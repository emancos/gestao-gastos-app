import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:uuid/uuid.dart';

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
        .map(
          (snapshot) => snapshot.docs
              .map((doc) => Expense.fromFirestore(doc))
              .toList(growable: false),
        );
  }

  Stream<List<Expense>> watchGroupExpenses(String groupId) {
    return _groupCollection(groupId)
        .orderBy('date', descending: true)
        .snapshots()
        .map(
          (snapshot) => snapshot.docs
              .map(
                (doc) => Expense.fromFirestore(doc, fallbackGroupId: groupId),
              )
              .toList(growable: false),
        );
  }

  /// Salva uma despesa única de forma imediata (Offline-First).
  String saveExpense({required Expense expense, required bool isNew}) {
    final id = (isNew && expense.id.isEmpty) ? _uuid.v4() : expense.id;
    final collection = expense.groupId != null
        ? _groupCollection(expense.groupId!)
        : _personalCollection(expense.ownerId);

    unawaited(
      collection
          .doc(id)
          .set(expense.toMap(isNew: isNew), SetOptions(merge: true)),
    );

    return id;
  }

  /// Salva todas as parcelas de uma compra em lote atômico (Offline-First).
  void saveInstallmentExpenses({required List<Expense> expenses}) {
    if (expenses.isEmpty) return;

    final batch = _firestore.batch();
    for (final expense in expenses) {
      final collection = expense.groupId != null
          ? _groupCollection(expense.groupId!)
          : _personalCollection(expense.ownerId);

      batch.set(
        collection.doc(expense.id),
        expense.toMap(isNew: true),
        SetOptions(merge: true),
      );
    }

    unawaited(batch.commit());
  }

  /// Atualiza em lote todas as parcelas de uma compra (Offline-First),
  /// preservando o `createdAt` original de cada parcela.
  void updateExpensesBatch({required List<Expense> expenses}) {
    if (expenses.isEmpty) return;

    final batch = _firestore.batch();
    for (final expense in expenses) {
      final collection = expense.groupId != null
          ? _groupCollection(expense.groupId!)
          : _personalCollection(expense.ownerId);

      batch.set(
        collection.doc(expense.id),
        expense.toMap(isNew: false),
        SetOptions(merge: true),
      );
    }

    unawaited(batch.commit());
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
    final collection = groupId != null
        ? _groupCollection(groupId)
        : _personalCollection(ownerId);

    unawaited(
      collection.doc(expenseId).set({
        'location': location.toMap(),
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true)),
    );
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
