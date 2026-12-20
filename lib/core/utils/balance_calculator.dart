class DebtTransfer {
  const DebtTransfer({
    required this.fromMemberId,
    required this.toMemberId,
    required this.amountInCents,
  });

  final String fromMemberId;
  final String toMemberId;
  final int amountInCents;
}

class ExpenseBalanceEntry {
  const ExpenseBalanceEntry({
    required this.paidByUserId,
    required this.totalAmountInCents,
    required this.splits,
  });

  final String paidByUserId;
  final int totalAmountInCents;
  final Map<String, int> splits;
}

/// Quitação já realizada: [fromMemberId] pagou [amountInCents] a [toMemberId].
class SettlementBalanceEntry {
  const SettlementBalanceEntry({
    required this.fromMemberId,
    required this.toMemberId,
    required this.amountInCents,
  });

  final String fromMemberId;
  final String toMemberId;
  final int amountInCents;
}

class BalanceCalculator {
  BalanceCalculator._();

  /// Calcula o saldo líquido de cada participante em centavos:
  /// - Valor positivo (> 0): o membro tem a RECEBER.
  /// - Valor negativo (< 0): o membro DEVE ao grupo.
  /// As [settlements] (quitações) são abatidas do saldo dos envolvidos.
  static Map<String, int> calculateNetBalances({
    required List<String> memberIds,
    required List<ExpenseBalanceEntry> entries,
    List<SettlementBalanceEntry> settlements = const [],
  }) {
    final balances = <String, int>{for (final id in memberIds) id: 0};

    for (final entry in entries) {
      balances[entry.paidByUserId] =
          (balances[entry.paidByUserId] ?? 0) + entry.totalAmountInCents;

      for (final split in entry.splits.entries) {
        balances[split.key] = (balances[split.key] ?? 0) - split.value;
      }
    }

    // Quitações: quem pagou (from) reduz o que deve; quem recebeu (to) reduz o que tem a receber.
    for (final settlement in settlements) {
      balances[settlement.fromMemberId] =
          (balances[settlement.fromMemberId] ?? 0) + settlement.amountInCents;
      balances[settlement.toMemberId] =
          (balances[settlement.toMemberId] ?? 0) - settlement.amountInCents;
    }

    return balances;
  }

  /// Algoritmo guloso de simplificação de dívidas:
  /// Reduz ao mínimo a quantidade de transferências necessárias para zerar todos os saldos.
  static List<DebtTransfer> simplifyDebts(Map<String, int> netBalances) {
    final creditors = <_BalanceNode>[];
    final debtors = <_BalanceNode>[];

    for (final entry in netBalances.entries) {
      if (entry.value > 0) {
        creditors.add(_BalanceNode(entry.key, entry.value));
      } else if (entry.value < 0) {
        debtors.add(_BalanceNode(entry.key, -entry.value));
      }
    }

    creditors.sort((a, b) => b.amount.compareTo(a.amount));
    debtors.sort((a, b) => b.amount.compareTo(a.amount));

    final transfers = <DebtTransfer>[];
    var i = 0;
    var j = 0;

    while (i < debtors.length && j < creditors.length) {
      final debtor = debtors[i];
      final creditor = creditors[j];
      final settled = debtor.amount < creditor.amount
          ? debtor.amount
          : creditor.amount;

      if (settled > 0) {
        transfers.add(
          DebtTransfer(
            fromMemberId: debtor.memberId,
            toMemberId: creditor.memberId,
            amountInCents: settled,
          ),
        );
      }

      debtor.amount -= settled;
      creditor.amount -= settled;

      if (debtor.amount == 0) i++;
      if (creditor.amount == 0) j++;
    }

    return transfers;
  }
}

class _BalanceNode {
  _BalanceNode(this.memberId, this.amount);

  final String memberId;
  int amount;
}
