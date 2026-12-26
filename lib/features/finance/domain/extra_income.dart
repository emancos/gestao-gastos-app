import 'package:cloud_firestore/cloud_firestore.dart';

/// Entrada de dinheiro extra (saldo adicional) pontual, vinculada a UM mês.
///
/// Diferente do salário (valor recorrente único) e dos gastos fixos, cada
/// entrada vale apenas para o mês [year]/[month] em que foi lançada.
/// Ex: freelance, 13º, venda de um item, reembolso, presente.
///
/// Firestore: `users/{uid}/extra_incomes/{id}`.
class ExtraIncome {
  const ExtraIncome({
    required this.id,
    required this.title,
    required this.amountInCents,
    required this.year,
    required this.month,
    this.notes,
    this.createdAt,
  });

  final String id;
  final String title;

  /// Valor sempre em centavos e positivo.
  final int amountInCents;

  /// Mês de competência (1 a 12) e ano em que o valor entra no saldo.
  final int year;
  final int month;

  final String? notes;
  final DateTime? createdAt;

  /// Chave ordenável do mês (ex: 2026/12 -> 24323).
  int get monthKey => year * 12 + (month - 1);

  /// Indica se esta entrada pertence ao mês [targetYear]/[targetMonth].
  bool appliesToMonth(int targetYear, int targetMonth) {
    return amountInCents > 0 && year == targetYear && month == targetMonth;
  }

  ExtraIncome copyWith({
    String? id,
    String? title,
    int? amountInCents,
    int? year,
    int? month,
    String? notes,
    DateTime? createdAt,
  }) {
    return ExtraIncome(
      id: id ?? this.id,
      title: title ?? this.title,
      amountInCents: amountInCents ?? this.amountInCents,
      year: year ?? this.year,
      month: month ?? this.month,
      notes: notes ?? this.notes,
      createdAt: createdAt ?? this.createdAt,
    );
  }

  factory ExtraIncome.fromFirestore(
    DocumentSnapshot<Map<String, dynamic>> doc,
  ) {
    return ExtraIncome.fromMap(
      doc.id,
      doc.data() ?? const <String, dynamic>{},
    );
  }

  factory ExtraIncome.fromMap(String id, Map<String, dynamic> data) {
    final now = DateTime.now();
    final rawCreatedAt = data['createdAt'];

    return ExtraIncome(
      id: id,
      title: (data['title'] as String?) ?? 'Entrada extra',
      amountInCents: (data['amountInCents'] as num?)?.toInt() ?? 0,
      year: (data['year'] as num?)?.toInt() ?? now.year,
      month: ((data['month'] as num?)?.toInt() ?? now.month).clamp(1, 12),
      notes: data['notes'] as String?,
      createdAt: rawCreatedAt is Timestamp ? rawCreatedAt.toDate() : null,
    );
  }

  Map<String, dynamic> toMap({required bool isNew}) {
    return {
      'title': title.trim(),
      'amountInCents': amountInCents,
      'year': year,
      'month': month.clamp(1, 12),
      'notes': notes?.trim().isNotEmpty == true ? notes!.trim() : null,
      'updatedAt': FieldValue.serverTimestamp(),
      if (isNew) 'createdAt': FieldValue.serverTimestamp(),
    };
  }
}
