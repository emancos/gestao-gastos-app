import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:uuid/uuid.dart';

import '../../../core/security/vault_firestore_codec.dart';
import '../domain/extra_income.dart';
import '../domain/fixed_expense.dart';

class FinanceRepository {
  FinanceRepository({FirebaseFirestore? firestore})
    : _firestore = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _firestore;
  final Uuid _uuid = const Uuid();

  DocumentReference<Map<String, dynamic>> _userDoc(String userId) {
    return _firestore.collection('users').doc(userId);
  }

  CollectionReference<Map<String, dynamic>> _fixedExpensesCollection(
    String userId,
  ) {
    return _userDoc(userId).collection('fixed_expenses');
  }

  CollectionReference<Map<String, dynamic>> _extraIncomesCollection(
    String userId,
  ) {
    return _userDoc(userId).collection('extra_incomes');
  }

  /// Observa o salário mensal do usuário em centavos (null se não definido).
  Stream<int?> watchMonthlySalaryInCents(String userId) {
    return _userDoc(userId).snapshots().asyncMap((doc) {
      return VaultFirestoreCodec.unpackSalary(
        uid: userId,
        userData: doc.data(),
      );
    });
  }

  /// Salva ou limpa o salário mensal do usuário (Offline-First, cifrado quando cofre ativo).
  void saveMonthlySalaryInCents({
    required String userId,
    required int? salaryInCents,
  }) {
    final normalized = (salaryInCents != null && salaryInCents > 0)
        ? salaryInCents
        : null;

    unawaited(() async {
      final update = await VaultFirestoreCodec.packSalary(
        uid: userId,
        salaryInCents: normalized,
      );
      await _userDoc(userId).set(update, SetOptions(merge: true));
    }());
  }

  /// Observa todos os gastos fixos mensais do usuário ordenados por vencimento e título.
  Stream<List<FixedExpense>> watchFixedExpenses(String userId) {
    return _fixedExpensesCollection(userId).snapshots().asyncMap((
      snapshot,
    ) async {
      final list = <FixedExpense>[];
      for (final doc in snapshot.docs) {
        final unpacked = await VaultFirestoreCodec.unpack(
          uid: userId,
          rawData: doc.data(),
        );
        list.add(FixedExpense.fromMap(doc.id, unpacked));
      }
      list.sort((a, b) {
        // Ativos primeiro, depois por dia de vencimento e por nome
        if (a.isActive != b.isActive) {
          return a.isActive ? -1 : 1;
        }
        final dayCompare = a.dueDay.compareTo(b.dueDay);
        if (dayCompare != 0) return dayCompare;
        return a.title.toLowerCase().compareTo(b.title.toLowerCase());
      });
      return list;
    });
  }

  /// Cria ou atualiza um gasto fixo mensal de forma imediata (Offline-First).
  String saveFixedExpense({
    required String userId,
    required FixedExpense expense,
    required bool isNew,
  }) {
    final id = (isNew && expense.id.isEmpty) ? _uuid.v4() : expense.id;

    unawaited(() async {
      final packed = await VaultFirestoreCodec.pack(
        uid: userId,
        fullData: expense.toMap(isNew: isNew),
        keepPlainKeys: VaultFirestoreCodec.fixedExpensePlainKeys,
      );
      await _fixedExpensesCollection(userId).doc(id).set(packed);
    }());

    return id;
  }

  /// Ativa ou pausa um gasto fixo sem removê-lo do histórico.
  void toggleFixedExpenseActive({
    required String userId,
    required String fixedExpenseId,
    required bool isActive,
  }) {
    unawaited(
      _fixedExpensesCollection(userId).doc(fixedExpenseId).set({
        'isActive': isActive,
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true)),
    );
  }

  void deleteFixedExpense({
    required String userId,
    required String fixedExpenseId,
  }) {
    unawaited(_fixedExpensesCollection(userId).doc(fixedExpenseId).delete());
  }

  // ---------------------------------------------------------------
  // Entradas extras (saldo adicional pontual, vinculado a um mês)
  // ---------------------------------------------------------------

  /// Observa todas as entradas extras do usuário, da mais recente para a mais antiga
  /// (por mês de competência e, dentro do mês, por título).
  Stream<List<ExtraIncome>> watchExtraIncomes(String userId) {
    return _extraIncomesCollection(userId).snapshots().asyncMap((
      snapshot,
    ) async {
      final list = <ExtraIncome>[];
      for (final doc in snapshot.docs) {
        final unpacked = await VaultFirestoreCodec.unpack(
          uid: userId,
          rawData: doc.data(),
        );
        list.add(ExtraIncome.fromMap(doc.id, unpacked));
      }
      list.sort((a, b) {
        final monthCompare = b.monthKey.compareTo(a.monthKey);
        if (monthCompare != 0) return monthCompare;
        return a.title.toLowerCase().compareTo(b.title.toLowerCase());
      });
      return list;
    });
  }

  /// Cria ou atualiza uma entrada extra de forma imediata (Offline-First).
  /// Retorna o id do documento.
  String saveExtraIncome({
    required String userId,
    required ExtraIncome income,
    required bool isNew,
  }) {
    final id = (isNew && income.id.isEmpty) ? _uuid.v4() : income.id;

    unawaited(() async {
      final packed = await VaultFirestoreCodec.pack(
        uid: userId,
        fullData: income.toMap(isNew: isNew),
        keepPlainKeys: VaultFirestoreCodec.extraIncomePlainKeys,
      );
      await _extraIncomesCollection(userId).doc(id).set(packed);
    }());

    return id;
  }

  void deleteExtraIncome({
    required String userId,
    required String extraIncomeId,
  }) {
    unawaited(_extraIncomesCollection(userId).doc(extraIncomeId).delete());
  }
}
