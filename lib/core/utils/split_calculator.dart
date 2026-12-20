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
}
