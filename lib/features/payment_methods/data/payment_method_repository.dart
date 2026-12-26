import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:uuid/uuid.dart';

import '../../../core/security/personal_vault_service.dart';
import '../../../core/security/vault_firestore_codec.dart';
import '../domain/payment_method.dart';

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
    }());

    return id;
  }

  /// Cria ou atualiza uma forma de pagamento exclusiva de grupo (Offline-First).
  String saveForGroup({
    required String groupId,
    required PaymentMethod method,
    required bool isNew,
  }) {
    final id = isNew ? _uuid.v4() : method.id;
    final normalized = PaymentMethod(
      id: id,
      name: method.name,
      type: method.type,
      closingDay: method.closingDay,
      dueDay: method.dueDay,
      groupId: groupId,
      ownerMemberId: method.ownerMemberId,
      ownerMemberName: method.ownerMemberName,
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

  /// Copia uma forma pessoal para o grupo sem levar o limite de crédito privado.
  String importPersonalToGroup({
    required String groupId,
    required PaymentMethod personalMethod,
    required String ownerMemberId,
    required String ownerMemberName,
  }) {
    final method = PaymentMethod(
      id: '',
      name: personalMethod.name,
      type: personalMethod.type,
      closingDay: personalMethod.closingDay,
      dueDay: personalMethod.dueDay,
      groupId: groupId,
      ownerMemberId: ownerMemberId,
      ownerMemberName: ownerMemberName,
    );

    return saveForGroup(groupId: groupId, method: method, isNew: true);
  }

  void delete({required String userId, required String methodId}) {
    unawaited(_personalCollection(userId).doc(methodId).delete());
  }

  void deleteForGroup({required String groupId, required String methodId}) {
    unawaited(_groupCollection(groupId).doc(methodId).delete());
  }
}
