import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/storage/receipt_providers.dart';
import '../../auth/presentation/auth_providers.dart';
import '../../groups/domain/group.dart';
import '../domain/expense.dart';
import 'expense_providers.dart';

/// Resultado da ação de exclusão / aprovação de exclusão de despesa.
enum ExpenseDeleteOutcome {
  cancelled,
  deleted,
  deletionRequested,
  approvalRecorded,
  requestRejected,
}

/// Fluxo padronizado de exclusão com janela de confirmação para DESPESAS INDIVIDUAIS.
Future<ExpenseDeleteOutcome> confirmAndDeletePersonalExpense({
  required BuildContext context,
  required WidgetRef ref,
  required Expense expense,
  required List<Expense> allPersonalExpenses,
}) async {
  final user = ref.read(authStateProvider).value;
  if (user == null) return ExpenseDeleteOutcome.cancelled;

  final syncService = ref.read(receiptSyncServiceProvider);
  final expenseRepo = ref.read(expenseRepositoryProvider);

  if (expense.isInstallment && expense.installmentGroupId != null) {
    final siblings = allPersonalExpenses
        .where((e) => e.installmentGroupId == expense.installmentGroupId)
        .toList();

    final choice = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Excluir compra parcelada'),
        content: Text(
          '"${expense.title}" (${expense.installmentLabel}) faz parte de uma compra em ${expense.installmentTotal}x.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancelar'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, 'single'),
            child: const Text('Só esta parcela'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, 'all'),
            child: Text('Todas (${siblings.length})'),
          ),
        ],
      ),
    );

    if (choice == 'all') {
      for (final item in siblings) {
        if (item.receiptStorageKey != null &&
            item.receiptStorageKey!.isNotEmpty) {
          unawaited(syncService.enqueueDelete(item.receiptStorageKey!));
        }
      }
      expenseRepo.deleteExpensesBatch(
        ownerId: user.uid,
        expenseIds: siblings.map((e) => e.id).toList(),
      );
      return ExpenseDeleteOutcome.deleted;
    } else if (choice == 'single') {
      if (expense.receiptStorageKey != null &&
          expense.receiptStorageKey!.isNotEmpty) {
        unawaited(syncService.enqueueDelete(expense.receiptStorageKey!));
      }
      expenseRepo.deleteExpense(ownerId: user.uid, expenseId: expense.id);
      return ExpenseDeleteOutcome.deleted;
    }
    return ExpenseDeleteOutcome.cancelled;
  }

  final confirmed = await showDialog<bool>(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: const Text('Excluir despesa'),
      content: Text('Deseja excluir "${expense.title}"?'),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext, false),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(
            backgroundColor: Theme.of(dialogContext).colorScheme.error,
            foregroundColor: Theme.of(dialogContext).colorScheme.onError,
          ),
          onPressed: () => Navigator.pop(dialogContext, true),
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
    return ExpenseDeleteOutcome.deleted;
  }
  return ExpenseDeleteOutcome.cancelled;
}

