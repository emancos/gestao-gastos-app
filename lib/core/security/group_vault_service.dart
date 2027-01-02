import 'dart:convert';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';

import 'personal_vault_service.dart';
import 'vault_firestore_codec.dart';

/// Resultado do parse de um código de convite de grupo.
///
/// Formatos aceitos:
/// - Novo (criptografado): `A7K9P2.<43 chars base64url>`
/// - Legado (sem chave): `A7K9P2`
class ParsedGroupInvite {
  const ParsedGroupInvite({required this.inviteCode, this.groupKey});

  final String inviteCode;
  final Uint8List? groupKey;
}

/// Gerencia chaves E2EE de grupos (`groupKey` de 256 bits):
/// - A `groupKey` NUNCA é salva em claro no documento `groups/<groupId>`.
/// - Cada membro guarda sua cópia cifrada com a própria DEK pessoal em
///   `users/<uid>/group_keys/<groupId>`.
/// - No convite compartilhado entre participantes, o código inclui a chave
///   (`CODIGO.CHAVE_BASE64URL`), que é armazenada automaticamente no cofre
///   do novo membro ao entrar no grupo.
class GroupVaultService {
  GroupVaultService({FirebaseFirestore? firestore})
    : _firestore = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _firestore;
  static const int _batchLimit = 400;

  /// Formata código de convite + chave do grupo (`CODIGO.CHAVE_BASE64URL`).
  static String formatEncryptedInvite({
    required String inviteCode,
    required Uint8List groupKey,
  }) {
    final encodedKey = base64Url.encode(groupKey).replaceAll('=', '');
    return '${inviteCode.trim().toUpperCase()}.$encodedKey';
  }

  /// Faz parse do texto colado pelo usuário ao entrar em um grupo.
  /// Aceita `CODIGO.CHAVE` ou apenas `CODIGO` (grupos legados).
  static ParsedGroupInvite parseInviteInput(String raw) {
    final trimmed = raw.trim();
    final dotIndex = trimmed.indexOf('.');
    if (dotIndex == -1) {
      return ParsedGroupInvite(inviteCode: trimmed.toUpperCase());
    }

    final code = trimmed.substring(0, dotIndex).trim().toUpperCase();
    final keyPart = trimmed.substring(dotIndex + 1).trim();
    if (keyPart.isEmpty) {
      return ParsedGroupInvite(inviteCode: code);
    }

    try {
      final normalized = base64Url.normalize(keyPart);
      final bytes = base64Url.decode(normalized);
      if (bytes.length != 32) {
        return ParsedGroupInvite(inviteCode: code);
      }
      return ParsedGroupInvite(
        inviteCode: code,
        groupKey: Uint8List.fromList(bytes),
      );
    } catch (_) {
      return ParsedGroupInvite(inviteCode: code);
    }
  }

  /// Salva a `groupKey` cifrada dentro do Cofre Pessoal do usuário
  /// (`users/<uid>/group_keys/<groupId>`) e a ativa em memória imediatamente.
  Future<void> saveGroupKeyForUser({
    required String uid,
    required String groupId,
    required Uint8List groupKey,
  }) async {
    PersonalVaultSession.instance.setGroupKey(groupId, groupKey);

    final personalDek = PersonalVaultSession.instance.dekFor(uid);
    if (personalDek == null) return;

    final enc = await PersonalVaultCrypto.encryptJsonMap({
      'groupKey': base64Encode(groupKey),
    }, personalDek);

    await _firestore
        .collection('users')
        .doc(uid)
        .collection('group_keys')
        .doc(groupId)
        .set({
          'encVersion': 1,
          'enc': enc,
          'updatedAt': FieldValue.serverTimestamp(),
        });
  }

  /// Remove a cópia local e remota da chave do grupo ao sair do grupo.
  Future<void> removeGroupKeyForUser({
    required String uid,
    required String groupId,
  }) async {
    PersonalVaultSession.instance.removeGroupKey(groupId);
    try {
      await _firestore
          .collection('users')
          .doc(uid)
          .collection('group_keys')
          .doc(groupId)
          .delete();
    } catch (_) {
      // Ignora se a chave não existia no Firestore.
    }
  }

