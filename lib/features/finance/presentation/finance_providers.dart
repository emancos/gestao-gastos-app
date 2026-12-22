import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/presentation/auth_providers.dart';
import '../data/finance_repository.dart';
import '../data/monthly_closure_repository.dart';
import '../domain/extra_income.dart';
import '../domain/fixed_expense.dart';
import '../domain/monthly_closure.dart';

final financeRepositoryProvider = Provider<FinanceRepository>((ref) {
  return FinanceRepository();
});

final monthlyClosureRepositoryProvider = Provider<MonthlyClosureRepository>((
  ref,
) {
  return MonthlyClosureRepository();
});

/// Observa o mapa de fechamentos/quitações mensais (`YYYY-MM` -> [MonthlyClosure]).
final monthlyClosuresProvider = StreamProvider<Map<String, MonthlyClosure>>((
  ref,
) {
  final user = ref.watch(authStateProvider).value;
  if (user == null) return Stream.value(const {});

  return ref
      .watch(monthlyClosureRepositoryProvider)
      .watchMonthlyClosures(user.uid);
});

/// Observa o salário mensal cadastrado pelo usuário em centavos (null se não definido).
final monthlySalaryInCentsProvider = StreamProvider<int?>((ref) {
  final user = ref.watch(authStateProvider).value;
  if (user == null) return Stream.value(null);

  return ref
      .watch(financeRepositoryProvider)
      .watchMonthlySalaryInCents(user.uid);
});

/// Observa a lista de gastos fixos mensais do usuário (ativos e pausados).
final fixedExpensesProvider = StreamProvider<List<FixedExpense>>((ref) {
  final user = ref.watch(authStateProvider).value;
  if (user == null) return Stream.value(const []);

  return ref.watch(financeRepositoryProvider).watchFixedExpenses(user.uid);
});

/// Soma rápida de todos os gastos fixos atualmente ativos (em centavos).
final activeFixedExpensesTotalProvider = Provider<int>((ref) {
  final expenses = ref.watch(fixedExpensesProvider).value ?? const [];
  return expenses
      .where((item) => item.isActive)
      .fold<int>(0, (sum, item) => sum + item.amountInCents);
});

/// Mês de competência usado para filtrar entradas extras (ano + mês de 1 a 12).
typedef IncomeMonth = ({int year, int month});

/// Observa todas as entradas extras (saldo adicional) do usuário, de qualquer mês.
final extraIncomesProvider = StreamProvider<List<ExtraIncome>>((ref) {
  final user = ref.watch(authStateProvider).value;
  if (user == null) return Stream.value(const []);

  return ref.watch(financeRepositoryProvider).watchExtraIncomes(user.uid);
});

/// Entradas extras de um mês específico.
/// Uso: `ref.watch(extraIncomesForMonthProvider((year: 2026, month: 12)))`.
final extraIncomesForMonthProvider =
    Provider.family<List<ExtraIncome>, IncomeMonth>((ref, target) {
      final all =
          ref.watch(extraIncomesProvider).value ?? const <ExtraIncome>[];
      return all
          .where((item) => item.appliesToMonth(target.year, target.month))
          .toList();
    });

/// Soma (em centavos) das entradas extras de um mês específico.
final extraIncomesTotalForMonthProvider = Provider.family<int, IncomeMonth>((
  ref,
  target,
) {
  final items = ref.watch(extraIncomesForMonthProvider(target));
  return items.fold<int>(0, (sum, item) => sum + item.amountInCents);
});
