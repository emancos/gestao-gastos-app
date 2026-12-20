import 'package:cloud_firestore/cloud_firestore.dart';

enum PaymentMethodType {
  creditCard,
  debitCard,
  pix,
  cash,
  bankAccount;

  String get label => switch (this) {
    PaymentMethodType.creditCard => 'Cartão de Crédito',
    PaymentMethodType.debitCard => 'Cartão de Débito',
    PaymentMethodType.pix => 'Pix',
    PaymentMethodType.cash => 'Dinheiro',
    PaymentMethodType.bankAccount => 'Conta Bancária',
  };

  bool get isCard =>
      this == PaymentMethodType.creditCard ||
      this == PaymentMethodType.debitCard;

  static PaymentMethodType fromString(String? value) {
    return PaymentMethodType.values.firstWhere(
      (e) => e.name == value,
      orElse: () => PaymentMethodType.pix,
    );
  }
}

class PaymentMethod {
  const PaymentMethod({
    required this.id,
    required this.name,
    required this.type,
    this.limitInCents,
    this.closingDay,
    this.dueDay,
    this.groupId,
    this.ownerMemberId,
    this.ownerMemberName,
    this.createdAt,
  });

  final String id;
  final String name;
  final PaymentMethodType type;
  final int? limitInCents;
  final int? closingDay;
  final int? dueDay;

  /// Preenchidos apenas para formas cadastradas dentro de um grupo.
  final String? groupId;
  final String? ownerMemberId; // null = forma compartilhada do grupo
  final String? ownerMemberName;
  final DateTime? createdAt;

  bool get isGroupMethod => groupId != null && groupId!.isNotEmpty;
  bool get isSharedInGroup => isGroupMethod && ownerMemberId == null;

  factory PaymentMethod.fromFirestore(
    DocumentSnapshot<Map<String, dynamic>> doc, {
    String? fallbackGroupId,
  }) {
    final data = doc.data() ?? {};
    final createdAtRaw = data['createdAt'];

    return PaymentMethod(
      id: doc.id,
      name: (data['name'] as String?) ?? 'Sem nome',
      type: PaymentMethodType.fromString(data['type'] as String?),
      limitInCents: (data['limitInCents'] as num?)?.toInt(),
      closingDay: (data['closingDay'] as num?)?.toInt(),
      dueDay: (data['dueDay'] as num?)?.toInt(),
      groupId: (data['groupId'] as String?) ?? fallbackGroupId,
      ownerMemberId: data['ownerMemberId'] as String?,
      ownerMemberName: data['ownerMemberName'] as String?,
      createdAt: createdAtRaw is Timestamp ? createdAtRaw.toDate() : null,
    );
  }

  Map<String, dynamic> toMap({required bool isNew}) {
    return {
      'name': name.trim(),
      'type': type.name,
      // Nunca salva limite privado em formas de grupo
      'limitInCents': (!isGroupMethod && type == PaymentMethodType.creditCard)
          ? limitInCents
          : null,
      'closingDay': type == PaymentMethodType.creditCard ? closingDay : null,
      'dueDay': type == PaymentMethodType.creditCard ? dueDay : null,
      if (groupId != null) 'groupId': groupId,
      if (isGroupMethod) 'ownerMemberId': ownerMemberId,
      if (isGroupMethod) 'ownerMemberName': ownerMemberName,
      'updatedAt': FieldValue.serverTimestamp(),
      if (isNew) 'createdAt': FieldValue.serverTimestamp(),
    };
  }
}
