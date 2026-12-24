import 'dart:math' as math;

import '../../features/expenses/domain/expense.dart';
import '../../features/expenses/domain/expense_location.dart';

/// Dados estruturados da despesa que o usuário está tentando salvar,
/// usados para detectar duplicatas sem depender da descrição.
class DuplicateExpenseCandidate {
  const DuplicateExpenseCandidate({
    required this.totalAmountInCents,
    required this.purchaseDate,
    required this.categoryKey,
    this.paymentMethodId,
    this.location,
    this.isInstallment = false,
    this.installmentTotal,
    this.isGroup = false,
    this.paidByUserId,
    this.excludeExpenseId,
    this.excludeInstallmentGroupId,
  });

  /// Valor total da compra (para parceladas, é o total da compra; para à vista,
  /// é o valor da despesa).
  final int totalAmountInCents;
  final DateTime purchaseDate;
  final String categoryKey;
  final String? paymentMethodId;
  final ExpenseLocation? location;
  final bool isInstallment;
  final int? installmentTotal;
  final bool isGroup;
  final String? paidByUserId;
  final String? excludeExpenseId;
  final String? excludeInstallmentGroupId;

  int? get perInstallmentAmountInCents {
    if (!isInstallment || installmentTotal == null || installmentTotal! <= 1) {
      return null;
    }
    return (totalAmountInCents / installmentTotal!).round();
  }
}

/// Resultado de uma possível despesa duplicada detectada.
class DuplicateExpenseMatch {
  const DuplicateExpenseMatch({
    required this.existingExpense,
    required this.score,
    required this.reasons,
  });

  final Expense existingExpense;
  final int score;
  final List<String> reasons;
}

/// Detector local (offline-first, custo zero no Firestore) de possíveis
/// despesas duplicadas baseado em pontuação ponderada de campos estruturados
/// (valor, data da compra/pagamento, forma de pagamento, localização GPS,
/// categoria, parcelamento e pagador em grupo) — sem depender da descrição.
class DuplicateExpenseDetector {
  DuplicateExpenseDetector._();

  static const int defaultThreshold = 80;
  static const double maxLocationDistanceMeters = 150.0;

  /// Retorna possíveis duplicatas com pontuação `>= threshold`, ordenadas da
  /// maior pontuação para a menor (no máximo 1 item por compra parcelada).
  static List<DuplicateExpenseMatch> findPotentialDuplicates({
    required DuplicateExpenseCandidate candidate,
    required List<Expense> existingExpenses,
    int threshold = defaultThreshold,
  }) {
    if (candidate.totalAmountInCents <= 0 || existingExpenses.isEmpty) {
      return const [];
    }

    final bestByKey = <String, DuplicateExpenseMatch>{};

    for (final existing in existingExpenses) {
      if (candidate.excludeExpenseId != null &&
          existing.id == candidate.excludeExpenseId) {
        continue;
      }
      if (candidate.excludeInstallmentGroupId != null &&
          existing.installmentGroupId != null &&
          existing.installmentGroupId == candidate.excludeInstallmentGroupId) {
        continue;
      }

      final match = _scoreExpense(candidate, existing);
      if (match == null || match.score < threshold) continue;

      final dedupeKey = existing.installmentGroupId ?? existing.id;
      final previous = bestByKey[dedupeKey];
      if (previous == null || match.score > previous.score) {
        bestByKey[dedupeKey] = match;
      }
    }

    final matches = bestByKey.values.toList()
      ..sort((a, b) => b.score.compareTo(a.score));
    return matches;
  }

