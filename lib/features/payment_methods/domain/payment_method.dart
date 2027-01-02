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
    this.sourceMethodId,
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
  /// ID da forma pessoal de origem quando compartilhada no grupo (evita duplicidade).
  final String? sourceMethodId;
  final DateTime? createdAt;

  bool get isGroupMethod => groupId != null && groupId!.isNotEmpty;
  bool get isSharedInGroup => isGroupMethod && ownerMemberId == null;

  /// Horário de corte no dia do fechamento (18:00).
  /// Compras a partir das 18:00 no dia do fechamento caem na fatura seguinte.
  static const int closingCutoffHour = 18;

  /// Calcula o dia efetivo de fechamento em [year]/[month].
  ///
  /// Quando o vencimento cai no mês seguinte (`dueDay < closingDay`), bancos
  /// mantêm uma distância fixa de dias até o vencimento — por isso um cartão
  /// que fecha dia 21 em meses de 31 dias fecha dia 20 em meses de 30 dias
  /// (e um que fecha dia 29 em meses de 31 dias fecha dia 28 em meses de 30).
  int? effectiveClosingDayForMonth(int year, int month) {
    final closing = closingDay;
    final due = dueDay;
    if (!type.isCard ||
        closing == null ||
        closing < 1 ||
        closing > 31 ||
        due == null ||
        due < 1 ||
        due > 31) {
      return null;
    }

    final daysInMonth = DateTime(year, month + 1, 0).day;
    if (due < closing) {
      final gapFromMonthEnd = 31 - closing;
      return (daysInMonth - gapFromMonthEnd).clamp(1, daysInMonth);
    }
    return closing.clamp(1, daysInMonth);
  }

  /// Calcula a data de vencimento da fatura em que uma compra realizada em
  /// [purchaseDate] irá cair, considerando [dueDay], [closingDay], o ajuste
  /// de meses com 30/31 dias e o horário de corte às 18:00 no dia do fechamento.
  ///
  /// Retorna `null` se não for cartão ou se [dueDay] ou [closingDay] estiverem
  /// em branco (nesse caso, o usuário preenche a data manualmente).
  DateTime? nextDueDateForPurchase(DateTime purchaseDate) {
    final due = dueDay;
    final closing = closingDay;
    if (!type.isCard ||
        due == null ||
        due < 1 ||
        due > 31 ||
        closing == null ||
        closing < 1 ||
        closing > 31) {
      return null;
    }

    final effectiveClosing = effectiveClosingDayForMonth(
      purchaseDate.year,
      purchaseDate.month,
    )!;

    final isAfterClosing =
        purchaseDate.day > effectiveClosing ||
        (purchaseDate.day == effectiveClosing &&
            purchaseDate.hour >= closingCutoffHour);

    final int monthOffset;
    if (due >= closing) {
      monthOffset = isAfterClosing ? 1 : 0;
    } else {
      // Vencimento ocorre no mês seguinte ao fechamento:
      // antes do corte -> próximo mês (+1); após o corte -> subsequente (+2).
      monthOffset = isAfterClosing ? 2 : 1;
    }

    final totalMonths =
        (purchaseDate.year * 12) + (purchaseDate.month - 1) + monthOffset;
    final targetYear = totalMonths ~/ 12;
    final targetMonth = (totalMonths % 12) + 1;
    final lastDayOfMonth = DateTime(targetYear, targetMonth + 1, 0).day;
    final clampedDay = due > lastDayOfMonth ? lastDayOfMonth : due;

    return DateTime(targetYear, targetMonth, clampedDay);
  }

  factory PaymentMethod.fromFirestore(
    DocumentSnapshot<Map<String, dynamic>> doc, {
    String? fallbackGroupId,
  }) {
    return PaymentMethod.fromMap(
      doc.id,
      doc.data() ?? const <String, dynamic>{},
      fallbackGroupId: fallbackGroupId,
    );
  }

  factory PaymentMethod.fromMap(
    String id,
    Map<String, dynamic> data, {
    String? fallbackGroupId,
  }) {
    final createdAtRaw = data['createdAt'];

    return PaymentMethod(
      id: id,
      name: (data['name'] as String?) ?? 'Sem nome',
      type: PaymentMethodType.fromString(data['type'] as String?),
      limitInCents: (data['limitInCents'] as num?)?.toInt(),
      closingDay: (data['closingDay'] as num?)?.toInt(),
      dueDay: (data['dueDay'] as num?)?.toInt(),
      groupId: (data['groupId'] as String?) ?? fallbackGroupId,
      ownerMemberId: data['ownerMemberId'] as String?,
      ownerMemberName: data['ownerMemberName'] as String?,
      sourceMethodId: data['sourceMethodId'] as String?,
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
      if (isGroupMethod && sourceMethodId != null)
        'sourceMethodId': sourceMethodId,
      'updatedAt': FieldValue.serverTimestamp(),
      if (isNew) 'createdAt': FieldValue.serverTimestamp(),
    };
  }
}
