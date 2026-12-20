class InstallmentValidationException implements Exception {
  const InstallmentValidationException(this.message);
  final String message;

  @override
  String toString() => message;
}

class InstallmentPlanItem {
  const InstallmentPlanItem({
    required this.installmentNumber,
    required this.installmentTotal,
    required this.dueDate,
    required this.amountInCents,
    required this.splits,
  });

  final int installmentNumber;
  final int installmentTotal;
  final DateTime dueDate;
  final int amountInCents;
  final Map<String, int> splits;
}

class InstallmentCalculator {
  InstallmentCalculator._();

  static const int minInstallments = 2;
  static const int maxInstallments = 48;

  /// Soma [monthsToAdd] meses preservando o dia sem estourar meses curtos.
  /// Ex: 31/01/2026 + 1 mês -> 28/02/2026.
  static DateTime addMonthsClamped(DateTime date, int monthsToAdd) {
    final totalMonths = (date.year * 12) + (date.month - 1) + monthsToAdd;
    final targetYear = totalMonths ~/ 12;
    final targetMonth = (totalMonths % 12) + 1;
    final lastDayOfTargetMonth = DateTime(targetYear, targetMonth + 1, 0).day;
    final clampedDay = date.day > lastDayOfTargetMonth
        ? lastDayOfTargetMonth
        : date.day;

    return DateTime(
      targetYear,
      targetMonth,
      clampedDay,
      date.hour,
      date.minute,
      date.second,
    );
  }

  /// Gera [installmentCount] parcelas mensais a partir dos [totalSplits] já validados.
  ///
  /// Garantias matemáticas:
  /// 1. A soma das parcelas de cada membro é 100% igual ao valor total dele em [totalSplits];
  /// 2. O valor total de cada parcela é igual à soma dos `splits` daquela parcela;
  /// 3. Os centavos excedentes são distribuídos em rodízio contínuo, mantendo todas as
  ///    parcelas equilibradas (diferença máxima de 1 centavo) e a soma geral exata.
  static List<InstallmentPlanItem> generatePlan({
    required int totalAmountInCents,
    required int installmentCount,
    required DateTime firstDate,
    required Map<String, int> totalSplits,
  }) {
    if (totalAmountInCents <= 0) {
      throw const InstallmentValidationException(
        'O valor total da compra deve ser maior que zero.',
      );
    }
    if (installmentCount < minInstallments ||
        installmentCount > maxInstallments) {
      throw const InstallmentValidationException(
        'O número de parcelas deve estar entre 2 e 48.',
      );
    }
    if (totalSplits.isEmpty) {
      throw const InstallmentValidationException(
        'Informe ao menos um participante para o parcelamento.',
      );
    }

    final splitSum = totalSplits.values.fold<int>(0, (acc, v) => acc + v);
    if (splitSum != totalAmountInCents) {
      throw const InstallmentValidationException(
        'A soma da divisão não corresponde ao valor total da compra.',
      );
    }

    final perInstallmentSplits = List<Map<String, int>>.generate(
      installmentCount,
      (_) => <String, int>{},
    );

    // Cursor rotativo garante que o resto de centavos fique equilibrado nas primeiras parcelas
    var remainderCursor = 0;

    for (final entry in totalSplits.entries) {
      final memberId = entry.key;
      final memberTotal = entry.value;
      if (memberTotal <= 0) continue;

      final baseShare = memberTotal ~/ installmentCount;
      final remainder = memberTotal % installmentCount;

      final extraSlots = <int>{};
      for (var r = 0; r < remainder; r++) {
        extraSlots.add(remainderCursor);
        remainderCursor = (remainderCursor + 1) % installmentCount;
      }

      for (var i = 0; i < installmentCount; i++) {
        final share = baseShare + (extraSlots.contains(i) ? 1 : 0);
        if (share > 0) {
          perInstallmentSplits[i][memberId] = share;
        }
      }
    }

    return List<InstallmentPlanItem>.generate(installmentCount, (index) {
      final splits = perInstallmentSplits[index];
      final installmentTotalCents = splits.values.fold<int>(
        0,
        (acc, v) => acc + v,
      );

      return InstallmentPlanItem(
        installmentNumber: index + 1,
        installmentTotal: installmentCount,
        dueDate: addMonthsClamped(firstDate, index),
        amountInCents: installmentTotalCents,
        splits: splits,
      );
    });
  }
}
