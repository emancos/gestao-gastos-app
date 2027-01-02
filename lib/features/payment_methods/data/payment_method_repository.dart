import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:uuid/uuid.dart';

import '../../../core/security/personal_vault_service.dart';
import '../../../core/security/vault_firestore_codec.dart';
import '../domain/payment_method.dart';
import '../domain/payment_method_deduplicator.dart';

class PaymentMethodRepository {
  PaymentMethodRepository({FirebaseFirestore? firestore})
    : _firestore = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _firestore;
  final Uuid _uuid = const Uuid();

  CollectionReference<Map<String, dynamic>> _personalCollection(String userId) {
    return _firestore
        .collection('users')
        .doc(userId)
        .collection('payment_methods');
  }

  CollectionReference<Map<String, dynamic>> _groupCollection(String groupId) {
    return _firestore
        .collection('groups')
        .doc(groupId)
        .collection('payment_methods');
  }

  Stream<List<PaymentMethod>> watchAll(String userId) {
    return _personalCollection(userId).snapshots().asyncMap((snapshot) async {
      final list = <PaymentMethod>[];
      for (final doc in snapshot.docs) {
        final unpacked = await VaultFirestoreCodec.unpack(
          uid: userId,
          rawData: doc.data(),
        );
        list.add(PaymentMethod.fromMap(doc.id, unpacked));
      }
      list.sort(
        (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
      );
      return list;
    });
  }

  Stream<List<PaymentMethod>> watchGroupAll(String groupId) {
    return _groupCollection(groupId).snapshots().asyncMap((snapshot) async {
      final groupKey = PersonalVaultSession.instance.groupKeyFor(groupId);
      final list = <PaymentMethod>[];
      for (final doc in snapshot.docs) {
        final unpacked = await VaultFirestoreCodec.unpack(
          uid: groupId,
          rawData: doc.data(),
          explicitDek: groupKey,
        );
        list.add(
          PaymentMethod.fromMap(doc.id, unpacked, fallbackGroupId: groupId),
        );
      }
      list.sort(
        (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
      );
      return list;
    });
  }

  /// Cria ou atualiza uma forma de pagamento pessoal (Offline-First).
  /// Ao editar uma forma existente, sincroniza automaticamente nome, fechamento
  /// e vencimento nas cópias compartilhadas em grupos (sem nunca expor limite).
  String save({
    required String userId,
    required PaymentMethod method,
    required bool isNew,
  }) {
    final id = isNew ? _uuid.v4() : method.id;
    final docRef = _personalCollection(userId).doc(id);

    unawaited(() async {
      final packed = await VaultFirestoreCodec.pack(
        uid: userId,
        fullData: method.toMap(isNew: isNew),
        keepPlainKeys: VaultFirestoreCodec.paymentMethodPlainKeys,
      );
      await docRef.set(packed);

      if (!isNew) {
        await _syncPersonalEditsToSharedGroups(
          userId: userId,
          personalMethodId: id,
          updatedMethod: method,
        );
      }
    }());

    return id;
  }

  Future<void> _syncPersonalEditsToSharedGroups({
    required String userId,
    required String personalMethodId,
    required PaymentMethod updatedMethod,
  }) async {
    try {
      final groupsSnap = await _firestore
          .collection('groups')
          .where('memberIds', arrayContains: userId)
          .get();

      final sharedDocId = PaymentMethodDeduplicator.sharedGroupMethodId(
        ownerMemberId: userId,
        personalMethodId: personalMethodId,
      );

      for (final groupDoc in groupsSnap.docs) {
        final groupId = groupDoc.id;
        final methodRef = _groupCollection(groupId).doc(sharedDocId);
        final existingSnap = await methodRef.get();
        if (!existingSnap.exists) continue;

        final groupKey = PersonalVaultSession.instance.groupKeyFor(groupId);
        final members = groupDoc.data()['members'];
        String? ownerName;
        if (members is Map && members[userId] is Map) {
          ownerName = (members[userId] as Map)['name'] as String?;
        }

        final synced = PaymentMethod(
          id: sharedDocId,
          name: updatedMethod.name,
          type: updatedMethod.type,
          closingDay: updatedMethod.closingDay,
          dueDay: updatedMethod.dueDay,
          groupId: groupId,
          ownerMemberId: userId,
          ownerMemberName: ownerName,
          sourceMethodId: personalMethodId,
        );

        if (groupKey != null) {
          final packed = await VaultFirestoreCodec.pack(
            uid: groupId,
            fullData: synced.toMap(isNew: false),
            keepPlainKeys: VaultFirestoreCodec.paymentMethodPlainKeys,
            explicitDek: groupKey,
          );
          await methodRef.set(packed);
        } else {
          await methodRef.set(
            synced.toMap(isNew: false),
            SetOptions(merge: true),
          );
        }
      }
    } catch (_) {
      // Sincronização em segundo plano: falhas pontuais não bloqueiam o salvamento pessoal.
    }
  }

  /// Cria ou atualiza uma forma de pagamento exclusiva de grupo (Offline-First).
  String saveForGroup({
    required String groupId,
    required PaymentMethod method,
    required bool isNew,
  }) {
    final id = (isNew && method.id.isEmpty) ? _uuid.v4() : method.id;
    final normalized = PaymentMethod(
      id: id,
      name: method.name,
      type: method.type,
      closingDay: method.closingDay,
      dueDay: method.dueDay,
      groupId: groupId,
      ownerMemberId: method.ownerMemberId,
      ownerMemberName: method.ownerMemberName,
      sourceMethodId: method.sourceMethodId,
    );

    final groupKey = PersonalVaultSession.instance.groupKeyFor(groupId);
    if (groupKey != null) {
      unawaited(() async {
        final packed = await VaultFirestoreCodec.pack(
          uid: groupId,
          fullData: normalized.toMap(isNew: isNew),
          keepPlainKeys: VaultFirestoreCodec.paymentMethodPlainKeys,
          explicitDek: groupKey,
        );
        await _groupCollection(groupId).doc(id).set(packed);
      }());
    } else {
      unawaited(
        _groupCollection(groupId)
            .doc(id)
            .set(normalized.toMap(isNew: isNew), SetOptions(merge: true)),
      );
    }

    return id;
  }

  /// Compartilha uma forma pessoal no grupo **sem duplicidade** (usando ID
  /// determinístico ou vinculando um cartão legado correspondente) e sem levar
  /// o limite de crédito privado.
  String sharePersonalToGroup({
    required String groupId,
    required PaymentMethod personalMethod,
    required String ownerMemberId,
    required String ownerMemberName,
    List<PaymentMethod> existingGroupMethods = const [],
  }) {
    final linked = PaymentMethodDeduplicator.findLinkedGroupMethod(
      personalMethod: personalMethod,
      ownerMemberId: ownerMemberId,
      groupMethods: existingGroupMethods,
    );

    final targetId =
        linked?.id ??
        PaymentMethodDeduplicator.sharedGroupMethodId(
          ownerMemberId: ownerMemberId,
          personalMethodId: personalMethod.id,
        );

    final method = PaymentMethod(
      id: targetId,
      name: personalMethod.name,
      type: personalMethod.type,
      closingDay: personalMethod.closingDay,
      dueDay: personalMethod.dueDay,
      groupId: groupId,
      ownerMemberId: ownerMemberId,
      ownerMemberName: ownerMemberName,
      sourceMethodId: personalMethod.id,
    );

    return saveForGroup(
      groupId: groupId,
      method: method,
      isNew: linked == null,
    );
  }

  /// Remove o compartilhamento de uma forma pessoal no grupo (preservando o
  /// histórico das despesas já lançadas).
  void unsharePersonalFromGroup({
    required String groupId,
    required PaymentMethod personalMethod,
    required String ownerMemberId,
    List<PaymentMethod> existingGroupMethods = const [],
  }) {
    final linked = PaymentMethodDeduplicator.findLinkedGroupMethod(
      personalMethod: personalMethod,
      ownerMemberId: ownerMemberId,
      groupMethods: existingGroupMethods,
    );
    final targetId =
        linked?.id ??
        PaymentMethodDeduplicator.sharedGroupMethodId(
          ownerMemberId: ownerMemberId,
          personalMethodId: personalMethod.id,
        );
    deleteForGroup(groupId: groupId, methodId: targetId);
  }

  /// Alias mantido por compatibilidade, delegando para [sharePersonalToGroup].
  String importPersonalToGroup({
    required String groupId,
    required PaymentMethod personalMethod,
    required String ownerMemberId,
    required String ownerMemberName,
    List<PaymentMethod> existingGroupMethods = const [],
  }) {
    return sharePersonalToGroup(
      groupId: groupId,
      personalMethod: personalMethod,
      ownerMemberId: ownerMemberId,
      ownerMemberName: ownerMemberName,
      existingGroupMethods: existingGroupMethods,
    );
  }

  void delete({required String userId, required String methodId}) {
    unawaited(_personalCollection(userId).doc(methodId).delete());
  }

  void deleteForGroup({required String groupId, required String methodId}) {
    unawaited(_groupCollection(groupId).doc(methodId).delete());
  }
}
