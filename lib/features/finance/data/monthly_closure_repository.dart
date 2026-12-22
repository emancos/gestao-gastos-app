import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';

import '../domain/monthly_closure.dart';

class MonthlyClosureRepository {
  MonthlyClosureRepository({FirebaseFirestore? firestore})
    : _firestore = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _firestore;

  CollectionReference<Map<String, dynamic>> _closuresCollection(String userId) {
    return _firestore
        .collection('users')
        .doc(userId)
        .collection('monthly_closures');
  }

  CollectionReference<Map<String, dynamic>> _personalExpensesCollection(
    String userId,
  ) {
    return _firestore.collection('users').doc(userId).collection('expenses');
  }

  Stream<Map<String, MonthlyClosure>> watchMonthlyClosures(String userId) {
    return _closuresCollection(userId).snapshots().map((snapshot) {
      final result = <String, MonthlyClosure>{};
      for (final doc in snapshot.docs) {
        final closure = MonthlyClosure.fromFirestore(doc);
        result[closure.monthKey] = closure;
      }
      return result;
    });
  }

  /// Marca ou desmarca um gasto fixo como pago em um mês específico (Offline-First).
  void toggleFixedExpensePaid({
    required String userId,
    required int year,
    required int month,
    required String fixedExpenseId,
    required bool isPaid,
  }) {
    final monthKey = MonthlyClosure.monthKeyFor(year, month);
    final docRef = _closuresCollection(userId).doc(monthKey);

    unawaited(
      docRef.set({
        'monthKey': monthKey,
        'paidFixedIds': isPaid
            ? FieldValue.arrayUnion([fixedExpenseId])
            : FieldValue.arrayRemove([fixedExpenseId]),
        if (!isPaid) 'isManuallyClosed': false,
        if (!isPaid) 'closedAt': null,
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true)),
    );
  }

  /// Limpa a flag de fechamento manual de um mês (ex.: ao desmarcar uma despesa
  /// individual ou adicionar uma nova despesa em aberto naquele mês).
  void clearManualClosure({
    required String userId,
    required int year,
    required int month,
  }) {
    final monthKey = MonthlyClosure.monthKeyFor(year, month);
    unawaited(
      _closuresCollection(userId).doc(monthKey).set({
        'monthKey': monthKey,
        'isManuallyClosed': false,
        'closedAt': null,
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true)),
    );
  }

  /// Quita em lote atômico todas as despesas individuais pendentes e todos os
  /// gastos fixos aplicáveis de um mês (Offline-First).
  void settleMonthBatch({
    required String userId,
    required int year,
    required int month,
    required List<String> pendingExpenseIds,
    required List<String> allFixedExpenseIds,
  }) {
    final monthKey = MonthlyClosure.monthKeyFor(year, month);
    final batch = _firestore.batch();
    final expensesCol = _personalExpensesCollection(userId);

    for (final expenseId in pendingExpenseIds) {
      batch.set(
        expensesCol.doc(expenseId),
        {
          'isPaid': true,
          'paidAt': FieldValue.serverTimestamp(),
          'updatedAt': FieldValue.serverTimestamp(),
        },
        SetOptions(merge: true),
      );
    }

    batch.set(
      _closuresCollection(userId).doc(monthKey),
      {
        'monthKey': monthKey,
        'paidFixedIds': allFixedExpenseIds,
        'isManuallyClosed': true,
        'closedAt': FieldValue.serverTimestamp(),
        'updatedAt': FieldValue.serverTimestamp(),
      },
      SetOptions(merge: true),
    );

    unawaited(batch.commit());
  }

  /// Reabre um mês (desfaz quitação em lote ou desmarca todas as contas do mês).
  void reopenMonthBatch({
    required String userId,
    required int year,
    required int month,
    required List<String> expenseIdsToReopen,
    List<String> fixedIdsToKeepPaid = const [],
  }) {
    final monthKey = MonthlyClosure.monthKeyFor(year, month);
    final batch = _firestore.batch();
    final expensesCol = _personalExpensesCollection(userId);

    for (final expenseId in expenseIdsToReopen) {
      batch.set(
        expensesCol.doc(expenseId),
        {
          'isPaid': false,
          'paidAt': null,
          'updatedAt': FieldValue.serverTimestamp(),
        },
        SetOptions(merge: true),
      );
    }

    batch.set(
      _closuresCollection(userId).doc(monthKey),
      {
        'monthKey': monthKey,
        'paidFixedIds': fixedIdsToKeepPaid,
        'isManuallyClosed': false,
        'closedAt': null,
        'updatedAt': FieldValue.serverTimestamp(),
      },
      SetOptions(merge: true),
    );

    unawaited(batch.commit());
  }
}
