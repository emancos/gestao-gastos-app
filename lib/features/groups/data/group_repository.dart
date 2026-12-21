import 'dart:async';
import 'dart:math';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:uuid/uuid.dart';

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

    unawaited(
      _groups.doc(groupId).set({
        'name': name.trim(),
        'description': description?.trim().isNotEmpty == true
            ? description!.trim()
            : null,
        'createdBy': creatorId,
        'inviteCode': inviteCode,
        'memberIds': [creatorId],
        'members': membersMap,
        'createdAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      }),
    );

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
  Future<String> joinGroupByCode({
    required String inviteCode,
    required String userId,
    required String userName,
    required String userEmail,
  }) async {
    final normalizedCode = inviteCode.trim().toUpperCase();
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
    final existingMemberIds =
        (doc.data()['memberIds'] as List<dynamic>?) ?? const [];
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
