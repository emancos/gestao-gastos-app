import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/presentation/auth_providers.dart';
import '../data/expense_repository.dart';
import '../domain/expense.dart';

final expenseRepositoryProvider = Provider<ExpenseRepository>((ref) {
  return ExpenseRepository();
});

final personalExpensesProvider = StreamProvider<List<Expense>>((ref) {
  final user = ref.watch(authStateProvider).value;
  if (user == null) return Stream.value(const []);

  return ref.watch(expenseRepositoryProvider).watchPersonalExpenses(user.uid);
});

final groupExpensesProvider = StreamProvider.family<List<Expense>, String>((
  ref,
  groupId,
) {
  return ref.watch(expenseRepositoryProvider).watchGroupExpenses(groupId);
});

final unencryptedGroupExpensesCountProvider = StreamProvider.family<int, String>(
  (ref, groupId) {
    return ref
        .watch(expenseRepositoryProvider)
        .watchUnencryptedGroupExpensesCount(groupId);
  },
);
