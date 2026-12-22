import 'package:flutter_test/flutter_test.dart';
import 'package:gestao_contas_app/core/utils/split_calculator.dart';
import 'package:gestao_contas_app/features/expenses/domain/expense.dart';
import 'package:gestao_contas_app/features/expenses/presentation/personal_expenses_tab.dart';

Expense _exp({
  required String id,
  required DateTime date,
  required bool isPaid,
}) {
  return Expense(
    id: id,
    ownerId: 'u1',
    title: 'Conta $id',
    category: ExpenseCategory.bills,
    totalAmountInCents: 10000,
    date: date,
    paidByUserId: 'u1',
    splitType: SplitType.equal,
    splits: const {'u1': 10000},
    isPaid: isPaid,
  );
}

void main() {
  group('partitionAndSortExpenseMonths', () {
    test(
      'coloca o mês mais próximo em aberto no topo (ordem crescente) e quitados do mais recente ao mais antigo',
      () {
        final expenses = [
          _exp(id: '1', date: DateTime(2028, 4, 10), isPaid: false),
          _exp(id: '2', date: DateTime(2027, 2, 15), isPaid: false),
          _exp(id: '3', date: DateTime(2027, 1, 15), isPaid: false),
          _exp(id: '4', date: DateTime(2027, 1, 5), isPaid: true),
          _exp(id: '5', date: DateTime(2026, 11, 10), isPaid: true),
          _exp(id: '6', date: DateTime(2026, 12, 10), isPaid: true),
          _exp(id: '7', date: DateTime(2026, 10, 10), isPaid: true),
        ];

        final result = partitionAndSortExpenseMonths(expenses);

        // Em aberto: Janeiro 2027 primeiro, Abril 2028 por último
        expect(result.openMonthKeys, ['2027-01', '2027-02', '2028-04']);
        // Quitados: Dezembro 2026 primeiro (mais recente)
        expect(result.settledMonthKeys, ['2026-12', '2026-11', '2026-10']);
      },
    );
  });
}
