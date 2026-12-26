import 'package:cloud_firestore/cloud_firestore.dart';

import '../../../core/utils/split_calculator.dart';
import 'expense_location.dart';

enum ExpenseCategory {
  food,
  transport,
  housing,
  bills,
  shopping,
  leisure,
  health,
  other;

  String get label => switch (this) {
    ExpenseCategory.food => 'Alimentação',
    ExpenseCategory.transport => 'Transporte',
    ExpenseCategory.housing => 'Moradia',
    ExpenseCategory.bills => 'Contas e Serviços',
    ExpenseCategory.shopping => 'Compras',
    ExpenseCategory.leisure => 'Lazer',
    ExpenseCategory.health => 'Saúde',
    ExpenseCategory.other => 'Outros',
  };

  static ExpenseCategory fromString(String? value) {
    return ExpenseCategory.values.firstWhere(
      (e) => e.name == value,
      orElse: () => ExpenseCategory.other,
    );
  }
}

/// Pedido de exclusão colaborativa de uma despesa de grupo.
/// A despesa só é removida quando todos os membros reais do grupo aprovarem.
class ExpenseDeletionRequest {
  const ExpenseDeletionRequest({
    required this.requestedBy,
    required this.approvals,
    this.scope = 'single',
    this.requestedAt,
  });

  final String requestedBy;
  final Set<String> approvals;

  /// `'single'` (só esta parcela/despesa) ou `'all'` (todas as parcelas).
  final String scope;
  final DateTime? requestedAt;

  bool isApprovedBy(String userId) => approvals.contains(userId);

  bool isUnanimouslyApproved(Iterable<String> requiredMemberIds) {
    final requiredSet = requiredMemberIds.toSet();
    if (requiredSet.isEmpty) return true;
    return requiredSet.every(approvals.contains);
  }

  List<String> pendingMemberIds(Iterable<String> requiredMemberIds) =>
      requiredMemberIds.where((id) => !approvals.contains(id)).toList();

  ExpenseDeletionRequest withApproval(String userId) {
    return ExpenseDeletionRequest(
      requestedBy: requestedBy,
      approvals: {...approvals, userId},
      scope: scope,
      requestedAt: requestedAt,
    );
  }

  factory ExpenseDeletionRequest.fromMap(Map<String, dynamic> map) {
    final rawApprovals = (map['approvals'] as List<dynamic>?) ?? const [];
    final rawRequestedAt = map['requestedAt'];
    return ExpenseDeletionRequest(
      requestedBy: (map['requestedBy'] as String?) ?? '',
      approvals: rawApprovals.map((e) => e.toString()).toSet(),
      scope: (map['scope'] as String?) == 'all' ? 'all' : 'single',
      requestedAt: rawRequestedAt is Timestamp
          ? rawRequestedAt.toDate()
          : null,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'requestedBy': requestedBy,
      'approvals': approvals.toList(growable: false),
      'scope': scope,
      'requestedAt': requestedAt != null
          ? Timestamp.fromDate(requestedAt!)
          : FieldValue.serverTimestamp(),
    };
  }
}

class Expense {
  const Expense({
    required this.id,
    required this.ownerId,
    required this.title,
    required this.category,
    this.customCategoryId,
    this.customCategoryName,
    this.customCategoryIconKey,
    this.customCategoryColorKey,
    required this.totalAmountInCents,
    required this.date,
    this.purchaseDate,
    required this.paidByUserId,
    required this.splitType,
    required this.splits,
    this.groupId,
    this.location,
    this.paymentMethodId,
    this.paymentMethodName,
    this.paymentMethodType,
    this.paymentMethodOwnerId,
    this.paymentMethodOwnerName,
    this.installmentGroupId,
    this.installmentNumber,
    this.installmentTotal,
    this.purchaseTotalInCents,
    this.notes,
    this.receiptStorageKey,
    this.receiptFileName,
    this.receiptMimeType,
    this.receiptLocalPath,
    this.receiptStatus = 'none',
    this.isPaid = false,
    this.paidAt,
    this.deletionRequest,
    this.createdAt,
  });

  final String id;
  final String? groupId;
  final String ownerId;
  final String title;
  final ExpenseCategory category;
  final String? customCategoryId;
  final String? customCategoryName;
  final String? customCategoryIconKey;
  final String? customCategoryColorKey;
  final int totalAmountInCents;
  final DateTime date;

