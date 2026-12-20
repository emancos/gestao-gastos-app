import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:uuid/uuid.dart';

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
    return _personalCollection(userId)
        .orderBy('name')
        .snapshots()
        .map(
          (snapshot) => snapshot.docs
              .map(PaymentMethod.fromFirestore)
              .toList(growable: false),
        );
  }

  Stream<List<PaymentMethod>> watchGroupAll(String groupId) {
    return _groupCollection(groupId)
        .orderBy('name')
        .snapshots()
        .map(
          (snapshot) => snapshot.docs
              .map(
                (doc) =>
                    PaymentMethod.fromFirestore(doc, fallbackGroupId: groupId),
              )
              .toList(growable: false),
        );
  }

  /// Cria ou atualiza uma forma de pagamento pessoal (Offline-First).
  String save({
    required String userId,
    required PaymentMethod method,
    required bool isNew,
  }) {
    final id = isNew ? _uuid.v4() : method.id;
    final docRef = _personalCollection(userId).doc(id);

    unawaited(docRef.set(method.toMap(isNew: isNew), SetOptions(merge: true)));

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

    unawaited(
      _groupCollection(groupId)
          .doc(id)
          .set(normalized.toMap(isNew: isNew), SetOptions(merge: true)),
    );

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