  static DuplicateExpenseMatch? _scoreExpense(
    DuplicateExpenseCandidate candidate,
    Expense existing,
  ) {
    // 1. Critério âncora: valor exato (total ou parcela)
    if (!_matchesAmount(candidate, existing)) return null;

    var score = 40;
    final reasons = <String>['Mesmo valor'];

    // 2. Data da compra / pagamento (mesmo dia: +25, ±1 dia: +12)
    final existingDate = existing.purchaseDate ?? existing.date;
    final dayDiff = _calendarDayDifference(
      candidate.purchaseDate,
      existingDate,
    );
    if (dayDiff == 0) {
      score += 25;
      reasons.add('Mesma data');
    } else if (dayDiff == 1) {
      score += 12;
      reasons.add('Data próxima (±1 dia)');
    }

    // 3. Forma de pagamento (+20)
    if (candidate.paymentMethodId != null &&
        candidate.paymentMethodId!.isNotEmpty &&
        existing.paymentMethodId == candidate.paymentMethodId) {
      score += 20;
      reasons.add('Mesma forma de pagamento');
    }

    // 4. Localização GPS (≤ 150m) ou endereço normalizado igual (+20)
    if (candidate.location != null &&
        existing.location != null &&
        _isSameLocation(candidate.location!, existing.location!)) {
      score += 20;
      reasons.add('Mesmo local');
    }

    // 5. Categoria (+10)
    if (existing.categoryKey == candidate.categoryKey) {
      score += 10;
      reasons.add('Mesma categoria');
    }

    // 6. Parcelamento igual (+10)
    if (candidate.isInstallment &&
        existing.isInstallment &&
        candidate.installmentTotal != null &&
        existing.installmentTotal == candidate.installmentTotal) {
      score += 10;
      reasons.add('Mesmo parcelamento (${candidate.installmentTotal}x)');
    }

    // 7. Pagador em grupo (+15)
    if (candidate.isGroup &&
        candidate.paidByUserId != null &&
        candidate.paidByUserId!.isNotEmpty &&
        existing.paidByUserId == candidate.paidByUserId) {
      score += 15;
      reasons.add('Mesmo pagador');
    }

    return DuplicateExpenseMatch(
      existingExpense: existing,
      score: score,
      reasons: List.unmodifiable(reasons),
    );
  }

  static bool _matchesAmount(
    DuplicateExpenseCandidate candidate,
    Expense existing,
  ) {
    if (candidate.isInstallment) {
      if (existing.purchaseTotalInCents != null &&
          existing.purchaseTotalInCents == candidate.totalAmountInCents) {
        return true;
      }
      final perInstallment = candidate.perInstallmentAmountInCents;
      if (existing.isInstallment &&
          perInstallment != null &&
          (existing.totalAmountInCents - perInstallment).abs() <= 1) {
        return true;
      }
      return existing.totalAmountInCents == candidate.totalAmountInCents;
    }

    return existing.totalAmountInCents == candidate.totalAmountInCents ||
        (existing.purchaseTotalInCents != null &&
            existing.purchaseTotalInCents == candidate.totalAmountInCents);
  }

  static int _calendarDayDifference(DateTime a, DateTime b) {
    final dateA = DateTime(a.year, a.month, a.day);
    final dateB = DateTime(b.year, b.month, b.day);
    return dateA.difference(dateB).inDays.abs();
  }

  static bool _isSameLocation(ExpenseLocation a, ExpenseLocation b) {
    if (a.hasCoordinates && b.hasCoordinates) {
      final meters = haversineDistanceMeters(
        a.latitude!,
        a.longitude!,
        b.latitude!,
        b.longitude!,
      );
      if (meters <= maxLocationDistanceMeters) return true;
    }

    final normAddrA = _normalizeText(a.address);
    final normAddrB = _normalizeText(b.address);
    if (normAddrA.length >= 4 && normAddrA == normAddrB) return true;

    final normTitleA = _normalizeText(a.displayTitle);
    final normTitleB = _normalizeText(b.displayTitle);
    return normTitleA.length >= 4 && normTitleA == normTitleB;
  }

  static String _normalizeText(String raw) {
    return raw.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
  }

  /// Distância em metros entre duas coordenadas (fórmula de Haversine).
  static double haversineDistanceMeters(
    double lat1,
    double lon1,
    double lat2,
    double lon2,
  ) {
    const earthRadiusMeters = 6371000.0;
    final dLat = _toRadians(lat2 - lat1);
    final dLon = _toRadians(lon2 - lon1);
    final sinDLat = math.sin(dLat / 2);
    final sinDLon = math.sin(dLon / 2);
    final a =
        sinDLat * sinDLat +
        math.cos(_toRadians(lat1)) *
            math.cos(_toRadians(lat2)) *
            sinDLon *
            sinDLon;
    final c = 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a));
    return earthRadiusMeters * c;
  }

  static double _toRadians(double degrees) => degrees * math.pi / 180.0;
}
