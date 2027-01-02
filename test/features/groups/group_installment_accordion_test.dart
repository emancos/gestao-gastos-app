import 'package:flutter_test/flutter_test.dart';
import 'package:gestao_contas_app/core/theme/app_theme.dart';
import 'package:gestao_contas_app/core/utils/split_calculator.dart';
import 'package:gestao_contas_app/features/expenses/domain/expense.dart';
import 'package:gestao_contas_app/features/groups/domain/group.dart';
import 'package:gestao_contas_app/features/groups/domain/group_expense_grouping.dart';
import 'package:gestao_contas_app/features/groups/presentation/widgets/group_installment_accordion_tile.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  final sampleGroup = Group(
    id: 'grp_1',
    name: 'Casa',
    createdBy: 'u1',
    inviteCode: 'ABC123',
    memberIds: const ['u1', 'u2'],
    members: const {
      'u1': GroupMember(id: 'u1', name: 'Emanuel'),
      'u2': GroupMember(id: 'u2', name: 'Raquel Costa'),
    },
  );

  List<Expense> buildSampleInstallments({bool allPaid = false}) {
    return [
      Expense(
        id: 'e3',
        groupId: 'grp_1',
        ownerId: 'u1',
        title: 'Smart TV 55"',
        category: ExpenseCategory.shopping,
        totalAmountInCents: 40000,
        date: DateTime(2027, 2, 10),
        paidByUserId: 'u1',
        paymentMethodName: 'Nubank Emanuel',
        installmentGroupId: 'inst_tv',
        installmentNumber: 3,
        installmentTotal: 3,
        purchaseTotalInCents: 120000,
        splitType: SplitType.exact,
        splits: const {'u1': 25000, 'u2': 15000},
        isPaid: allPaid,
      ),
      Expense(
        id: 'e1',
        groupId: 'grp_1',
        ownerId: 'u1',
        title: 'Smart TV 55"',
        category: ExpenseCategory.shopping,
        totalAmountInCents: 40000,
        date: DateTime(2026, 12, 10),
        paidByUserId: 'u1',
        paymentMethodName: 'Nubank Emanuel',
        installmentGroupId: 'inst_tv',
        installmentNumber: 1,
        installmentTotal: 3,
        purchaseTotalInCents: 120000,
        splitType: SplitType.exact,
        splits: const {'u1': 25000, 'u2': 15000},
        isPaid: true,
      ),
      Expense(
        id: 'e2',
        groupId: 'grp_1',
        ownerId: 'u1',
        title: 'Smart TV 55"',
        category: ExpenseCategory.shopping,
        totalAmountInCents: 40000,
        date: DateTime(2027, 1, 10),
        paidByUserId: 'u1',
        paymentMethodName: 'Nubank Emanuel',
        installmentGroupId: 'inst_tv',
        installmentNumber: 2,
        installmentTotal: 3,
        purchaseTotalInCents: 120000,
        splitType: SplitType.exact,
        splits: const {'u1': 25000, 'u2': 15000},
        isPaid: allPaid,
      ),
    ];
  }

  group('GroupExpenseGrouper', () {
    test('agrupa parcelas pelo installmentGroupId ordenadas e mantém avulsas separadas', () {
      final single = Expense(
        id: 'e_single',
        groupId: 'grp_1',
        ownerId: 'u2',
        title: 'Supermercado',
        category: ExpenseCategory.food,
        totalAmountInCents: 15000,
        date: DateTime(2027, 1, 15),
        paidByUserId: 'u2',
        splitType: SplitType.equal,
        splits: const {'u1': 7500, 'u2': 7500},
      );

      final items = GroupExpenseGrouper.group([
        ...buildSampleInstallments(),
        single,
      ]);

      expect(items, hasLength(2));
      expect(items.first, isA<InstallmentGroupExpenseItem>());
      expect(items.last, isA<SingleGroupExpenseItem>());

      final instItem = items.first as InstallmentGroupExpenseItem;
      expect(
        instItem.installments.map((e) => e.installmentNumber).toList(),
        [1, 2, 3],
      );
      expect(instItem.paidInstallmentsCount, 1);
      expect(instItem.openInstallmentsCount, 2);
      expect(instItem.isAllPaid, isFalse);
      expect(instItem.totalPurchaseCents, 120000);
      // Próxima parcela em aberto é a 2/3
      expect(instItem.representativeExpense.id, 'e2');
    });

    test('quando todas as parcelas estão pagas, isAllPaid é true e representativa é a 1ª', () {
      final items = GroupExpenseGrouper.group(
        buildSampleInstallments(allPaid: true),
      );
      final instItem = items.single as InstallmentGroupExpenseItem;
      expect(instItem.isAllPaid, isTrue);
      expect(instItem.paidInstallmentsCount, 3);
      expect(instItem.representativeExpense.id, 'e1');
    });
  });

  group('GroupInstallmentAccordionTile (Widget)', () {
    testWidgets(
      'inicia recolhido, ícone de olho abre detalhes sem expandir e toque no card exibe parcelas',
      (tester) async {
        final item =
            GroupExpenseGrouper.group(buildSampleInstallments()).single
                as InstallmentGroupExpenseItem;

        var purchaseDetailsOpened = 0;
        Expense? openedInstallment;
        Expense? editedInstallment;

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light,
            home: Scaffold(
              body: GroupInstallmentAccordionTile(
                item: item,
                group: sampleGroup,
                isStriped: false,
                onOpenPurchaseDetails: () => purchaseDetailsOpened++,
                onOpenInstallmentDetails: (e) => openedInstallment = e,
                onEditInstallment: (e) => editedInstallment = e,
                onDeleteInstallment: (_) {},
              ),
            ),
          ),
        );

        // Cabeçalho visível com título e badge
        expect(find.text('Smart TV 55"'), findsOneWidget);
        expect(find.text('3x · 1/3 pagas'), findsOneWidget);

        // Inicialmente recolhido (AnimatedCrossFade em showFirst)
        final crossFadeBefore = tester.widget<AnimatedCrossFade>(
          find.byType(AnimatedCrossFade),
        );
        expect(crossFadeBefore.crossFadeState, CrossFadeState.showFirst);

        // Tocar no ícone de detalhes da compra dispara callback sem expandir
        await tester.tap(find.byTooltip('Detalhes da compra'));
        await tester.pumpAndSettle();
        expect(purchaseDetailsOpened, 1);
        expect(
          tester
              .widget<AnimatedCrossFade>(find.byType(AnimatedCrossFade))
              .crossFadeState,
          CrossFadeState.showFirst,
        );

        // Tocar no cabeçalho do card expande e mostra as 3 parcelas
        await tester.tap(find.text('Smart TV 55"'));
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<AnimatedCrossFade>(find.byType(AnimatedCrossFade))
              .crossFadeState,
          CrossFadeState.showSecond,
        );
        expect(find.text('1/3'), findsOneWidget);
        expect(find.text('2/3'), findsOneWidget);
        expect(find.text('3/3'), findsOneWidget);

        // Tocar na parcela 2/3 abre os detalhes daquela parcela
        await tester.tap(find.text('2/3'));
        await tester.pumpAndSettle();
        expect(openedInstallment?.id, 'e2');

        // Tocar no primeiro botão de editar parcela dispara onEditInstallment
        await tester.tap(find.byTooltip('Editar parcela').first);
        await tester.pumpAndSettle();
        expect(editedInstallment?.id, 'e1');
      },
    );
  });
}
