import 'package:flutter_test/flutter_test.dart';
import 'package:gestao_contas_app/core/theme/app_theme.dart';
import 'package:gestao_contas_app/core/utils/split_calculator.dart';
import 'package:gestao_contas_app/features/dashboard/domain/monthly_conference_calculator.dart';
import 'package:gestao_contas_app/features/dashboard/presentation/monthly_conference_screen.dart';
import 'package:gestao_contas_app/features/expenses/domain/expense.dart';
import 'package:gestao_contas_app/features/groups/domain/group.dart';
import 'package:gestao_contas_app/features/payment_methods/domain/payment_method.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  final sampleGroup = Group(
    id: 'g1',
    name: 'As Galeguinhas',
    createdBy: 'u_emanuel',
    inviteCode: 'XPAHFS',
    memberIds: const ['u_emanuel', 'u_carla'],
    members: const {
      'u_emanuel': GroupMember(id: 'u_emanuel', name: 'Emanuel'),
      'u_carla': GroupMember(id: 'u_carla', name: 'Carla'),
    },
  );

  const personalMethods = [
    PaymentMethod(
      id: 'pm_nubank',
      name: 'Nubank Emanuel',
      type: PaymentMethodType.creditCard,
    ),
    PaymentMethod(
      id: 'pm_pix',
      name: 'Pix',
      type: PaymentMethodType.pix,
    ),
  ];

  MonthlyConferenceSummary buildSampleSummary() {
    final personalExpenses = [
      Expense(
        id: 'p_card_open',
        ownerId: 'u_emanuel',
        title: 'Supermercado',
        category: ExpenseCategory.food,
        totalAmountInCents: 30000,
        date: DateTime(2027, 1, 10),
        paidByUserId: 'u_emanuel',
        paymentMethodId: 'pm_nubank',
        paymentMethodName: 'Nubank Emanuel',
        paymentMethodType: PaymentMethodType.creditCard.name,
        splitType: SplitType.equal,
        splits: const {'u_emanuel': 30000},
        isPaid: false,
      ),
      Expense(
        id: 'p_card_paid',
        ownerId: 'u_emanuel',
        title: 'Farmácia',
        category: ExpenseCategory.health,
        totalAmountInCents: 10000,
        date: DateTime(2027, 1, 12),
        paidByUserId: 'u_emanuel',
        paymentMethodId: 'pm_nubank',
        paymentMethodName: 'Nubank Emanuel',
        paymentMethodType: PaymentMethodType.creditCard.name,
        splitType: SplitType.equal,
        splits: const {'u_emanuel': 10000},
        isPaid: true,
      ),
      // Pix pessoal não deve entrar na lista de cartões individuais
      Expense(
        id: 'p_pix',
        ownerId: 'u_emanuel',
        title: 'Padaria Pix',
        category: ExpenseCategory.food,
        totalAmountInCents: 2500,
        date: DateTime(2027, 1, 15),
        paidByUserId: 'u_emanuel',
        paymentMethodId: 'pm_pix',
        paymentMethodName: 'Pix',
        paymentMethodType: PaymentMethodType.pix.name,
        splitType: SplitType.equal,
        splits: const {'u_emanuel': 2500},
      ),
      // Outro mês não deve entrar
      Expense(
        id: 'p_feb',
        ownerId: 'u_emanuel',
        title: 'Conta Fevereiro',
        category: ExpenseCategory.other,
        totalAmountInCents: 9900,
        date: DateTime(2027, 2, 5),
        paidByUserId: 'u_emanuel',
        paymentMethodId: 'pm_nubank',
        paymentMethodName: 'Nubank Emanuel',
        paymentMethodType: PaymentMethodType.creditCard.name,
        splitType: SplitType.equal,
        splits: const {'u_emanuel': 9900},
      ),
    ];

    final groupExpenses = [
      Expense(
        id: 'g_carla_card',
        groupId: 'g1',
        ownerId: 'u_carla',
        title: 'Compras Natal',
        category: ExpenseCategory.shopping,
        totalAmountInCents: 20000,
        date: DateTime(2027, 1, 18),
        paidByUserId: 'u_carla',
        paymentMethodName: 'Inter Carla',
        paymentMethodType: PaymentMethodType.creditCard.name,
        paymentMethodOwnerId: 'u_carla',
        paymentMethodOwnerName: 'Carla',
        splitType: SplitType.equal,
        splits: const {'u_emanuel': 10000, 'u_carla': 10000},
        isPaid: false,
      ),
    ];

    return MonthlyConferenceCalculator.build(
      year: 2027,
      month: 1,
      currentUserId: 'u_emanuel',
      currentUserName: 'Emanuel',
      personalExpenses: personalExpenses,
      personalPaymentMethods: personalMethods,
      groups: [sampleGroup],
      groupExpensesByGroupId: {'g1': groupExpenses},
    );
  }

  group('MonthlyConferenceCalculator', () {
    test('consolida cartões individuais e grupos do mês e lista titulares ordenados', () {
      final summary = buildSampleSummary();

      expect(summary.allItems, hasLength(3));
      expect(summary.availableCardOwners, ['Carla', 'Emanuel']);

      final allView = summary.filter(statusFilter: ConferenceStatusFilter.all);
      expect(allView.totalCents, 50000); // 300 + 100 + 100 (parte do Emanuel)
      expect(allView.paidCents, 10000);
      expect(allView.remainingCents, 40000);
      expect(allView.paidCount, 1);
      expect(allView.totalCount, 3);
    });

    test('filtra por titular do cartão ("Cartões de: Carla") recalculando KPIs', () {
      final summary = buildSampleSummary();
      final carlaView = summary.filter(
        statusFilter: ConferenceStatusFilter.all,
        cardOwnerName: 'Carla',
      );

      expect(carlaView.filteredItems, hasLength(1));
      expect(carlaView.filteredItems.first.expense.id, 'g_carla_card');
      expect(carlaView.totalCents, 10000);
      expect(carlaView.remainingCents, 10000);
      expect(carlaView.personalCardItems, isEmpty);
      expect(carlaView.groupItems, hasLength(1));
    });

    test('combina filtro de status Em aberto e Quitadas corretamente', () {
      final summary = buildSampleSummary();
      final openView = summary.filter(
        statusFilter: ConferenceStatusFilter.open,
      );
      expect(openView.filteredItems.map((i) => i.expense.id).toList(), [
        'p_card_open',
        'g_carla_card',
      ]);

      final paidView = summary.filter(
        statusFilter: ConferenceStatusFilter.paid,
      );
      expect(paidView.filteredItems.map((i) => i.expense.id).toList(), [
        'p_card_paid',
      ]);
    });
  });

  group('MonthlyConferenceBody (Widget)', () {
    testWidgets(
      'filtra por pessoa ("Cartões de: Carla"), alterna quitação e aciona Quitar todas',
      (tester) async {
        final summary = buildSampleSummary();
        final toggled = <(String, bool)>[];
        List<MonthlyConferenceItem>? markedBatch;
        MonthlyConferenceItem? openedDetail;

        await tester.binding.setSurfaceSize(const Size(800, 1400));
        addTearDown(() => tester.binding.setSurfaceSize(null));

        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.light,
            home: Scaffold(
              body: MonthlyConferenceBody(
                summary: summary,
                onPreviousMonth: () {},
                onNextMonth: () {},
                onTogglePaid: (item, isPaid) =>
                    toggled.add((item.expense.id, isPaid)),
                onMarkSectionPaid: (items) => markedBatch = items,
                onOpenDetail: (item) => openedDetail = item,
              ),
            ),
          ),
        );

        expect(find.text('Janeiro de 2027'), findsOneWidget);
        expect(find.text('Supermercado'), findsOneWidget);
        expect(find.text('Compras Natal'), findsOneWidget);

        // Filtrar por "Cartões de: Carla" oculta os cartões do Emanuel
        await tester.tap(find.widgetWithText(ChoiceChip, 'Carla'));
        await tester.pumpAndSettle();
        expect(find.text('Supermercado'), findsNothing);
        expect(find.text('Compras Natal'), findsOneWidget);

        // Clicar na linha de Compras Natal marca como quitada
        await tester.tap(find.text('Compras Natal'));
        await tester.pumpAndSettle();
        expect(toggled, [('g_carla_card', true)]);

        // Clicar no ícone de detalhes abre o detalhe daquela conta
        await tester.tap(find.byTooltip('Ver detalhes').first);
        await tester.pumpAndSettle();
        expect(openedDetail?.expense.id, 'g_carla_card');

        // Clicar em "Quitar todas" envia apenas o item filtrado da Carla
        await tester.tap(find.text('Quitar todas').first);
        await tester.pumpAndSettle();
        expect(markedBatch?.map((i) => i.expense.id).toList(), [
          'g_carla_card',
        ]);
      },
    );
  });
}
