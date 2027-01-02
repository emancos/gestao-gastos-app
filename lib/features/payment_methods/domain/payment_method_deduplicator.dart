import 'payment_method.dart';

/// Utilitário puro para evitar duplicidade ao compartilhar ou cadastrar
/// cartões/formas de pagamento dentro de um grupo.
class PaymentMethodDeduplicator {
  PaymentMethodDeduplicator._();

  static const _diacriticsFrom = 'áàâãäéèêëíìîïóòôõöúùûüçñ';
  static const _diacriticsTo = 'aaaaaeeeeiiiiooooouuuucn';

  /// Gera um ID determinístico para a cópia compartilhada de uma forma pessoal
  /// dentro de um grupo, tornando estruturalmente impossível duplicar o mesmo
  /// cartão mesmo com cliques repetidos ou uso offline.
  static String sharedGroupMethodId({
    required String ownerMemberId,
    required String personalMethodId,
  }) {
    return 'shared_${ownerMemberId}_$personalMethodId';
  }

  /// Normaliza o nome do cartão (minúsculo, sem acentos e sem espaços extras).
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

  /// Procura um cartão duplicado na lista [existing] do grupo considerando:
  /// 1. Mesmo `sourceMethodId` e mesmo `ownerMemberId`;
  /// 2. Mesmo `(ownerMemberId, type, nomeNormalizado)`.
  static PaymentMethod? findDuplicate({
    required PaymentMethod candidate,
    required List<PaymentMethod> existing,
    String? ignoreMethodId,
  }) {
    final candidateNorm = normalizeName(candidate.name);

    for (final item in existing) {
      if (ignoreMethodId != null && item.id == ignoreMethodId) continue;

      if (candidate.sourceMethodId != null &&
          candidate.sourceMethodId!.isNotEmpty &&
          item.sourceMethodId == candidate.sourceMethodId &&
          item.ownerMemberId == candidate.ownerMemberId) {
        return item;
      }

      if (item.ownerMemberId == candidate.ownerMemberId &&
          item.type == candidate.type &&
          normalizeName(item.name) == candidateNorm) {
        return item;
      }
    }

    return null;
  }

  /// Localiza o documento correspondente a [personalMethod] dentro de um grupo
  /// (seja pelo ID determinístico, por `sourceMethodId`, ou por legado com
  /// mesmo dono, tipo e nome normalizado).
  static PaymentMethod? findLinkedGroupMethod({
    required PaymentMethod personalMethod,
    required String ownerMemberId,
    required List<PaymentMethod> groupMethods,
  }) {
    final deterministicId = sharedGroupMethodId(
      ownerMemberId: ownerMemberId,
      personalMethodId: personalMethod.id,
    );

    for (final item in groupMethods) {
      if (item.id == deterministicId) return item;
    }

    return findDuplicate(
      candidate: PaymentMethod(
        id: deterministicId,
        name: personalMethod.name,
        type: personalMethod.type,
        ownerMemberId: ownerMemberId,
        sourceMethodId: personalMethod.id,
      ),
      existing: groupMethods,
    );
  }
}
