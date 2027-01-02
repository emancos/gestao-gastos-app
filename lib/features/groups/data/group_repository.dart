import 'dart:async';
import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:uuid/uuid.dart';

import '../../../core/security/group_vault_service.dart';
import '../../../core/security/personal_vault_service.dart';
import '../../../core/security/vault_firestore_codec.dart';
import '../domain/group.dart';
import '../domain/group_member_transfer.dart';

class GroupActionException implements Exception {
  const GroupActionException(this.message);
  final String message;

  @override
  String toString() => message;
}

class GroupRepository {
  GroupRepository({FirebaseFirestore? firestore})
    : _firestore = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _firestore;
  final Uuid _uuid = const Uuid();
  final Random _random = Random();

  CollectionReference<Map<String, dynamic>> get _groups =>
      _firestore.collection('groups');

  Stream<List<Group>> watchUserGroups(String userId) {
    return _groups.where('memberIds', arrayContains: userId).snapshots().map((
      snapshot,
    ) {
      final groups = snapshot.docs.map(Group.fromFirestore).toList();
      groups.sort(
        (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
      );
      return groups;
    });
  }

  Stream<Group?> watchGroup(String groupId) {
    return _groups.doc(groupId).snapshots().map((doc) {
      if (!doc.exists) return null;
      return Group.fromFirestore(doc);
    });
  }

  String _generateInviteCode() {
    const chars = 'ABCDEFGHJKLMNPQRSTUVWXYZ23456789';
    return List.generate(6, (_) => chars[_random.nextInt(chars.length)]).join();
  }

  /// Cria um grupo instantaneamente (Offline-First).
  String createGroup({
    required String creatorId,
    required String creatorName,
    required String creatorEmail,
    required String name,
    String? description,
    List<String> initialGuestNames = const [],
  }) {
    final groupId = _uuid.v4();
    final inviteCode = _generateInviteCode();

    final membersMap = <String, dynamic>{
      creatorId: GroupMember(
        id: creatorId,
        name: creatorName,
        email: creatorEmail,
      ).toMap(),
    };

    for (final rawName in initialGuestNames) {
      final cleanName = rawName.trim();
      if (cleanName.isEmpty) continue;
      final guestId = 'guest_${_uuid.v4().substring(0, 8)}';
      membersMap[guestId] = GroupMember(
        id: guestId,
        name: cleanName,
        isGuest: true,
      ).toMap();
    }

    final groupKey = PersonalVaultCrypto.generateDek();
    PersonalVaultSession.instance.setGroupKey(groupId, groupKey);

    unawaited(() async {
      final keyCheck = await PersonalVaultCrypto.createKeyCheck(groupKey);
      await _groups.doc(groupId).set({
        'name': name.trim(),
        'description': description?.trim().isNotEmpty == true
            ? description!.trim()
            : null,
        'createdBy': creatorId,
        'inviteCode': inviteCode,
        'encEnabled': true,
        'keyCheck': keyCheck,
        'memberIds': [creatorId],
        'members': membersMap,
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
      await GroupVaultService(firestore: _firestore).saveGroupKeyForUser(
        uid: creatorId,
        groupId: groupId,
        groupKey: groupKey,
      );
    }());

    return groupId;
  }

  /// Adiciona um participante local/convidado ao grupo (funciona offline).
  void addGuestMember({required String groupId, required String name}) {
    final cleanName = name.trim();
    if (cleanName.isEmpty) return;

    final guestId = 'guest_${_uuid.v4().substring(0, 8)}';
    final member = GroupMember(id: guestId, name: cleanName, isGuest: true);

    unawaited(
      _groups.doc(groupId).update({
        'members.$guestId': member.toMap(),
        'updatedAt': FieldValue.serverTimestamp(),
      }),
    );
  }

  /// Entra em um grupo existente usando o código de convite (requer conexão).
  /// Aceita tanto o formato criptografado (`CODIGO.CHAVE`) quanto o legado (`CODIGO`).
  Future<String> joinGroupByCode({
    required String inviteCode,
    required String userId,
    required String userName,
    required String userEmail,
  }) async {
    final parsed = GroupVaultService.parseInviteInput(inviteCode);
    final normalizedCode = parsed.inviteCode;
    if (normalizedCode.length < 4) {
      throw const GroupActionException('Informe um código de convite válido.');
    }

    final query = await _groups
        .where('inviteCode', isEqualTo: normalizedCode)
        .limit(1)
        .get();

    if (query.docs.isEmpty) {
      throw const GroupActionException(
        'Nenhum grupo encontrado com este código. Verifique se está online e confira o código.',
      );
    }

    final doc = query.docs.first;
    final data = doc.data();
    final rawKeyCheck = data['keyCheck'];
    final keyCheck = rawKeyCheck is Map
        ? Map<String, dynamic>.from(rawKeyCheck)
        : null;
    final isEncryptedGroup =
        (data['encEnabled'] as bool?) ?? (keyCheck != null);
    final groupKey = parsed.groupKey;

    if (isEncryptedGroup && groupKey == null) {
      throw const GroupActionException(
        'Este grupo é criptografado. Peça ao criador para tocar em "Copiar convite" e enviar o código completo (incluindo a chave após o ponto).',
      );
    }

    if (groupKey != null) {
      if (keyCheck != null) {
        final valid = await PersonalVaultCrypto.verifyKeyCheck(
          keyCheck,
          groupKey,
        );
        if (!valid) {
          throw const GroupActionException(
            'A chave de criptografia do convite é inválida. Peça o código completo novamente.',
          );
        }
      }
      await GroupVaultService(firestore: _firestore).saveGroupKeyForUser(
        uid: userId,
        groupId: doc.id,
        groupKey: groupKey,
      );
    }

    final existingMemberIds =
        (data['memberIds'] as List<dynamic>?) ?? const [];
    if (existingMemberIds.contains(userId)) {
      return doc.id;
    }

    final member = GroupMember(id: userId, name: userName, email: userEmail);

    await doc.reference.update({
      'memberIds': FieldValue.arrayUnion([userId]),
      'members.$userId': member.toMap(),
      'updatedAt': FieldValue.serverTimestamp(),
    });

    return doc.id;
  }

  /// Remove um participante convidado manual (`isGuest == true`) do grupo.
  Future<void> removeGuestMember({
    required String groupId,
    required String guestId,
  }) async {
    await _groups.doc(groupId).update({
      'members.$guestId': FieldValue.delete(),
      'updatedAt': FieldValue.serverTimestamp(),
    });
  }

  /// Permite que um membro (não criador) saia voluntariamente do grupo,
  /// removendo também sua cópia da chave E2EE do cofre pessoal.
  Future<void> leaveGroup({
    required String groupId,
    required String userId,
  }) async {
    final groupRef = _groups.doc(groupId);
    final snap = await groupRef.get();
    if (!snap.exists) return;

    final data = snap.data() ?? const <String, dynamic>{};
    if (data['createdBy'] == userId) {
      throw const GroupActionException(
        'O criador não pode sair do grupo. Use a opção "Excluir grupo" quando todas as contas estiverem quitadas.',
      );
    }

    await groupRef.update({
      'memberIds': FieldValue.arrayRemove([userId]),
      'members.$userId': FieldValue.delete(),
      'updatedAt': FieldValue.serverTimestamp(),
    });

    await GroupVaultService(
      firestore: _firestore,
    ).removeGroupKeyForUser(uid: userId, groupId: groupId);
  }

  /// Substitui um convidado manual (`guest_*`) por um membro real autenticado,
  /// transferindo automaticamente todas as despesas, divisões, quitações e
  /// formas de pagamento do convidado para o membro real (com suporte E2EE).
  Future<({int expensesUpdated, int settlementsUpdated, int methodsUpdated})>
  mergeGuestIntoMember({
    required String groupId,
    required String guestId,
    required String targetMemberId,
    required String targetMemberName,
    required String actorUserId,
  }) async {
    if (guestId == targetMemberId) {
      return (expensesUpdated: 0, settlementsUpdated: 0, methodsUpdated: 0);
    }

    final groupRef = _groups.doc(groupId);
    final groupDoc = await groupRef.get();
    if (!groupDoc.exists) {
      throw const GroupActionException('Grupo não encontrado.');
    }

    final groupData = groupDoc.data() ?? const <String, dynamic>{};
    final isEncrypted =
        (groupData['encEnabled'] as bool?) ?? (groupData['keyCheck'] is Map);
    final groupKey = PersonalVaultSession.instance.groupKeyFor(groupId);

    if (isEncrypted && groupKey == null) {
      throw const GroupActionException(
        'Desbloqueie a chave do grupo antes de transferir contas de um convidado.',
      );
    }

    const batchLimit = 400;

    // 1. Despesas do grupo
    final expensesSnap = await groupRef.collection('expenses').get();
    final expenseUpdates =
        <({DocumentReference<Map<String, dynamic>> ref, Map<String, dynamic> data})>[];

    for (final doc in expensesSnap.docs) {
      final unpacked = await VaultFirestoreCodec.unpack(
        uid: groupId,
        rawData: doc.data(),
        explicitDek: groupKey,
      );
      final remapped = GroupMemberTransferHelper.remapExpenseMap(
        data: unpacked,
        fromGuestId: guestId,
        toMemberId: targetMemberId,
        toMemberName: targetMemberName,
      );
      if (!remapped.changed) continue;

      final toWrite = groupKey != null
          ? await VaultFirestoreCodec.pack(
              uid: actorUserId,
              fullData: {
                ...remapped.updated,
                'updatedAt': FieldValue.serverTimestamp(),
              },
              keepPlainKeys: VaultFirestoreCodec.groupExpensePlainKeys,
              explicitDek: groupKey,
            )
          : {
              ...remapped.updated,
              'updatedAt': FieldValue.serverTimestamp(),
            };
      expenseUpdates.add((ref: doc.reference, data: toWrite));
    }

    for (var i = 0; i < expenseUpdates.length; i += batchLimit) {
      final end = (i + batchLimit) > expenseUpdates.length
          ? expenseUpdates.length
          : i + batchLimit;
      final batch = _firestore.batch();
      for (final item in expenseUpdates.sublist(i, end)) {
        batch.set(item.ref, item.data);
      }
      await batch.commit();
    }

    // 2. Quitações (settlements) do grupo
    final settlementsSnap = await groupRef.collection('settlements').get();
    final settlementUpdates =
        <({DocumentReference<Map<String, dynamic>> ref, Map<String, dynamic> data})>[];

    for (final doc in settlementsSnap.docs) {
      final remapped = GroupMemberTransferHelper.remapSettlementMap(
        data: doc.data(),
        fromGuestId: guestId,
        toMemberId: targetMemberId,
      );
      if (!remapped.changed) continue;
      settlementUpdates.add((ref: doc.reference, data: remapped.updated));
    }

    for (var i = 0; i < settlementUpdates.length; i += batchLimit) {
      final end = (i + batchLimit) > settlementUpdates.length
          ? settlementUpdates.length
          : i + batchLimit;
      final batch = _firestore.batch();
      for (final item in settlementUpdates.sublist(i, end)) {
        batch.set(item.ref, item.data);
      }
      await batch.commit();
    }

    // 3. Formas de pagamento do grupo
    final methodsSnap = await groupRef.collection('payment_methods').get();
    final methodUpdates =
        <({DocumentReference<Map<String, dynamic>> ref, Map<String, dynamic> data})>[];

    for (final doc in methodsSnap.docs) {
      final unpacked = await VaultFirestoreCodec.unpack(
        uid: groupId,
        rawData: doc.data(),
        explicitDek: groupKey,
      );
      final remapped = GroupMemberTransferHelper.remapPaymentMethodMap(
        data: unpacked,
        fromGuestId: guestId,
        toMemberId: targetMemberId,
        toMemberName: targetMemberName,
      );
      if (!remapped.changed) continue;

      final toWrite = groupKey != null
          ? await VaultFirestoreCodec.pack(
              uid: groupId,
              fullData: {
                ...remapped.updated,
                'updatedAt': FieldValue.serverTimestamp(),
              },
              keepPlainKeys: VaultFirestoreCodec.paymentMethodPlainKeys,
              explicitDek: groupKey,
            )
          : {
              ...remapped.updated,
              'updatedAt': FieldValue.serverTimestamp(),
            };
      methodUpdates.add((ref: doc.reference, data: toWrite));
    }

    for (var i = 0; i < methodUpdates.length; i += batchLimit) {
      final end = (i + batchLimit) > methodUpdates.length
          ? methodUpdates.length
          : i + batchLimit;
      final batch = _firestore.batch();
      for (final item in methodUpdates.sublist(i, end)) {
        batch.set(item.ref, item.data);
      }
      await batch.commit();
    }

    // 4. Remove o convidado manual do documento do grupo
    await groupRef.update({
      'members.$guestId': FieldValue.delete(),
      'updatedAt': FieldValue.serverTimestamp(),
    });

    return (
      expensesUpdated: expenseUpdates.length,
      settlementsUpdated: settlementUpdates.length,
      methodsUpdated: methodUpdates.length,
    );
  }

  void deleteGroup(String groupId) {
    unawaited(_groups.doc(groupId).delete());
  }
}
