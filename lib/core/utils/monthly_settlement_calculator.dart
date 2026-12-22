import '../../features/expenses/domain/expense.dart';
import '../../features/finance/domain/fixed_expense.dart';
import '../../features/finance/domain/monthly_closure.dart';
import 'financial_period.dart';
import 'installment_calculator.dart';

/// Resumo do status de quitação (Pago / Em aberto) de um mês financeiro.
class MonthlySettlementStatus {
  const MonthlySettlementStatus({
    required this.year,
    required this.month,
    required this.monthKey,
    required this.fixedExpenses,
    required this.personalExpenses,
    required this.paidFixedIds,
    required this.isManuallyClosed,
  });

  final int year;
  final int month;
  final String monthKey;
  final List<FixedExpense> fixedExpenses;
  final List<Expense> personalExpenses;
  final Set<String> paidFixedIds;
  final bool isManuallyClosed;

  bool isFixedPaid(String fixedExpenseId) =>
      paidFixedIds.contains(fixedExpenseId);

  int get totalCount => fixedExpenses.length + personalExpenses.length;

  int get paidFixedCount =>
      fixedExpenses.where((f) => paidFixedIds.contains(f.id)).length;

  int get paidPersonalCount => personalExpenses.where((e) => e.isPaid).length;

  int get paidCount => paidFixedCount + paidPersonalCount;

  int get pendingCount => totalCount - paidCount;

  int get totalFixedAmountInCents =>
      fixedExpenses.fold<int>(0, (sum, f) => sum + f.amountInCents);

  int get totalPersonalAmountInCents =>
      personalExpenses.fold<int>(0, (sum, e) => sum + e.totalAmountInCents);

  int get totalAmountInCents =>
      totalFixedAmountInCents + totalPersonalAmountInCents;

  int get paidAmountInCents {
    final fixedPaid = fixedExpenses
        .where((f) => paidFixedIds.contains(f.id))
        .fold<int>(0, (sum, f) => sum + f.amountInCents);
    final personalPaid = personalExpenses
        .where((e) => e.isPaid)
        .fold<int>(0, (sum, e) => sum + e.totalAmountInCents);
    return fixedPaid + personalPaid;
  }

  int get remainingAmountInCents => totalAmountInCents - paidAmountInCents;

  /// Um mês com itens só é considerado quitado quando TODOS os itens estão
  /// pagos (proteção automática contra novas despesas lançadas depois).
  /// Um mês sem itens só é considerado quitado se fechado manualmente.
  bool get isSettled {
    if (totalCount == 0) return isManuallyClosed;
    return paidCount == totalCount;
  }

  double get progressRatio {
    if (totalCount == 0) return isManuallyClosed ? 1.0 : 0.0;
    return (paidCount / totalCount).clamp(0.0, 1.0);
  }

  List<String> get pendingPersonalExpenseIds => personalExpenses
      .where((e) => !e.isPaid)
      .map((e) => e.id)
      .toList(growable: false);

  List<String> get allPersonalExpenseIds =>
      personalExpenses.map((e) => e.id).toList(growable: false);

  List<String> get allFixedExpenseIds =>
      fixedExpenses.map((f) => f.id).toList(growable: false);
}

class InitialDashboardMonthResolution {
  const InitialDashboardMonthResolution({
    required this.month,
    this.autoAdvancedFrom,
  });

  /// Mês a ser exibido inicialmente no Dashboard (normalizado no dia 1).
  final DateTime month;

  /// Quando houve avanço automático, guarda o mês atual que já está quitado.
  final DateTime? autoAdvancedFrom;

  bool get wasAutoAdvanced => autoAdvancedFrom != null;
}

class MonthlySettlementCalculator {
  MonthlySettlementCalculator._();

  /// Calcula o status de quitação de um mês financeiro específico.
  static MonthlySettlementStatus evaluateMonth({
    required int year,
    required int month,
    required List<Expense> personalExpenses,
    required List<FixedExpense> fixedExpenses,
    required Map<String, MonthlyClosure> closures,
    int financialMonthStartDay = 1,
  }) {
    final normalized = DateTime(year, month);
    final monthKey = MonthlyClosure.monthKeyFor(
      normalized.year,
      normalized.month,
    );
    final closure = closures[monthKey];

    final monthFixed =
        fixedExpenses
            .where((f) => f.appliesToMonth(normalized.year, normalized.month))
            .toList()
          ..sort((a, b) => a.dueDay.compareTo(b.dueDay));

    final monthPersonal =
        personalExpenses
            .where(
              (e) => FinancialPeriod.contains(
                e.date,
                normalized.year,
                normalized.month,
                financialMonthStartDay,
              ),
            )
            .toList()
          ..sort((a, b) => a.date.compareTo(b.date));

    return MonthlySettlementStatus(
      year: normalized.year,
      month: normalized.month,
      monthKey: monthKey,
      fixedExpenses: List.unmodifiable(monthFixed),
      personalExpenses: List.unmodifiable(monthPersonal),
      paidFixedIds: closure?.paidFixedIds ?? const <String>{},
      isManuallyClosed: closure?.isManuallyClosed ?? false,
    );
  }

  /// Resolve qual mês deve ser exibido inicialmente no Dashboard:
  /// - Se [autoAdvanceSettledMonth] estiver desligado, retorna o mês financeiro atual.
  /// - Se o mês atual estiver 100% quitado, avança para o próximo mês em aberto
  ///   (até [maxAdvanceMonths], sem avançar além de +1 mês se os meses seguintes
  ///   não tiverem contas).
  static InitialDashboardMonthResolution resolveInitialMonth({
    required DateTime today,
    required int financialMonthStartDay,
    required bool autoAdvanceSettledMonth,
    required List<Expense> personalExpenses,
    required List<FixedExpense> fixedExpenses,
    required Map<String, MonthlyClosure> closures,
    int maxAdvanceMonths = 3,
  }) {
    final current = FinancialPeriod.currentMonth(today, financialMonthStartDay);
    if (!autoAdvanceSettledMonth) {
      return InitialDashboardMonthResolution(month: current);
    }

    final currentStatus = evaluateMonth(
      year: current.year,
      month: current.month,
      personalExpenses: personalExpenses,
      fixedExpenses: fixedExpenses,
      closures: closures,
      financialMonthStartDay: financialMonthStartDay,
    );

    if (!currentStatus.isSettled) {
      return InitialDashboardMonthResolution(month: current);
    }

    var candidate = InstallmentCalculator.addMonthsClamped(current, 1);
    candidate = DateTime(candidate.year, candidate.month);

    for (var step = 1; step < maxAdvanceMonths; step++) {
      final candidateStatus = evaluateMonth(
        year: candidate.year,
        month: candidate.month,
        personalExpenses: personalExpenses,
        fixedExpenses: fixedExpenses,
        closures: closures,
        financialMonthStartDay: financialMonthStartDay,
      );

      if (!candidateStatus.isSettled) {
        break;
      }

      final next = InstallmentCalculator.addMonthsClamped(candidate, 1);
      final nextNormalized = DateTime(next.year, next.month);
      final nextStatus = evaluateMonth(
        year: nextNormalized.year,
        month: nextNormalized.month,
        personalExpenses: personalExpenses,
        fixedExpenses: fixedExpenses,
        closures: closures,
        financialMonthStartDay: financialMonthStartDay,
      );

      if (nextStatus.totalCount == 0 && !nextStatus.isManuallyClosed) {
        break;
      }

      candidate = nextNormalized;
    }

    return InitialDashboardMonthResolution(
      month: candidate,
      autoAdvancedFrom: current,
    );
  }
}
