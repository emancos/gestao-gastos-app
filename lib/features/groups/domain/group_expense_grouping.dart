import '../../expenses/domain/expense.dart';

/// Item exibido na lista de despesas de um grupo: ou uma despesa avulsa ou
/// uma compra parcelada consolidada em card acordeon.
sealed class GroupExpenseListItem {
  const GroupExpenseListItem();

  DateTime get sortDate;
}

class SingleGroupExpenseItem extends GroupExpenseListItem {
  const SingleGroupExpenseItem(this.expense);

  final Expense expense;

  @override
  DateTime get sortDate => expense.date;
}

class InstallmentGroupExpenseItem extends GroupExpenseListItem {
  InstallmentGroupExpenseItem({
    required this.installmentGroupId,
    required List<Expense> installments,
  }) : installments = List<Expense>.unmodifiable(
         List<Expense>.from(installments)..sort((a, b) {
           final numCmp = (a.installmentNumber ?? 0).compareTo(
             b.installmentNumber ?? 0,
           );
           if (numCmp != 0) return numCmp;
           return a.date.compareTo(b.date);
         }),
       );

  final String installmentGroupId;
  final List<Expense> installments;

  /// Parcela representativa para abrir os detalhes da compra ao tocar no ícone
  /// de olho do cabeçalho do acordeon (próxima em aberto, ou a 1ª se quitada).
  Expense get representativeExpense => installments.firstWhere(
    (e) => !e.isPaid,
    orElse: () => installments.first,
  );

  String get title => representativeExpense.title;
  String get paidByUserId => representativeExpense.paidByUserId;
  String? get paymentMethodName => representativeExpense.paymentMethodName;

  int get totalInstallmentsCount =>
      representativeExpense.installmentTotal ?? installments.length;

  int get paidInstallmentsCount => installments.where((e) => e.isPaid).length;

  int get openInstallmentsCount => installments.length - paidInstallmentsCount;

  bool get isAllPaid => installments.every((e) => e.isPaid);

  bool get hasAnyDeletionRequest =>
      installments.any((e) => e.hasDeletionRequest);

  int get perInstallmentCents => representativeExpense.totalAmountInCents;

  int get totalPurchaseCents {
    final stored = representativeExpense.purchaseTotalInCents;
    if (stored != null && stored > 0) return stored;
    return installments.fold<int>(0, (sum, e) => sum + e.totalAmountInCents);
  }

  @override
  DateTime get sortDate => installments
      .map((e) => e.date)
      .reduce((a, b) => a.isAfter(b) ? a : b);
}

/// Agrupa parcelas de uma mesma compra (`installmentGroupId`) em um único
/// [InstallmentGroupExpenseItem], mantendo despesas avulsas intactas.
class GroupExpenseGrouper {
  GroupExpenseGrouper._();

  static List<GroupExpenseListItem> group(List<Expense> expenses) {
    final groupedInstallments = <String, List<Expense>>{};
    final singles = <SingleGroupExpenseItem>[];

    for (final expense in expenses) {
      final groupId = expense.installmentGroupId;
      if (expense.isInstallment && groupId != null && groupId.isNotEmpty) {
        groupedInstallments.putIfAbsent(groupId, () => <Expense>[]).add(expense);
      } else {
        singles.add(SingleGroupExpenseItem(expense));
      }
    }

    final result = <GroupExpenseListItem>[
      ...singles,
      for (final entry in groupedInstallments.entries)
        InstallmentGroupExpenseItem(
          installmentGroupId: entry.key,
          installments: entry.value,
        ),
    ];

    result.sort((a, b) => b.sortDate.compareTo(a.sortDate));
    return result;
  }
}
