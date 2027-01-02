import '../../../core/utils/financial_period.dart';
import '../../expenses/domain/expense.dart';
import '../../groups/domain/group.dart';
import '../../payment_methods/domain/payment_method.dart';

enum ConferenceItemKind { personalCard, group }

enum ConferenceStatusFilter { all, open, paid, onlyCards, onlyGroups }

class MonthlyConferenceItem {
  const MonthlyConferenceItem({
    required this.id,
    required this.kind,
    required this.expense,
    required this.userAmountInCents,
    required this.cardOwnerName,
    this.cardName,
    this.group,
  });

  final String id;
  final ConferenceItemKind kind;
  final Expense expense;
  final int userAmountInCents;
  final String cardOwnerName;
  final String? cardName;
  final Group? group;

  bool get isPaid => expense.isPaid;

  bool get isCardBased {
    if (kind == ConferenceItemKind.personalCard) return true;
    return expense.paymentMethodType == PaymentMethodType.creditCard.name ||
        expense.paymentMethodType == PaymentMethodType.debitCard.name;
  }
}

class MonthlyConferenceFilteredView {
  const MonthlyConferenceFilteredView({
    required this.ownerScopedItems,
    required this.filteredItems,
  });

  final List<MonthlyConferenceItem> ownerScopedItems;
  final List<MonthlyConferenceItem> filteredItems;

  List<MonthlyConferenceItem> get personalCardItems => filteredItems
      .where((i) => i.kind == ConferenceItemKind.personalCard)
      .toList(growable: false);

  List<MonthlyConferenceItem> get groupItems => filteredItems
      .where((i) => i.kind == ConferenceItemKind.group)
      .toList(growable: false);

  int get totalCount => ownerScopedItems.length;

  int get paidCount => ownerScopedItems.where((i) => i.isPaid).length;

  int get totalCents =>
      ownerScopedItems.fold<int>(0, (sum, i) => sum + i.userAmountInCents);

  int get paidCents => ownerScopedItems
      .where((i) => i.isPaid)
      .fold<int>(0, (sum, i) => sum + i.userAmountInCents);

  int get remainingCents => totalCents - paidCents;

  double get progressRatio => totalCount == 0 ? 0.0 : paidCount / totalCount;

  int get personalCardsSubtotalCents =>
      personalCardItems.fold<int>(0, (sum, i) => sum + i.userAmountInCents);

  int get groupsSubtotalCents =>
      groupItems.fold<int>(0, (sum, i) => sum + i.userAmountInCents);
}

class MonthlyConferenceSummary {
  const MonthlyConferenceSummary({
    required this.year,
    required this.month,
    required this.allItems,
    required this.availableCardOwners,
  });

  final int year;
  final int month;
  final List<MonthlyConferenceItem> allItems;
  final List<String> availableCardOwners;

  MonthlyConferenceFilteredView filter({
    required ConferenceStatusFilter statusFilter,
    String? cardOwnerName,
  }) {
    final ownerScoped = (cardOwnerName == null || cardOwnerName.isEmpty)
        ? allItems
        : allItems
              .where((i) => i.cardOwnerName == cardOwnerName)
              .toList(growable: false);

    final filtered = ownerScoped
        .where((item) {
          return switch (statusFilter) {
            ConferenceStatusFilter.all => true,
            ConferenceStatusFilter.open => !item.isPaid,
            ConferenceStatusFilter.paid => item.isPaid,
            ConferenceStatusFilter.onlyCards => item.isCardBased,
            ConferenceStatusFilter.onlyGroups =>
              item.kind == ConferenceItemKind.group,
          };
        })
        .toList(growable: false);

    return MonthlyConferenceFilteredView(
      ownerScopedItems: ownerScoped,
      filteredItems: filtered,
    );
  }
}

/// Constrói a lista consolidada de conferência mensal (cartões individuais +
/// despesas em grupo do período financeiro) e oferece filtragem por status,
/// tipo e titular do cartão.
class MonthlyConferenceCalculator {
  MonthlyConferenceCalculator._();

