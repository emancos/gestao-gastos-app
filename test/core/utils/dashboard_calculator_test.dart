import 'package:flutter_test/flutter_test.dart';
import 'package:gestao_contas_app/core/utils/dashboard_calculator.dart';
import 'package:gestao_contas_app/core/utils/split_calculator.dart';
import 'package:gestao_contas_app/features/expenses/domain/expense.dart';
import 'package:gestao_contas_app/features/finance/domain/fixed_expense.dart';
import 'package:gestao_contas_app/features/groups/domain/group.dart';
import 'package:gestao_contas_app/features/groups/domain/settlement.dart';
import 'package:gestao_contas_app/features/payment_methods/domain/payment_method.dart';

void main() {
  const me = 'user_me';
  const maria = 'user_maria';

  final casa = Group(
    id: 'grp_casa',
    name: 'Casa',
    createdBy: me,
    inviteCode: 'CASA01',
    memberIds: const [me, maria],
    members: const {
      me: GroupMember(id: me, name: 'Você'),
      maria: GroupMember(id: maria, name: 'Maria'),
    },
  );

  final myCard = const PaymentMethod(
    id: 'pm_nubank',
    name: 'Nubank',
    type: PaymentMethodType.creditCard,
    limitInCents: 300000,
    dueDay: 12,
  );

  group('DashboardCalculator', () {
    test(
      'consolida mês com fixos, parcelas, salário, meus cartões, cartões de membros e quitações',
      () {
        final personalExpenses = [
          // Despesa pessoal no meu cartão em Dez/2026
          Expense(
            id: 'p1',
            ownerId: me,
            title: 'Supermercado',
            category: ExpenseCategory.food,
            totalAmountInCents: 20000, // R$ 200,00
            date: DateTime(2026, 12, 10),
            paidByUserId: me,
            paymentMethodId: myCard.id,
            paymentMethodName: myCard.name,
            paymentMethodType: PaymentMethodType.creditCard.name,
            splitType: SplitType.equal,
            splits: const {me: 20000},
          ),
          // Parcela 1/2 pessoal em Dez/2026
          Expense(
            id: 'p2_1',
            ownerId: me,
            title: 'Tênis',
            category: ExpenseCategory.shopping,
            totalAmountInCents: 15000, // R$ 150,00
            date: DateTime(2026, 12, 15),
            paidByUserId: me,
            paymentMethodId: myCard.id,
            paymentMethodName: myCard.name,
            paymentMethodType: PaymentMethodType.creditCard.name,
            installmentGroupId: 'inst_tenis',
            installmentNumber: 1,
            installmentTotal: 2,
            purchaseTotalInCents: 30000,
            splitType: SplitType.equal,
            splits: const {me: 15000},
          ),
          // Parcela 2/2 pessoal em Jan/2027 (só entra na projeção de Jan/2027)
          Expense(
            id: 'p2_2',
            ownerId: me,
            title: 'Tênis',
            category: ExpenseCategory.shopping,
            totalAmountInCents: 15000, // R$ 150,00
            date: DateTime(2027, 1, 15),
            paidByUserId: me,
            paymentMethodId: myCard.id,
            paymentMethodName: myCard.name,
            paymentMethodType: PaymentMethodType.creditCard.name,
            installmentGroupId: 'inst_tenis',
            installmentNumber: 2,
            installmentTotal: 2,
            purchaseTotalInCents: 30000,
            splitType: SplitType.equal,
            splits: const {me: 15000},
          ),
        ];

        final fixedExpenses = [
          const FixedExpense(
            id: 'f1',
            title: 'Aluguel',
            amountInCents: 100000, // R$ 1.000,00
            dueDay: 5,
            category: ExpenseCategory.housing,
            isActive: true,
          ),
          const FixedExpense(
            id: 'f2',
            title: 'Streaming Pausado',
            amountInCents: 5000,
            dueDay: 10,
            category: ExpenseCategory.leisure,
            isActive: false, // não deve entrar
          ),
        ];

        final groupExpenses = [
          // Compra parcelada 1/2 no cartão da MARIA (R$ 400,00 -> 200 cada)
          Expense(
            id: 'g1_1',
            groupId: casa.id,
            ownerId: maria,
            title: 'Geladeira',
            category: ExpenseCategory.housing,
            totalAmountInCents: 40000, // R$ 400,00
            date: DateTime(2026, 12, 12),
            paidByUserId: maria,
            paymentMethodId: 'pm_inter_maria',
            paymentMethodName: 'Inter Maria',
            paymentMethodType: PaymentMethodType.creditCard.name,
            paymentMethodOwnerId: maria,
            paymentMethodOwnerName: 'Maria',
            installmentGroupId: 'inst_geladeira',
            installmentNumber: 1,
            installmentTotal: 2,
            purchaseTotalInCents: 80000,
            splitType: SplitType.equal,
            splits: const {me: 20000, maria: 20000},
          ),
          // Compra parcelada 2/2 no cartão da MARIA em Jan/2027
          Expense(
            id: 'g1_2',
            groupId: casa.id,
            ownerId: maria,
            title: 'Geladeira',
            category: ExpenseCategory.housing,
            totalAmountInCents: 40000,
            date: DateTime(2027, 1, 12),
            paidByUserId: maria,
            paymentMethodId: 'pm_inter_maria',
            paymentMethodName: 'Inter Maria',
            paymentMethodType: PaymentMethodType.creditCard.name,
            paymentMethodOwnerId: maria,
            paymentMethodOwnerName: 'Maria',
            installmentGroupId: 'inst_geladeira',
            installmentNumber: 2,
            installmentTotal: 2,
            purchaseTotalInCents: 80000,
            splitType: SplitType.equal,
            splits: const {me: 20000, maria: 20000},
          ),
          // Compra do grupo paga no MEU cartão Nubank em Dez/2026 (R$ 100,00 -> 50 cada)
          Expense(
            id: 'g2',
            groupId: casa.id,
            ownerId: me,
            title: 'Pizza',
            category: ExpenseCategory.food,
            totalAmountInCents: 10000,
            date: DateTime(2026, 12, 18),
            paidByUserId: me,
            paymentMethodId: 'grp_pm_nubank',
            paymentMethodName: 'Nubank',
            paymentMethodType: PaymentMethodType.creditCard.name,
            paymentMethodOwnerId: me,
            paymentMethodOwnerName: 'Você',
            splitType: SplitType.equal,
            splits: const {me: 5000, maria: 5000},
          ),
        ];

        // Quitação de R$ 100,00 paga por mim à Maria
        final settlements = [
          Settlement(
            id: 's1',
            groupId: casa.id,
            fromMemberId: me,
            toMemberId: maria,
            amountInCents: 10000,
            date: DateTime(2026, 12, 18),
            createdBy: me,
          ),
        ];

        final summary = DashboardCalculator.calculate(
          currentUserId: me,
          year: 2026,
          month: 12,
          monthlySalaryInCents: 400000, // R$ 4.000,00
          personalExpenses: personalExpenses,
          fixedExpenses: fixedExpenses,
          personalPaymentMethods: [myCard],
          groups: [
            GroupDashboardInput(
              group: casa,
              expenses: groupExpenses,
              settlements: settlements,
            ),
          ],
          forecastMonthsCount: 3,
        );

        // Totais de Dez/2026:
        // Pessoal = 200 + 150 = R$ 350,00 (35000)
        // Fixos ativos = R$ 1.000,00 (100000)
        // Grupo volume bruto = 400 + 100 = R$ 500,00 (50000)
        // Minha parte no grupo = 200 + 50 = R$ 250,00 (25000)
        // Total devido no mês = 350 + 1000 + 250 = R$ 1.600,00 (160000)
        expect(summary.personalTotalInCents, 35000);
        expect(summary.fixedTotalInCents, 100000);
        expect(summary.groupTotalVolumeInCents, 50000);
        expect(summary.myGroupShareInCents, 25000);
        expect(summary.totalMonthlyDueInCents, 160000);

        // Parcelas devidas em Dez/2026: 150 (Tênis 1/2) + 200 (Geladeira 1/2) = 350 (35000)
        expect(summary.installmentsDueInMonthCents, 35000);
        expect(summary.installmentItemsInMonth.length, 2);

        // Salário: 1600 / 4000 = 40%, sobra R$ 2.400,00
        expect(summary.salaryCommittedRatio, closeTo(0.40, 0.0001));
        expect(summary.salaryRemainingInCents, 240000);

        // Meu cartão Nubank (consolidou pessoal + grupo pelo nome):
        // Fatura total = 200 + 150 + 100 = R$ 450,00 (45000)
        // Minha parte = 200 + 150 + 50 = R$ 400,00 (40000)
        // Parte de outros = R$ 50,00 (5000)
        expect(summary.myCards.length, 1);
        expect(summary.myCards.first.totalChargedInCents, 45000);
        expect(summary.myCards.first.myShareInCents, 40000);
        expect(summary.myCards.first.othersShareInCents, 5000);
        expect(summary.myCards.first.limitInCents, 300000);

        // Cartão de membro do grupo (Inter Maria): devo R$ 200,00 em Dez/2026
        expect(summary.memberCards.length, 1);
        expect(summary.memberCards.first.cardName, 'Inter Maria');
        expect(summary.memberCards.first.ownerName, 'Maria');
        expect(summary.memberCards.first.myShareInCents, 20000);
        expect(summary.memberCardsTotalOwedInCents, 20000);

        // Saldo consolidado no grupo (todas as despesas - quitação de 100):
        // Eu paguei 100, consumi 200+200+50 = 450 -> saldo = -350 + 100 (quitação) = -250
        expect(summary.totalToPayInGroupsInCents, 25000);
        expect(summary.totalToReceiveInGroupsInCents, 0);

        // Projeção de 3 meses:
        // Dez/2026: 160000
        // Jan/2027: 15000 (Tênis 2/2) + 20000 (Geladeira 2/2) + 100000 (Aluguel) = 135000
        // Fev/2027: 100000 (Aluguel)
        expect(summary.monthlyForecast.length, 3);
        expect(summary.monthlyForecast[0].totalInCents, 160000);
        expect(summary.monthlyForecast[1].totalInCents, 135000);
        expect(summary.monthlyForecast[1].installmentsInCents, 35000);
        expect(summary.monthlyForecast[2].totalInCents, 100000);
        expect(summary.monthlyForecast[2].installmentsInCents, 0);
      },
    );

    test('agrupa categorias personalizadas separadamente de Outros', () {
      final personalExpenses = [
        Expense(
          id: 'c1',
          ownerId: me,
          title: 'Ração',
          category: ExpenseCategory.other,
          customCategoryId: 'custom_pets',
          customCategoryName: 'Pets',
          customCategoryIconKey: 'pets',
          customCategoryColorKey: 'teal',
          totalAmountInCents: 15000,
          date: DateTime(2026, 12, 10),
          paidByUserId: me,
          splitType: SplitType.equal,
          splits: const {me: 15000},
        ),
        Expense(
          id: 'c2',
          ownerId: me,
          title: 'Imprevisto',
          category: ExpenseCategory.other,
          totalAmountInCents: 5000,
          date: DateTime(2026, 12, 12),
          paidByUserId: me,
          splitType: SplitType.equal,
          splits: const {me: 5000},
        ),
      ];

      final summary = DashboardCalculator.calculate(
        currentUserId: me,
        year: 2026,
        month: 12,
        monthlySalaryInCents: 200000,
        personalExpenses: personalExpenses,
        fixedExpenses: const [],
        personalPaymentMethods: const [],
        groups: const [],
      );

      expect(summary.categoryTotals.length, 2);
      expect(summary.categoryTotals[0].isCustom, isTrue);
      expect(summary.categoryTotals[0].customCategoryId, 'custom_pets');
      expect(summary.categoryTotals[0].label, 'Pets');
      expect(summary.categoryTotals[0].amountInCents, 15000);
      expect(summary.categoryTotals[1].isCustom, isFalse);
      expect(summary.categoryTotals[1].category, ExpenseCategory.other);
      expect(summary.categoryTotals[1].amountInCents, 5000);
    });
  });
}