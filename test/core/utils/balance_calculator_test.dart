import 'package:flutter_test/flutter_test.dart';
import 'package:gestao_contas_app/core/utils/balance_calculator.dart';

void main() {
  group('BalanceCalculator', () {
    test(
      'calcula saldos e simplifica cadeia de dívidas (A -> B -> C vira A -> C)',
      () {
        // B pagou R$ 20,00 dividido igualmente entre A e B (A deve 10 a B)
        // C pagou R$ 20,00 dividido igualmente entre B e C (B deve 10 a C)
        final balances = BalanceCalculator.calculateNetBalances(
          memberIds: ['A', 'B', 'C'],
          entries: const [
            ExpenseBalanceEntry(
              paidByUserId: 'B',
              totalAmountInCents: 2000,
              splits: {'A': 1000, 'B': 1000},
            ),
            ExpenseBalanceEntry(
              paidByUserId: 'C',
              totalAmountInCents: 2000,
              splits: {'B': 1000, 'C': 1000},
            ),
          ],
        );

        expect(balances, {'A': -1000, 'B': 0, 'C': 1000});

        final transfers = BalanceCalculator.simplifyDebts(balances);
        expect(transfers.length, 1);
        expect(transfers.first.fromMemberId, 'A');
        expect(transfers.first.toMemberId, 'C');
        expect(transfers.first.amountInCents, 1000);
      },
    );
  });
}
