import 'package:flutter_test/flutter_test.dart';
import 'package:gestao_contas_app/core/notifications/alert_evaluator.dart';
import 'package:gestao_contas_app/core/notifications/reminder_planner.dart';
import 'package:gestao_contas_app/core/utils/dashboard_calculator.dart';
import 'package:gestao_contas_app/features/expenses/domain/expense.dart';
import 'package:gestao_contas_app/features/finance/domain/fixed_expense.dart';
import 'package:gestao_contas_app/features/payment_methods/domain/payment_method.dart';
import 'package:gestao_contas_app/features/settings/domain/app_settings.dart';

void main() {
  final now = DateTime(2026, 12, 20, 10);

  FixedExpense fixed(String id, int dueDay, {bool active = true}) =>
      FixedExpense(
        id: id,
        title: 'Aluguel',
        amountInCents: 100000,
        dueDay: dueDay,
        category: ExpenseCategory.housing,
        isActive: active,
      );

  group('ReminderPlanner', () {
    test('desligado não agenda nada', () {
      final result = ReminderPlanner.plan(
        now: now,
        settings: const AppSettings(),
        fixedExpenses: [fixed('f1', 25)],
        paymentMethods: const [],
      );
      expect(result, isEmpty);
    });

    test(
      'gasto fixo: avisa N dias antes às 9h e repete nos meses seguintes',
      () {
        final result = ReminderPlanner.plan(
          now: now,
          settings: const AppSettings(
            notifyFixedDue: true,
            fixedDueLeadDays: 2,
          ),
          fixedExpenses: [fixed('f1', 25)],
          paymentMethods: const [],
        );

        expect(result.first.when, DateTime(2026, 12, 23, 9));
        expect(result.first.body, contains('vence em 2 dias (25/12)'));
        expect(result.length, ReminderPlanner.monthsAhead + 1);
        expect(result[1].when, DateTime(2027, 1, 23, 9));
      },
    );

    test('ignora lembretes no passado e gastos pausados', () {
      final result = ReminderPlanner.plan(
        now: now,
        settings: const AppSettings(notifyFixedDue: true, fixedDueLeadDays: 2),
        fixedExpenses: [fixed('f1', 21), fixed('f2', 28, active: false)],
        paymentMethods: const [],
      );

      // Dez/21 menos 2 dias (19/12) já passou; começa em Janeiro.
      expect(result.first.when, DateTime(2027, 1, 19, 9));
      expect(result.any((r) => r.body.contains('28/')), isFalse);
    });

    test('vencimento dia 31 cai no último dia de meses curtos', () {
      final result = ReminderPlanner.plan(
        now: now,
        settings: const AppSettings(notifyFixedDue: true, fixedDueLeadDays: 0),
        fixedExpenses: [fixed('f1', 31)],
        paymentMethods: const [],
      );

      final feb = result.firstWhere((r) => r.when.month == 2);
      expect(feb.when, DateTime(2027, 2, 28, 9));
      expect(feb.body, contains('vence hoje'));
    });

    test('fatura: só cartões de crédito pessoais com dia de vencimento', () {
      const personal = PaymentMethod(
        id: 'pm1',
        name: 'Nubank',
        type: PaymentMethodType.creditCard,
        dueDay: 28,
      );
      const noDueDay = PaymentMethod(
        id: 'pm2',
        name: 'Inter',
        type: PaymentMethodType.creditCard,
      );
      const group = PaymentMethod(
        id: 'pm3',
        name: 'Cartão do grupo',
        type: PaymentMethodType.creditCard,
        dueDay: 10,
        groupId: 'g1',
      );

      final result = ReminderPlanner.plan(
        now: now,
        settings: const AppSettings(notifyCardDue: true, cardDueLeadDays: 3),
        fixedExpenses: const [],
        paymentMethods: [personal, noDueDay, group],
      );

      expect(result.every((r) => r.title.contains('Fatura')), isTrue);
      expect(result.every((r) => r.body.contains('Nubank')), isTrue);
      expect(result.first.when, DateTime(2026, 12, 25, 9));
    });

    test('ids são estáveis e distintos por item e mês', () {
      final a = ReminderPlanner.stableId('fixed|f1|2026-12');
      expect(a, ReminderPlanner.stableId('fixed|f1|2026-12'));
      expect(a, isNot(ReminderPlanner.stableId('fixed|f1|2027-1')));
      expect(a, lessThan(0x40000000));
    });
  });

  group('AlertEvaluator', () {
    CardDebtItem card(int charged, {int limit = 100000}) => CardDebtItem(
      cardKey: 'pm_nubank',
      cardName: 'Nubank',
      cardType: PaymentMethodType.creditCard,
      ownerId: 'me',
      ownerName: 'Você',
      isMyCard: true,
      totalChargedInCents: charged,
      myShareInCents: charged,
      othersShareInCents: 0,
      itemsCount: 1,
      limitInCents: limit,
    );

    List<PlannedAlert> evaluate({
      required AppSettings settings,
      List<CardDebtItem> cards = const [],
      List<PendingGroupDebt> debts = const [],
      int year = 2026,
      int month = 12,
    }) {
      return AlertEvaluator.evaluate(
        now: now,
        year: year,
        month: month,
        myCards: cards,
        pendingDebts: debts,
        settings: settings,
      );
    }

    test('alerta de limite dispara ao atingir o percentual', () {
      const settings = AppSettings(cardLimitAlertPercent: 80);

      final over = evaluate(settings: settings, cards: [card(85000)]);
      expect(over.length, 1);
      expect(over.first.body, contains('85%'));
      expect(over.first.key, 'limit|pm_nubank|2026-12');

      expect(evaluate(settings: settings, cards: [card(70000)]), isEmpty);
    });

    test(
      'não avalia limite de mês diferente do atual nem com alerta desligado',
      () {
        const settings = AppSettings(cardLimitAlertPercent: 80);

        expect(
          evaluate(settings: settings, cards: [card(95000)], month: 11),
          isEmpty,
        );
        expect(
          evaluate(settings: const AppSettings(), cards: [card(95000)]),
          isEmpty,
        );
      },
    );

    test('dívidas em grupos: só as que EU devo, um aviso por semana', () {
      const settings = AppSettings(notifyGroupDebts: true);
      const iOwe = PendingGroupDebt(
        groupId: 'g1',
        groupName: 'Casa',
        counterpartyId: 'maria',
        counterpartyName: 'Maria',
        amountInCents: 5000,
        iOwe: true,
      );
      const owedToMe = PendingGroupDebt(
        groupId: 'g1',
        groupName: 'Casa',
        counterpartyId: 'joao',
        counterpartyName: 'João',
        amountInCents: 3000,
        iOwe: false,
      );

      final alerts = evaluate(settings: settings, debts: [iOwe, owedToMe]);
      expect(alerts.length, 1);
      // 20/12/2026 é domingo: a semana começa na segunda 14/12.
      expect(alerts.first.key, 'debt|20261214');
      expect(alerts.first.body, contains('1 pendência'));

      expect(evaluate(settings: settings, debts: [owedToMe]), isEmpty);
    });

    test('ids de alerta ficam na faixa separada dos lembretes', () {
      const alert = PlannedAlert(key: 'x', title: 't', body: 'b');
      expect(alert.id & 0x40000000, 0x40000000);
    });
  });
}
