import '../../features/expenses/domain/expense.dart';
import '../../features/finance/domain/extra_income.dart';
import '../../features/finance/domain/fixed_expense.dart';
import '../../features/groups/domain/group.dart';
import '../../features/groups/domain/settlement.dart';
import '../../features/payment_methods/domain/payment_method.dart';
import 'balance_calculator.dart';
import 'financial_period.dart';
import 'installment_calculator.dart';

class GroupDashboardInput {
  const GroupDashboardInput({
    required this.group,
    required this.expenses,
    required this.settlements,
  });

  final Group group;
  final List<Expense> expenses;
  final List<Settlement> settlements;
}

enum CardDebtEntrySource { personal, fixed, group }

/// Lançamento individual que compõe a fatura de um cartão no mês selecionado.
class CardDebtExpenseEntry {
  const CardDebtExpenseEntry({
    required this.source,
    required this.title,
    required this.category,
    required this.date,
    required this.chargedInCents,
    required this.myShareInCents,
    this.customCategoryId,
    this.customCategoryName,
    this.customCategoryIconKey,
    this.customCategoryColorKey,
    this.expense,
    this.group,
    this.fixedExpense,
  });

  final CardDebtEntrySource source;
  final String title;
  final ExpenseCategory category;
  final String? customCategoryId;
  final String? customCategoryName;
  final String? customCategoryIconKey;
  final String? customCategoryColorKey;
  final DateTime date;
  final int chargedInCents;
  final int myShareInCents;
  final Expense? expense;
  final Group? group;
  final FixedExpense? fixedExpense;

  String get categoryLabel =>
      (customCategoryName != null && customCategoryName!.trim().isNotEmpty)
      ? customCategoryName!.trim()
      : category.label;
}

class CardDebtItem {
  const CardDebtItem({
    required this.cardKey,
    required this.cardName,
    required this.cardType,
    required this.ownerId,
    required this.ownerName,
    required this.isMyCard,
    required this.totalChargedInCents,
    required this.myShareInCents,
    required this.othersShareInCents,
    required this.itemsCount,
    this.entries = const [],
    this.groupName,
    this.limitInCents,
    this.dueDay,
  });

  final String cardKey;
  final String cardName;
  final PaymentMethodType cardType;
  final String ownerId;
  final String ownerName;
  final bool isMyCard;

  /// Valor total cobrado na fatura deste cartão no mês (relevante para os seus cartões).
  final int totalChargedInCents;

  /// Quanto VOCÊ deve neste cartão no mês.
  final int myShareInCents;

  /// Quanto outros membros do grupo consumiram no SEU cartão no mês.
  final int othersShareInCents;

  final int itemsCount;
  final List<CardDebtExpenseEntry> entries;
  final String? groupName;
  final int? limitInCents;
  final int? dueDay;

  double? get limitUsageRatio => (limitInCents != null && limitInCents! > 0)
      ? totalChargedInCents / limitInCents!
      : null;
}

class CategoryTotal {
  const CategoryTotal({
    required this.category,
    required this.amountInCents,
    required this.percentage,
    this.customCategoryId,
    this.customCategoryName,
    this.customCategoryIconKey,
    this.customCategoryColorKey,
  });

  final ExpenseCategory category;
  final String? customCategoryId;
  final String? customCategoryName;
  final String? customCategoryIconKey;
  final String? customCategoryColorKey;
  final int amountInCents;
  final double percentage; // 0.0 a 1.0

  bool get isCustom =>
      customCategoryId != null && customCategoryId!.isNotEmpty;

  String get label =>
      (customCategoryName != null && customCategoryName!.trim().isNotEmpty)
      ? customCategoryName!.trim()
      : category.label;
}

class MonthlyForecastPoint {
  const MonthlyForecastPoint({
    required this.year,
    required this.month,
    required this.personalInCents,
    required this.groupShareInCents,
    required this.fixedInCents,
    required this.installmentsInCents,
    this.extraIncomeInCents = 0,
  });

  final int year;
  final int month;
  final int personalInCents;
  final int groupShareInCents;
  final int fixedInCents;

  /// Parcela do total deste mês vinda de compras parceladas (pessoais + grupo).
  final int installmentsInCents;

  /// Entradas extras (saldo adicional) lançadas para este mês.
  /// Não entra em [totalInCents], que representa apenas as saídas.
  final int extraIncomeInCents;

  int get totalInCents => personalInCents + groupShareInCents + fixedInCents;
}

class PendingGroupDebt {
  const PendingGroupDebt({
    required this.groupId,
    required this.groupName,
    required this.counterpartyId,
    required this.counterpartyName,
    required this.amountInCents,
    required this.iOwe,
  });

  final String groupId;
  final String groupName;
  final String counterpartyId;
  final String counterpartyName;
  final int amountInCents;

  /// `true` = você deve para [counterpartyName]; `false` = [counterpartyName] deve para você.
  final bool iOwe;
}

