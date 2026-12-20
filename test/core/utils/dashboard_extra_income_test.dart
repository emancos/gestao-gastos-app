import 'package:flutter_test/flutter_test.dart';
import 'package:gestao_contas_app/core/utils/dashboard_calculator.dart';
import 'package:gestao_contas_app/features/expenses/domain/expense.dart';
import 'package:gestao_contas_app/features/finance/domain/extra_income.dart';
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

  final extras = [
    const ExtraIncome(
      id: 'e1',
      title: 'Freelance',
      amountInCents: 50000,
      year: 2026,
      month: 12,
    ),
    const ExtraIncome(
      id: 'e2',
      title: 'Venda de bicicleta',
      amountInCents: 20000,
      year: 2026,
      month: 12,
    ),
    const ExtraIncome(
      id: 'e3',
      title: '13º',
      amountInCents: 30000,
      year: 2027,
      month: 1,
    ),
    // Outro ano: não pode entrar em Dez/2026
    const ExtraIncome(
      id: 'e4',
      title: 'Bônus antigo',
      amountInCents: 99999,
      year: 2025,
      month: 12,
    ),
  ];

  DashboardSummary calculate({int? salary, List<ExtraIncome>? incomes}) {
    return DashboardCalculator.calculate(
      currentUserId: me,
      year: 2026,
      month: 12,
      monthlySalaryInCents: salary,
      personalExpenses: const [],
      fixedExpenses: const [aluguel],
      personalPaymentMethods: const [],
      groups: const [],
      extraIncomes: incomes ?? const [],
      forecastMonthsCount: 3,
    );
  }

  group('DashboardCalculator - entradas extras', () {
    test('soma só as entradas do mês selecionado e eleva a renda total', () {
      final summary = calculate(salary: 400000, incomes: extras);

      expect(summary.extraIncomeInCents, 70000);
      expect(summary.extraIncomesCount, 2);
      expect(summary.totalIncomeInCents, 470000);

      // Saídas do mês: apenas o aluguel (100000)
      expect(summary.totalMonthlyDueInCents, 100000);
      expect(summary.salaryRemainingInCents, 370000);
      expect(summary.salaryCommittedRatio, closeTo(100000 / 470000, 0.0001));
    });

    test('previsão carrega as entradas extras de cada mês', () {
      final summary = calculate(salary: 400000, incomes: extras);

      expect(summary.monthlyForecast.length, 3);
      expect(summary.monthlyForecast[0].extraIncomeInCents, 70000); // Dez/2026
      expect(summary.monthlyForecast[1].extraIncomeInCents, 30000); // Jan/2027
      expect(summary.monthlyForecast[2].extraIncomeInCents, 0); // Fev/2027
      // Entradas extras não alteram o total de saídas
      expect(summary.monthlyForecast[0].totalInCents, 100000);
    });

    test('funciona sem salário: renda vem só das entradas extras', () {
      final summary = calculate(salary: null, incomes: extras);

      expect(summary.totalIncomeInCents, 70000);
      expect(summary.salaryRemainingInCents, -30000); // 70000 - 100000
      expect(summary.salaryCommittedRatio, closeTo(100000 / 70000, 0.0001));
    });

    test('sem salário e sem entradas, renda e sobra ficam indefinidas', () {
      final summary = calculate(salary: null);

      expect(summary.totalIncomeInCents, 0);
      expect(summary.salaryRemainingInCents, isNull);
      expect(summary.salaryCommittedRatio, isNull);
    });
  });
}
