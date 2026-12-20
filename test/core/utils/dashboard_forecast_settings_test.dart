import 'package:flutter_test/flutter_test.dart';
import 'package:gestao_contas_app/core/utils/dashboard_calculator.dart';
import 'package:gestao_contas_app/core/utils/split_calculator.dart';
import 'package:gestao_contas_app/features/expenses/domain/expense.dart';
import 'package:gestao_contas_app/features/finance/domain/fixed_expense.dart';

void main() {
  const me = 'user_me';

  const aluguel = FixedExpense(
    id: 'f1',
    title: 'Aluguel',
    amountInCents: 100000, // R$ 1.000,00
    dueDay: 5,
    category: ExpenseCategory.housing,
  );

  // Parcela pessoal 2/2 em Jan/2027 (mês seguinte ao selecionado, Dez/2026).
  final parcelaJaneiro = Expense(
    id: 'p_jan',
    ownerId: me,
    title: 'Tênis',
    category: ExpenseCategory.shopping,
    totalAmountInCents: 15000,
    date: DateTime(2027, 1, 15),
    paidByUserId: me,
    installmentGroupId: 'inst_tenis',
    installmentNumber: 2,
    installmentTotal: 2,
    purchaseTotalInCents: 30000,
    splitType: SplitType.equal,
    splits: const {me: 15000},
  );

  DashboardSummary calculate({
    int? salary,
    bool includeFixed = true,
    bool includeInstallments = true,
    int? savingsGoal,
    int forecastMonths = 3,
  }) {
    return DashboardCalculator.calculate(
      currentUserId: me,
      year: 2026,
      month: 12,
      monthlySalaryInCents: salary,
      personalExpenses: [parcelaJaneiro],
      fixedExpenses: const [aluguel],
      personalPaymentMethods: const [],
      groups: const [],
      forecastMonthsCount: forecastMonths,
      includeFixedInForecast: includeFixed,
      includeInstallmentsInForecast: includeInstallments,
      monthlySavingsGoalInCents: savingsGoal,
    );
  }

  group('Previsão configurável', () {
    test('padrão inclui fixos e parcelas nos meses seguintes', () {
      final summary = calculate();

      expect(summary.monthlyForecast[1].fixedInCents, 100000);
      expect(summary.monthlyForecast[1].installmentsInCents, 15000);
      expect(summary.monthlyForecast[1].totalInCents, 115000);
    });

    test('sem fixos: meses seguintes não somam fixos, o selecionado sim', () {
      final summary = calculate(includeFixed: false);

      expect(summary.monthlyForecast[0].fixedInCents, 100000);
      expect(
        summary.monthlyForecast[0].totalInCents,
        summary.totalMonthlyDueInCents,
      );
      expect(summary.monthlyForecast[1].fixedInCents, 0);
      expect(summary.monthlyForecast[1].totalInCents, 15000);
    });

    test('sem parcelas: meses seguintes não somam parcelas', () {
      final summary = calculate(includeInstallments: false);

      expect(summary.monthlyForecast[1].installmentsInCents, 0);
      expect(summary.monthlyForecast[1].personalInCents, 0);
      expect(summary.monthlyForecast[1].totalInCents, 100000);
    });

    test('respeita a quantidade de meses configurada', () {
      expect(calculate(forecastMonths: 3).monthlyForecast.length, 3);
      expect(calculate(forecastMonths: 12).monthlyForecast.length, 12);
    });
  });

  group('Meta de economia', () {
    // Salário 4.000 - fixos 1.000 = sobra de 3.000 em Dez/2026
    test('atingida quando a sobra cobre a meta', () {
      final summary = calculate(salary: 400000, savingsGoal: 250000);

      expect(summary.savingsGoalGapInCents, 50000);
      expect(summary.savingsGoalReached, isTrue);
    });

    test('não atingida mostra quanto falta', () {
      final summary = calculate(salary: 400000, savingsGoal: 350000);

      expect(summary.savingsGoalGapInCents, -50000);
      expect(summary.savingsGoalReached, isFalse);
    });

    test('sem meta ou sem renda não há situação da meta', () {
      expect(calculate(salary: 400000).savingsGoalGapInCents, isNull);
      expect(calculate(savingsGoal: 100000).savingsGoalGapInCents, isNull);
    });
  });
}
