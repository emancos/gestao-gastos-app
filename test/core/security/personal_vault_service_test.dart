import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gestao_contas_app/core/security/group_vault_service.dart';
import 'package:gestao_contas_app/core/security/personal_vault_service.dart';
import 'package:gestao_contas_app/core/security/vault_firestore_codec.dart';
import 'package:gestao_contas_app/features/security/presentation/vault_gate.dart';

void main() {
  group('PersonalVaultCrypto', () {
    test('gera DEK de 256 bits e faz round-trip do código de recuperação', () {
      final dek = PersonalVaultCrypto.generateDek();
      expect(dek.length, 32);

      final formatted = PersonalVaultCrypto.formatRecoveryCode(dek);
      expect(formatted.contains('-'), isTrue);

      final parsed = PersonalVaultCrypto.parseRecoveryCode(formatted);
      expect(parsed, equals(dek));

      // Aceita sem hífens e em minúsculas
      final parsedLower = PersonalVaultCrypto.parseRecoveryCode(
        formatted.replaceAll('-', '').toLowerCase(),
      );
      expect(parsedLower, equals(dek));
    });

    test('cifra e decifra mapa JSON preservando Timestamp e estruturas aninhadas', () async {
      final dek = PersonalVaultCrypto.generateDek();
      final ts = Timestamp.fromDate(DateTime.utc(2027, 1, 15, 10, 30));
      final original = <String, dynamic>{
        'title': 'Supermercado Paulinos',
        'totalAmountInCents': 48250,
        'purchaseDate': ts,
        'location': {
          'name': 'Paulinos',
          'lat': -6.4636,
          'lon': -37.1075,
        },
        'notes': 'Compra do mês',
      };

      final enc1 = await PersonalVaultCrypto.encryptJsonMap(original, dek);
      final enc2 = await PersonalVaultCrypto.encryptJsonMap(original, dek);

      // Nonces devem ser únicos a cada cifragem
      expect(enc1['n'], isNot(equals(enc2['n'])));
      expect(enc1['c'], isNot(equals(enc2['c'])));

      final decrypted = await PersonalVaultCrypto.decryptJsonMap(enc1, dek);
      expect(decrypted['title'], 'Supermercado Paulinos');
      expect(decrypted['totalAmountInCents'], 48250);
      expect(decrypted['purchaseDate'], ts);
      expect((decrypted['location'] as Map)['name'], 'Paulinos');
      expect(decrypted['notes'], 'Compra do mês');
    });

    test('keyCheck valida chave correta e rejeita chave incorreta', () async {
      final dek = PersonalVaultCrypto.generateDek();
      final wrongDek = PersonalVaultCrypto.generateDek();

      final check = await PersonalVaultCrypto.createKeyCheck(dek);
      expect(await PersonalVaultCrypto.verifyKeyCheck(check, dek), isTrue);
      expect(
        await PersonalVaultCrypto.verifyKeyCheck(check, wrongDek),
        isFalse,
      );
    });

    test('embrulha e desembrulha DEK com senha do cofre (PBKDF2 + AES-GCM)', () async {
      final dek = PersonalVaultCrypto.generateDek();
      final wrapped = await PersonalVaultCrypto.wrapDekWithPassword(
        dek: dek,
        password: 'MinhaSenhaForte#2027',
      );

      final unwrapped = await PersonalVaultCrypto.unwrapDekWithPassword(
        wrapped: wrapped,
        password: 'MinhaSenhaForte#2027',
      );
      expect(unwrapped, equals(dek));

      await expectLater(
        () => PersonalVaultCrypto.unwrapDekWithPassword(
          wrapped: wrapped,
          password: 'SenhaErrada123',
        ),
        throwsA(isA<VaultException>()),
      );
    });

    test('cifra e decifra bytes de recibo e mantém retrocompatibilidade com legado', () async {
      final dek = PersonalVaultCrypto.generateDek();
      final plainReceipt = Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 1, 2, 3, 4, 5]);

      expect(PersonalVaultCrypto.isEncryptedBytes(plainReceipt), isFalse);
      // Legado sem cabeçalho CCENC1 volta intacto
      final legacyOut = await PersonalVaultCrypto.decryptBytes(plainReceipt, dek);
      expect(legacyOut, equals(plainReceipt));

      final encrypted = await PersonalVaultCrypto.encryptBytes(plainReceipt, dek);
      expect(PersonalVaultCrypto.isEncryptedBytes(encrypted), isTrue);
      expect(encrypted, isNot(equals(plainReceipt)));

      final decrypted = await PersonalVaultCrypto.decryptBytes(encrypted, dek);
      expect(decrypted, equals(plainReceipt));
    });
  });

  group('VaultFirestoreCodec', () {
    test('pack oculta campos sensíveis e mantém metadados técnicos em claro', () async {
      final dek = PersonalVaultCrypto.generateDek();
      final ts = Timestamp.fromDate(DateTime.utc(2027, 2, 10));
      final rawExpense = <String, dynamic>{
        'ownerId': 'u1',
        'date': ts,
        'isPaid': false,
        'title': 'Aluguel Secreto',
        'totalAmountInCents': 180000,
        'notes': 'Pix proprietário',
      };

      final packed = await VaultFirestoreCodec.pack(
        uid: 'u1',
        fullData: rawExpense,
        keepPlainKeys: VaultFirestoreCodec.expensePlainKeys,
        explicitDek: dek,
      );

      expect(packed['encVersion'], 1);
      expect(packed['enc'], isA<Map>());
      expect(packed['ownerId'], 'u1');
      expect(packed['date'], ts);
      expect(packed['isPaid'], isFalse);
      // Campos sensíveis NÃO podem existir em claro no documento gravado
      expect(packed.containsKey('title'), isFalse);
      expect(packed.containsKey('totalAmountInCents'), isFalse);
      expect(packed.containsKey('notes'), isFalse);

      // Simula toggleExpensePaid atualizando isPaid fora de enc
      packed['isPaid'] = true;

      final unpacked = await VaultFirestoreCodec.unpack(
        uid: 'u1',
        rawData: packed,
        explicitDek: dek,
      );
      expect(unpacked['title'], 'Aluguel Secreto');
      expect(unpacked['totalAmountInCents'], 180000);
      expect(unpacked['notes'], 'Pix proprietário');
      expect(unpacked['isPaid'], isTrue);
    });

    test('unpack preserva documentos legados sem encVersion intactos', () async {
      final dek = PersonalVaultCrypto.generateDek();
      final legacy = {'title': 'Conta antiga', 'totalAmountInCents': 5000};
      final out = await VaultFirestoreCodec.unpack(
        uid: 'u1',
        rawData: legacy,
        explicitDek: dek,
      );
      expect(out, equals(legacy));
    });

    test('packSalary e unpackSalary cifram e recuperam salário mensal', () async {
      final dek = PersonalVaultCrypto.generateDek();
      final update = await VaultFirestoreCodec.packSalary(
        uid: 'u1',
        salaryInCents: 650000,
        explicitDek: dek,
      );
      expect(update['encryptedSalary'], isA<Map>());

      final recovered = await VaultFirestoreCodec.unpackSalary(
        uid: 'u1',
        userData: {'encryptedSalary': update['encryptedSalary']},
        explicitDek: dek,
      );
      expect(recovered, 650000);
    });
  });

  group('GroupVaultService', () {
    test('formata e faz parse do convite criptografado (CODIGO.CHAVE) preservando case da chave', () {
      final key = PersonalVaultCrypto.generateDek();
      final invite = GroupVaultService.formatEncryptedInvite(
        inviteCode: 'a7k9p2',
        groupKey: key,
      );

      expect(invite.startsWith('A7K9P2.'), isTrue);
      final parsed = GroupVaultService.parseInviteInput('  $invite  ');
      expect(parsed.inviteCode, 'A7K9P2');
      expect(parsed.groupKey, equals(key));
    });

    test('aceita convite legado sem chave (retrocompatibilidade)', () {
      final parsed = GroupVaultService.parseInviteInput('a7k9p2');
      expect(parsed.inviteCode, 'A7K9P2');
      expect(parsed.groupKey, isNull);
    });
  });

  group('decideVaultGateMode', () {
    test('retorna unlocked quando há DEK local válida', () {
      expect(
        decideVaultGateMode(
          serverReadFailed: false,
          hasVaultMetadata: true,
          hasAnyEncryptedData: true,
          hasValidLocalDek: true,
        ),
        VaultGateMode.unlocked,
      );
    });

    test('força needsUnlock quando já existem dados cifrados mesmo sem vault metadata', () {
      expect(
        decideVaultGateMode(
          serverReadFailed: false,
          hasVaultMetadata: false,
          hasAnyEncryptedData: true,
          hasValidLocalDek: false,
        ),
        VaultGateMode.needsUnlock,
      );
    });

    test('NUNCA entra em needsSetup quando falha a leitura do servidor', () {
      expect(
        decideVaultGateMode(
          serverReadFailed: true,
          hasVaultMetadata: false,
          hasAnyEncryptedData: false,
          hasValidLocalDek: false,
        ),
        VaultGateMode.error,
      );
    });

    test('só entra em needsSetup quando servidor confirmou zero dados cifrados e sem cofre', () {
      expect(
        decideVaultGateMode(
          serverReadFailed: false,
          hasVaultMetadata: false,
          hasAnyEncryptedData: false,
          hasValidLocalDek: false,
        ),
        VaultGateMode.needsSetup,
      );
    });
  });
}
