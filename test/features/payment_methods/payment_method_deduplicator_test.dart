import 'package:flutter_test/flutter_test.dart';
import 'package:gestao_contas_app/features/payment_methods/domain/payment_method.dart';
import 'package:gestao_contas_app/features/payment_methods/domain/payment_method_deduplicator.dart';

void main() {
  group('PaymentMethodDeduplicator', () {
    test('sharedGroupMethodId gera ID determinístico por dono e forma pessoal', () {
      final id1 = PaymentMethodDeduplicator.sharedGroupMethodId(
        ownerMemberId: 'uid_1',
        personalMethodId: 'card_abc',
      );
      final id2 = PaymentMethodDeduplicator.sharedGroupMethodId(
        ownerMemberId: 'uid_1',
        personalMethodId: 'card_abc',
      );
      expect(id1, 'shared_uid_1_card_abc');
      expect(id1, id2);
    });

    test('findDuplicate detecta duplicatas ignorando acentos, caixa e espaços extras', () {
      const existing = [
        PaymentMethod(
          id: 'm1',
          name: 'Nubank Crédito',
          type: PaymentMethodType.creditCard,
          groupId: 'g1',
          ownerMemberId: 'uid_1',
        ),
      ];

      final dup = PaymentMethodDeduplicator.findDuplicate(
        candidate: const PaymentMethod(
          id: '',
          name: '  nubank   credito ',
          type: PaymentMethodType.creditCard,
          groupId: 'g1',
          ownerMemberId: 'uid_1',
        ),
        existing: existing,
      );
      expect(dup?.id, 'm1');

      // Mesmo nome, mas de outro membro -> NÃO é duplicata
      final otherOwner = PaymentMethodDeduplicator.findDuplicate(
        candidate: const PaymentMethod(
          id: '',
          name: 'Nubank Crédito',
          type: PaymentMethodType.creditCard,
          groupId: 'g1',
          ownerMemberId: 'uid_2',
        ),
        existing: existing,
      );
      expect(otherOwner, isNull);

      // Editando o próprio cartão (ignoreMethodId) -> NÃO é duplicata
      final editingSelf = PaymentMethodDeduplicator.findDuplicate(
        candidate: const PaymentMethod(
          id: 'm1',
          name: 'Nubank Crédito',
          type: PaymentMethodType.creditCard,
          groupId: 'g1',
          ownerMemberId: 'uid_1',
        ),
        existing: existing,
        ignoreMethodId: 'm1',
      );
      expect(editingSelf, isNull);
    });

    test('findLinkedGroupMethod vincula cartão legado manual sem duplicar', () {
      const personalCard = PaymentMethod(
        id: 'pers_99',
        name: 'Inter Black',
        type: PaymentMethodType.creditCard,
        limitInCents: 1500000,
        closingDay: 20,
        dueDay: 27,
      );

      const legacyGroupCard = PaymentMethod(
        id: 'legacy_uuid_123',
        name: 'inter black',
        type: PaymentMethodType.creditCard,
        groupId: 'g1',
        ownerMemberId: 'uid_1',
      );

      final linked = PaymentMethodDeduplicator.findLinkedGroupMethod(
        personalMethod: personalCard,
        ownerMemberId: 'uid_1',
        groupMethods: const [legacyGroupCard],
      );

      expect(linked?.id, 'legacy_uuid_123');

      // Garante que toMap em forma de grupo NUNCA inclui limitInCents
      final groupCopy = PaymentMethod(
        id: linked!.id,
        name: personalCard.name,
        type: personalCard.type,
        limitInCents: personalCard.limitInCents,
        closingDay: personalCard.closingDay,
        dueDay: personalCard.dueDay,
        groupId: 'g1',
        ownerMemberId: 'uid_1',
        ownerMemberName: 'Emanuel',
        sourceMethodId: personalCard.id,
      );
      final map = groupCopy.toMap(isNew: false);
      expect(map['limitInCents'], isNull);
      expect(map['sourceMethodId'], 'pers_99');
    });
  });
}
