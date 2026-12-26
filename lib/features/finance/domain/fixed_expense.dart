import 'package:cloud_firestore/cloud_firestore.dart';

import '../../expenses/domain/expense.dart';

class FixedExpense {
  const FixedExpense({
    required this.id,
    required this.title,
    required this.amountInCents,
    required this.dueDay,
    required this.category,
    this.customCategoryId,
    this.customCategoryName,
    this.customCategoryIconKey,
    this.customCategoryColorKey,
    this.isActive = true,
    this.startDate,
    this.paymentMethodId,
    this.paymentMethodName,
    this.paymentMethodType,
    this.notes,
    this.createdAt,
  });

  final String id;
  final String title;
  final int amountInCents;
  final int dueDay; // 1 a 31
  final ExpenseCategory category;
  final String? customCategoryId;
  final String? customCategoryName;
  final String? customCategoryIconKey;
  final String? customCategoryColorKey;
  final bool isActive;

  bool get hasCustomCategory =>
      customCategoryId != null && customCategoryId!.isNotEmpty;

  String get categoryKey =>
      hasCustomCategory ? customCategoryId! : category.name;

  String get categoryLabel =>
      (customCategoryName != null && customCategoryName!.trim().isNotEmpty)
      ? customCategoryName!.trim()
      : category.label;

  /// Mês inicial em que este gasto fixo passa a ser contabilizado.
  /// Se nulo, aplica-se a qualquer mês enquanto estiver ativo.
  final DateTime? startDate;

  /// Forma de pagamento opcional (ex: débito automático, Pix ou cartão de crédito).
  final String? paymentMethodId;
  final String? paymentMethodName;
  final String? paymentMethodType;

  final String? notes;
  final DateTime? createdAt;

  /// Verifica se este gasto fixo deve entrar no cálculo do mês [year]/[month].
  bool appliesToMonth(int year, int month) {
    if (!isActive || amountInCents <= 0) return false;
    if (startDate == null) return true;

    final targetKey = year * 12 + (month - 1);
    final startKey = startDate!.year * 12 + (startDate!.month - 1);
    return targetKey >= startKey;
  }

  FixedExpense copyWith({
    String? id,
    String? title,
    int? amountInCents,
    int? dueDay,
    ExpenseCategory? category,
    String? customCategoryId,
    String? customCategoryName,
    String? customCategoryIconKey,
    String? customCategoryColorKey,
    bool clearCustomCategory = false,
    bool? isActive,
    DateTime? startDate,
    String? paymentMethodId,
    String? paymentMethodName,
    String? paymentMethodType,
    String? notes,
    DateTime? createdAt,
  }) {
    return FixedExpense(
      id: id ?? this.id,
      title: title ?? this.title,
      amountInCents: amountInCents ?? this.amountInCents,
      dueDay: dueDay ?? this.dueDay,
      category: category ?? this.category,
      customCategoryId: clearCustomCategory
          ? null
          : (customCategoryId ?? this.customCategoryId),
      customCategoryName: clearCustomCategory
          ? null
          : (customCategoryName ?? this.customCategoryName),
      customCategoryIconKey: clearCustomCategory
          ? null
          : (customCategoryIconKey ?? this.customCategoryIconKey),
      customCategoryColorKey: clearCustomCategory
          ? null
          : (customCategoryColorKey ?? this.customCategoryColorKey),
      isActive: isActive ?? this.isActive,
      startDate: startDate ?? this.startDate,
      paymentMethodId: paymentMethodId ?? this.paymentMethodId,
      paymentMethodName: paymentMethodName ?? this.paymentMethodName,
      paymentMethodType: paymentMethodType ?? this.paymentMethodType,
      notes: notes ?? this.notes,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  factory FixedExpense.fromFirestore(
    DocumentSnapshot<Map<String, dynamic>> doc,
  ) {
    return FixedExpense.fromMap(
      doc.id,
      doc.data() ?? const <String, dynamic>{},
    );
  }

  factory FixedExpense.fromMap(String id, Map<String, dynamic> data) {
    final rawStartDate = data['startDate'];
    final rawCreatedAt = data['createdAt'];

    return FixedExpense(
      id: id,
      title: (data['title'] as String?) ?? 'Gasto fixo',
      amountInCents: (data['amountInCents'] as num?)?.toInt() ?? 0,
      dueDay: ((data['dueDay'] as num?)?.toInt() ?? 1).clamp(1, 31),
      category: ExpenseCategory.fromString(data['category'] as String?),
      customCategoryId: data['customCategoryId'] as String?,
      customCategoryName: data['customCategoryName'] as String?,
      customCategoryIconKey: data['customCategoryIconKey'] as String?,
      customCategoryColorKey: data['customCategoryColorKey'] as String?,
      isActive: (data['isActive'] as bool?) ?? true,
      startDate: rawStartDate is Timestamp ? rawStartDate.toDate() : null,
      paymentMethodId: data['paymentMethodId'] as String?,
      paymentMethodName: data['paymentMethodName'] as String?,
      paymentMethodType: data['paymentMethodType'] as String?,
      notes: data['notes'] as String?,
      createdAt: rawCreatedAt is Timestamp ? rawCreatedAt.toDate() : null,
    );
  }

  Map<String, dynamic> toMap({required bool isNew}) {
    final normalizedStart = startDate != null
        ? DateTime(startDate!.year, startDate!.month)
        : null;

    return {
      'title': title.trim(),
      'amountInCents': amountInCents,
      'dueDay': dueDay.clamp(1, 31),
      'category': category.name,
      'customCategoryId': customCategoryId,
      'customCategoryName': customCategoryName,
      'customCategoryIconKey': customCategoryIconKey,
      'customCategoryColorKey': customCategoryColorKey,
      'isActive': isActive,
      'startDate': normalizedStart != null
          ? Timestamp.fromDate(normalizedStart)
          : null,
      'paymentMethodId': paymentMethodId,
      'paymentMethodName': paymentMethodName,
      'paymentMethodType': paymentMethodType,
      'notes': notes?.trim().isNotEmpty == true ? notes!.trim() : null,
      'updatedAt': FieldValue.serverTimestamp(),
      if (isNew) 'createdAt': FieldValue.serverTimestamp(),
    };
  }
}
