import 'package:flutter_test/flutter_test.dart';
import 'package:gestao_contas_app/core/utils/dashboard_calculator.dart';
import 'package:gestao_contas_app/core/utils/financial_period.dart';
import 'package:gestao_contas_app/core/utils/split_calculator.dart';
import 'package:gestao_contas_app/features/expenses/domain/expense.dart';

void main() {
  group('FinancialPeriod', () {
    test('início no dia 1 equivale ao mês de calendário', () {
      expect(
        FinancialPeriod.contains(DateTime(2026, 12, 1), 2026, 12, 1),
        isTrue,
      );
      expect(
        FinancialPeriod.contains(DateTime(2026, 12, 31, 23, 59), 2026, 12, 1),
        isTrue,
      );
      expect(
        FinancialPeriod.contains(DateTime(2027, 1, 1), 2026, 12, 1),
        isFalse,
      );
      expect(
        FinancialPeriod.contains(DateTime(2026, 11, 30), 2026, 12, 1),
        isFalse,
      );
    });

    test('início no dia 20: Dez/2026 vai de 20/12 a 19/01', () {
      expect(
        FinancialPeriod.contains(DateTime(2026, 12, 19, 23, 59), 2026, 12, 20),
        isFalse,
      );
      expect(
        FinancialPeriod.contains(DateTime(2026, 12, 20), 2026, 12, 20),
        isTrue,
      );
      expect(
        FinancialPeriod.contains(DateTime(2027, 1, 19, 23, 59), 2026, 12, 20),
        isTrue,
      );
      expect(
        FinancialPeriod.contains(DateTime(2027, 1, 20), 2026, 12, 20),
        isFalse,
      );
    });

    test('virada de ano e rótulo do período', () {
      expect(FinancialPeriod.rangeLabel(2026, 12, 20), '20/12 a 19/01');
      expect(FinancialPeriod.rangeLabel(2026, 12, 1), '01/12 a 31/12');
      expect(FinancialPeriod.rangeLabel(2026, 2, 5), '05/02 a 04/03');
    });

    test('mês financeiro atual conforme o dia de hoje', () {
      // Dia 15/12 com início no dia 20 ainda é o período de Novembro.
      expect(
        FinancialPeriod.currentMonth(DateTime(2026, 12, 15), 20),
        DateTime(2026, 11),
      );
      expect(
        FinancialPeriod.currentMonth(DateTime(2026, 12, 20), 20),
        DateTime(2026, 12),
      );
      expect(
        FinancialPeriod.currentMonth(DateTime(2026, 12, 25), 20),
        DateTime(2026, 12),
      );
      // Em Janeiro, antes do início, volta para Dezembro do ano anterior.
      expect(
        FinancialPeriod.currentMonth(DateTime(2027, 1, 10), 20),
        DateTime(2026, 12),
      );
      expect(
        FinancialPeriod.currentMonth(DateTime(2027, 1, 10), 1),
        DateTime(2027, 1),
      );
    });
  });

  group('DashboardCalculator com mês financeiro', () {
    const me = 'user_me';

    Expense expense(String id, DateTime date, int cents) => Expense(
      id: id,
      ownerId: me,
      title: id,
      category: ExpenseCategory.food,
      totalAmountInCents: cents,
      date: date,
      paidByUserId: me,
      splitType: SplitType.equal,
      splits: {me: cents},
    );

    DashboardSummary calculate(int startDay, {int month = 12}) {
      return DashboardCalculator.calculate(
        currentUserId: me,
        year: 2026,
        month: month,
        monthlySalaryInCents: null,
        personalExpenses: [
          expense('antes', DateTime(2026, 12, 19), 1000),
          expense('inicio', DateTime(2026, 12, 20), 2000),
          expense('virada', DateTime(2027, 1, 5), 4000),
          expense('fim', DateTime(2027, 1, 19), 8000),
          expense('proximo', DateTime(2027, 1, 20), 16000),
        ],
        fixedExpenses: const [],
        personalPaymentMethods: const [],
        groups: const [],
        forecastMonthsCount: 2,
        financialMonthStartDay: startDay,
      );
    }

    test('com início no dia 20, Dez/2026 soma 20/12 a 19/01', () {
      final summary = calculate(20);

      expect(summary.personalTotalInCents, 2000 + 4000 + 8000);
      expect(summary.personalExpensesCount, 3);
      // Previsão: Dez (período atual) e Jan/2027 (20/01 em diante).
      expect(summary.monthlyForecast[0].personalInCents, 14000);
      expect(summary.monthlyForecast[1].personalInCents, 16000);
    });

    test('com início no dia 1 mantém o mês de calendário', () {
      final summary = calculate(1);

      expect(summary.personalTotalInCents, 1000 + 2000);
      expect(summary.personalExpensesCount, 2);
    });
  });
}