  static bool _isPersonalCardExpense(
    Expense expense,
    Map<String, PaymentMethod> personalMethodById,
  ) {
    if (expense.paymentMethodType == PaymentMethodType.creditCard.name ||
        expense.paymentMethodType == PaymentMethodType.debitCard.name) {
      return true;
    }
    final methodId = expense.paymentMethodId;
    if (methodId != null) {
      final method = personalMethodById[methodId];
      if (method != null && method.type.isCard) return true;
    }
    return false;
  }

  static MonthlyConferenceSummary build({
    required int year,
    required int month,
    required String currentUserId,
    required String currentUserName,
    required List<Expense> personalExpenses,
    required List<PaymentMethod> personalPaymentMethods,
    required List<Group> groups,
    required Map<String, List<Expense>> groupExpensesByGroupId,
    int financialMonthStartDay = 1,
  }) {
    final personalMethodById = <String, PaymentMethod>{
      for (final m in personalPaymentMethods) m.id: m,
    };

    final items = <MonthlyConferenceItem>[];
    final cleanUserName = currentUserName.trim().isNotEmpty
        ? currentUserName.trim()
        : 'Você';

    // 1. Dívidas individuais em cartões no mês financeiro
    for (final expense in personalExpenses) {
      if (!FinancialPeriod.contains(
        expense.date,
        year,
        month,
        financialMonthStartDay,
      )) {
        continue;
      }
      if (!_isPersonalCardExpense(expense, personalMethodById)) continue;

      final method = expense.paymentMethodId != null
          ? personalMethodById[expense.paymentMethodId!]
          : null;
      items.add(
        MonthlyConferenceItem(
          id: 'personal_${expense.id}',
          kind: ConferenceItemKind.personalCard,
          expense: expense,
          userAmountInCents: expense.totalAmountInCents,
          cardOwnerName: cleanUserName,
          cardName: expense.paymentMethodName ?? method?.name ?? 'Cartão',
        ),
      );
    }

    // 2. Despesas em grupo no mês financeiro onde o usuário participa
    for (final group in groups) {
      final groupExpenses =
          groupExpensesByGroupId[group.id] ?? const <Expense>[];
      for (final expense in groupExpenses) {
        if (!FinancialPeriod.contains(
          expense.date,
          year,
          month,
          financialMonthStartDay,
        )) {
          continue;
        }

        final userShare = expense.splits[currentUserId] ?? 0;
        final isPayer = expense.paidByUserId == currentUserId;
        final isCardOwner = expense.paymentMethodOwnerId == currentUserId;
        if (userShare <= 0 && !isPayer && !isCardOwner) continue;

        final amountForConference = userShare > 0
            ? userShare
            : expense.totalAmountInCents;

        String ownerName;
        if (expense.paymentMethodOwnerId != null &&
            expense.paymentMethodOwnerId!.isNotEmpty) {
          ownerName = group.members.containsKey(expense.paymentMethodOwnerId)
              ? group.memberName(expense.paymentMethodOwnerId!)
              : (expense.paymentMethodOwnerName?.trim().isNotEmpty == true
                    ? expense.paymentMethodOwnerName!.trim()
                    : group.memberName(expense.paidByUserId));
        } else if (expense.paymentMethodOwnerName?.trim().isNotEmpty == true) {
          ownerName = expense.paymentMethodOwnerName!.trim();
        } else {
          ownerName = group.memberName(expense.paidByUserId);
        }

        items.add(
          MonthlyConferenceItem(
            id: 'group_${group.id}_${expense.id}',
            kind: ConferenceItemKind.group,
            expense: expense,
            userAmountInCents: amountForConference,
            cardOwnerName: ownerName,
            cardName: expense.paymentMethodName,
            group: group,
          ),
        );
      }
    }

    items.sort((a, b) {
      final dateCmp = a.expense.date.compareTo(b.expense.date);
      if (dateCmp != 0) return dateCmp;
      return a.expense.title.toLowerCase().compareTo(
        b.expense.title.toLowerCase(),
      );
    });

    final owners = items.map((i) => i.cardOwnerName).toSet().toList()
      ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));

    return MonthlyConferenceSummary(
      year: year,
      month: month,
      allItems: List<MonthlyConferenceItem>.unmodifiable(items),
      availableCardOwners: List<String>.unmodifiable(owners),
    );
  }
}
