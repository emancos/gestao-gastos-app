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

  /// Calcula o valor total da compra a partir do valor de uma parcela.
  static int totalFromInstallmentAmount({
    required int installmentAmountInCents,
    required int installmentCount,
  }) {
    if (installmentAmountInCents <= 0 || installmentCount <= 0) return 0;
    return installmentAmountInCents * installmentCount;
  }

  /// Calcula a data da 1ª parcela já paga a partir da data da última parcela
  /// paga (ex: última paga 05/12/2026 com 2 pagas -> 1ª parcela em 05/11/2026).
  static DateTime firstPaidDate({
    required DateTime lastPaidDate,
    required int paidInstallmentsCount,
  }) {
    if (paidInstallmentsCount <= 1) return lastPaidDate;
    return addMonthsClamped(lastPaidDate, -(paidInstallmentsCount - 1));
  }

  /// Gera as parcelas mensais a partir dos [totalSplits] já validados.
  ///
  /// Quando [paidInstallmentsCount] > 0 (parcelamento retroativo), [firstDate]
  /// representa a data da **última parcela já paga** (ex: 05/12/2026 para 2
  /// pagas em 05/11 e 05/12), gerando apenas as parcelas restantes a partir do
  /// mês seguinte (`paidInstallmentsCount + 1` em `firstDate + 1 mês`).
  static List<InstallmentPlanItem> generatePlan({
    required int totalAmountInCents,
    required int installmentCount,
    required DateTime firstDate,
    required Map<String, int> totalSplits,
    int paidInstallmentsCount = 0,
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
    if (paidInstallmentsCount < 0 ||
        paidInstallmentsCount >= installmentCount) {
      throw const InstallmentValidationException(
        'As parcelas já pagas devem ser menores que o total de parcelas.',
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

    final remainingCount = installmentCount - paidInstallmentsCount;
    final monthShift = paidInstallmentsCount > 0 ? 1 : 0;
    return List<InstallmentPlanItem>.generate(remainingCount, (offset) {
      final index = paidInstallmentsCount + offset;
      final splits = perInstallmentSplits[index];
      final installmentTotalCents = splits.values.fold<int>(
        0,
        (acc, v) => acc + v,
      );

      return InstallmentPlanItem(
        installmentNumber: index + 1,
        installmentTotal: installmentCount,
        dueDate: addMonthsClamped(firstDate, offset + monthShift),
        amountInCents: installmentTotalCents,
        splits: splits,
      );
    });
  }

  /// Gera as parcelas mensais diretamente a partir da divisão **por parcela**
  /// ([perInstallmentSplits]), onde cada valor representa quanto aquele membro
  /// paga em cada parcela mensal.
  ///
  /// Garante que todas as parcelas tenham exatamente os valores por membro
  /// informados (sem arredondamento entre parcelas) e que o total da compra
  /// corresponda a `soma(perInstallmentSplits) * installmentCount`.
  static List<InstallmentPlanItem> generatePlanFromPerInstallmentSplits({
    required Map<String, int> perInstallmentSplits,
    required int installmentCount,
    required DateTime firstDate,
    int paidInstallmentsCount = 0,
  }) {
    if (installmentCount < minInstallments ||
        installmentCount > maxInstallments) {
      throw const InstallmentValidationException(
        'O número de parcelas deve estar entre 2 e 48.',
      );
    }
    if (paidInstallmentsCount < 0 ||
        paidInstallmentsCount >= installmentCount) {
      throw const InstallmentValidationException(
        'As parcelas já pagas devem ser menores que o total de parcelas.',
      );
    }

    final cleanedSplits = <String, int>{};
    var installmentTotalCents = 0;
    for (final entry in perInstallmentSplits.entries) {
      if (entry.value < 0) {
        throw const InstallmentValidationException(
          'Os valores da divisão por parcela não podem ser negativos.',
        );
      }
      if (entry.value > 0) {
        cleanedSplits[entry.key] = entry.value;
        installmentTotalCents += entry.value;
      }
    }

    if (cleanedSplits.isEmpty || installmentTotalCents <= 0) {
      throw const InstallmentValidationException(
        'Informe ao menos um participante com valor maior que zero na parcela.',
      );
    }

    final remainingCount = installmentCount - paidInstallmentsCount;
    final monthShift = paidInstallmentsCount > 0 ? 1 : 0;
    return List<InstallmentPlanItem>.generate(remainingCount, (offset) {
      final index = paidInstallmentsCount + offset;
      return InstallmentPlanItem(
        installmentNumber: index + 1,
        installmentTotal: installmentCount,
        dueDate: addMonthsClamped(firstDate, offset + monthShift),
        amountInCents: installmentTotalCents,
        splits: Map<String, int>.from(cleanedSplits),
      );
    });
  }
}

/// Avaliador seguro de expressões matemáticas simples (+, -, *, x, /) com
/// suporte a vírgula ou ponto decimal para a calculadora do input de valor.
class AmountExpressionEvaluator {
  AmountExpressionEvaluator._();

  /// Retorna o resultado em centavos (arredondado) ou `null` se a expressão
  /// for inválida ou resultar em valor <= 0.
  static int? evaluateToCents(String rawExpression) {
    final cleaned = rawExpression
        .replaceAll('R\$', '')
        .replaceAll(' ', '')
        .replaceAll('×', '*')
        .replaceAll('x', '*')
        .replaceAll('X', '*')
        .replaceAll('÷', '/')
        .replaceAll(',', '.');

    if (cleaned.isEmpty) return null;

    // Tokeniza números e operadores (+, -, *, /).
    final tokens = <String>[];
    final buffer = StringBuffer();
    for (var i = 0; i < cleaned.length; i++) {
      final ch = cleaned[i];
      if ((ch.codeUnitAt(0) >= 48 && ch.codeUnitAt(0) <= 57) || ch == '.') {
        buffer.write(ch);
      } else if (ch == '+' || ch == '-' || ch == '*' || ch == '/') {
        if (buffer.isEmpty) {
          // Permite sinal unário no início (ex: "-10+50").
          if (ch == '-' && tokens.isEmpty) {
            buffer.write(ch);
            continue;
          }
          return null;
        }
        tokens.add(buffer.toString());
        buffer.clear();
        tokens.add(ch);
      } else {
        return null;
      }
    }
    if (buffer.isEmpty) return null;
    tokens.add(buffer.toString());

    // 1ª passagem: resolve multiplicações e divisões da esquerda para a direita.
    final addSubTokens = <Object>[];
    double? current = double.tryParse(tokens[0]);
    if (current == null || current.isNaN || current.isInfinite) return null;

    var i = 1;
    while (i < tokens.length) {
      final op = tokens[i];
      final next = double.tryParse(tokens[i + 1]);
      if (next == null || next.isNaN || next.isInfinite) return null;

      if (op == '*') {
        current = current! * next;
      } else if (op == '/') {
        if (next == 0) return null;
        current = current! / next;
      } else {
        addSubTokens.add(current!);
        addSubTokens.add(op);
        current = next;
      }
      i += 2;
    }
    addSubTokens.add(current!);

    // 2ª passagem: resolve somas e subtrações.
    var result = addSubTokens[0] as double;
    for (var j = 1; j < addSubTokens.length; j += 2) {
      final op = addSubTokens[j] as String;
      final rhs = addSubTokens[j + 1] as double;
      result = op == '+' ? result + rhs : result - rhs;
    }

    if (result.isNaN || result.isInfinite || result <= 0) return null;
    return (result * 100).round();
  }
}
