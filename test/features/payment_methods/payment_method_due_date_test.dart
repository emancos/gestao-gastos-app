import 'package:flutter_test/flutter_test.dart';
import 'package:gestao_contas_app/features/payment_methods/domain/payment_method.dart';

void main() {
  group('PaymentMethod.nextDueDateForPurchase', () {
    test('retorna null para formas que não são cartão ou sem dueDay', () {
      const pix = PaymentMethod(
        id: 'pm_pix',
        name: 'Pix',
        type: PaymentMethodType.pix,
        dueDay: 10,
      );
      const cardNoDue = PaymentMethod(
        id: 'pm_card',
        name: 'Nubank',
        type: PaymentMethodType.creditCard,
      );

      expect(pix.nextDueDateForPurchase(DateTime(2026, 12, 21)), isNull);
      expect(cardNoDue.nextDueDateForPurchase(DateTime(2026, 12, 21)), isNull);
    });

    test('sem closingDay: usa mês atual se ainda não venceu, ou próximo mês se já passou', () {
      const card = PaymentMethod(
        id: 'pm_1',
        name: 'Nubank',
        type: PaymentMethodType.creditCard,
        dueDay: 12,
      );

      expect(
        card.nextDueDateForPurchase(DateTime(2026, 12, 5)),
        DateTime(2026, 12, 12),
      );
      expect(
        card.nextDueDateForPurchase(DateTime(2026, 12, 21)),
        DateTime(2027, 1, 12),
      );
    });

    test('com closingDay < dueDay: respeita fechamento da fatura no mesmo mês', () {
      const card = PaymentMethod(
        id: 'pm_2',
        name: 'Inter',
        type: PaymentMethodType.creditCard,
        closingDay: 5,
        dueDay: 12,
      );

      // Comprou antes do fechamento -> vence dia 12 do mesmo mês
      expect(
        card.nextDueDateForPurchase(DateTime(2026, 12, 4)),
        DateTime(2026, 12, 12),
      );
      // Comprou no dia/após fechamento -> cai na fatura do mês seguinte
      expect(
        card.nextDueDateForPurchase(DateTime(2026, 12, 5)),
        DateTime(2027, 1, 12),
      );
    });

    test('com dueDay < closingDay: fatura fecha em um mês e vence no seguinte', () {
      const card = PaymentMethod(
        id: 'pm_3',
        name: 'Itaú',
        type: PaymentMethodType.creditCard,
        closingDay: 25,
        dueDay: 5,
      );

      // Comprou em 20/12 (antes do fechamento 25/12) -> vence em 05/01/2027
      expect(
        card.nextDueDateForPurchase(DateTime(2026, 12, 20)),
        DateTime(2027, 1, 5),
      );
      // Comprou em 26/12 (após fechamento 25/12) -> fecha 25/01, vence 05/02/2027
      expect(
        card.nextDueDateForPurchase(DateTime(2026, 12, 26)),
        DateTime(2027, 2, 5),
      );
    });

    test('ajusta dia de vencimento em meses curtos (dia 31 em fevereiro)', () {
      const card = PaymentMethod(
        id: 'pm_4',
        name: 'XP',
        type: PaymentMethodType.creditCard,
        dueDay: 31,
      );

      expect(
        card.nextDueDateForPurchase(DateTime(2026, 2, 10)),
        DateTime(2026, 2, 28),
      );
    });
  });
}
