import 'package:flutter_test/flutter_test.dart';
import 'package:gestao_contas_app/core/utils/dashboard_calculator.dart';
import 'package:gestao_contas_app/core/utils/split_calculator.dart';
import 'package:gestao_contas_app/features/expenses/domain/expense.dart';
import 'package:gestao_contas_app/features/groups/domain/group.dart';
import 'package:gestao_contas_app/features/groups/domain/settlement.dart';
import 'package:gestao_contas_app/features/settings/domain/app_settings.dart';

Group _group() {
  return const Group(
    id: 'g1',
    name: 'Casa',
    createdBy: 'maria',
    inviteCode: 'CASA01',
    memberIds: ['eu', 'maria'],
    members: {
      'eu': GroupMember(id: 'eu', name: 'Eu'),
      'maria': GroupMember(id: 'maria', name: 'Maria'),
    },
  );
}

Expense _groupInstallment({
  required String id,
  required int number,
  required int total,
  required DateTime date,
  int shareCents = 10000,
}) {
  return Expense(
    id: id,
    groupId: 'g1',
    ownerId: 'maria',
    title: 'TV Sala',
    category: ExpenseCategory.shopping,
    totalAmountInCents: shareCents * 2,
    date: date,
    paidByUserId: 'maria',
    splitType: SplitType.equal,
    splits: {'eu': shareCents, 'maria': shareCents},
    installmentGroupId: 'inst_tv',
    installmentNumber: number,
    installmentTotal: total,
    purchaseTotalInCents: shareCents * 2 * total,
  );
}

void main() {
  group('DashboardCalculator — Dívidas em grupo no mês vs total', () {
    test('exibe apenas a parcela do mês no aviso e separa saldo do mês do total', () {
      final expenses = [
        _groupInstallment(
          id: 'p1',
          number: 1,
          total: 10,
          date: DateTime(2026, 12, 27),
        ),
        _groupInstallment(
          id: 'p2',
          number: 2,
          total: 10,
          date: DateTime(2027, 1, 27),
        ),
        _groupInstallment(
          id: 'p3',
          number: 3,
          total: 10,
          date: DateTime(2027, 2, 27),
        ),
      ];

      final summary = DashboardCalculator.calculate(
        currentUserId: 'eu',
        year: 2026,
        month: 12,
        monthlySalaryInCents: 500000,
        personalExpenses: const [],
        fixedExpenses: const [],
        personalPaymentMethods: const [],
        groups: [
          GroupDashboardInput(
            group: _group(),
            expenses: expenses,
            settlements: const [],
          ),
        ],
      );

      // Total geral inclui parcelas futuras (R$ 300,00)
      expect(summary.totalToPayInGroupsInCents, 30000);
      // Saldo do mês inclui apenas a parcela de Dezembro (R$ 100,00)
      expect(summary.monthlyToPayInGroupsInCents, 10000);
      expect(summary.monthlyGroupDebtItems.length, 1);
      expect(summary.monthlyGroupDebtItems.first.amountDueInCents, 10000);
      expect(summary.monthlyGroupDebtItems.first.paymentTypeLabel, 'Parcela 1/10');
    });

    test('abate parcela quitada via Settlement em ordem cronológica (FIFO)', () {
      final expenses = [
        _groupInstallment(
          id: 'p1',
          number: 1,
          total: 10,
          date: DateTime(2026, 11, 27),
        ),
        _groupInstallment(
          id: 'p2',
          number: 2,
          total: 10,
          date: DateTime(2026, 12, 27),
        ),
      ];

      final settlement = Settlement(
        id: 's1',
        groupId: 'g1',
        fromMemberId: 'eu',
        toMemberId: 'maria',
        amountInCents: 10000,
        date: DateTime(2026, 11, 28),
        createdBy: 'eu',
      );

      final summary = DashboardCalculator.calculate(
        currentUserId: 'eu',
        year: 2026,
        month: 12,
        monthlySalaryInCents: 500000,
        personalExpenses: const [],
        fixedExpenses: const [],
        personalPaymentMethods: const [],
        groups: [
          GroupDashboardInput(
            group: _group(),
            expenses: expenses,
            settlements: [settlement],
          ),
        ],
      );

      expect(summary.monthlyGroupDebtItems.length, 1);
      expect(summary.monthlyGroupDebtItems.first.expenseId, 'p2');
      expect(summary.monthlyGroupDebtItems.first.paymentTypeLabel, 'Parcela 2/10');
      expect(summary.monthlyGroupDebtItems.first.amountDueInCents, 10000);
    });
  });

  group('MonthlyGroupDebtItem.canDismiss', () {
    test('permite fechar com X apenas quando faltam mais dias que leadDays', () {
      final item = MonthlyGroupDebtItem(
        groupId: 'g1',
        groupName: 'Casa',
        expenseId: 'p1',
        title: 'TV Sala',
        creditorId: 'maria',
        creditorName: 'Maria',
        dueDate: DateTime(2026, 12, 26),
        amountDueInCents: 10000,
        isInstallment: true,
        installmentLabel: '3/10',
      );

      // Antecedência configurada = 3 dias
      // 22/12 -> faltam 4 dias (> 3) => pode fechar
      expect(item.canDismiss(DateTime(2026, 12, 22), 3), isTrue);
      // 23/12 -> faltam 3 dias (== 3) => travado
      expect(item.canDismiss(DateTime(2026, 12, 23), 3), isFalse);
      // 26/12 -> vence hoje (0 <= 3) => travado
      expect(item.canDismiss(DateTime(2026, 12, 26), 3), isFalse);
      // 28/12 -> vencido (-2 <= 3) => travado
      expect(item.canDismiss(DateTime(2026, 12, 28), 3), isFalse);
    });
  });

  group('AppSettings groupDebtLeadDays', () {
    test('usa padrão 3 dias, faz clamp 0..7 e persiste no mapa', () {
      expect(const AppSettings().groupDebtLeadDays, 3);
      expect(AppSettings.fromMap(const {}).groupDebtLeadDays, 3);
      expect(AppSettings.fromMap({'groupDebtLeadDays': 99}).groupDebtLeadDays, 7);

      final custom = const AppSettings().copyWith(groupDebtLeadDays: 5);
      expect(AppSettings.fromMap(custom.toMap()).groupDebtLeadDays, 5);
    });
  });
}
