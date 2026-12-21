import 'package:flutter_test/flutter_test.dart';
import 'package:gestao_contas_app/core/utils/installment_calculator.dart';
import 'package:gestao_contas_app/core/utils/split_calculator.dart';

void main() {
  group('InstallmentCalculator', () {
    test('ajusta fim do mês corretamente (31/01 -> 28/02 e ano bissexto)', () {
      expect(
        InstallmentCalculator.addMonthsClamped(DateTime(2026, 1, 31), 1),
        DateTime(2026, 2, 28),
      );
      expect(
        InstallmentCalculator.addMonthsClamped(DateTime(2028, 1, 31), 1),
        DateTime(2028, 2, 29),
      );
      expect(
        InstallmentCalculator.addMonthsClamped(DateTime(2026, 12, 15), 2),
        DateTime(2027, 2, 15),
      );
    });

    test('parcela compra em grupo com divisão igual sem perder centavos', () {
      final totalSplits = SplitCalculator.calculateEqualSplit(
        totalAmountInCents: 10000, // R$ 100,00
        participantIds: ['u1', 'u2', 'u3'],
      );

      final plan = InstallmentCalculator.generatePlan(
        totalAmountInCents: 10000,
        installmentCount: 3,
        firstDate: DateTime(2026, 12, 18),
        totalSplits: totalSplits,
      );

      expect(plan.length, 3);
      expect(plan.map((p) => p.amountInCents).toList(), [3334, 3333, 3333]);

      final grandTotal = plan.fold<int>(0, (sum, p) => sum + p.amountInCents);
      expect(grandTotal, 10000);

      for (final memberId in ['u1', 'u2', 'u3']) {
        final memberSum = plan.fold<int>(
          0,
          (sum, p) => sum + (p.splits[memberId] ?? 0),
        );
        expect(memberSum, totalSplits[memberId]);
      }
    });

    test(
      'parcela compra em grupo com valores diferentes preservando cada membro',
      () {
        final totalSplits = SplitCalculator.validateExactSplit(
          totalAmountInCents: 10000,
          exactSplitsInCents: {'maria': 6500, 'joao': 3500},
        );

        final plan = InstallmentCalculator.generatePlan(
          totalAmountInCents: 10000,
          installmentCount: 3,
          firstDate: DateTime(2026, 12, 18),
          totalSplits: totalSplits,
        );

        expect(plan.map((p) => p.amountInCents).toList(), [3334, 3333, 3333]);

        final mariaTotal = plan.fold<int>(
          0,
          (sum, p) => sum + (p.splits['maria'] ?? 0),
        );
        final joaoTotal = plan.fold<int>(
          0,
          (sum, p) => sum + (p.splits['joao'] ?? 0),
        );

        expect(mariaTotal, 6500);
        expect(joaoTotal, 3500);
      },
    );

    test(
      'parcelamento retroativo gera apenas parcelas restantes (4/10 a 10/10)',
      () {
        final totalCents = InstallmentCalculator.totalFromInstallmentAmount(
          installmentAmountInCents: 15000, // R$ 150,00
          installmentCount: 10,
        );
        expect(totalCents, 150000);

        final plan = InstallmentCalculator.generatePlan(
          totalAmountInCents: totalCents,
          installmentCount: 10,
          paidInstallmentsCount: 3,
          firstDate: DateTime(2026, 12, 20),
          totalSplits: const {'u1': 150000},
        );

        expect(plan.length, 7);
        expect(plan.first.installmentNumber, 4);
        expect(plan.first.installmentTotal, 10);
        expect(plan.first.dueDate, DateTime(2026, 12, 20));
        expect(plan.last.installmentNumber, 10);
        expect(plan.last.dueDate, DateTime(2027, 6, 20));

        final remainingSum = plan.fold<int>(0, (s, p) => s + p.amountInCents);
        expect(remainingSum, 105000); // 7 * R$ 150,00
      },
    );

    test('AmountExpressionEvaluator avalia somas e multiplicações com vírgula', () {
      expect(AmountExpressionEvaluator.evaluateToCents('89,90 + 60,10'), 15000);
      expect(AmountExpressionEvaluator.evaluateToCents('150,00 x 10'), 150000);
      expect(AmountExpressionEvaluator.evaluateToCents('100 + 25 * 2'), 15000);
      expect(AmountExpressionEvaluator.evaluateToCents('300 / 2'), 15000);
      expect(AmountExpressionEvaluator.evaluateToCents('10 / 0'), isNull);
      expect(AmountExpressionEvaluator.evaluateToCents('abc'), isNull);
    });
  });
}
