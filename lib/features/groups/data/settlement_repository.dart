import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:uuid/uuid.dart';

import '../domain/settlement.dart';

class SettlementRepository {
  SettlementRepository({FirebaseFirestore? firestore})
    : _firestore = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _firestore;
  final Uuid _uuid = const Uuid();

  CollectionReference<Map<String, dynamic>> _collection(String groupId) {
    return _firestore
        .collection('groups')
        .doc(groupId)
        .collection('settlements');
  }

  /// Observa em tempo real todas as quitações de um grupo, das mais recentes às mais antigas.
  Stream<List<Settlement>> watchGroupSettlements(String groupId) {
    return _collection(groupId)
        .orderBy('date', descending: true)
        .snapshots()
        .map(
          (snapshot) => snapshot.docs
              .map(
                (doc) =>
                    Settlement.fromFirestore(doc, fallbackGroupId: groupId),
              )
              .toList(growable: false),
        );
  }

  /// Registra uma quitação (pagamento entre membros) de forma imediata (Offline-First).
  String recordSettlement(Settlement settlement) {
    final id = settlement.id.isEmpty ? _uuid.v4() : settlement.id;
    final docRef = _collection(settlement.groupId).doc(id);

    unawaited(
      docRef.set(settlement.toMap(isNew: true), SetOptions(merge: true)),
    );

    return id;
  }

  /// Remove/estorna uma quitação registrada (Offline-First).
  void deleteSettlement({
    required String groupId,
    required String settlementId,
  }) {
    unawaited(_collection(groupId).doc(settlementId).delete());
  }
}