/// Item individual de dívida em grupo devido até o mês selecionado (parcela ou pagamento único).
class MonthlyGroupDebtItem {
  const MonthlyGroupDebtItem({
    required this.groupId,
    required this.groupName,
    required this.expenseId,
    required this.title,
    required this.creditorId,
    required this.creditorName,
    required this.dueDate,
    required this.amountDueInCents,
    required this.isInstallment,
    this.installmentLabel,
    this.purchaseTotalInCents,
  });

  final String groupId;
  final String groupName;
  final String expenseId;
  final String title;
  final String creditorId;
  final String creditorName;
  final DateTime dueDate;

  /// Valor ainda em aberto desta parcela/despesa para o usuário atual.
  final int amountDueInCents;
  final bool isInstallment;
  final String? installmentLabel;
  final int? purchaseTotalInCents;

  String get alertKey => '${groupId}_$expenseId';

  String get paymentTypeLabel =>
      isInstallment && installmentLabel != null
      ? 'Parcela $installmentLabel'
      : 'Pagamento único';

  /// Diferença em dias inteiros entre hoje (00:00) e a data de vencimento (00:00).
  /// Negativo = vencido; 0 = vence hoje; positivo = dias restantes.
  int daysUntilDue(DateTime today) {
    final todayDate = DateTime(today.year, today.month, today.day);
    final targetDate = DateTime(dueDate.year, dueDate.month, dueDate.day);
    return targetDate.difference(todayDate).inDays;
  }

  /// Pode ser fechado com `X` apenas enquanto faltam MAIS dias do que a
  /// antecedência configurada (ex.: `leadDays = 3` -> pode fechar com 4+ dias;
  /// com 3, 2, 1, 0 ou vencido fica travado até quitar).
  bool canDismiss(DateTime today, int leadDays) =>
      daysUntilDue(today) > leadDays;
}

class MonthlyInstallmentSummaryItem {
  const MonthlyInstallmentSummaryItem({
    required this.expense,
    required this.myShareInCents,
    this.groupName,
  });

  final Expense expense;
  final int myShareInCents;
  final String? groupName;
}

class DashboardSummary {
  const DashboardSummary({
    required this.year,
    required this.month,
    required this.monthlySalaryInCents,
    required this.personalTotalInCents,
    required this.personalExpensesCount,
    required this.groupTotalVolumeInCents,
    required this.myGroupShareInCents,
    required this.groupExpensesCount,
    required this.fixedTotalInCents,
    required this.activeFixedCount,
    required this.installmentsDueInMonthCents,
    required this.installmentItemsInMonth,
    required this.myCards,
    required this.memberCards,
    required this.categoryTotals,
    required this.monthlyForecast,
    required this.pendingGroupDebts,
    this.monthlyPendingGroupDebts = const [],
    this.monthlyGroupDebtItems = const [],
    this.extraIncomeInCents = 0,
    this.extraIncomesCount = 0,
    this.monthlySavingsGoalInCents,
  });

  final int year;
  final int month;
  final int? monthlySalaryInCents;

  /// Soma das entradas extras (saldo adicional) lançadas para este mês.
  final int extraIncomeInCents;
  final int extraIncomesCount;

  /// Meta de economia mensal definida nas Configurações (null = sem meta).
  final int? monthlySavingsGoalInCents;

  /// Diferença entre a sobra do mês e a meta de economia.
  /// Positivo: sobra além da meta. Negativo: falta para atingir a meta.
  /// `null` sem meta ou sem renda no mês.
  int? get savingsGoalGapInCents {
    final goal = monthlySavingsGoalInCents;
    final remaining = salaryRemainingInCents;
    if (goal == null || remaining == null) return null;
    return remaining - goal;
  }

  /// `true` se a sobra do mês cobre a meta de economia.
  bool get savingsGoalReached => (savingsGoalGapInCents ?? -1) >= 0;

  /// Renda total do mês: salário (se houver) + entradas extras.
  int get totalIncomeInCents =>
      (monthlySalaryInCents ?? 0) + extraIncomeInCents;

  /// Total de despesas individuais no mês.
  final int personalTotalInCents;
  final int personalExpensesCount;

  /// Valor bruto total das compras de grupo no mês (soma das notas).
  final int groupTotalVolumeInCents;

  /// Sua parte real nas compras de grupo no mês.
  final int myGroupShareInCents;
  final int groupExpensesCount;

  /// Soma dos gastos fixos mensais ativos no mês.
  final int fixedTotalInCents;
  final int activeFixedCount;

  /// Total devido por você neste mês referente a parcelas (individuais + grupo).
  final int installmentsDueInMonthCents;
  final List<MonthlyInstallmentSummaryItem> installmentItemsInMonth;

  /// Seus cartões utilizados no mês (pessoais, fixos no cartão e compras de grupo no seu cartão).
  final List<CardDebtItem> myCards;

  /// Cartões de outros membros do grupo onde você tem valor a pagar no mês.
  final List<CardDebtItem> memberCards;

  /// Gastos do mês consolidados por categoria (Individual + Minha parte Grupo + Fixos).
  final List<CategoryTotal> categoryTotals;

