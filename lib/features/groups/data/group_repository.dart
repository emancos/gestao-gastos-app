import 'dart:async';
import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:uuid/uuid.dart';

import '../../../core/security/group_vault_service.dart';
import '../../../core/security/personal_vault_service.dart';
import '../domain/group.dart';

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
    final keyCheck = (data['keyCheck'] as Map?)?.cast<String, dynamic>();
    final groupKey = parsed.groupKey;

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

  void deleteGroup(String groupId) {
    unawaited(_groups.doc(groupId).delete());
  }
}
