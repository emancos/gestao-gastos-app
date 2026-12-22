import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/utils/dashboard_calculator.dart';
import '../../../core/utils/financial_period.dart';
import '../../../core/utils/installment_calculator.dart';
import '../../../core/utils/monthly_settlement_calculator.dart';
import '../../auth/presentation/auth_providers.dart';
import '../../expenses/domain/expense.dart';
import '../../expenses/presentation/expense_providers.dart';
import '../../finance/domain/extra_income.dart';
import '../../finance/domain/fixed_expense.dart';
import '../../finance/domain/monthly_closure.dart';
import '../../finance/presentation/finance_providers.dart';
import '../../groups/domain/group.dart';
import '../../groups/domain/settlement.dart';
import '../../groups/presentation/group_providers.dart';
import '../../settings/presentation/settings_providers.dart';
import '../../payment_methods/domain/payment_method.dart';
import '../../payment_methods/presentation/payment_method_providers.dart';

/// Calcula qual mês deveria ser exibido por padrão no Dashboard considerando
/// o mês financeiro atual e o avanço automático quando o mês está 100% quitado.
final initialDashboardMonthResolutionProvider =
    Provider<InitialDashboardMonthResolution>((ref) {
      final startDay = ref.watch(
        appSettingsProvider.select((s) => s.financialMonthStartDay),
      );
      final autoAdvance = ref.watch(
        appSettingsProvider.select((s) => s.autoAdvanceSettledMonth),
      );
      final personalExpenses =
          ref.watch(personalExpensesProvider).value ?? const <Expense>[];
      final fixedExpenses =
          ref.watch(fixedExpensesProvider).value ?? const <FixedExpense>[];
      final closures =
          ref.watch(monthlyClosuresProvider).value ??
          const <String, MonthlyClosure>{};

      return MonthlySettlementCalculator.resolveInitialMonth(
        today: DateTime.now(),
        financialMonthStartDay: startDay,
        autoAdvanceSettledMonth: autoAdvance,
        personalExpenses: personalExpenses,
        fixedExpenses: fixedExpenses,
        closures: closures,
      );
    });

/// Controla o mês financeiro atualmente selecionado no Dashboard
/// (sempre normalizado no dia 1; o nome do mês é o mês em que o período começa).
/// Enquanto o usuário não navegar manualmente, acompanha automaticamente a
/// resolução padrão (incluindo avanço automático quando o mês atual é quitado).
class SelectedDashboardMonthNotifier extends Notifier<DateTime> {
  DateTime? _manualSelection;

  @override
  DateTime build() {
    // Se o dia de início do mês financeiro mudar nas Configurações, limpa
    // a navegação manual e volta para o período padrão.
    ref.listen<int>(
      appSettingsProvider.select((s) => s.financialMonthStartDay),
      (_, _) => _manualSelection = null,
    );

    final resolved = ref.watch(initialDashboardMonthResolutionProvider);
    return _manualSelection ?? resolved.month;
  }

  void previousMonth() {
    final prev = InstallmentCalculator.addMonthsClamped(state, -1);
    final nextState = DateTime(prev.year, prev.month);
    _manualSelection = nextState;
    state = nextState;
  }

  void nextMonth() {
    final next = InstallmentCalculator.addMonthsClamped(state, 1);
    final nextState = DateTime(next.year, next.month);
    _manualSelection = nextState;
    state = nextState;
  }

  void selectMonth(int year, int month) {
    final nextState = DateTime(year, month);
    _manualSelection = nextState;
    state = nextState;
  }

  void goToCurrentMonth() {
    final startDay = ref.read(appSettingsProvider).financialMonthStartDay;
    final current = FinancialPeriod.currentMonth(DateTime.now(), startDay);
    _manualSelection = current;
    state = current;
  }

  void followAutoMonth() {
    _manualSelection = null;
    state = ref.read(initialDashboardMonthResolutionProvider).month;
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

/// Status de quitação (individuais + fixas) do mês atualmente selecionado no Dashboard.
final selectedMonthSettlementProvider = Provider<MonthlySettlementStatus>((
  ref,
) {
  final selected = ref.watch(selectedDashboardMonthProvider);
  final startDay = ref.watch(
    appSettingsProvider.select((s) => s.financialMonthStartDay),
  );
  final personalExpenses =
      ref.watch(personalExpensesProvider).value ?? const <Expense>[];
  final fixedExpenses =
      ref.watch(fixedExpensesProvider).value ?? const <FixedExpense>[];
  final closures =
      ref.watch(monthlyClosuresProvider).value ??
      const <String, MonthlyClosure>{};

  return MonthlySettlementCalculator.evaluateMonth(
    year: selected.year,
    month: selected.month,
    personalExpenses: personalExpenses,
    fixedExpenses: fixedExpenses,
    closures: closures,
    financialMonthStartDay: startDay,
  );
});

/// Quando o Dashboard está exibindo o mês avançado automaticamente (porque o
/// mês atual foi 100% quitado), retorna o mês atual quitado; caso contrário null.
final autoAdvancedFromMonthProvider = Provider<DateTime?>((ref) {
  final selected = ref.watch(selectedDashboardMonthProvider);
  final resolution = ref.watch(initialDashboardMonthResolutionProvider);
  if (!resolution.wasAutoAdvanced) return null;
  if (selected.year == resolution.month.year &&
      selected.month == resolution.month.month) {
    return resolution.autoAdvancedFrom;
  }
  return null;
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