  /// Projeção mensal (mês selecionado + próximos 5 meses).
  final List<MonthlyForecastPoint> monthlyForecast;

  /// Acertos líquidos pendentes em todos os grupos (consolidado geral, incl. parcelas futuras).
  final List<PendingGroupDebt> pendingGroupDebts;

  /// Acertos líquidos pendentes nos grupos considerando apenas despesas até o mês selecionado.
  final List<PendingGroupDebt> monthlyPendingGroupDebts;

  /// Parcelas / pagamentos únicos de grupo ainda em aberto até o mês selecionado.
  final List<MonthlyGroupDebtItem> monthlyGroupDebtItems;

  /// Valor total devido por você neste mês (Individuais + Minha parte dos Grupos + Fixos).
  int get totalMonthlyDueInCents =>
      personalTotalInCents + myGroupShareInCents + fixedTotalInCents;

  /// Quanto sobra (ou falta, se negativo) do salário no mês.
  /// Considera salário + entradas extras do mês; `null` se não houver renda alguma.
  int? get salaryRemainingInCents => totalIncomeInCents > 0
      ? totalIncomeInCents - totalMonthlyDueInCents
      : null;

  /// Fração do salário comprometida (ex: 0.65 = 65%, pode passar de 1.0 se estourar).
  /// Calculada sobre a renda total (salário + entradas extras do mês).
  double? get salaryCommittedRatio => totalIncomeInCents > 0
      ? totalMonthlyDueInCents / totalIncomeInCents
      : null;

  /// Total a pagar nas faturas dos SEUS cartões no mês (incluindo compras de grupo passadas neles).
  int get myCardsTotalChargedInCents =>
      myCards.fold<int>(0, (sum, c) => sum + c.totalChargedInCents);

  /// Sua parte própria nos SEUS cartões no mês.
  int get myCardsMyShareInCents =>
      myCards.fold<int>(0, (sum, c) => sum + c.myShareInCents);

  /// Total que você deve nos cartões de OUTROS membros dos grupos no mês.
  int get memberCardsTotalOwedInCents =>
      memberCards.fold<int>(0, (sum, c) => sum + c.myShareInCents);

  /// Total que você deve pagar a membros de grupos (consolidado geral, após quitações).
  int get totalToPayInGroupsInCents => pendingGroupDebts
      .where((d) => d.iOwe)
      .fold<int>(0, (sum, d) => sum + d.amountInCents);

  /// Total que você tem a receber de membros de grupos (consolidado geral, após quitações).
  int get totalToReceiveInGroupsInCents => pendingGroupDebts
      .where((d) => !d.iOwe)
      .fold<int>(0, (sum, d) => sum + d.amountInCents);

  /// Total que você deve pagar em grupos considerando apenas até o mês selecionado.
  int get monthlyToPayInGroupsInCents => monthlyPendingGroupDebts
      .where((d) => d.iOwe)
      .fold<int>(0, (sum, d) => sum + d.amountInCents);

  /// Total que você tem a receber em grupos considerando apenas até o mês selecionado.
  int get monthlyToReceiveInGroupsInCents => monthlyPendingGroupDebts
      .where((d) => !d.iOwe)
      .fold<int>(0, (sum, d) => sum + d.amountInCents);

  /// Soma dos itens individuais de dívida de grupo em aberto no mês.
  int get monthlyGroupDebtAlertTotalInCents =>
      monthlyGroupDebtItems.fold<int>(0, (sum, i) => sum + i.amountDueInCents);
}

class DashboardCalculator {
  DashboardCalculator._();

  static PaymentMethodType? _resolveMethodType({
    required String? rawType,
    required String? paymentMethodId,
    required Map<String, PaymentMethod> personalMethodsById,
  }) {
    if (rawType != null && rawType.isNotEmpty) {
      return PaymentMethodType.fromString(rawType);
    }
    if (paymentMethodId != null &&
        personalMethodsById.containsKey(paymentMethodId)) {
      return personalMethodsById[paymentMethodId]!.type;
    }
    return null;
  }

