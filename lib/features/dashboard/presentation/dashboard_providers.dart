import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/utils/dashboard_calculator.dart';
import '../../../core/utils/financial_period.dart';
import '../../../core/utils/installment_calculator.dart';
import '../../auth/presentation/auth_providers.dart';
import '../../expenses/domain/expense.dart';
import '../../expenses/presentation/expense_providers.dart';
import '../../finance/domain/extra_income.dart';
import '../../finance/domain/fixed_expense.dart';
import '../../finance/presentation/finance_providers.dart';
import '../../groups/domain/group.dart';
import '../../groups/domain/settlement.dart';
import '../../groups/presentation/group_providers.dart';
import '../../settings/presentation/settings_providers.dart';
import '../../payment_methods/domain/payment_method.dart';
import '../../payment_methods/presentation/payment_method_providers.dart';

/// Controla o mês financeiro atualmente selecionado no Dashboard
/// (sempre normalizado no dia 1; o nome do mês é o mês em que o período começa).
class SelectedDashboardMonthNotifier extends Notifier<DateTime> {
  @override
  DateTime build() {
    // Se o dia de início do mês financeiro mudar nas Configurações, volta
    // para o período atual.
    final startDay = ref.watch(
      appSettingsProvider.select((s) => s.financialMonthStartDay),
    );
    return FinancialPeriod.currentMonth(DateTime.now(), startDay);
  }

  void previousMonth() {
    final prev = InstallmentCalculator.addMonthsClamped(state, -1);
    state = DateTime(prev.year, prev.month);
  }

  void nextMonth() {
    final next = InstallmentCalculator.addMonthsClamped(state, 1);
    state = DateTime(next.year, next.month);
  }

  void selectMonth(int year, int month) {
    state = DateTime(year, month);
  }

  void goToCurrentMonth() {
    final startDay = ref.read(appSettingsProvider).financialMonthStartDay;
    state = FinancialPeriod.currentMonth(DateTime.now(), startDay);
  }
}

final selectedDashboardMonthProvider =
    NotifierProvider<SelectedDashboardMonthNotifier, DateTime>(
      SelectedDashboardMonthNotifier.new,
    );

/// Indica se o mês selecionado no Dashboard é o mês financeiro atual.
final isViewingCurrentMonthProvider = Provider<bool>((ref) {
  final selected = ref.watch(selectedDashboardMonthProvider);
  final startDay = ref.watch(
    appSettingsProvider.select((s) => s.financialMonthStartDay),
  );
  final current = FinancialPeriod.currentMonth(DateTime.now(), startDay);
  return selected.year == current.year && selected.month == current.month;
});

/// Consolida todos os streams financeiros do usuário e calcula o [DashboardSummary] do mês.
final dashboardSummaryProvider = Provider<AsyncValue<DashboardSummary>>((ref) {
  final authAsync = ref.watch(authStateProvider);
  final user = authAsync.value;

  if (user == null) {
    if (authAsync.hasError) {
      return AsyncValue.error(
        authAsync.error!,
        authAsync.stackTrace ?? StackTrace.current,
      );
    }
    return const AsyncValue.loading();
  }

  final selectedMonth = ref.watch(selectedDashboardMonthProvider);
  final salaryAsync = ref.watch(monthlySalaryInCentsProvider);
  final personalAsync = ref.watch(personalExpensesProvider);
  final fixedAsync = ref.watch(fixedExpensesProvider);
  final extraIncomesAsync = ref.watch(extraIncomesProvider);
  final settings = ref.watch(appSettingsProvider);
  final methodsAsync = ref.watch(paymentMethodsProvider);
  final groupsAsync = ref.watch(userGroupsProvider);

  // Propaga erro apenas se algum stream principal falhar sem cache local
  final primaryStreams = <AsyncValue<Object?>>[
    personalAsync,
    fixedAsync,
    groupsAsync,
  ];
  for (final stream in primaryStreams) {
    if (stream.hasError && !stream.hasValue) {
      return AsyncValue.error(
        stream.error!,
        stream.stackTrace ?? StackTrace.current,
      );
    }
  }

  // Exibe loading inicial apenas enquanto ainda não há dados em cache
  final isInitialLoading = primaryStreams.any(
    (stream) => stream.isLoading && !stream.hasValue,
  );
  if (isInitialLoading) {
    return const AsyncValue.loading();
  }

  final personalExpenses = personalAsync.value ?? const <Expense>[];
  final fixedExpenses = fixedAsync.value ?? const <FixedExpense>[];
  final personalMethods = methodsAsync.value ?? const <PaymentMethod>[];
  final groups = groupsAsync.value ?? const <Group>[];
  // Entradas extras não bloqueiam o Dashboard: enquanto carregam (ou se falharem), valem 0.
  final extraIncomes = extraIncomesAsync.value ?? const <ExtraIncome>[];

  // Observa as despesas e quitações de cada grupo do usuário
  final groupInputs = <GroupDashboardInput>[];
  for (final group in groups) {
    final groupExpenses =
        ref.watch(groupExpensesProvider(group.id)).value ?? const <Expense>[];
    final groupSettlements =
        ref.watch(groupSettlementsProvider(group.id)).value ??
        const <Settlement>[];

    groupInputs.add(
      GroupDashboardInput(
        group: group,
        expenses: groupExpenses,
        settlements: groupSettlements,
      ),
    );
  }

  final summary = DashboardCalculator.calculate(
    currentUserId: user.uid,
    year: selectedMonth.year,
    month: selectedMonth.month,
    monthlySalaryInCents: salaryAsync.value,
    personalExpenses: personalExpenses,
    fixedExpenses: fixedExpenses,
    personalPaymentMethods: personalMethods,
    groups: groupInputs,
    extraIncomes: extraIncomes,
    forecastMonthsCount: settings.forecastMonthsCount,
    includeFixedInForecast: settings.forecastIncludeFixed,
    includeInstallmentsInForecast: settings.forecastIncludeInstallments,
    monthlySavingsGoalInCents: settings.monthlySavingsGoalInCents,
    financialMonthStartDay: settings.financialMonthStartDay,
  );

  return AsyncValue.data(summary);
});
