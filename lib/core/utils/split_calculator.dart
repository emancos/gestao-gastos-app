enum SplitType {
  equal,
  exact;

  String get label => switch (this) {
    SplitType.equal => 'Divisão igual',
    SplitType.exact => 'Valores diferentes',
  };

  static SplitType fromString(String? value) {
    return SplitType.values.firstWhere(
      (e) => e.name == value,
      orElse: () => SplitType.equal,
    );
  }
}

class SplitValidationException implements Exception {
  const SplitValidationException(this.message);
  final String message;

  @override
  String toString() => message;
}

class SplitCalculator {
  SplitCalculator._();

  /// Divide [totalAmountInCents] igualmente entre os [participantIds].
  ///
  /// Se houver resto (ex: R$ 10,00 dividido por 3 = 333 centavos com resto 1),
  /// os centavos restantes são distribuídos (1 centavo por vez) para os primeiros
  /// participantes da lista ordenada, garantindo que a soma bata 100% com o total.
  static Map<String, int> calculateEqualSplit({
    required int totalAmountInCents,
    required List<String> participantIds,
  }) {
    if (totalAmountInCents <= 0) {
      throw const SplitValidationException(
        'O valor total da despesa deve ser maior que zero.',
      );
    }

    final uniqueIds = participantIds.toSet().toList();
    if (uniqueIds.isEmpty) {
      throw const SplitValidationException(
        'Selecione pelo menos um participante para a divisão.',
      );
    }

    final count = uniqueIds.length;
    final baseShare = totalAmountInCents ~/ count;
    final remainder = totalAmountInCents % count;

    final splits = <String, int>{};
    for (var i = 0; i < count; i++) {
      final extraCent = i < remainder ? 1 : 0;
      splits[uniqueIds[i]] = baseShare + extraCent;
    }

    return splits;
  }

  /// Valida e normaliza uma divisão personalizada (valores exatos por membro).
  ///
  /// Lança [SplitValidationException] se houver valores negativos ou se a soma
  /// dos valores informados for diferente de [totalAmountInCents].
  static Map<String, int> validateExactSplit({
    required int totalAmountInCents,
    required Map<String, int> exactSplitsInCents,
  }) {
    if (totalAmountInCents <= 0) {
      throw const SplitValidationException(
        'O valor total da despesa deve ser maior que zero.',
      );
    }

    if (exactSplitsInCents.isEmpty) {
      throw const SplitValidationException(
        'Informe o valor de pelo menos um participante.',
      );
    }

    var sum = 0;
    final cleanedSplits = <String, int>{};

    for (final entry in exactSplitsInCents.entries) {
      if (entry.value < 0) {
        throw const SplitValidationException(
          'Os valores da divisão não podem ser negativos.',
        );
      }
      if (entry.value > 0) {
        cleanedSplits[entry.key] = entry.value;
        sum += entry.value;
      }
    }

    if (cleanedSplits.isEmpty) {
      throw const SplitValidationException(
        'Pelo menos um participante precisa ter valor maior que zero.',
      );
    }

    if (sum != totalAmountInCents) {
      final diff = totalAmountInCents - sum;
      if (diff > 0) {
        throw SplitValidationException(
          'Faltam $diff centavos para completar o valor total da despesa.',
        );
      } else {
        throw SplitValidationException(
          'A soma das partes ultrapassou o valor total em ${diff.abs()} centavos.',
        );
      }
    }

    return cleanedSplits;
  }

  /// Recalcula automaticamente os valores dos demais membros ao editar
  /// [editedMemberId] no modo "Valores diferentes".
  ///
  /// - Em grupos de **2 membros**: o outro membro absorve automaticamente
  ///   `(targetTotalCents - editedValue).clamp(0, targetTotalCents)`.
  /// - Em grupos de **3+ membros**: distribui o restante igualmente entre os
  ///   membros ainda não editados manualmente ([lockedMemberIds]). Se todos já
  ///   tiverem sido editados manualmente, mantém os valores atuais para o
  ///   usuário conferir a diferença.
  static Map<String, int> rebalanceExactSplits({
    required int targetTotalCents,
    required List<String> memberIds,
    required Map<String, int> currentSplits,
    required String editedMemberId,
    required Set<String> lockedMemberIds,
  }) {
    final uniqueIds = memberIds.toSet().toList();
    final result = <String, int>{
      for (final id in uniqueIds) id: (currentSplits[id] ?? 0) < 0 ? 0 : (currentSplits[id] ?? 0),
    };

    if (uniqueIds.length <= 1 || targetTotalCents <= 0) {
      return result;
    }

    if (uniqueIds.length == 2) {
      final editedValue = result[editedMemberId] ?? 0;
      final otherId = uniqueIds.firstWhere((id) => id != editedMemberId);
      result[otherId] = (targetTotalCents - editedValue).clamp(
        0,
        targetTotalCents,
      );
      return result;
    }

    final effectiveLocked = <String>{...lockedMemberIds, editedMemberId};
    final unlockedIds = uniqueIds
        .where((id) => !effectiveLocked.contains(id))
        .toList();

    if (unlockedIds.isEmpty) {
      return result;
    }

    final lockedSum = effectiveLocked
        .where(result.containsKey)
        .fold<int>(0, (sum, id) => sum + (result[id] ?? 0));
    final remaining = targetTotalCents - lockedSum;

    if (remaining <= 0) {
      for (final id in unlockedIds) {
        result[id] = 0;
      }
      return result;
    }

    final equalRemainder = calculateEqualSplit(
      totalAmountInCents: remaining,
      participantIds: unlockedIds,
    );
    for (final entry in equalRemainder.entries) {
      result[entry.key] = entry.value;
    }

    return result;
  }
}