  static DashboardSummary calculate({
    required String currentUserId,
    required int year,
    required int month,
    required int? monthlySalaryInCents,
    required List<Expense> personalExpenses,
    required List<FixedExpense> fixedExpenses,
    required List<PaymentMethod> personalPaymentMethods,
    required List<GroupDashboardInput> groups,
    List<ExtraIncome> extraIncomes = const [],
    int forecastMonthsCount = 6,
    bool includeFixedInForecast = true,
    bool includeInstallmentsInForecast = true,
    int? monthlySavingsGoalInCents,
    int financialMonthStartDay = 1,
  }) {
    // Período financeiro: com início no dia 1 equivale ao mês de calendário.
    bool inPeriod(DateTime date, int y, int m) =>
        FinancialPeriod.contains(date, y, m, financialMonthStartDay);

    final personalMethodsById = <String, PaymentMethod>{
      for (final m in personalPaymentMethods) m.id: m,
    };

    var personalTotalInCents = 0;
    var personalExpensesCount = 0;
    var groupTotalVolumeInCents = 0;
    var myGroupShareInCents = 0;
    var groupExpensesCount = 0;
    var fixedTotalInCents = 0;
    var activeFixedCount = 0;
    var installmentsDueInMonthCents = 0;

    final installmentItemsInMonth = <MonthlyInstallmentSummaryItem>[];
    final categoryAccumulator = <String, _CategoryAccumulator>{};
    final myCardAccumulators = <String, _CardAccumulator>{};
    final memberCardAccumulators = <String, _CardAccumulator>{};

    void accumulateCategory({
      required String key,
      required ExpenseCategory category,
      String? customCategoryId,
      String? customCategoryName,
      String? customCategoryIconKey,
      String? customCategoryColorKey,
      required int amountInCents,
    }) {
      final bucket = categoryAccumulator.putIfAbsent(
        key,
        () => _CategoryAccumulator(
          category: category,
          customCategoryId: customCategoryId,
          customCategoryName: customCategoryName,
          customCategoryIconKey: customCategoryIconKey,
          customCategoryColorKey: customCategoryColorKey,
        ),
      );
      bucket.amountInCents += amountInCents;
    }

    // ── 1. Despesas Individuais do Mês ──
    for (final expense in personalExpenses) {
      if (!inPeriod(expense.date, year, month)) continue;

      personalTotalInCents += expense.totalAmountInCents;
      personalExpensesCount++;
      accumulateCategory(
        key: expense.categoryKey,
        category: expense.category,
        customCategoryId: expense.customCategoryId,
        customCategoryName: expense.customCategoryName,
        customCategoryIconKey: expense.customCategoryIconKey,
        customCategoryColorKey: expense.customCategoryColorKey,
        amountInCents: expense.totalAmountInCents,
      );

      if (expense.isInstallment) {
        installmentsDueInMonthCents += expense.totalAmountInCents;
        installmentItemsInMonth.add(
          MonthlyInstallmentSummaryItem(
            expense: expense,
            myShareInCents: expense.totalAmountInCents,
          ),
        );
      }

      final resolvedType = _resolveMethodType(
        rawType: expense.paymentMethodType,
        paymentMethodId: expense.paymentMethodId,
        personalMethodsById: personalMethodsById,
      );

      if (resolvedType != null && resolvedType.isCard) {
        final personalMethod = expense.paymentMethodId != null
            ? personalMethodsById[expense.paymentMethodId!]
            : null;
        final cardName =
            (expense.paymentMethodName ?? personalMethod?.name ?? 'Cartão')
                .trim();
        final cardKey =
            'my_${expense.paymentMethodId ?? cardName.toLowerCase()}';

        final acc = myCardAccumulators.putIfAbsent(
          cardKey,
          () => _CardAccumulator(
            cardKey: cardKey,
            cardName: cardName,
            cardType: resolvedType,
            ownerId: currentUserId,
            ownerName: 'Você',
            isMyCard: true,
            limitInCents: personalMethod?.limitInCents,
            dueDay: personalMethod?.dueDay,
          ),
        );
        acc.totalChargedInCents += expense.totalAmountInCents;
        acc.myShareInCents += expense.totalAmountInCents;
        acc.itemsCount++;
        acc.entries.add(
          CardDebtExpenseEntry(
            source: CardDebtEntrySource.personal,
            title: expense.title,
            category: expense.category,
            customCategoryId: expense.customCategoryId,
            customCategoryName: expense.customCategoryName,
            customCategoryIconKey: expense.customCategoryIconKey,
            customCategoryColorKey: expense.customCategoryColorKey,
            date: expense.date,
            chargedInCents: expense.totalAmountInCents,
            myShareInCents: expense.totalAmountInCents,
            expense: expense,
          ),
        );
      }
    }

    // ── 2. Gastos Fixos Mensais Ativos no Mês ──
    for (final fixed in fixedExpenses) {
      if (!fixed.appliesToMonth(year, month)) continue;

      fixedTotalInCents += fixed.amountInCents;
      activeFixedCount++;
      accumulateCategory(
        key: fixed.categoryKey,
        category: fixed.category,
        customCategoryId: fixed.customCategoryId,
        customCategoryName: fixed.customCategoryName,
        customCategoryIconKey: fixed.customCategoryIconKey,
        customCategoryColorKey: fixed.customCategoryColorKey,
        amountInCents: fixed.amountInCents,
      );

      final resolvedType = _resolveMethodType(
        rawType: fixed.paymentMethodType,
        paymentMethodId: fixed.paymentMethodId,
        personalMethodsById: personalMethodsById,
      );

      if (resolvedType != null && resolvedType.isCard) {
        final personalMethod = fixed.paymentMethodId != null
            ? personalMethodsById[fixed.paymentMethodId!]
            : null;
        final cardName =
            (fixed.paymentMethodName ?? personalMethod?.name ?? 'Cartão')
                .trim();
        final cardKey = 'my_${fixed.paymentMethodId ?? cardName.toLowerCase()}';

        final acc = myCardAccumulators.putIfAbsent(
          cardKey,
          () => _CardAccumulator(
            cardKey: cardKey,
            cardName: cardName,
            cardType: resolvedType,
            ownerId: currentUserId,
            ownerName: 'Você',
            isMyCard: true,
            limitInCents: personalMethod?.limitInCents,
            dueDay: personalMethod?.dueDay,
          ),
        );
        final lastDay = DateTime(year, month + 1, 0).day;
        final fixedDueDate = DateTime(
          year,
          month,
          fixed.dueDay.clamp(1, lastDay),
        );
        acc.totalChargedInCents += fixed.amountInCents;
        acc.myShareInCents += fixed.amountInCents;
        acc.itemsCount++;
        acc.entries.add(
          CardDebtExpenseEntry(
            source: CardDebtEntrySource.fixed,
            title: fixed.title,
            category: fixed.category,
            customCategoryId: fixed.customCategoryId,
            customCategoryName: fixed.customCategoryName,
            customCategoryIconKey: fixed.customCategoryIconKey,
            customCategoryColorKey: fixed.customCategoryColorKey,
            date: fixedDueDate,
            chargedInCents: fixed.amountInCents,
            myShareInCents: fixed.amountInCents,
            fixedExpense: fixed,
          ),
        );
      }
    }

    // ── 3. Despesas de Grupos do Mês + Saldos Gerais com Quitações ──
    final pendingGroupDebts = <PendingGroupDebt>[];
    final monthlyPendingGroupDebts = <PendingGroupDebt>[];
    final monthlyGroupDebtItems = <MonthlyGroupDebtItem>[];
    final periodEndExclusive = FinancialPeriod.endExclusive(
      year,
      month,
      financialMonthStartDay,
    );

    for (final groupInput in groups) {
      final group = groupInput.group;

      for (final expense in groupInput.expenses) {
        if (!inPeriod(expense.date, year, month)) continue;

        final myShare = expense.splits[currentUserId] ?? 0;
        groupTotalVolumeInCents += expense.totalAmountInCents;
        myGroupShareInCents += myShare;
        groupExpensesCount++;

        if (myShare > 0) {
          accumulateCategory(
            key: expense.categoryKey,
            category: expense.category,
            customCategoryId: expense.customCategoryId,
            customCategoryName: expense.customCategoryName,
            customCategoryIconKey: expense.customCategoryIconKey,
            customCategoryColorKey: expense.customCategoryColorKey,
            amountInCents: myShare,
          );

          if (expense.isInstallment) {
            installmentsDueInMonthCents += myShare;
            installmentItemsInMonth.add(
              MonthlyInstallmentSummaryItem(
                expense: expense,
                myShareInCents: myShare,
                groupName: group.name,
              ),
            );
          }
        }

        final resolvedType = _resolveMethodType(
          rawType: expense.paymentMethodType,
          paymentMethodId: expense.paymentMethodId,
          personalMethodsById: personalMethodsById,
        );

        if (resolvedType != null && resolvedType.isCard) {
          final effectiveOwnerId =
              expense.paymentMethodOwnerId ?? expense.paidByUserId;
          final isMyCard = effectiveOwnerId == currentUserId;
          final cardName = (expense.paymentMethodName ?? 'Cartão').trim();

          if (isMyCard) {
            // Tenta casar por nome ou ID com um cartão pessoal para consolidar na mesma fatura
            PaymentMethod? matchedPersonal;
            if (expense.paymentMethodId != null &&
                personalMethodsById.containsKey(expense.paymentMethodId!)) {
              matchedPersonal = personalMethodsById[expense.paymentMethodId!];
            } else {
              for (final pm in personalPaymentMethods) {
                if (pm.type.isCard &&
                    pm.name.trim().toLowerCase() == cardName.toLowerCase()) {
                  matchedPersonal = pm;
                  break;
                }
              }
            }

            final cardKey = matchedPersonal != null
                ? 'my_${matchedPersonal.id}'
                : 'my_grp_${group.id}_${expense.paymentMethodId ?? cardName.toLowerCase()}';

            final acc = myCardAccumulators.putIfAbsent(
              cardKey,
              () => _CardAccumulator(
                cardKey: cardKey,
                cardName: matchedPersonal?.name ?? cardName,
                cardType: resolvedType,
                ownerId: currentUserId,
                ownerName: 'Você',
                isMyCard: true,
                groupName: matchedPersonal == null ? group.name : null,
                limitInCents: matchedPersonal?.limitInCents,
                dueDay: matchedPersonal?.dueDay,
              ),
            );

            final othersShare = expense.totalAmountInCents - myShare;
            acc.totalChargedInCents += expense.totalAmountInCents;
            acc.myShareInCents += myShare;
            acc.othersShareInCents += othersShare > 0 ? othersShare : 0;
            acc.itemsCount++;
            acc.entries.add(
              CardDebtExpenseEntry(
                source: CardDebtEntrySource.group,
                title: expense.title,
                category: expense.category,
                customCategoryId: expense.customCategoryId,
                customCategoryName: expense.customCategoryName,
                customCategoryIconKey: expense.customCategoryIconKey,
                customCategoryColorKey: expense.customCategoryColorKey,
                date: expense.date,
                chargedInCents: expense.totalAmountInCents,
                myShareInCents: myShare,
                expense: expense,
                group: group,
              ),
            );
          } else if (myShare > 0) {
            // Cartão de outro membro do grupo onde você tem parte a pagar
            final ownerName =
                expense.paymentMethodOwnerName?.trim().isNotEmpty == true
                ? expense.paymentMethodOwnerName!.trim()
                : group.memberName(effectiveOwnerId);
            final cardKey =
                'member_${group.id}_${effectiveOwnerId}_${expense.paymentMethodId ?? cardName.toLowerCase()}';

            final acc = memberCardAccumulators.putIfAbsent(
              cardKey,
              () => _CardAccumulator(
                cardKey: cardKey,
                cardName: cardName,
                cardType: resolvedType,
                ownerId: effectiveOwnerId,
                ownerName: ownerName,
                isMyCard: false,
                groupName: group.name,
              ),
            );
            acc.totalChargedInCents += expense.totalAmountInCents;
            acc.myShareInCents += myShare;
            acc.itemsCount++;
            acc.entries.add(
              CardDebtExpenseEntry(
                source: CardDebtEntrySource.group,
                title: expense.title,
                category: expense.category,
                customCategoryId: expense.customCategoryId,
                customCategoryName: expense.customCategoryName,
                customCategoryIconKey: expense.customCategoryIconKey,
                customCategoryColorKey: expense.customCategoryColorKey,
                date: expense.date,
                chargedInCents: expense.totalAmountInCents,
                myShareInCents: myShare,
                expense: expense,
                group: group,
              ),
            );
          }
        }
      }

      // Acertos líquidos consolidados do grupo (todas as despesas + quitações)
      final netBalances = BalanceCalculator.calculateNetBalances(
        memberIds: group.members.keys.toList(),
        entries: groupInput.expenses
            .map(
              (e) => ExpenseBalanceEntry(
                paidByUserId: e.paidByUserId,
                totalAmountInCents: e.totalAmountInCents,
                splits: e.splits,
              ),
            )
            .toList(),
        settlements: groupInput.settlements
            .map(
              (s) => SettlementBalanceEntry(
                fromMemberId: s.fromMemberId,
                toMemberId: s.toMemberId,
                amountInCents: s.amountInCents,
              ),
            )
            .toList(),
      );

      final transfers = BalanceCalculator.simplifyDebts(netBalances);
      for (final transfer in transfers) {
        if (transfer.fromMemberId == currentUserId) {
          pendingGroupDebts.add(
            PendingGroupDebt(
              groupId: group.id,
              groupName: group.name,
              counterpartyId: transfer.toMemberId,
              counterpartyName: group.memberName(transfer.toMemberId),
              amountInCents: transfer.amountInCents,
              iOwe: true,
            ),
          );
        } else if (transfer.toMemberId == currentUserId) {
          pendingGroupDebts.add(
            PendingGroupDebt(
              groupId: group.id,
              groupName: group.name,
              counterpartyId: transfer.fromMemberId,
              counterpartyName: group.memberName(transfer.fromMemberId),
              amountInCents: transfer.amountInCents,
              iOwe: false,
            ),
          );
        }
      }

      // Acertos líquidos do grupo considerando apenas despesas até o fim do mês selecionado
      final expensesUpToMonth = groupInput.expenses
          .where((e) => e.date.isBefore(periodEndExclusive))
          .toList();

      final monthlyNetBalances = BalanceCalculator.calculateNetBalances(
        memberIds: group.members.keys.toList(),
        entries: expensesUpToMonth
            .map(
              (e) => ExpenseBalanceEntry(
                paidByUserId: e.paidByUserId,
                totalAmountInCents: e.totalAmountInCents,
                splits: e.splits,
              ),
            )
            .toList(),
        settlements: groupInput.settlements
            .map(
              (s) => SettlementBalanceEntry(
                fromMemberId: s.fromMemberId,
                toMemberId: s.toMemberId,
                amountInCents: s.amountInCents,
              ),
            )
            .toList(),
      );

      final monthlyTransfers = BalanceCalculator.simplifyDebts(
        monthlyNetBalances,
      );
      for (final transfer in monthlyTransfers) {
        if (transfer.fromMemberId == currentUserId) {
          monthlyPendingGroupDebts.add(
            PendingGroupDebt(
              groupId: group.id,
              groupName: group.name,
              counterpartyId: transfer.toMemberId,
              counterpartyName: group.memberName(transfer.toMemberId),
              amountInCents: transfer.amountInCents,
              iOwe: true,
            ),
          );
        } else if (transfer.toMemberId == currentUserId) {
          monthlyPendingGroupDebts.add(
            PendingGroupDebt(
              groupId: group.id,
              groupName: group.name,
              counterpartyId: transfer.fromMemberId,
              counterpartyName: group.memberName(transfer.fromMemberId),
              amountInCents: transfer.amountInCents,
              iOwe: false,
            ),
          );
        }
      }

      // Itens individuais (parcelas ou pagamentos únicos) devidos pelo usuário
      // até o mês selecionado, abatendo quitações e créditos mútuos em FIFO.
      final debtsByCreditor = <String, List<Expense>>{};
      final creditByCreditor = <String, int>{};

      for (final e in expensesUpToMonth) {
        if (e.paidByUserId != currentUserId) {
          final myShare = e.splits[currentUserId] ?? 0;
          if (myShare > 0) {
            debtsByCreditor.putIfAbsent(e.paidByUserId, () => []).add(e);
          }
        } else {
          for (final entry in e.splits.entries) {
            if (entry.key != currentUserId && entry.value > 0) {
              creditByCreditor[entry.key] =
                  (creditByCreditor[entry.key] ?? 0) + entry.value;
            }
          }
        }
      }

      for (final s in groupInput.settlements) {
        if (s.fromMemberId == currentUserId) {
          creditByCreditor[s.toMemberId] =
              (creditByCreditor[s.toMemberId] ?? 0) + s.amountInCents;
        } else if (s.toMemberId == currentUserId) {
          creditByCreditor[s.fromMemberId] =
              (creditByCreditor[s.fromMemberId] ?? 0) - s.amountInCents;
        }
      }

      for (final entry in debtsByCreditor.entries) {
        final creditorId = entry.key;
        final creditorExpenses = entry.value
          ..sort((a, b) => a.date.compareTo(b.date));
        var availableCredit = (creditByCreditor[creditorId] ?? 0);
        if (availableCredit < 0) availableCredit = 0;

        for (final exp in creditorExpenses) {
          final myShare = exp.splits[currentUserId] ?? 0;
          if (myShare <= 0) continue;

          if (availableCredit >= myShare) {
            availableCredit -= myShare;
            continue;
          }

          final remainingDue = myShare - availableCredit;
          availableCredit = 0;

          monthlyGroupDebtItems.add(
            MonthlyGroupDebtItem(
              groupId: group.id,
              groupName: group.name,
              expenseId: exp.id,
              title: exp.title,
              creditorId: creditorId,
              creditorName: group.memberName(creditorId),
              dueDate: exp.date,
              amountDueInCents: remainingDue,
              isInstallment: exp.isInstallment,
              installmentLabel: exp.installmentLabel,
              purchaseTotalInCents: exp.purchaseTotalInCents,
            ),
          );
        }
      }
    }

    // ── 4. Categorias ordenadas do maior para o menor ──
    final totalForCategories = categoryAccumulator.values.fold<int>(
      0,
      (sum, bucket) => sum + bucket.amountInCents,
    );

    final categoryTotals =
        categoryAccumulator.values
            .where((bucket) => bucket.amountInCents > 0)
            .map(
              (bucket) => CategoryTotal(
                category: bucket.category,
                customCategoryId: bucket.customCategoryId,
                customCategoryName: bucket.customCategoryName,
                customCategoryIconKey: bucket.customCategoryIconKey,
                customCategoryColorKey: bucket.customCategoryColorKey,
                amountInCents: bucket.amountInCents,
                percentage: totalForCategories > 0
                    ? bucket.amountInCents / totalForCategories
                    : 0.0,
              ),
            )
            .toList()
          ..sort((a, b) => b.amountInCents.compareTo(a.amountInCents));

    // ── 5. Cartões ordenados do maior valor para o menor ──
    final myCards = myCardAccumulators.values.map((a) => a.build()).toList()
      ..sort((a, b) => b.totalChargedInCents.compareTo(a.totalChargedInCents));

    final memberCards =
        memberCardAccumulators.values.map((a) => a.build()).toList()
          ..sort((a, b) => b.myShareInCents.compareTo(a.myShareInCents));

    // ── 6. Pendências de grupo ordenadas (primeiro o que você deve, maior valor) ──
    pendingGroupDebts.sort((a, b) {
      if (a.iOwe != b.iOwe) return a.iOwe ? -1 : 1;
      return b.amountInCents.compareTo(a.amountInCents);
    });
    monthlyPendingGroupDebts.sort((a, b) {
      if (a.iOwe != b.iOwe) return a.iOwe ? -1 : 1;
      return b.amountInCents.compareTo(a.amountInCents);
    });
    monthlyGroupDebtItems.sort((a, b) => a.dueDate.compareTo(b.dueDate));

    // ── 7. Parcelas do mês ordenadas por data ──
    installmentItemsInMonth.sort(
      (a, b) => a.expense.date.compareTo(b.expense.date),
    );

    // ── 8. Projeção Mensal (mês selecionado + próximos meses) ──
    final baseMonthDate = DateTime(year, month);
    final forecast = <MonthlyForecastPoint>[];

    for (var offset = 0; offset < forecastMonthsCount; offset++) {
      final target = InstallmentCalculator.addMonthsClamped(
        baseMonthDate,
        offset,
      );
      final targetYear = target.year;
      final targetMonth = target.month;

      var monthPersonal = 0;
      var monthGroupShare = 0;
      var monthFixed = 0;
      var monthInstallments = 0;

      // O mês selecionado (offset 0) sempre considera tudo, para bater com o
      // "Total a pagar"; as opções de previsão valem só para os meses seguintes.
      final isFuture = offset > 0;
      final skipFixed = isFuture && !includeFixedInForecast;
      final skipInstallments = isFuture && !includeInstallmentsInForecast;

      for (final e in personalExpenses) {
        if (!inPeriod(e.date, targetYear, targetMonth)) continue;
        if (e.isInstallment && skipInstallments) continue;
        monthPersonal += e.totalAmountInCents;
        if (e.isInstallment) monthInstallments += e.totalAmountInCents;
      }

      for (final f in fixedExpenses) {
        if (!skipFixed && f.appliesToMonth(targetYear, targetMonth)) {
          monthFixed += f.amountInCents;
        }
      }

      for (final groupInput in groups) {
        for (final e in groupInput.expenses) {
          if (!inPeriod(e.date, targetYear, targetMonth)) continue;
          final myShare = e.splits[currentUserId] ?? 0;
          if (e.isInstallment && skipInstallments) continue;
          monthGroupShare += myShare;
          if (e.isInstallment && myShare > 0) {
            monthInstallments += myShare;
          }
        }
      }

      var monthExtraIncome = 0;
      for (final income in extraIncomes) {
        if (income.appliesToMonth(targetYear, targetMonth)) {
          monthExtraIncome += income.amountInCents;
        }
      }

      forecast.add(
        MonthlyForecastPoint(
          year: targetYear,
          month: targetMonth,
          personalInCents: monthPersonal,
          groupShareInCents: monthGroupShare,
          fixedInCents: monthFixed,
          installmentsInCents: monthInstallments,
          extraIncomeInCents: monthExtraIncome,
        ),
      );
    }

    // ── 9. Entradas extras do mês selecionado ──
    final monthExtraIncomes = extraIncomes
        .where((income) => income.appliesToMonth(year, month))
        .toList();
    final extraIncomeInCents = monthExtraIncomes.fold<int>(
      0,
      (sum, income) => sum + income.amountInCents,
    );

    return DashboardSummary(
      year: year,
      month: month,
      monthlySalaryInCents: monthlySalaryInCents,
      personalTotalInCents: personalTotalInCents,
      personalExpensesCount: personalExpensesCount,
      groupTotalVolumeInCents: groupTotalVolumeInCents,
      myGroupShareInCents: myGroupShareInCents,
      groupExpensesCount: groupExpensesCount,
      fixedTotalInCents: fixedTotalInCents,
      activeFixedCount: activeFixedCount,
      installmentsDueInMonthCents: installmentsDueInMonthCents,
      installmentItemsInMonth: installmentItemsInMonth,
      myCards: myCards,
      memberCards: memberCards,
      categoryTotals: categoryTotals,
      monthlyForecast: forecast,
      pendingGroupDebts: pendingGroupDebts,
      monthlyPendingGroupDebts: monthlyPendingGroupDebts,
      monthlyGroupDebtItems: monthlyGroupDebtItems,
      extraIncomeInCents: extraIncomeInCents,
      extraIncomesCount: monthExtraIncomes.length,
      monthlySavingsGoalInCents: monthlySavingsGoalInCents,
    );
  }
}