  /// Data em que a compra foi realizada (Cartão de Crédito) ou em que o
  /// pagamento foi efetuado (Pix, Dinheiro, Débito, Conta Bancária).
  final DateTime? purchaseDate;
  final String paidByUserId;

  // Forma de pagamento + titular (permite calcular dívidas por cartão na Parte 2)
  final String? paymentMethodId;
  final String? paymentMethodName;
  final String? paymentMethodType;
  final String? paymentMethodOwnerId;
  final String? paymentMethodOwnerName;

  // Parcelamento (null quando compra à vista)
  final String? installmentGroupId;
  final int? installmentNumber;
  final int? installmentTotal;
  final int? purchaseTotalInCents;

  final SplitType splitType;
  final Map<String, int> splits;
  final String? notes;
  final ExpenseLocation? location;

  // Metadados da nota fiscal (OCI Object Storage via Micro-Gateway)
  final String? receiptStorageKey;
  final String? receiptFileName;
  final String? receiptMimeType;
  final String? receiptLocalPath;
  final String receiptStatus; // 'none' | 'pending_upload' | 'synced' | 'error'
  final bool isPaid;
  final DateTime? paidAt;
  final ExpenseDeletionRequest? deletionRequest;
  final DateTime? createdAt;

  bool get hasDeletionRequest => deletionRequest != null;

  /// Define se uma nova despesa deve nascer marcada como paga com base na forma
  /// de pagamento: Pix, Dinheiro, Cartão de Débito e Conta Bancária (à vista)
  /// nascem pagas; Cartão de Crédito e compras parceladas nascem em aberto.
  static bool defaultPaidForPaymentMethod({
    String? paymentMethodType,
    bool isInstallment = false,
  }) {
    if (isInstallment) return false;
    return paymentMethodType == 'pix' ||
        paymentMethodType == 'cash' ||
        paymentMethodType == 'debitCard' ||
        paymentMethodType == 'bankAccount';
  }

  bool get isGroupExpense => groupId != null;

  bool get hasCustomCategory =>
      customCategoryId != null && customCategoryId!.isNotEmpty;

  String get categoryKey => hasCustomCategory ? customCategoryId! : category.name;

  String get categoryLabel =>
      (customCategoryName != null && customCategoryName!.trim().isNotEmpty)
      ? customCategoryName!.trim()
      : category.label;

  bool get isInstallment =>
      installmentTotal != null &&
      installmentTotal! > 1 &&
      installmentNumber != null;

  String? get installmentLabel =>
      isInstallment ? '$installmentNumber/$installmentTotal' : null;

  bool get hasReceipt =>
      receiptStatus != 'none' &&
      ((receiptStorageKey != null && receiptStorageKey!.isNotEmpty) ||
          (receiptLocalPath != null && receiptLocalPath!.isNotEmpty));

  bool get hasLocation => location != null;

  bool get isReceiptPdf => receiptMimeType == 'application/pdf';
  bool get isReceiptPending => receiptStatus == 'pending_upload';
  bool get isReceiptSynced => receiptStatus == 'synced';
  bool get isReceiptError => receiptStatus == 'error';

  factory Expense.fromFirestore(
    DocumentSnapshot<Map<String, dynamic>> doc, {
    String? fallbackGroupId,
  }) {
    return Expense.fromMap(
      doc.id,
      doc.data() ?? const <String, dynamic>{},
      fallbackGroupId: fallbackGroupId,
    );
  }

