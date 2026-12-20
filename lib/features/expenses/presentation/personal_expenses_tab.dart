import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/location/location_providers.dart';
import '../../../core/storage/receipt_providers.dart';
import '../../../core/utils/currency_utils.dart';
import '../../auth/presentation/auth_providers.dart';
import '../domain/expense.dart';
import 'expense_category_ui.dart';
import 'expense_form_screen.dart';
import 'expense_providers.dart';

class PersonalExpensesTab extends ConsumerWidget {
  const PersonalExpensesTab({super.key});

  Future<void> _confirmDelete(
    BuildContext context,
    WidgetRef ref,
    Expense expense,
    List<Expense> allPersonalExpenses,
  ) async {
    final user = ref.read(authStateProvider).value;
    if (user == null) return;

    final syncService = ref.read(receiptSyncServiceProvider);
    final expenseRepo = ref.read(expenseRepositoryProvider);

    if (expense.isInstallment && expense.installmentGroupId != null) {
      final siblingInstallments = allPersonalExpenses
          .where((e) => e.installmentGroupId == expense.installmentGroupId)
          .toList();

      final choice = await showDialog<String>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Excluir compra parcelada'),
          content: Text(
            '"${expense.title}" (${expense.installmentLabel}) faz parte de uma compra em ${expense.installmentTotal}x.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Cancelar'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, 'single'),
              child: const Text('Só esta parcela'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, 'all'),
              child: Text('Todas (${siblingInstallments.length})'),
            ),
          ],
        ),
      );

      if (choice == 'all') {
        for (final item in siblingInstallments) {
          if (item.receiptStorageKey != null &&
              item.receiptStorageKey!.isNotEmpty) {
            unawaited(syncService.enqueueDelete(item.receiptStorageKey!));
          }
        }
        expenseRepo.deleteExpensesBatch(
          ownerId: user.uid,
          expenseIds: siblingInstallments.map((e) => e.id).toList(),
        );
      } else if (choice == 'single') {
        if (expense.receiptStorageKey != null &&
            expense.receiptStorageKey!.isNotEmpty) {
          unawaited(syncService.enqueueDelete(expense.receiptStorageKey!));
        }
        expenseRepo.deleteExpense(ownerId: user.uid, expenseId: expense.id);
      }
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Excluir despesa'),
        content: Text('Deseja excluir "${expense.title}"?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Excluir'),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      if (expense.receiptStorageKey != null &&
          expense.receiptStorageKey!.isNotEmpty) {
        unawaited(syncService.enqueueDelete(expense.receiptStorageKey!));
      }
      expenseRepo.deleteExpense(ownerId: user.uid, expenseId: expense.id);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final expensesAsync = ref.watch(personalExpensesProvider);
    final theme = Theme.of(context);
    final dateFormat = DateFormat('dd/MM/yyyy');

    return expensesAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (error, _) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text('Erro ao carregar despesas: $error'),
        ),
      ),
      data: (expenses) {
        final totalCents = expenses.fold<int>(
          0,
          (sum, item) => sum + item.totalAmountInCents,
        );

        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
          children: [
            Card(
              color: theme.colorScheme.primaryContainer,
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Total em Contas Individuais',
                      style: theme.textTheme.labelLarge?.copyWith(
                        color: theme.colorScheme.onPrimaryContainer,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      CurrencyUtils.formatCents(totalCents),
                      style: theme.textTheme.headlineMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                        color: theme.colorScheme.onPrimaryContainer,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      '${expenses.length} lançamento(s) registrado(s)',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onPrimaryContainer,
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            if (expenses.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 48),
                child: Column(
                  children: [
                    Icon(
                      Icons.receipt_long_outlined,
                      size: 56,
                      color: theme.colorScheme.primary,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'Nenhuma despesa individual ainda',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Toque em "Nova despesa" para registrar seu primeiro gasto — funciona até offline.',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              )
            else
              ...expenses.map((expense) {
                final subtitleParts = <String>[
                  expense.categoryLabel,
                  if (expense.isInstallment)
                    'Parcela ${expense.installmentLabel}',
                  dateFormat.format(expense.date),
                  if (expense.paymentMethodName != null)
                    expense.paymentMethodName!,
                ];

                return Padding(
                  padding: const EdgeInsets.only(bottom: 10),
                  child: Card(
                    child: ListTile(
                      leading: CircleAvatar(
                        backgroundColor: theme.colorScheme.primaryContainer,
                        foregroundColor: theme.colorScheme.onPrimaryContainer,
                        child: Icon(expense.categoryIcon),
                      ),
                      title: Row(
                        children: [
                          Expanded(
                            child: Text(
                              expense.title,
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          if (expense.isInstallment)
                            Container(
                              margin: const EdgeInsets.only(left: 6),
                              padding: const EdgeInsets.symmetric(
                                horizontal: 6,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: theme.colorScheme.secondaryContainer,
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                expense.installmentLabel!,
                                style: theme.textTheme.labelSmall?.copyWith(
                                  fontWeight: FontWeight.bold,
                                  color: theme.colorScheme.onSecondaryContainer,
                                ),
                              ),
                            ),
                        ],
                      ),
                      subtitle: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(subtitleParts.join(' • ')),
                          if (expense.hasLocation)
                            Padding(
                              padding: const EdgeInsets.only(top: 4),
                              child: InkWell(
                                borderRadius: BorderRadius.circular(6),
                                onTap: () => ref
                                    .read(locationServiceProvider)
                                    .openInMaps(expense.location!),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      expense.location!.isAddressPending
                                          ? Icons.gps_fixed_rounded
                                          : Icons.location_on_outlined,
                                      size: 14,
                                      color: theme.colorScheme.primary,
                                    ),
                                    const SizedBox(width: 4),
                                    Flexible(
                                      child: Text(
                                        expense.location!.displayTitle,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: theme.textTheme.labelSmall
                                            ?.copyWith(
                                              color: theme.colorScheme.primary,
                                              fontWeight: FontWeight.w600,
                                            ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                        ],
                      ),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          if (expense.hasReceipt)
                            IconButton(
                              tooltip: expense.isReceiptPending
                                  ? 'Nota pendente de sincronização'
                                  : 'Ver nota fiscal',
                              icon: Icon(
                                expense.isReceiptPending
                                    ? Icons.cloud_upload_outlined
                                    : Icons.receipt_long_rounded,
                                size: 20,
                                color: theme.colorScheme.primary,
                              ),
                              onPressed: () => context.push(
                                '/receipt-viewer',
                                extra: expense,
                              ),
                            ),
                          Text(
                            CurrencyUtils.formatCents(
                              expense.totalAmountInCents,
                            ),
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          IconButton(
                            tooltip: 'Excluir',
                            icon: const Icon(Icons.delete_outline, size: 20),
                            onPressed: () =>
                                _confirmDelete(context, ref, expense, expenses),
                          ),
                        ],
                      ),
                      onTap: () => context.push(
                        '/expense-form',
                        extra: ExpenseFormArgs(existing: expense),
                      ),
                    ),
                  ),
                );
              }),
          ],
        );
      },
    );
  }
}