class _CategoryAccumulator {
  _CategoryAccumulator({
    required this.category,
    this.customCategoryId,
    this.customCategoryName,
    this.customCategoryIconKey,
    this.customCategoryColorKey,
  });

  final ExpenseCategory category;
  final String? customCategoryId;
  final String? customCategoryName;
  final String? customCategoryIconKey;
  final String? customCategoryColorKey;
  int amountInCents = 0;
}

class _CardAccumulator {
  _CardAccumulator({
    required this.cardKey,
    required this.cardName,
    required this.cardType,
    required this.ownerId,
    required this.ownerName,
    required this.isMyCard,
    this.groupName,
    this.limitInCents,
    this.dueDay,
  });

  final String cardKey;
  final String cardName;
  final PaymentMethodType cardType;
  final String ownerId;
  final String ownerName;
  final bool isMyCard;
  final String? groupName;
  final int? limitInCents;
  final int? dueDay;

  int totalChargedInCents = 0;
  int myShareInCents = 0;
  int othersShareInCents = 0;
  int itemsCount = 0;
  final List<CardDebtExpenseEntry> entries = [];

  CardDebtItem build() {
    entries.sort((a, b) => a.date.compareTo(b.date));
    return CardDebtItem(
      cardKey: cardKey,
      cardName: cardName,
      cardType: cardType,
      ownerId: ownerId,
      ownerName: ownerName,
      isMyCard: isMyCard,
      totalChargedInCents: totalChargedInCents,
      myShareInCents: myShareInCents,
      othersShareInCents: othersShareInCents,
      itemsCount: itemsCount,
      entries: List.unmodifiable(entries),
      groupName: groupName,
      limitInCents: limitInCents,
      dueDay: dueDay,
    );
  }
}