  factory Expense.fromMap(
    String id,
    Map<String, dynamic> data, {
    String? fallbackGroupId,
  }) {
    final rawDate = data['date'];
    final rawPurchaseDate = data['purchaseDate'];
    final rawCreatedAt = data['createdAt'];
    final rawPaidAt = data['paidAt'];
    final rawSplits =
        (data['splits'] as Map<String, dynamic>?) ?? const <String, dynamic>{};

    final parsedSplits = <String, int>{};
    for (final entry in rawSplits.entries) {
      if (entry.value is num) {
        parsedSplits[entry.key] = (entry.value as num).toInt();
      }
    }

    return Expense(
      id: id,
      groupId: (data['groupId'] as String?) ?? fallbackGroupId,
      ownerId: (data['ownerId'] as String?) ?? '',
      title: (data['title'] as String?) ?? 'Sem título',
      category: ExpenseCategory.fromString(data['category'] as String?),
      customCategoryId: data['customCategoryId'] as String?,
      customCategoryName: data['customCategoryName'] as String?,
      customCategoryIconKey: data['customCategoryIconKey'] as String?,
      customCategoryColorKey: data['customCategoryColorKey'] as String?,
      totalAmountInCents: (data['totalAmountInCents'] as num?)?.toInt() ?? 0,
      date: rawDate is Timestamp ? rawDate.toDate() : DateTime.now(),
      purchaseDate: rawPurchaseDate is Timestamp
          ? rawPurchaseDate.toDate()
          : null,
      paidByUserId: (data['paidByUserId'] as String?) ?? '',
      paymentMethodId: data['paymentMethodId'] as String?,
      paymentMethodName: data['paymentMethodName'] as String?,
      paymentMethodType: data['paymentMethodType'] as String?,
      paymentMethodOwnerId: data['paymentMethodOwnerId'] as String?,
      paymentMethodOwnerName: data['paymentMethodOwnerName'] as String?,
      installmentGroupId: data['installmentGroupId'] as String?,
      installmentNumber: (data['installmentNumber'] as num?)?.toInt(),
      installmentTotal: (data['installmentTotal'] as num?)?.toInt(),
      purchaseTotalInCents: (data['purchaseTotalInCents'] as num?)?.toInt(),
      splitType: SplitType.fromString(data['splitType'] as String?),
      splits: parsedSplits,
      notes: data['notes'] as String?,
      location: data['location'] is Map
          ? ExpenseLocation.fromMap(
              Map<String, dynamic>.from(data['location'] as Map),
            )
          : null,
      receiptStorageKey:
          (data['receiptStorageKey'] as String?) ??
          (data['receiptUrl'] as String?),
      receiptFileName: data['receiptFileName'] as String?,
      receiptMimeType: data['receiptMimeType'] as String?,
      receiptLocalPath: data['receiptLocalPath'] as String?,
      receiptStatus: (data['receiptStatus'] as String?) ?? 'none',
      isPaid: (data['isPaid'] as bool?) ?? false,
      paidAt: rawPaidAt is Timestamp ? rawPaidAt.toDate() : null,
      deletionRequest: data['deletionRequest'] is Map
          ? ExpenseDeletionRequest.fromMap(
              Map<String, dynamic>.from(data['deletionRequest'] as Map),
            )
          : null,
      createdAt: rawCreatedAt is Timestamp ? rawCreatedAt.toDate() : null,
    );
  }

  Map<String, dynamic> toMap({required bool isNew}) {
    return {
      'groupId': groupId,
      'ownerId': ownerId,
      'title': title.trim(),
      'category': category.name,
      'customCategoryId': customCategoryId,
      'customCategoryName': customCategoryName,
      'customCategoryIconKey': customCategoryIconKey,
      'customCategoryColorKey': customCategoryColorKey,
      'totalAmountInCents': totalAmountInCents,
      'date': Timestamp.fromDate(date),
      'purchaseDate': purchaseDate != null
          ? Timestamp.fromDate(purchaseDate!)
          : null,
      'paidByUserId': paidByUserId,
      'paymentMethodId': paymentMethodId,
      'paymentMethodName': paymentMethodName,
      'paymentMethodType': paymentMethodType,
      'paymentMethodOwnerId': paymentMethodOwnerId,
      'paymentMethodOwnerName': paymentMethodOwnerName,
      'installmentGroupId': installmentGroupId,
      'installmentNumber': installmentNumber,
      'installmentTotal': installmentTotal,
      'purchaseTotalInCents': purchaseTotalInCents,
      'splitType': splitType.name,
      'splits': splits,
      'notes': notes?.trim().isNotEmpty == true ? notes!.trim() : null,
      'location': location?.toMap(),
      'receiptStorageKey': receiptStorageKey,
      'receiptFileName': receiptFileName,
      'receiptMimeType': receiptMimeType,
      'receiptLocalPath': receiptLocalPath,
      'receiptStatus': receiptStatus,
      'isPaid': isPaid,
      'paidAt': isPaid
          ? (paidAt != null
                ? Timestamp.fromDate(paidAt!)
                : FieldValue.serverTimestamp())
          : null,
      'deletionRequest': deletionRequest?.toMap(),
      'updatedAt': FieldValue.serverTimestamp(),
      if (isNew) 'createdAt': FieldValue.serverTimestamp(),
    };
  }
}
