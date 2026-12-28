import 'package:flutter_test/flutter_test.dart';
import 'package:gestao_contas_app/core/utils/currency_utils.dart';
import 'package:gestao_contas_app/core/utils/split_calculator.dart';

void main() {
  group('CurrencyUtils', () {
    test('parseToCents converte corretamente diferentes formatos', () {
      expect(CurrencyUtils.parseToCents('100'), 10000);
      expect(CurrencyUtils.parseToCents('100,5'), 10050);
      expect(CurrencyUtils.parseToCents('100,50'), 10050);
      expect(CurrencyUtils.parseToCents('1.234,56'), 123456);
      expect(CurrencyUtils.parseToCents('R\$ 0,05'), 5);
      expect(CurrencyUtils.parseToCents('12.90'), 1290);
      expect(CurrencyUtils.parseToCents('abc'), isNull);
    });

    test('formatCentsForInput formata sem símbolo', () {
      expect(CurrencyUtils.formatCentsForInput(1250), '12,50');
      expect(CurrencyUtils.formatCentsForInput(5), '0,05');
    });
  });

  group('SplitCalculator - Divisão Igualitária', () {
    test('divide valor exato entre 2 pessoas', () {
      final result = SplitCalculator.calculateEqualSplit(
        totalAmountInCents: 10000,
        participantIds: ['u1', 'u2'],
      );

      expect(result, {'u1': 5000, 'u2': 5000});
    });

    test('distribui resto de dízima (R\$10,00 / 3) sem perder centavos', () {
      final result = SplitCalculator.calculateEqualSplit(
        totalAmountInCents: 1000,
        participantIds: ['u1', 'u2', 'u3'],
      );

      expect(result, {'u1': 334, 'u2': 333, 'u3': 333});
      expect(result.values.reduce((a, b) => a + b), 1000);
    });

    test('distribui resto de 2 centavos (R\$10,01 / 3)', () {
      final result = SplitCalculator.calculateEqualSplit(
        totalAmountInCents: 1001,
        participantIds: ['u1', 'u2', 'u3'],
      );

      expect(result, {'u1': 334, 'u2': 334, 'u3': 333});
      expect(result.values.reduce((a, b) => a + b), 1001);
    });
  });

  group('SplitCalculator - Divisão Personalizada', () {
    test('valida divisão com valores diferentes corretos', () {
      final result = SplitCalculator.validateExactSplit(
        totalAmountInCents: 10000,
        exactSplitsInCents: {'u1': 6500, 'u2': 3500},
      );

      expect(result, {'u1': 6500, 'u2': 3500});
    });

    test('lança exceção quando soma não bate com o total', () {
      expect(
        () => SplitCalculator.validateExactSplit(
          totalAmountInCents: 10000,
          exactSplitsInCents: {'u1': 6000, 'u2': 3000},
        ),
        throwsA(isA<SplitValidationException>()),
      );
    });

    test('lança exceção quando há valor negativo', () {
      expect(
        () => SplitCalculator.validateExactSplit(
          totalAmountInCents: 10000,
          exactSplitsInCents: {'u1': 11000, 'u2': -1000},
        ),
        throwsA(isA<SplitValidationException>()),
      );
    });
  });

  group('SplitCalculator - Rebalanceamento Automático', () {
    test('com 2 membros, editar A ajusta B automaticamente e vice-versa', () {
      final afterEditA = SplitCalculator.rebalanceExactSplits(
        targetTotalCents: 10000,
        memberIds: ['u1', 'u2'],
        currentSplits: {'u1': 6500, 'u2': 5000},
        editedMemberId: 'u1',
        lockedMemberIds: const {},
      );
      expect(afterEditA, {'u1': 6500, 'u2': 3500});

      final afterEditB = SplitCalculator.rebalanceExactSplits(
        targetTotalCents: 10000,
        memberIds: ['u1', 'u2'],
        currentSplits: {'u1': 6500, 'u2': 4000},
        editedMemberId: 'u2',
        lockedMemberIds: const {'u1'},
      );
      expect(afterEditB, {'u1': 6000, 'u2': 4000});
    });

    test(
      'com 3 membros, editar A redistribui restante igualmente entre B e C e editar B ajusta C',
      () {
        final afterEditA = SplitCalculator.rebalanceExactSplits(
          targetTotalCents: 10000,
          memberIds: ['u1', 'u2', 'u3'],
          currentSplits: {'u1': 4000, 'u2': 3333, 'u3': 3333},
          editedMemberId: 'u1',
          lockedMemberIds: const {},
        );
        expect(afterEditA, {'u1': 4000, 'u2': 3000, 'u3': 3000});

        final afterEditB = SplitCalculator.rebalanceExactSplits(
          targetTotalCents: 10000,
          memberIds: ['u1', 'u2', 'u3'],
          currentSplits: {'u1': 4000, 'u2': 2500, 'u3': 3000},
          editedMemberId: 'u2',
          lockedMemberIds: const {'u1'},
        );
        expect(afterEditB, {'u1': 4000, 'u2': 2500, 'u3': 3500});
      },
    );

    test('quando valor editado excede o alvo, zera os demais membros livres', () {
      final result = SplitCalculator.rebalanceExactSplits(
        targetTotalCents: 10000,
        memberIds: ['u1', 'u2', 'u3'],
        currentSplits: {'u1': 12000, 'u2': 3000, 'u3': 3000},
        editedMemberId: 'u1',
        lockedMemberIds: const {},
      );
      expect(result, {'u1': 12000, 'u2': 0, 'u3': 0});
    });
  });
}