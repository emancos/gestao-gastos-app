import 'package:flutter_test/flutter_test.dart';
import 'package:gestao_contas_app/core/utils/monthly_settlement_calculator.dart';
import 'package:gestao_contas_app/core/utils/split_calculator.dart';
import 'package:gestao_contas_app/features/expenses/domain/expense.dart';
import 'package:gestao_contas_app/features/finance/domain/fixed_expense.dart';
import 'package:gestao_contas_app/features/finance/domain/monthly_closure.dart';
import 'package:gestao_contas_app/features/settings/domain/app_settings.dart';

Expense _personal({
  required String id,
  required DateTime date,
  required int cents,
  bool isPaid = false,
}) {
  return Expense(
    id: id,
    ownerId: 'u1',
    title: 'Despesa $id',
    category: ExpenseCategory.bills,
    totalAmountInCents: cents,
    date: date,
    paidByUserId: 'u1',
    splitType: SplitType.equal,
    splits: {'u1': cents},
    isPaid: isPaid,
  );
}

FixedExpense _fixed({
  required String id,
  required int cents,
  int dueDay = 10,
  bool isActive = true,
}) {
  return FixedExpense(
    id: id,
    title: 'Fixo $id',
    amountInCents: cents,
    dueDay: dueDay,
    category: ExpenseCategory.housing,
    isActive: isActive,
  );
}

void main() {
  group('Expense.defaultPaidForPaymentMethod', () {
    test('Pix, Dinheiro, Débito e Conta à vista nascem pagas', () {
      expect(
        Expense.defaultPaidForPaymentMethod(paymentMethodType: 'pix'),
        isTrue,
      );
      expect(
        Expense.defaultPaidForPaymentMethod(paymentMethodType: 'cash'),
        isTrue,
      );
      expect(
        Expense.defaultPaidForPaymentMethod(paymentMethodType: 'debitCard'),
        isTrue,
      );
      expect(
        Expense.defaultPaidForPaymentMethod(paymentMethodType: 'bankAccount'),
        isTrue,
      );
    });

    test('Cartão de Crédito, nulo e parceladas nascem em aberto', () {
      expect(
        Expense.defaultPaidForPaymentMethod(paymentMethodType: 'creditCard'),
        isFalse,
      );
      expect(
        Expense.defaultPaidForPaymentMethod(paymentMethodType: null),
        isFalse,
      );
      expect(
        Expense.defaultPaidForPaymentMethod(
          paymentMethodType: 'pix',
          isInstallment: true,
        ),
        isFalse,
      );
    });
  });

  group('MonthlySettlementCalculator', () {
    test('calcula progresso parcial de despesas individuais e fixas', () {
      final status = MonthlySettlementCalculator.evaluateMonth(
        year: 2026,
        month: 12,
        personalExpenses: [
          _personal(id: 'p1', date: DateTime(2026, 12, 5), cents: 10000, isPaid: true),
          _personal(id: 'p2', date: DateTime(2026, 12, 18), cents: 20000, isPaid: false),
          _personal(id: 'p3', date: DateTime(2027, 1, 10), cents: 50000, isPaid: false),
        ],
        fixedExpenses: [
          _fixed(id: 'f1', cents: 120000, dueDay: 5),
          _fixed(id: 'f2', cents: 15000, dueDay: 15),
        ],
        closures: const {
          '2026-12': MonthlyClosure(
            monthKey: '2026-12',
            paidFixedIds: {'f1'},
          ),
        },
      );

      expect(status.totalCount, 4);
      expect(status.paidCount, 2);
      expect(status.pendingCount, 2);
      expect(status.paidAmountInCents, 130000);
      expect(status.remainingAmountInCents, 35000);
      expect(status.isSettled, isFalse);
      expect(status.progressRatio, closeTo(0.5, 0.001));
    });

    test('nova despesa em aberto reabre mês mesmo se isManuallyClosed for true', () {
      final status = MonthlySettlementCalculator.evaluateMonth(
        year: 2026,
        month: 12,
        personalExpenses: [
          _personal(id: 'p1', date: DateTime(2026, 12, 5), cents: 10000, isPaid: true),
          _personal(id: 'p2', date: DateTime(2026, 12, 22), cents: 5000, isPaid: false),
        ],
        fixedExpenses: [_fixed(id: 'f1', cents: 120000)],
        closures: const {
          '2026-12': MonthlyClosure(
            monthKey: '2026-12',
            paidFixedIds: {'f1'},
            isManuallyClosed: true,
          ),
        },
      );

      expect(status.isSettled, isFalse);
      expect(status.pendingPersonalExpenseIds, ['p2']);
    });

    test('avança automaticamente de Dez/2026 para Jan/2027 quando Dez está 100% quitado', () {
      final resolution = MonthlySettlementCalculator.resolveInitialMonth(
        today: DateTime(2026, 12, 22),
        financialMonthStartDay: 1,
        autoAdvanceSettledMonth: true,
        personalExpenses: [
          _personal(id: 'p1', date: DateTime(2026, 12, 10), cents: 20000, isPaid: true),
          _personal(id: 'p2', date: DateTime(2027, 1, 10), cents: 30000, isPaid: false),
        ],
        fixedExpenses: [_fixed(id: 'f1', cents: 100000)],
        closures: const {
          '2026-12': MonthlyClosure(
            monthKey: '2026-12',
            paidFixedIds: {'f1'},
          ),
        },
      );

      expect(resolution.wasAutoAdvanced, isTrue);
      expect(resolution.month, DateTime(2027, 1));
      expect(resolution.autoAdvancedFrom, DateTime(2026, 12));
    });

    test('não avança quando autoAdvanceSettledMonth está desativado', () {
      final resolution = MonthlySettlementCalculator.resolveInitialMonth(
        today: DateTime(2026, 12, 22),
        financialMonthStartDay: 1,
        autoAdvanceSettledMonth: false,
        personalExpenses: [
          _personal(id: 'p1', date: DateTime(2026, 12, 10), cents: 20000, isPaid: true),
        ],
        fixedExpenses: [_fixed(id: 'f1', cents: 100000)],
        closures: const {
          '2026-12': MonthlyClosure(
            monthKey: '2026-12',
            paidFixedIds: {'f1'},
          ),
        },
      );

      expect(resolution.wasAutoAdvanced, isFalse);
      expect(resolution.month, DateTime(2026, 12));
    });
  });

  group('AppSettings autoAdvanceSettledMonth', () {
    test('padrão é true e persiste false corretamente', () {
      expect(const AppSettings().autoAdvanceSettledMonth, isTrue);
      expect(AppSettings.fromMap(const {}).autoAdvanceSettledMonth, isTrue);

      final disabled = const AppSettings().copyWith(
        autoAdvanceSettledMonth: false,
      );
      final restored = AppSettings.fromMap(disabled.toMap());
      expect(restored.autoAdvanceSettledMonth, isFalse);
    });
  });
}
