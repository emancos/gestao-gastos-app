import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:uuid/uuid.dart';

import '../../../core/security/personal_vault_service.dart';
import '../../../core/security/vault_firestore_codec.dart';
import '../domain/expense.dart';
import '../domain/expense_location.dart';

class ExpenseRepository {
  ExpenseRepository({FirebaseFirestore? firestore})
    : _firestore = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _firestore;
  final Uuid _uuid = const Uuid();

  CollectionReference<Map<String, dynamic>> _personalCollection(String userId) {
    return _firestore.collection('users').doc(userId).collection('expenses');
  }

  CollectionReference<Map<String, dynamic>> _groupCollection(String groupId) {
    return _firestore.collection('groups').doc(groupId).collection('expenses');
  }

  String generateExpenseId() => _uuid.v4();

  Stream<List<Expense>> watchPersonalExpenses(String userId) {
    return _personalCollection(userId)
        .orderBy('date', descending: true)
        .snapshots()
        .asyncMap((snapshot) async {
          final results = <Expense>[];
          for (final doc in snapshot.docs) {
            final unpacked = await VaultFirestoreCodec.unpack(
              uid: userId,
              rawData: doc.data(),
            );
            results.add(Expense.fromMap(doc.id, unpacked));
          }
          return results;
        });
  }

  Stream<List<Expense>> watchGroupExpenses(String groupId) {
    return _groupCollection(groupId)
        .orderBy('date', descending: true)
        .snapshots()
        .asyncMap((snapshot) async {
          final groupKey = PersonalVaultSession.instance.groupKeyFor(groupId);
          final results = <Expense>[];
          for (final doc in snapshot.docs) {
            final rawData = doc.data();
            final isEncrypted =
                (rawData['encVersion'] as num?)?.toInt() == 1 &&
                rawData['enc'] is Map;
            if (isEncrypted && groupKey == null) {
              // Membro ainda sem a chave do grupo: ignora silenciosamente os
              // registros cifrados até ele desbloquear com o convite completo.
              continue;
            }
            try {
              final unpacked = await VaultFirestoreCodec.unpack(
                uid: groupId,
                rawData: rawData,
                explicitDek: groupKey,
              );
              results.add(
                Expense.fromMap(doc.id, unpacked, fallbackGroupId: groupId),
              );
            } catch (_) {
              // Evita derrubar o stream inteiro caso algum documento esteja com chave incompatível.
            }
          }
          return results;
        });
  }

  /// Conta quantas despesas do grupo ainda estão sem `encVersion == 1`
  /// (útil para exibir o botão "Criptografar pendentes" em grupos já criptografados).
  Stream<int> watchUnencryptedGroupExpensesCount(String groupId) {
    return _groupCollection(groupId).snapshots().map((snapshot) {
      var count = 0;
      for (final doc in snapshot.docs) {
        if ((doc.data()['encVersion'] as num?)?.toInt() != 1) {
          count++;
        }
      }
      return count;
    });
  }

  /// Salva uma despesa única de forma imediata (Offline-First).
  String saveExpense({required Expense expense, required bool isNew}) {
    final id = (isNew && expense.id.isEmpty) ? _uuid.v4() : expense.id;
    final collection = expense.groupId != null
        ? _groupCollection(expense.groupId!)
        : _personalCollection(expense.ownerId);

    if (expense.groupId != null) {
      final groupKey = PersonalVaultSession.instance.groupKeyFor(
        expense.groupId!,
      );
      if (groupKey != null) {
        unawaited(() async {
          final packed = await VaultFirestoreCodec.pack(
            uid: expense.ownerId,
            fullData: expense.toMap(isNew: isNew),
            keepPlainKeys: VaultFirestoreCodec.groupExpensePlainKeys,
            explicitDek: groupKey,
          );
          await collection.doc(id).set(packed);
        }());
      } else {
        unawaited(
          collection
              .doc(id)
              .set(expense.toMap(isNew: isNew), SetOptions(merge: true)),
        );
      }
      return id;
    }

    unawaited(() async {
      final packed = await VaultFirestoreCodec.pack(
        uid: expense.ownerId,
        fullData: expense.toMap(isNew: isNew),
        keepPlainKeys: VaultFirestoreCodec.expensePlainKeys,
      );
      await collection.doc(id).set(packed);
    }());

    return id;
  }

  /// Salva todas as parcelas de uma compra em lote atômico (Offline-First).
  void saveInstallmentExpenses({required List<Expense> expenses}) {
    if (expenses.isEmpty) return;

    unawaited(() async {
      final batch = _firestore.batch();
      for (final expense in expenses) {
        final collection = expense.groupId != null
            ? _groupCollection(expense.groupId!)
            : _personalCollection(expense.ownerId);

        if (expense.groupId != null) {
          final groupKey = PersonalVaultSession.instance.groupKeyFor(
            expense.groupId!,
          );
          if (groupKey != null) {
            final packed = await VaultFirestoreCodec.pack(
              uid: expense.ownerId,
              fullData: expense.toMap(isNew: true),
              keepPlainKeys: VaultFirestoreCodec.groupExpensePlainKeys,
              explicitDek: groupKey,
            );
            batch.set(collection.doc(expense.id), packed);
          } else {
            batch.set(
              collection.doc(expense.id),
              expense.toMap(isNew: true),
              SetOptions(merge: true),
            );
          }
        } else {
          final packed = await VaultFirestoreCodec.pack(
            uid: expense.ownerId,
            fullData: expense.toMap(isNew: true),
            keepPlainKeys: VaultFirestoreCodec.expensePlainKeys,
          );
          batch.set(collection.doc(expense.id), packed);
        }
      }
      await batch.commit();
    }());
  }

