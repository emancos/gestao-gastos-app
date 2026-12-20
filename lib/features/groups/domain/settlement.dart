import 'package:cloud_firestore/cloud_firestore.dart';

class Settlement {
  const Settlement({
    required this.id,
    required this.groupId,
    required this.fromMemberId,
    required this.toMemberId,
    required this.amountInCents,
    required this.date,
    required this.createdBy,
    this.paymentMethodId,
    this.paymentMethodName,
    this.notes,
    this.createdAt,
  });

  final String id;
  final String groupId;

  /// Membro que efetuou o pagamento (estava devendo).
  final String fromMemberId;

  /// Membro que recebeu o pagamento (tinha a receber).
  final String toMemberId;

  /// Valor quitado em centavos (sempre > 0).
  final int amountInCents;

  final DateTime date;
  final String createdBy;

  final String? paymentMethodId;
  final String? paymentMethodName;
  final String? notes;
  final DateTime? createdAt;

  factory Settlement.fromFirestore(
    DocumentSnapshot<Map<String, dynamic>> doc, {
    String? fallbackGroupId,
  }) {
    final data = doc.data() ?? {};
    final rawDate = data['date'];
    final rawCreatedAt = data['createdAt'];

    return Settlement(
      id: doc.id,
      groupId: (data['groupId'] as String?) ?? fallbackGroupId ?? '',
      fromMemberId: (data['fromMemberId'] as String?) ?? '',
      toMemberId: (data['toMemberId'] as String?) ?? '',
      amountInCents: (data['amountInCents'] as num?)?.toInt() ?? 0,
      date: rawDate is Timestamp ? rawDate.toDate() : DateTime.now(),
      createdBy: (data['createdBy'] as String?) ?? '',
      paymentMethodId: data['paymentMethodId'] as String?,
      paymentMethodName: data['paymentMethodName'] as String?,
      notes: data['notes'] as String?,
      createdAt: rawCreatedAt is Timestamp ? rawCreatedAt.toDate() : null,
    );
  }

  Map<String, dynamic> toMap({required bool isNew}) {
    return {
      'groupId': groupId,
      'fromMemberId': fromMemberId,
      'toMemberId': toMemberId,
      'amountInCents': amountInCents,
      'date': Timestamp.fromDate(date),
      'createdBy': createdBy,
      'paymentMethodId': paymentMethodId,
      'paymentMethodName': paymentMethodName,
      'notes': notes?.trim().isNotEmpty == true ? notes!.trim() : null,
      'updatedAt': FieldValue.serverTimestamp(),
      if (isNew) 'createdAt': FieldValue.serverTimestamp(),
    };
  }
}
