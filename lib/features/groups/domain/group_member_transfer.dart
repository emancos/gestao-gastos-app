import 'group.dart';

/// Utilitários puros para substituição/vínculo de um convidado manual
/// (`guest_*`) por um membro real autenticado no grupo.
class GroupMemberTransferHelper {
  GroupMemberTransferHelper._();

  static const _diacriticsFrom = 'áàâãäéèêëíìîïóòôõöúùûüçñ';
  static const _diacriticsTo = 'aaaaaeeeeiiiiooooouuuucn';

  /// Normaliza nomes removendo acentos, espaços extras e diferenciando caixa.
  static String normalizeName(String raw) {
    final lower = raw.trim().toLowerCase();
    final buffer = StringBuffer();
    for (var i = 0; i < lower.length; i++) {
      final ch = lower[i];
      final idx = _diacriticsFrom.indexOf(ch);
      buffer.write(idx >= 0 ? _diacriticsTo[idx] : ch);
    }
    return buffer.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  /// Tenta identificar automaticamente um convidado manual cujo nome corresponda
  /// ao novo membro (ex.: "Raquel" ↔ "Raquel Costa").
  static GroupMember? findSuggestedGuestMatch({
    required String userName,
    required List<GroupMember> guests,
  }) {
    final normUser = normalizeName(userName);
    if (normUser.isEmpty || guests.isEmpty) return null;

    final userWords = normUser.split(' ').where((w) => w.length >= 2).toList();
    if (userWords.isEmpty) return null;

    // 1. Correspondência exata
    for (final guest in guests) {
      if (normalizeName(guest.name) == normUser) return guest;
    }

    // 2. Nome do convidado está contido como palavra inicial/inteira do nome real
    //    (ex.: convidado "Raquel" e usuário "Raquel Costa", ou vice-versa)
    for (final guest in guests) {
      final normGuest = normalizeName(guest.name);
      if (normGuest.isEmpty) continue;
      final guestWords = normGuest
          .split(' ')
          .where((w) => w.length >= 2)
          .toList();
      if (guestWords.isEmpty) continue;

      if (guestWords.first == userWords.first) {
        return guest;
      }
      if (normUser.startsWith('$normGuest ') ||
          normGuest.startsWith('$normUser ')) {
        return guest;
      }
    }

    return null;
  }

  /// Remapeia todas as referências de [fromGuestId] para [toMemberId] em um
  /// mapa de despesa já decifrado.
  static ({bool changed, Map<String, dynamic> updated}) remapExpenseMap({
    required Map<String, dynamic> data,
    required String fromGuestId,
    required String toMemberId,
    required String toMemberName,
  }) {
    var changed = false;
    final out = Map<String, dynamic>.from(data);

    if (out['paidByUserId'] == fromGuestId) {
      out['paidByUserId'] = toMemberId;
      changed = true;
    }

    if (out['paymentMethodOwnerId'] == fromGuestId) {
      out['paymentMethodOwnerId'] = toMemberId;
      out['paymentMethodOwnerName'] = toMemberName;
      changed = true;
    }

    final rawSplits = out['splits'];
    if (rawSplits is Map && rawSplits.containsKey(fromGuestId)) {
      final newSplits = <String, int>{};
      for (final entry in rawSplits.entries) {
        final key = entry.key.toString();
        final val = (entry.value as num?)?.toInt() ?? 0;
        final mappedKey = key == fromGuestId ? toMemberId : key;
        newSplits[mappedKey] = (newSplits[mappedKey] ?? 0) + val;
      }
      out['splits'] = newSplits;
      changed = true;
    }

    final rawDel = out['deletionRequest'];
    if (rawDel is Map) {
      final del = Map<String, dynamic>.from(rawDel);
      var delChanged = false;
      if (del['requestedByUserId'] == fromGuestId) {
        del['requestedByUserId'] = toMemberId;
        del['requestedByName'] = toMemberName;
        delChanged = true;
      }
      final rawApprovals = del['approvedByUserIds'];
      if (rawApprovals is List && rawApprovals.contains(fromGuestId)) {
        final mapped = rawApprovals
            .map((e) => e == fromGuestId ? toMemberId : e.toString())
            .toSet()
            .toList(growable: false);
        del['approvedByUserIds'] = mapped;
        delChanged = true;
      }
      if (delChanged) {
        out['deletionRequest'] = del;
        changed = true;
      }
    }

    return (changed: changed, updated: out);
  }

  /// Remapeia referências de [fromGuestId] para [toMemberId] em uma quitação.
  static ({bool changed, Map<String, dynamic> updated}) remapSettlementMap({
    required Map<String, dynamic> data,
    required String fromGuestId,
    required String toMemberId,
  }) {
    var changed = false;
    final out = Map<String, dynamic>.from(data);

    if (out['fromUserId'] == fromGuestId) {
      out['fromUserId'] = toMemberId;
      changed = true;
    }
    if (out['toUserId'] == fromGuestId) {
      out['toUserId'] = toMemberId;
      changed = true;
    }

    return (changed: changed, updated: out);
  }

  /// Remapeia referências de [fromGuestId] para [toMemberId] em uma forma de pagamento.
  static ({bool changed, Map<String, dynamic> updated}) remapPaymentMethodMap({
    required Map<String, dynamic> data,
    required String fromGuestId,
    required String toMemberId,
    required String toMemberName,
  }) {
    if (data['ownerMemberId'] != fromGuestId) {
      return (changed: false, updated: data);
    }
    final out = Map<String, dynamic>.from(data);
    out['ownerMemberId'] = toMemberId;
    out['ownerMemberName'] = toMemberName;
    return (changed: true, updated: out);
  }
}