  /// Atualiza em lote todas as parcelas de uma compra (Offline-First),
  /// preservando o `createdAt` original de cada parcela.
  void updateExpensesBatch({required List<Expense> expenses}) {
    if (expenses.isEmpty) return;

    unawaited(() async {
      final batch = _firestore.batch();
      for (final expense in expenses) {
        final collection = expense.groupId != null
            ? _groupCollection(expense.groupId!)
            : _personalCollection(expense.ownerId);

        if (expense.groupId != null) {
          final groupKey = PersonalVaultSession.instance.groupKeyFor(
            expense.groupId!,
          );
          if (groupKey != null) {
            final packed = await VaultFirestoreCodec.pack(
              uid: expense.ownerId,
              fullData: expense.toMap(isNew: false),
              keepPlainKeys: VaultFirestoreCodec.groupExpensePlainKeys,
              explicitDek: groupKey,
            );
            batch.set(collection.doc(expense.id), packed);
          } else {
            batch.set(
              collection.doc(expense.id),
              expense.toMap(isNew: false),
              SetOptions(merge: true),
            );
          }
        } else {
          final packed = await VaultFirestoreCodec.pack(
            uid: expense.ownerId,
            fullData: expense.toMap(isNew: false),
            keepPlainKeys: VaultFirestoreCodec.expensePlainKeys,
          );
          batch.set(collection.doc(expense.id), packed);
        }
      }
      await batch.commit();
    }());
  }

  void updateReceiptStatus({
    required String ownerId,
    required String expenseId,
    required String status,
    String? groupId,
  }) {
    final collection = groupId != null
        ? _groupCollection(groupId)
        : _personalCollection(ownerId);

    unawaited(
      collection.doc(expenseId).set({
        'receiptStatus': status,
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true)),
    );
  }

  void updateExpenseLocation({
    required String ownerId,
    required String expenseId,
    required ExpenseLocation location,
    String? groupId,
  }) {
    if (groupId != null) {
      unawaited(
        _groupCollection(groupId).doc(expenseId).set({
          'location': location.toMap(),
          'updatedAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true)),
      );
      return;
    }

    unawaited(() async {
      final docRef = _personalCollection(ownerId).doc(expenseId);
      final snap = await docRef.get();
      final raw = snap.data();
      if (raw == null) return;
      final unpacked = await VaultFirestoreCodec.unpack(
        uid: ownerId,
        rawData: raw,
      );
      unpacked['location'] = location.toMap();
      unpacked['updatedAt'] = FieldValue.serverTimestamp();
      final packed = await VaultFirestoreCodec.pack(
        uid: ownerId,
        fullData: unpacked,
        keepPlainKeys: VaultFirestoreCodec.expensePlainKeys,
      );
      await docRef.set(packed);
    }());
  }

  /// Alterna o status de quitação (Pago / Em aberto) de uma despesa (Offline-First).
  void toggleExpensePaid({
    required String ownerId,
    required String expenseId,
    required bool isPaid,
    String? groupId,
  }) {
    final collection = groupId != null
        ? _groupCollection(groupId)
        : _personalCollection(ownerId);

    unawaited(
      collection.doc(expenseId).set({
        'isPaid': isPaid,
        'paidAt': isPaid ? FieldValue.serverTimestamp() : null,
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true)),
    );
  }

  void deleteExpense({
    required String ownerId,
    required String expenseId,
    String? groupId,
  }) {
    final collection = groupId != null
        ? _groupCollection(groupId)
        : _personalCollection(ownerId);

    unawaited(collection.doc(expenseId).delete());
  }

  /// Remove em lote todas as parcelas da mesma compra (Offline-First).
  void deleteExpensesBatch({
    required String ownerId,
    required List<String> expenseIds,
    String? groupId,
  }) {
    if (expenseIds.isEmpty) return;

    final collection = groupId != null
        ? _groupCollection(groupId)
        : _personalCollection(ownerId);

    final batch = _firestore.batch();
    for (final id in expenseIds) {
      batch.delete(collection.doc(id));
    }

    unawaited(batch.commit());
  }

  /// Grava ou atualiza o pedido de exclusão colaborativa nas despesas de grupo.
  void setGroupDeletionRequestBatch({
    required String groupId,
    required List<String> expenseIds,
    required ExpenseDeletionRequest? request,
  }) {
    if (expenseIds.isEmpty) return;

    final collection = _groupCollection(groupId);
    final batch = _firestore.batch();
    for (final id in expenseIds) {
      batch.set(
        collection.doc(id),
        {
          'deletionRequest': request?.toMap(),
          'updatedAt': FieldValue.serverTimestamp(),
        },
        SetOptions(merge: true),
      );
    }

    unawaited(batch.commit());
  }
}
