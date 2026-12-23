import 'package:flutter_test/flutter_test.dart';
import 'package:gestao_contas_app/features/payment_methods/domain/payment_method.dart';

void main() {
  group('PaymentMethod.nextDueDateForPurchase', () {
    test('retorna null para formas que não são cartão ou sem dueDay/closingDay', () {
      const pix = PaymentMethod(
        id: 'pm_pix',
        name: 'Pix',
        type: PaymentMethodType.pix,
        closingDay: 10,
        dueDay: 15,
      );
      const cardNoDue = PaymentMethod(
        id: 'pm_card_nodue',
        name: 'Nubank',
        type: PaymentMethodType.creditCard,
        closingDay: 21,
      );
      const cardNoClosing = PaymentMethod(
        id: 'pm_card_noclosing',
        name: 'Inter',
        type: PaymentMethodType.creditCard,
        dueDay: 10,
      );

      expect(pix.nextDueDateForPurchase(DateTime(2026, 12, 21)), isNull);
      expect(cardNoDue.nextDueDateForPurchase(DateTime(2026, 12, 21)), isNull);
      expect(
        cardNoClosing.nextDueDateForPurchase(DateTime(2026, 12, 21)),
        isNull,
      );
    });

    test('com closingDay < dueDay: respeita horário de corte às 18h no dia do fechamento', () {
      const card = PaymentMethod(
        id: 'pm_2',
        name: 'Inter',
        type: PaymentMethodType.creditCard,
        closingDay: 5,
        dueDay: 12,
      );

      // No dia do fechamento às 17:59 -> ainda cai na fatura do mesmo mês
      expect(
        card.nextDueDateForPurchase(DateTime(2026, 12, 5, 17, 59)),
        DateTime(2026, 12, 12),
      );
      // No dia do fechamento às 18:00 -> cai na fatura do mês seguinte
      expect(
        card.nextDueDateForPurchase(DateTime(2026, 12, 5, 18, 0)),
        DateTime(2027, 1, 12),
      );
    });

    test('com dueDay < closingDay: compra dia 21 após 18h pula Janeiro e cai em Fevereiro', () {
      const card = PaymentMethod(
        id: 'pm_3',
        name: 'Nubank',
        type: PaymentMethodType.creditCard,
        closingDay: 21,
        dueDay: 1,
      );

      // Dia 21/12 às 15:00 (antes das 18h) -> vence em Janeiro/2027
      expect(
        card.nextDueDateForPurchase(DateTime(2026, 12, 21, 15, 0)),
        DateTime(2027, 1, 1),
      );
      // Dia 21/12 às 18:01 (após 18h) -> pula Janeiro e cai em Fevereiro/2027
      expect(
        card.nextDueDateForPurchase(DateTime(2026, 12, 21, 18, 1)),
        DateTime(2027, 2, 1),
      );
    });

    test('ajusta fechamento entre meses de 30 e 31 dias (21->20 e 29->28)', () {
      const card21 = PaymentMethod(
        id: 'pm_21',
        name: 'Cartão 21',
        type: PaymentMethodType.creditCard,
        closingDay: 21,
        dueDay: 1,
      );
      const card29 = PaymentMethod(
        id: 'pm_29',
        name: 'Cartão 29',
        type: PaymentMethodType.creditCard,
        closingDay: 29,
        dueDay: 5,
      );

      // Mês de 31 dias (Dezembro) vs mês de 30 dias (Novembro)
      expect(card21.effectiveClosingDayForMonth(2026, 12), 21);
      expect(card21.effectiveClosingDayForMonth(2026, 11), 20);
      expect(card21.effectiveClosingDayForMonth(2026, 2), 18);

      expect(card29.effectiveClosingDayForMonth(2026, 12), 29);
      expect(card29.effectiveClosingDayForMonth(2026, 11), 28);
      expect(card29.effectiveClosingDayForMonth(2026, 2), 26);

      // Em Novembro (30 dias), compra dia 20 às 19h já passou do fechamento efetivo (20) -> Janeiro
      expect(
        card21.nextDueDateForPurchase(DateTime(2026, 11, 20, 19, 0)),
        DateTime(2027, 1, 1),
      );
      // Em Novembro (30 dias), compra dia 20 às 14h ainda antes das 18h -> Dezembro
      expect(
        card21.nextDueDateForPurchase(DateTime(2026, 11, 20, 14, 0)),
        DateTime(2026, 12, 1),
      );
    });

    test('ajusta dia de vencimento em meses curtos (dia 31 em fevereiro)', () {
      const card = PaymentMethod(
        id: 'pm_4',
        name: 'XP',
        type: PaymentMethodType.creditCard,
        closingDay: 20,
        dueDay: 31,
      );

      expect(
        card.nextDueDateForPurchase(DateTime(2026, 2, 10, 12, 0)),
        DateTime(2026, 2, 28),
      );
    });
  });
}