  /// Valida um convite completo (`CODIGO.CHAVE`) para um grupo criptografado
  /// ao qual o usuário já pertence, salvando a chave no cofre pessoal.
  Future<void> unlockGroupWithInvite({
    required String uid,
    required String groupId,
    required String expectedInviteCode,
    required Map<String, dynamic>? keyCheck,
    required String rawInviteInput,
  }) async {
    final parsed = parseInviteInput(rawInviteInput);
    if (parsed.inviteCode != expectedInviteCode.trim().toUpperCase()) {
      throw const VaultException(
        'O código informado não pertence a este grupo.',
      );
    }
    final groupKey = parsed.groupKey;
    if (groupKey == null) {
      throw const VaultException(
        'Cole o convite completo (com a chave após o ponto) copiado pelo criador do grupo.',
      );
    }
    if (keyCheck != null) {
      final valid = await PersonalVaultCrypto.verifyKeyCheck(
        keyCheck,
        groupKey,
      );
      if (!valid) {
        throw const VaultException(
          'A chave de criptografia do convite é inválida.',
        );
      }
    }
    await saveGroupKeyForUser(uid: uid, groupId: groupId, groupKey: groupKey);
  }

  /// Carrega todas as chaves de grupo do usuário a partir do Cofre Pessoal
  /// (`users/<uid>/group_keys`) para a sessão em memória.
  Future<int> loadAllUserGroupKeys({required String uid}) async {
    final personalDek = PersonalVaultSession.instance.dekFor(uid);
    if (personalDek == null) return 0;

    final snap = await _firestore
        .collection('users')
        .doc(uid)
        .collection('group_keys')
        .get();

    var loaded = 0;
    for (final doc in snap.docs) {
      final data = doc.data();
      final enc = data['enc'];
      if (enc is! Map) continue;
      try {
        final plain = await PersonalVaultCrypto.decryptJsonMap(
          enc.cast<String, dynamic>(),
          personalDek,
        );
        final keyB64 = plain['groupKey'] as String?;
        if (keyB64 == null || keyB64.isEmpty) continue;
        final bytes = base64Decode(keyB64);
        if (bytes.length == 32) {
          PersonalVaultSession.instance.setGroupKey(
            doc.id,
            Uint8List.fromList(bytes),
          );
          loaded++;
        }
      } catch (_) {
        // Ignora entrada corrompida sem impedir carregamento dos demais grupos.
      }
    }
    return loaded;
  }

  /// Ativa criptografia E2EE em um grupo legado já existente e migra todas as
  /// despesas e formas de pagamento em texto claro do grupo.
  /// Retorna a `groupKey` gerada (para o usuário poder compartilhar o novo convite).
  Future<({Uint8List groupKey, int migratedDocs})> migrateExistingGroup({
    required String uid,
    required String groupId,
  }) async {
    final groupRef = _firestore.collection('groups').doc(groupId);
    final existingKey = PersonalVaultSession.instance.groupKeyFor(groupId);
    final groupKey = existingKey ?? PersonalVaultCrypto.generateDek();
    final keyCheck = await PersonalVaultCrypto.createKeyCheck(groupKey);

    // 1. Salva a chave no cofre pessoal do usuário e ativa em memória
    await saveGroupKeyForUser(uid: uid, groupId: groupId, groupKey: groupKey);

    // 2. Marca o grupo como criptografado (gravando apenas keyCheck, nunca a chave!)
    await groupRef.set({
      'encEnabled': true,
      'keyCheck': keyCheck,
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));

    // 3. Migra despesas e formas de pagamento ainda sem encVersion == 1
    final expensesSnap = await groupRef.collection('expenses').get();
    final methodsSnap = await groupRef.collection('payment_methods').get();

    final legacyExpenses = expensesSnap.docs
        .where((d) => (d.data()['encVersion'] as num?)?.toInt() != 1)
        .toList();
    final legacyMethods = methodsSnap.docs
        .where((d) => (d.data()['encVersion'] as num?)?.toInt() != 1)
        .toList();

    Future<void> migrateDocs(
      List<QueryDocumentSnapshot<Map<String, dynamic>>> docs,
      Set<String> keepPlainKeys,
    ) async {
      for (var i = 0; i < docs.length; i += _batchLimit) {
        final chunk = docs.sublist(
          i,
          i + _batchLimit > docs.length ? docs.length : i + _batchLimit,
        );
        final batch = _firestore.batch();
        for (final doc in chunk) {
          final packed = await VaultFirestoreCodec.pack(
            uid: uid,
            fullData: doc.data(),
            keepPlainKeys: keepPlainKeys,
            explicitDek: groupKey,
          );
          batch.set(doc.reference, packed);
        }
        await batch.commit();
      }
    }

    await migrateDocs(legacyExpenses, VaultFirestoreCodec.groupExpensePlainKeys);
    await migrateDocs(legacyMethods, VaultFirestoreCodec.paymentMethodPlainKeys);

    return (
      groupKey: groupKey,
      migratedDocs: legacyExpenses.length + legacyMethods.length,
    );
  }
}
