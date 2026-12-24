import 'package:flutter_test/flutter_test.dart';
import 'package:gestao_contas_app/core/utils/duplicate_expense_detector.dart';
import 'package:gestao_contas_app/core/utils/split_calculator.dart';
import 'package:gestao_contas_app/features/expenses/domain/expense.dart';
import 'package:gestao_contas_app/features/expenses/domain/expense_location.dart';

Expense _expense({
  required String id,
  required String title,
  required int cents,
  required DateTime purchaseDate,
  String paymentMethodId = 'pm_nubank',
  ExpenseCategory category = ExpenseCategory.food,
  ExpenseLocation? location,
  String? installmentGroupId,
  int? installmentNumber,
  int? installmentTotal,
  int? purchaseTotalInCents,
  String? groupId,
  String paidByUserId = 'u1',
}) {
  return Expense(
    id: id,
    groupId: groupId,
    ownerId: 'u1',
    title: title,
    category: category,
    totalAmountInCents: cents,
    date: purchaseDate,
    purchaseDate: purchaseDate,
    paidByUserId: paidByUserId,
    paymentMethodId: paymentMethodId,
    splitType: SplitType.equal,
    splits: {paidByUserId: cents},
    location: location,
    installmentGroupId: installmentGroupId,
    installmentNumber: installmentNumber,
    installmentTotal: installmentTotal,
    purchaseTotalInCents: purchaseTotalInCents,
  );
}

void main() {
  const supermercadoLoc = ExpenseLocation(
    name: 'Supermercado Paulino',
    address: 'Av. Seridó, 420 - Caicó',
    latitude: -6.45812,
    longitude: -37.09745,
  );

  // ~40 metros de distância do supermercadoLoc
  const nearbyLoc = ExpenseLocation(
    name: 'Outro Nome',
    address: 'Rua Próxima',
    latitude: -6.45835,
    longitude: -37.09760,
  );

  group('DuplicateExpenseDetector', () {
    test(
      'detecta duplicata mesmo com descrições totalmente diferentes (valor + data + cartão + GPS)',
      () {
        final existing = [
          _expense(
            id: 'e1',
            title: 'Supermercado',
            cents: 18500,
            purchaseDate: DateTime(2026, 12, 23, 14, 0),
            location: supermercadoLoc,
          ),
        ];

        final matches = DuplicateExpenseDetector.findPotentialDuplicates(
          candidate: DuplicateExpenseCandidate(
            totalAmountInCents: 18500,
            purchaseDate: DateTime(2026, 12, 23, 18, 30),
            categoryKey: ExpenseCategory.shopping.name, // categoria diferente
            paymentMethodId: 'pm_nubank',
            location: nearbyLoc,
          ),
          existingExpenses: existing,
        );

        expect(matches.length, 1);
        expect(matches.first.existingExpense.id, 'e1');
        // 40 (valor) + 25 (mesma data) + 20 (cartão) + 20 (local <= 150m) = 105
        expect(matches.first.score, 105);
        expect(
          matches.first.reasons,
          containsAll([
            'Mesmo valor',
            'Mesma data',
            'Mesma forma de pagamento',
            'Mesmo local',
          ]),
        );
      },
    );

    test('detecta duplicata mesmo com erro de ±1 dia na data da compra', () {
      final existing = [
        _expense(
          id: 'e1',
          title: 'Compras da semana',
          cents: 18500,
          purchaseDate: DateTime(2026, 12, 22),
          location: supermercadoLoc,
        ),
      ];

      final matches = DuplicateExpenseDetector.findPotentialDuplicates(
        candidate: DuplicateExpenseCandidate(
          totalAmountInCents: 18500,
          purchaseDate: DateTime(2026, 12, 23),
          categoryKey: ExpenseCategory.other.name,
          paymentMethodId: 'pm_nubank',
          location: supermercadoLoc,
        ),
        existingExpenses: existing,
      );

      expect(matches.length, 1);
      // 40 + 12 (±1 dia) + 20 (cartão) + 20 (local) = 92 >= 80
      expect(matches.first.score, 92);
    });

    test('não dispara alerta quando o valor é diferente', () {
      final existing = [
        _expense(
          id: 'e1',
          title: 'Supermercado',
          cents: 18500,
          purchaseDate: DateTime(2026, 12, 23),
          location: supermercadoLoc,
        ),
      ];

      final matches = DuplicateExpenseDetector.findPotentialDuplicates(
        candidate: DuplicateExpenseCandidate(
          totalAmountInCents: 4200,
          purchaseDate: DateTime(2026, 12, 23),
          categoryKey: ExpenseCategory.food.name,
          paymentMethodId: 'pm_nubank',
          location: supermercadoLoc,
        ),
        existingExpenses: existing,
      );

      expect(matches, isEmpty);
    });

    test('agrupa parcelas da mesma compra em um único alerta de duplicata', () {
      final existing = [
        for (var i = 1; i <= 10; i++)
          _expense(
            id: 'inst_$i',
            title: 'TV Sala',
            cents: 20000,
            purchaseDate: DateTime(2026, 12, 23),
            installmentGroupId: 'grp_tv',
            installmentNumber: i,
            installmentTotal: 10,
            purchaseTotalInCents: 200000,
            location: supermercadoLoc,
          ),
      ];

      final matches = DuplicateExpenseDetector.findPotentialDuplicates(
        candidate: DuplicateExpenseCandidate(
          totalAmountInCents: 200000,
          purchaseDate: DateTime(2026, 12, 23),
          categoryKey: ExpenseCategory.food.name,
          paymentMethodId: 'pm_nubank',
          isInstallment: true,
          installmentTotal: 10,
          location: supermercadoLoc,
        ),
        existingExpenses: existing,
      );

      expect(matches.length, 1);
      expect(matches.first.reasons, contains('Mesmo parcelamento (10x)'));
    });

    test('em grupo, soma bônus de mesmo pagador e detecta lançamento duplicado', () {
      final existing = [
        _expense(
          id: 'g_exp1',
          groupId: 'g1',
          title: 'Pizzaria',
          cents: 13000,
          purchaseDate: DateTime(2026, 12, 23),
          paidByUserId: 'maria',
          paymentMethodId: 'pm_maria',
          location: supermercadoLoc,
        ),
      ];

      final matches = DuplicateExpenseDetector.findPotentialDuplicates(
        candidate: DuplicateExpenseCandidate(
          totalAmountInCents: 13000,
          purchaseDate: DateTime(2026, 12, 23),
          categoryKey: ExpenseCategory.leisure.name,
          paymentMethodId: 'pm_maria',
          location: supermercadoLoc,
          isGroup: true,
          paidByUserId: 'maria',
        ),
        existingExpenses: existing,
      );

      expect(matches.length, 1);
      expect(matches.first.reasons, contains('Mesmo pagador'));
      expect(matches.first.score, greaterThanOrEqualTo(100));
    });
  });
}