/// Fluxo colaborativo de exclusão para DESPESAS DE GRUPO:
/// - Se o grupo tiver apenas 1 membro autenticado, exclui após confirmação.
/// - Se o grupo tiver 2+ membros autenticados, exige que TODOS confirmem
///   a exclusão antes de apagar definitivamente.
Future<ExpenseDeleteOutcome> handleGroupExpenseDeletion({
  required BuildContext context,
  required WidgetRef ref,
  required Group group,
  required Expense expense,
  required List<Expense> allGroupExpenses,
}) async {
  final user = ref.read(authStateProvider).value;
  if (user == null) return ExpenseDeleteOutcome.cancelled;

  final requiredMemberIds = group.memberIds.toSet();
  final needsConsensus = requiredMemberIds.length > 1;
  final syncService = ref.read(receiptSyncServiceProvider);
  final expenseRepo = ref.read(expenseRepositoryProvider);

  List<Expense> resolveTargets(String scope) {
    if (scope == 'all' &&
        expense.isInstallment &&
        expense.installmentGroupId != null) {
      return allGroupExpenses
          .where((e) => e.installmentGroupId == expense.installmentGroupId)
          .toList();
    }
    return [expense];
  }

  void executeDelete(List<Expense> targets) {
    for (final item in targets) {
      if (item.receiptStorageKey != null &&
          item.receiptStorageKey!.isNotEmpty) {
        unawaited(syncService.enqueueDelete(item.receiptStorageKey!));
      }
    }
    if (targets.length == 1) {
      expenseRepo.deleteExpense(
        ownerId: user.uid,
        groupId: group.id,
        expenseId: targets.first.id,
      );
    } else {
      expenseRepo.deleteExpensesBatch(
        ownerId: user.uid,
        groupId: group.id,
        expenseIds: targets.map((e) => e.id).toList(),
      );
    }
  }

  // ── Caso 1: Já existe pedido de exclusão pendente ──
  final existingReq = expense.deletionRequest;
  if (existingReq != null) {
    final alreadyApproved = existingReq.isApprovedBy(user.uid);
    final approvedCount = requiredMemberIds
        .where(existingReq.isApprovedBy)
        .length;
    final pendingNames = existingReq
        .pendingMemberIds(requiredMemberIds)
        .map(group.memberName)
        .join(', ');
    final requesterName = group.memberName(existingReq.requestedBy);

    final action = await showDialog<String>(
      context: context,
      builder: (dialogContext) {
        final theme = Theme.of(dialogContext);
        return AlertDialog(
          icon: Icon(
            Icons.how_to_vote_outlined,
            color: theme.colorScheme.primary,
            size: 28,
          ),
          title: const Text('Confirmação de exclusão no grupo'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '$requesterName solicitou a exclusão de "${expense.title}"'
                '${existingReq.scope == 'all' ? ' (todas as parcelas)' : ''}.',
              ),
              const SizedBox(height: 10),
              Text(
                'Confirmações: $approvedCount de ${requiredMemberIds.length}',
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
              if (pendingNames.isNotEmpty) ...[
                const SizedBox(height: 4),
                Text(
                  'Aguardando: $pendingNames',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, 'close'),
              child: const Text('Fechar'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, 'reject'),
              child: const Text('Cancelar pedido'),
            ),
            if (!alreadyApproved)
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: theme.colorScheme.error,
                  foregroundColor: theme.colorScheme.onError,
                ),
                onPressed: () => Navigator.pop(dialogContext, 'approve'),
                child: const Text('Confirmar exclusão'),
              ),
          ],
        );
      },
    );

    if (action == 'reject') {
      final targets = resolveTargets(existingReq.scope);
      expenseRepo.setGroupDeletionRequestBatch(
        groupId: group.id,
        expenseIds: targets.map((e) => e.id).toList(),
        request: null,
      );
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Pedido de exclusão cancelado.')),
        );
      }
      return ExpenseDeleteOutcome.requestRejected;
    }

    if (action == 'approve') {
      final updated = existingReq.withApproval(user.uid);
      final targets = resolveTargets(existingReq.scope);
      if (updated.isUnanimouslyApproved(requiredMemberIds)) {
        executeDelete(targets);
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Todos confirmaram! Despesa excluída do grupo.'),
            ),
          );
        }
        return ExpenseDeleteOutcome.deleted;
      } else {
        expenseRepo.setGroupDeletionRequestBatch(
          groupId: group.id,
          expenseIds: targets.map((e) => e.id).toList(),
          request: updated,
        );
        final count = requiredMemberIds.where(updated.isApprovedBy).length;
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                'Confirmação registrada ($count/${requiredMemberIds.length}).',
              ),
            ),
          );
        }
        return ExpenseDeleteOutcome.approvalRecorded;
      }
    }

    return ExpenseDeleteOutcome.cancelled;
  }

  // ── Caso 2: Novo pedido de exclusão (ou exclusão direta se grupo só tem 1 membro) ──
  String? chosenScope;
  if (expense.isInstallment && expense.installmentGroupId != null) {
    final siblings = resolveTargets('all');
    chosenScope = await showDialog<String>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Excluir compra parcelada'),
        content: Text(
          '"${expense.title}" (${expense.installmentLabel}) faz parte de uma compra em ${expense.installmentTotal}x.'
          '${needsConsensus ? '\n\nTodos os ${requiredMemberIds.length} membros do grupo precisarão confirmar a exclusão.' : ''}',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Cancelar'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, 'single'),
            child: const Text('Só esta parcela'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, 'all'),
            child: Text('Todas (${siblings.length})'),
          ),
        ],
      ),
    );
  } else {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(
          needsConsensus ? 'Solicitar exclusão no grupo' : 'Excluir despesa',
        ),
        content: Text(
          needsConsensus
              ? 'Para excluir "${expense.title}", todos os ${requiredMemberIds.length} membros do grupo precisam confirmar. Deseja iniciar o pedido de exclusão?'
              : 'Deseja excluir "${expense.title}" do grupo?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Theme.of(dialogContext).colorScheme.error,
              foregroundColor: Theme.of(dialogContext).colorScheme.onError,
            ),
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(needsConsensus ? 'Solicitar exclusão' : 'Excluir'),
          ),
        ],
      ),
    );
    if (confirmed == true) chosenScope = 'single';
  }

  if (chosenScope == null) return ExpenseDeleteOutcome.cancelled;

  final targets = resolveTargets(chosenScope);
  if (!needsConsensus) {
    executeDelete(targets);
    return ExpenseDeleteOutcome.deleted;
  }

  final request = ExpenseDeletionRequest(
    requestedBy: user.uid,
    approvals: {user.uid},
    scope: chosenScope,
  );
  expenseRepo.setGroupDeletionRequestBatch(
    groupId: group.id,
    expenseIds: targets.map((e) => e.id).toList(),
    request: request,
  );

  if (context.mounted) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'Pedido de exclusão enviado (1/${requiredMemberIds.length}). Aguardando os demais membros.',
        ),
      ),
    );
  }
  return ExpenseDeleteOutcome.deletionRequested;
}
