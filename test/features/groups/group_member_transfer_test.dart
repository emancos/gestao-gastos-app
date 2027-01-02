import 'package:flutter_test/flutter_test.dart';
import 'package:gestao_contas_app/core/security/group_vault_service.dart';
import 'package:gestao_contas_app/core/security/personal_vault_service.dart';
import 'package:gestao_contas_app/features/groups/domain/group.dart';
import 'package:gestao_contas_app/features/groups/domain/group_member_transfer.dart';

void main() {
  group('GroupMemberTransferHelper - sugestão de convidado', () {
    const guests = [
      GroupMember(id: 'guest_raquel', name: 'Raquel', isGuest: true),
      GroupMember(id: 'guest_ceica', name: 'Ceiça', isGuest: true),
      GroupMember(id: 'guest_pai', name: 'Pai', isGuest: true),
    ];

    test('sugere "Raquel" quando o novo membro se chama "Raquel Costa"', () {
      final match = GroupMemberTransferHelper.findSuggestedGuestMatch(
        userName: 'Raquel Costa',
        guests: guests,
      );
      expect(match?.id, 'guest_raquel');
    });

    test('encontra correspondência ignorando acentos e caixa', () {
      final match = GroupMemberTransferHelper.findSuggestedGuestMatch(
        userName: 'ceica silva',
        guests: guests,
      );
      expect(match?.id, 'guest_ceica');
    });

    test('retorna null quando nenhum convidado tem nome compatível', () {
      final match = GroupMemberTransferHelper.findSuggestedGuestMatch(
        userName: 'Lucas Andrade',
        guests: guests,
      );
      expect(match, isNull);
    });
  });

  group('GroupMemberTransferHelper - transferência de dados', () {
    test(
      'remapExpenseMap transfere paidByUserId, splits (somando colisões), cartão e deletionRequest',
      () {
        final raw = <String, dynamic>{
          'title': 'Supermercado',
          'totalAmountInCents': 10000,
          'paidByUserId': 'guest_raquel',
          'paymentMethodOwnerId': 'guest_raquel',
          'paymentMethodOwnerName': 'Raquel',
          'splits': <String, dynamic>{
            'guest_raquel': 4000,
            'uid_raquel': 1000, // caso raro: ambos já estavam na mesma conta
            'uid_emanuel': 5000,
          },
          'deletionRequest': <String, dynamic>{
            'requestedByUserId': 'guest_raquel',
            'requestedByName': 'Raquel',
            'approvedByUserIds': ['guest_raquel', 'uid_raquel'],
          },
        };

        final res = GroupMemberTransferHelper.remapExpenseMap(
          data: raw,
          fromGuestId: 'guest_raquel',
          toMemberId: 'uid_raquel',
          toMemberName: 'Raquel Costa',
        );

        expect(res.changed, isTrue);
        expect(res.updated['paidByUserId'], 'uid_raquel');
        expect(res.updated['paymentMethodOwnerId'], 'uid_raquel');
        expect(res.updated['paymentMethodOwnerName'], 'Raquel Costa');
        expect(res.updated['splits'], {'uid_raquel': 5000, 'uid_emanuel': 5000});

        final del = res.updated['deletionRequest'] as Map<String, dynamic>;
        expect(del['requestedByUserId'], 'uid_raquel');
        expect(del['requestedByName'], 'Raquel Costa');
        expect(del['approvedByUserIds'], ['uid_raquel']);
      },
    );

    test('remapExpenseMap retorna changed=false quando convidado não participa', () {
      final raw = <String, dynamic>{
        'paidByUserId': 'uid_emanuel',
        'splits': <String, dynamic>{'uid_emanuel': 5000, 'guest_pai': 5000},
      };

      final res = GroupMemberTransferHelper.remapExpenseMap(
        data: raw,
        fromGuestId: 'guest_raquel',
        toMemberId: 'uid_raquel',
        toMemberName: 'Raquel Costa',
      );

      expect(res.changed, isFalse);
    });

    test('remapSettlementMap transfere fromUserId e toUserId', () {
      final fromGuest = GroupMemberTransferHelper.remapSettlementMap(
        data: {'fromUserId': 'guest_raquel', 'toUserId': 'uid_emanuel', 'amountInCents': 2500},
        fromGuestId: 'guest_raquel',
        toMemberId: 'uid_raquel',
      );
      expect(fromGuest.changed, isTrue);
      expect(fromGuest.updated['fromUserId'], 'uid_raquel');
      expect(fromGuest.updated['toUserId'], 'uid_emanuel');

      final toGuest = GroupMemberTransferHelper.remapSettlementMap(
        data: {'fromUserId': 'uid_emanuel', 'toUserId': 'guest_raquel', 'amountInCents': 2500},
        fromGuestId: 'guest_raquel',
        toMemberId: 'uid_raquel',
      );
      expect(toGuest.changed, isTrue);
      expect(toGuest.updated['toUserId'], 'uid_raquel');
    });

    test('remapPaymentMethodMap transfere dono e nome do cartão do convidado', () {
      final res = GroupMemberTransferHelper.remapPaymentMethodMap(
        data: {
          'name': 'Nubank Raquel',
          'ownerMemberId': 'guest_raquel',
          'ownerMemberName': 'Raquel',
        },
        fromGuestId: 'guest_raquel',
        toMemberId: 'uid_raquel',
        toMemberName: 'Raquel Costa',
      );

      expect(res.changed, isTrue);
      expect(res.updated['ownerMemberId'], 'uid_raquel');
      expect(res.updated['ownerMemberName'], 'Raquel Costa');
    });
  });

  group('GroupVaultService - validação de convite criptografado', () {
    test('parseInviteInput extrai chave válida e valida contra keyCheck', () async {
      final key = PersonalVaultCrypto.generateDek();
      final keyCheck = await PersonalVaultCrypto.createKeyCheck(key);
      final invite = GroupVaultService.formatEncryptedInvite(
        inviteCode: 'XPAHFS',
        groupKey: key,
      );

      final parsed = GroupVaultService.parseInviteInput(invite);
      expect(parsed.inviteCode, 'XPAHFS');
      expect(parsed.groupKey, isNotNull);
      expect(
        await PersonalVaultCrypto.verifyKeyCheck(keyCheck, parsed.groupKey!),
        isTrue,
      );

      // Convite curto sem a parte `.CHAVE` retorna groupKey == null
      final plainParsed = GroupVaultService.parseInviteInput('XPAHFS');
      expect(plainParsed.inviteCode, 'XPAHFS');
      expect(plainParsed.groupKey, isNull);
    });
  });
}
