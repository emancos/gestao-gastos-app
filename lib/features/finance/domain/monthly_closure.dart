import 'package:cloud_firestore/cloud_firestore.dart';

/// Guarda o estado de quitação de um mês financeiro específico do usuário:
/// quais gastos fixos já foram pagos naquele mês e se o mês foi fechado
/// manualmente (ou em lote).
///
/// Firestore: `users/{uid}/monthly_closures/{YYYY-MM}`
class MonthlyClosure {
  const MonthlyClosure({
    required this.monthKey,
    this.paidFixedIds = const <String>{},
    this.isManuallyClosed = false,
    this.closedAt,
  });

  /// Chave normalizada no formato `YYYY-MM` (ex: `2026-12`).
  final String monthKey;

  /// IDs dos [FixedExpense] marcados como pagos neste mês.
  final Set<String> paidFixedIds;

  /// Indica fechamento manual/em lote (útil inclusive quando não há itens).
  final bool isManuallyClosed;

  final DateTime? closedAt;

  static String monthKeyFor(int year, int month) {
    final normalized = DateTime(year, month);
    return '${normalized.year}-${normalized.month.toString().padLeft(2, '0')}';
  }

  bool isFixedPaid(String fixedExpenseId) =>
      paidFixedIds.contains(fixedExpenseId);

  factory MonthlyClosure.fromFirestore(
    DocumentSnapshot<Map<String, dynamic>> doc,
  ) {
    final data = doc.data() ?? const <String, dynamic>{};
    final rawPaidFixed = (data['paidFixedIds'] as List<dynamic>?) ?? const [];
    final rawClosedAt = data['closedAt'];

    return MonthlyClosure(
      monthKey: (data['monthKey'] as String?) ?? doc.id,
      paidFixedIds: rawPaidFixed.map((e) => e.toString()).toSet(),
      isManuallyClosed: (data['isManuallyClosed'] as bool?) ?? false,
      closedAt: rawClosedAt is Timestamp ? rawClosedAt.toDate() : null,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'monthKey': monthKey,
      'paidFixedIds': paidFixedIds.toList(growable: false),
      'isManuallyClosed': isManuallyClosed,
      'closedAt': closedAt != null ? Timestamp.fromDate(closedAt!) : null,
      'updatedAt': FieldValue.serverTimestamp(),
    };
  }
}
