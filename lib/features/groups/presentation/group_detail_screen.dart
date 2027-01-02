import 'dart:async';

import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/location/location_providers.dart';
import '../../../core/security/group_vault_service.dart';
import '../../../core/security/personal_vault_service.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/balance_calculator.dart';
import '../../../core/utils/currency_utils.dart';
import '../../auth/presentation/auth_providers.dart';
import '../../expenses/domain/expense.dart';
import '../../expenses/presentation/expense_category_ui.dart';
import '../../expenses/presentation/expense_delete_helper.dart';
import '../../expenses/presentation/expense_detail_screen.dart';
import '../../expenses/presentation/expense_form_screen.dart';
import '../../expenses/presentation/expense_providers.dart';
import '../../payment_methods/domain/payment_method.dart';
import '../../payment_methods/presentation/payment_method_providers.dart';
import '../data/group_repository.dart';
import '../domain/group.dart';
import '../domain/group_expense_grouping.dart';
import '../domain/settlement.dart';
import 'group_providers.dart';
import 'widgets/group_installment_accordion_tile.dart';

class GroupDetailScreen extends ConsumerWidget {
  const GroupDetailScreen({super.key, required this.groupId});

  final String groupId;

  Future<void> _addMemberDialog(
    BuildContext context,
    WidgetRef ref,
    Group group,
  ) async {
    final name = await showDialog<String>(
      context: context,
      builder: (_) => const _AddMemberDialog(),
    );

    if (name != null && name.isNotEmpty) {
      ref
          .read(groupRepositoryProvider)
          .addGuestMember(groupId: group.id, name: name);
    }
  }

  Future<void> _openSettleDialog(
    BuildContext context,
    WidgetRef ref,
    Group group,
    DebtTransfer transfer,
  ) async {
    final user = ref.read(authStateProvider).value;
    if (user == null) return;

    final groupMethods =
        ref.read(groupPaymentMethodsProvider(group.id)).value ??
        const <PaymentMethod>[];

    final settlement = await showDialog<Settlement>(
      context: context,
      builder: (_) => _RecordSettlementDialog(
        group: group,
        transfer: transfer,
        currentUserId: user.uid,
        paymentMethods: groupMethods,
      ),
    );

    if (settlement != null) {
      ref.read(settlementRepositoryProvider).recordSettlement(settlement);
      if (context.mounted) {
        final amountStr = CurrencyUtils.formatCents(settlement.amountInCents);
        final toName = group.memberName(settlement.toMemberId);
        final notePart =
            (settlement.notes != null && settlement.notes!.trim().isNotEmpty)
            ? ' referente a ${settlement.notes!.trim()}'
            : '';
        final shareText =
            'Paguei $amountStr para $toName$notePart (Grupo ${group.name}).';

        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text('Quitação de $amountStr registrada!'),
              action: SnackBarAction(
                label: 'Copiar resumo',
                onPressed: () {
                  Clipboard.setData(ClipboardData(text: shareText));
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Resumo copiado para colar no WhatsApp!'),
                      duration: Duration(seconds: 2),
                    ),
                  );
                },
              ),
            ),
          );
      }
    }
  }

  Future<void> _confirmDeleteGroup(
    BuildContext context,
    WidgetRef ref,
    Group group,
    List<DebtTransfer> openTransfers,
  ) async {
    if (openTransfers.isNotEmpty) {
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          icon: Icon(
            Icons.block_rounded,
            color: Theme.of(dialogContext).colorScheme.error,
            size: 28,
          ),
          title: const Text('Não é possível excluir o grupo'),
          content: Text(
            'Ainda ${openTransfers.length == 1 ? 'existe 1 conta em aberto' : 'existem ${openTransfers.length} contas em aberto'} '
            'no grupo "${group.name}". Quite todos os saldos pendentes antes de excluí-lo.',
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Entendi'),
            ),
          ],
        ),
      );
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        final theme = Theme.of(dialogContext);
        return AlertDialog(
          icon: Icon(
            Icons.delete_forever_outlined,
            color: theme.colorScheme.error,
            size: 28,
          ),
          title: Text('Excluir grupo "${group.name}"?'),
          content: const Text(
            'Todas as contas deste grupo estão quitadas. Esta ação é permanente e removerá o grupo para todos os membros.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancelar'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: theme.colorScheme.error,
                foregroundColor: theme.colorScheme.onError,
              ),
              onPressed: () => Navigator.pop(dialogContext, true),
              child: const Text('Excluir grupo'),
            ),
          ],
        );
      },
    );

    if (confirmed == true) {
      ref.read(groupRepositoryProvider).deleteGroup(group.id);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Grupo "${group.name}" excluído.')),
        );
        context.pop();
      }
    }
  }

  Future<void> _confirmDeleteSettlement(
    BuildContext context,
    WidgetRef ref,
    Group group,
    Settlement settlement,
  ) async {
    final fromName = group.memberName(settlement.fromMemberId);
    final toName = group.memberName(settlement.toMemberId);

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Estornar quitação'),
        content: Text(
          'Deseja remover o pagamento de ${CurrencyUtils.formatCents(settlement.amountInCents)} '
          '($fromName → $toName)? O saldo do grupo será recalculado.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Estornar'),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      ref
          .read(settlementRepositoryProvider)
          .deleteSettlement(groupId: group.id, settlementId: settlement.id);
    }
  }

  Future<void> _openUnlockGroupDialog(
    BuildContext context,
    WidgetRef ref,
    Group group,
    String currentUserId,
  ) async {
    final controller = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Inserir chave do grupo'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Peça ao criador do grupo para tocar em "Copiar convite" e cole o texto completo abaixo (CODIGO.CHAVE).',
            ),
            const SizedBox(height: 12),
            TextField(
              controller: controller,
              autofocus: true,
              decoration: const InputDecoration(
                labelText: 'Convite completo do grupo',
                hintText: 'Ex: XPAHFS.abc123...',
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: const Text('Desbloquear'),
          ),
        ],
      ),
    );

    if (confirmed != true || controller.text.trim().isEmpty) {
      controller.dispose();
      return;
    }

    try {
      await GroupVaultService().unlockGroupWithInvite(
        uid: currentUserId,
        groupId: group.id,
        expectedInviteCode: group.inviteCode,
        keyCheck: group.keyCheck,
        rawInviteInput: controller.text,
      );
      ref.invalidate(groupExpensesProvider(group.id));
      ref.invalidate(groupPaymentMethodsProvider(group.id));
      ref.invalidate(unencryptedGroupExpensesCountProvider(group.id));
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Grupo desbloqueado! Carregando despesas...'),
          ),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('$e'),
            backgroundColor: Theme.of(context).colorScheme.error,
          ),
        );
      }
    } finally {
      controller.dispose();
    }
  }

  Future<void> _confirmLeaveGroup(
    BuildContext context,
    WidgetRef ref,
    Group group,
    String currentUserId,
    int myNetBalanceCents,
  ) async {
    if (myNetBalanceCents != 0) {
      final status = myNetBalanceCents > 0
          ? 'você ainda tem ${CurrencyUtils.formatCents(myNetBalanceCents)} a receber'
          : 'você ainda deve ${CurrencyUtils.formatCents(myNetBalanceCents.abs())}';
      await showDialog<void>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Não é possível sair agora'),
          content: Text(
            'Para sair de "${group.name}", seu saldo no grupo precisa estar quitado. No momento $status.',
          ),
          actions: [
            FilledButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Entendi'),
            ),
          ],
        ),
      );
      return;
    }

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Sair do grupo'),
        content: Text(
          'Deseja realmente sair de "${group.name}"? Você deixará de ver as despesas deste grupo até receber um novo convite.',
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
            child: const Text('Sair do grupo'),
          ),
        ],
      ),
    );

    if (confirmed != true) return;

    try {
      await ref
          .read(groupRepositoryProvider)
          .leaveGroup(groupId: group.id, userId: currentUserId);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Você saiu do grupo "${group.name}".')),
        );
        context.go('/home');
      }
    } on GroupActionException catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(e.message),
            backgroundColor: Theme.of(context).colorScheme.error,
          ),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Erro ao sair do grupo: $e')),
        );
      }
    }
  }

  Future<void> _openGuestActionsSheet({
    required BuildContext context,
    required WidgetRef ref,
    required Group group,
    required GroupMember guest,
    required int guestBalanceCents,
    required String? currentUserId,
  }) async {
    final realMembers = group.realMembers;
    final action = await showModalBottomSheet<String>(
      context: context,
      useSafeArea: true,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                guest.name,
                style: Theme.of(sheetContext).textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Participante adicionado manualmente (sem conta vinculada).',
                style: Theme.of(sheetContext).textTheme.bodySmall?.copyWith(
                  color: Theme.of(sheetContext).colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 12),
              if (realMembers.isNotEmpty)
                ListTile(
                  leading: const Icon(Icons.swap_horiz_rounded),
                  title: const Text('Substituir por membro do grupo'),
                  subtitle: const Text(
                    'Transfere todas as despesas, divisões, quitações e cartões para um membro com conta.',
                  ),
                  onTap: () => Navigator.pop(sheetContext, 'merge'),
                ),
              ListTile(
                leading: Icon(
                  Icons.person_remove_outlined,
                  color: Theme.of(sheetContext).colorScheme.error,
                ),
                title: Text(
                  'Remover convidado',
                  style: TextStyle(
                    color: Theme.of(sheetContext).colorScheme.error,
                  ),
                ),
                subtitle: Text(
                  guestBalanceCents == 0
                      ? 'Remove este participante manual do grupo.'
                      : 'Saldo pendente de ${CurrencyUtils.formatCents(guestBalanceCents.abs())} — substitua por um membro ou quite antes de remover.',
                ),
                onTap: () => Navigator.pop(sheetContext, 'remove'),
              ),
            ],
          ),
        ),
      ),
    );

    if (action == null || !context.mounted) return;

    if (action == 'merge') {
      if (currentUserId == null) return;
      final target = await showDialog<GroupMember>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: Text('Substituir "${guest.name}" por:'),
          content: SizedBox(
            width: 360,
            child: ListView.separated(
              shrinkWrap: true,
              itemCount: realMembers.length,
              separatorBuilder: (_, _) => const Divider(height: 1),
              itemBuilder: (_, index) {
                final member = realMembers[index];
                return ListTile(
                  leading: const Icon(Icons.verified_user_outlined),
                  title: Text(member.name),
                  subtitle: member.email != null ? Text(member.email!) : null,
                  onTap: () => Navigator.pop(dialogContext, member),
                );
              },
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Cancelar'),
            ),
          ],
        ),
      );

      if (target == null || !context.mounted) return;

      final messenger = ScaffoldMessenger.of(context);
      final errorColor = Theme.of(context).colorScheme.error;
      messenger.showSnackBar(
        SnackBar(
          content: Text(
            'Transferindo contas de "${guest.name}" para "${target.name}"...',
          ),
        ),
      );

      try {
        final res = await ref
            .read(groupRepositoryProvider)
            .mergeGuestIntoMember(
              groupId: group.id,
              guestId: guest.id,
              targetMemberId: target.id,
              targetMemberName: target.name,
              actorUserId: currentUserId,
            );
        messenger.hideCurrentSnackBar();
        messenger.showSnackBar(
          SnackBar(
            content: Text(
              '"${guest.name}" substituído por "${target.name}" (${res.expensesUpdated} despesa(s), ${res.settlementsUpdated} quitação(ões), ${res.methodsUpdated} cartão(ões)).',
            ),
          ),
        );
      } catch (e) {
        messenger.hideCurrentSnackBar();
        messenger.showSnackBar(
          SnackBar(
            content: Text('Erro ao substituir convidado: $e'),
            backgroundColor: errorColor,
          ),
        );
      }
      return;
    }

    if (action == 'remove') {
      if (guestBalanceCents != 0) {
        await showDialog<void>(
          context: context,
          builder: (dialogContext) => AlertDialog(
            title: const Text('Não é possível remover'),
            content: Text(
              '"${guest.name}" ainda possui saldo pendente de ${CurrencyUtils.formatCents(guestBalanceCents.abs())}. Use "Substituir por membro do grupo" ou quite as pendências antes de remover.',
            ),
            actions: [
              FilledButton(
                onPressed: () => Navigator.pop(dialogContext),
                child: const Text('Entendi'),
              ),
            ],
          ),
        );
        return;
      }

      final confirmed = await showDialog<bool>(
        context: context,
        builder: (dialogContext) => AlertDialog(
          title: const Text('Remover convidado'),
          content: Text(
            'Deseja remover "${guest.name}" da lista de participantes deste grupo?',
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
              child: const Text('Remover'),
            ),
          ],
        ),
      );

      if (confirmed != true) return;
      try {
        await ref
            .read(groupRepositoryProvider)
            .removeGuestMember(groupId: group.id, guestId: guest.id);
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('"${guest.name}" removido do grupo.')),
          );
        }
      } catch (e) {
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Erro ao remover convidado: $e')),
          );
        }
      }
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final groupAsync = ref.watch(groupByIdProvider(groupId));
    final expensesAsync = ref.watch(groupExpensesProvider(groupId));
    final settlementsAsync = ref.watch(groupSettlementsProvider(groupId));
    final unencryptedCount =
        ref.watch(unencryptedGroupExpensesCountProvider(groupId)).value ?? 0;
    final theme = Theme.of(context);
    final financialColors = theme.extension<FinancialColors>();
    final dateFormat = DateFormat('dd/MM/yyyy');

    return groupAsync.when(
      loading: () =>
          const Scaffold(body: Center(child: CircularProgressIndicator())),
      error: (error, _) => Scaffold(
        appBar: AppBar(title: const Text('Grupo')),
        body: Center(child: Text('Erro ao carregar grupo: $error')),
      ),
      data: (group) {
        if (group == null) {
          return Scaffold(
            appBar: AppBar(title: const Text('Grupo')),
            body: const Center(child: Text('Grupo não encontrado.')),
          );
        }

        final expenses = expensesAsync.value ?? const <Expense>[];
        final settlements = settlementsAsync.value ?? const <Settlement>[];

        final totalGroupCents = expenses.fold<int>(
          0,
          (sum, e) => sum + e.totalAmountInCents,
        );

        final netBalances = BalanceCalculator.calculateNetBalances(
          memberIds: group.members.keys.toList(),
          entries: expenses
              .map(
                (e) => ExpenseBalanceEntry(
                  paidByUserId: e.paidByUserId,
                  totalAmountInCents: e.totalAmountInCents,
                  splits: e.splits,
                ),
              )
              .toList(),
          settlements: settlements
              .map(
                (s) => SettlementBalanceEntry(
                  fromMemberId: s.fromMemberId,
                  toMemberId: s.toMemberId,
                  amountInCents: s.amountInCents,
                ),
              )
              .toList(),
        );

        final simplifiedTransfers = BalanceCalculator.simplifyDebts(
          netBalances,
        );
        final currentUserId = ref.watch(authStateProvider).value?.uid;
        final isCreator =
            currentUserId != null && group.createdBy == currentUserId;
        final groupKey = PersonalVaultSession.instance.groupKeyFor(group.id);
        final isLockedGroup = group.encEnabled && groupKey == null;
        final myNetBalanceCents = currentUserId != null
            ? (netBalances[currentUserId] ?? 0)
            : 0;

        return Scaffold(
          appBar: AppBar(
            title: Text(group.name),
            actions: [
              IconButton(
                tooltip: 'Formas de pagamento do grupo',
                icon: const Icon(Icons.credit_card_rounded),
                onPressed: () =>
                    context.push('/groups/${group.id}/payment-methods'),
              ),
              IconButton(
                tooltip: 'Adicionar participante',
                icon: const Icon(Icons.person_add_outlined),
                onPressed: () => _addMemberDialog(context, ref, group),
              ),
              if (isCreator)
                IconButton(
                  tooltip: 'Excluir grupo',
                  icon: Icon(
                    Icons.delete_outline_rounded,
                    color: simplifiedTransfers.isEmpty
                        ? theme.colorScheme.error
                        : theme.colorScheme.onSurfaceVariant,
                  ),
                  onPressed: () => _confirmDeleteGroup(
                    context,
                    ref,
                    group,
                    simplifiedTransfers,
                  ),
                )
              else if (currentUserId != null)
                IconButton(
                  tooltip: 'Sair do grupo',
                  icon: Icon(
                    Icons.exit_to_app_rounded,
                    color: myNetBalanceCents == 0
                        ? theme.colorScheme.error
                        : theme.colorScheme.onSurfaceVariant,
                  ),
                  onPressed: () => _confirmLeaveGroup(
                    context,
                    ref,
                    group,
                    currentUserId,
                    myNetBalanceCents,
                  ),
                ),
            ],
          ),
          floatingActionButton: isLockedGroup
              ? null
              : FloatingActionButton.extended(
                  onPressed: () => context.push(
                    '/expense-form',
                    extra: ExpenseFormArgs(group: group),
                  ),
                  icon: const Icon(Icons.add),
                  label: const Text('Nova despesa'),
                ),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
            children: [
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Total do grupo',
                        style: theme.textTheme.labelMedium?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                      Text(
                        CurrencyUtils.formatCents(totalGroupCents),
                        style: theme.textTheme.headlineSmall?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 10),
                      if (isLockedGroup && currentUserId != null)
                        Container(
                          width: double.infinity,
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                            color: theme.colorScheme.errorContainer,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Icon(
                                    Icons.lock_outline_rounded,
                                    size: 18,
                                    color: theme.colorScheme.onErrorContainer,
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    child: Text(
                                      'Grupo criptografado sem chave neste dispositivo',
                                      style: theme.textTheme.titleSmall
                                          ?.copyWith(
                                            fontWeight: FontWeight.bold,
                                            color: theme
                                                .colorScheme
                                                .onErrorContainer,
                                          ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              Text(
                                'Para ver as despesas criptografadas e lançar novas contas com segurança, cole o convite completo (CODIGO.CHAVE) enviado pelo criador.',
                                style: theme.textTheme.bodySmall?.copyWith(
                                  color: theme.colorScheme.onErrorContainer,
                                ),
                              ),
                              const SizedBox(height: 10),
                              FilledButton.icon(
                                onPressed: () => _openUnlockGroupDialog(
                                  context,
                                  ref,
                                  group,
                                  currentUserId,
                                ),
                                icon: const Icon(Icons.key_rounded, size: 18),
                                label: const Text('Inserir chave do grupo'),
                              ),
                            ],
                          ),
                        )
                      else
                        Builder(
                          builder: (context) {
                            final hasE2e = groupKey != null;

                            return Wrap(
                              spacing: 8,
                              runSpacing: 8,
                              children: [
                                ActionChip(
                                  avatar: Icon(
                                    hasE2e
                                        ? Icons.lock_rounded
                                        : Icons.copy_rounded,
                                    size: 16,
                                  ),
                                  label: Text(
                                    hasE2e
                                        ? 'Copiar convite (${group.inviteCode})'
                                        : 'Código: ${group.inviteCode}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  onPressed: () {
                                    final textToCopy = hasE2e
                                        ? GroupVaultService.formatEncryptedInvite(
                                            inviteCode: group.inviteCode,
                                            groupKey: groupKey,
                                          )
                                        : group.inviteCode;
                                    Clipboard.setData(
                                      ClipboardData(text: textToCopy),
                                    );
                                    ScaffoldMessenger.of(context).showSnackBar(
                                      SnackBar(
                                        content: Text(
                                          hasE2e
                                              ? 'Convite completo copiado! Envie o texto inteiro para o participante colar.'
                                              : 'Código de convite copiado!',
                                        ),
                                      ),
                                    );
                                  },
                                ),
                                if (!group.encEnabled &&
                                    !hasE2e &&
                                    currentUserId != null)
                                  ActionChip(
                                    avatar: const Icon(
                                      Icons.enhanced_encryption_outlined,
                                      size: 16,
                                    ),
                                    label: const Text(
                                      'Criptografar grupo',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    onPressed: () async {
                                      final messenger = ScaffoldMessenger.of(
                                        context,
                                      );
                                      messenger.showSnackBar(
                                        const SnackBar(
                                          content: Text(
                                            'Ativando criptografia e migrando despesas do grupo...',
                                          ),
                                        ),
                                      );
                                      try {
                                        final res = await GroupVaultService()
                                            .migrateExistingGroup(
                                              uid: currentUserId,
                                              groupId: group.id,
                                            );
                                        final invite =
                                            GroupVaultService.formatEncryptedInvite(
                                              inviteCode: group.inviteCode,
                                              groupKey: res.groupKey,
                                            );
                                        await Clipboard.setData(
                                          ClipboardData(text: invite),
                                        );
                                        messenger.hideCurrentSnackBar();
                                        messenger.showSnackBar(
                                          SnackBar(
                                            content: Text(
                                              'Grupo criptografado (${res.migratedDocs} registro(s))! Novo convite copiado.',
                                            ),
                                          ),
                                        );
                                      } catch (e) {
                                        messenger.hideCurrentSnackBar();
                                        messenger.showSnackBar(
                                          SnackBar(
                                            content: Text(
                                              'Erro ao criptografar grupo: $e',
                                            ),
                                          ),
                                        );
                                      }
                                    },
                                  ),
                                if (hasE2e &&
                                    unencryptedCount > 0 &&
                                    currentUserId != null)
                                  ActionChip(
                                    avatar: const Icon(
                                      Icons.shield_outlined,
                                      size: 16,
                                    ),
                                    label: Text(
                                      'Criptografar pendentes ($unencryptedCount)',
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                    onPressed: () async {
                                      final messenger = ScaffoldMessenger.of(
                                        context,
                                      );
                                      messenger.showSnackBar(
                                        const SnackBar(
                                          content: Text(
                                            'Criptografando registros pendentes com a chave do grupo...',
                                          ),
                                        ),
                                      );
                                      try {
                                        final res = await GroupVaultService()
                                            .migrateExistingGroup(
                                              uid: currentUserId,
                                              groupId: group.id,
                                            );
                                        messenger.hideCurrentSnackBar();
                                        messenger.showSnackBar(
                                          SnackBar(
                                            content: Text(
                                              '${res.migratedDocs} registro(s) criptografado(s) com sucesso!',
                                            ),
                                          ),
                                        );
                                      } catch (e) {
                                        messenger.hideCurrentSnackBar();
                                        messenger.showSnackBar(
                                          SnackBar(
                                            content: Text(
                                              'Erro ao criptografar pendentes: $e',
                                            ),
                                          ),
                                        );
                                      }
                                    },
                                  ),
                              ],
                            );
                          },
                        ),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 8,
                        runSpacing: 6,
                        children: group.sortedMembers.map((member) {
                          if (member.isGuest) {
                            return InputChip(
                              visualDensity: VisualDensity.compact,
                              avatar: const Icon(
                                Icons.person_outline,
                                size: 16,
                              ),
                              label: Text(member.name),
                              tooltip: 'Toque para substituir ou remover convidado',
                              onPressed: () => _openGuestActionsSheet(
                                context: context,
                                ref: ref,
                                group: group,
                                guest: member,
                                guestBalanceCents: netBalances[member.id] ?? 0,
                                currentUserId: currentUserId,
                              ),
                            );
                          }
                          return Chip(
                            visualDensity: VisualDensity.compact,
                            avatar: const Icon(
                              Icons.verified_user_outlined,
                              size: 16,
                            ),
                            label: Text(member.name),
                          );
                        }).toList(),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),

              // Saldos e Acertos sugeridos com botão Quitar
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Saldos do Grupo',
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 10),
                      ...group.sortedMembers.map((member) {
                        final balance = netBalances[member.id] ?? 0;
                        final color = balance > 0
                            ? (financialColors?.positive ?? Colors.green)
                            : balance < 0
                            ? (financialColors?.negative ?? Colors.red)
                            : (financialColors?.neutral ?? Colors.grey);

                        final label = balance > 0
                            ? 'Recebe ${CurrencyUtils.formatCents(balance)}'
                            : balance < 0
                            ? 'Deve ${CurrencyUtils.formatCents(balance.abs())}'
                            : 'Quitado';

                        return Padding(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text(member.name),
                              Text(
                                label,
                                style: TextStyle(
                                  fontWeight: FontWeight.w600,
                                  color: color,
                                ),
                              ),
                            ],
                          ),
                        );
                      }),
                      if (simplifiedTransfers.isNotEmpty) ...[
                        const Divider(height: 24),
                        Text(
                          'Acertos sugeridos',
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 8),
                        ...simplifiedTransfers.map(
                          (transfer) => Padding(
                            padding: const EdgeInsets.symmetric(vertical: 4),
                            child: Row(
                              children: [
                                Icon(
                                  Icons.arrow_forward_rounded,
                                  size: 18,
                                  color: theme.colorScheme.primary,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    '${group.memberName(transfer.fromMemberId)} paga '
                                    '${CurrencyUtils.formatCents(transfer.amountInCents)} para '
                                    '${group.memberName(transfer.toMemberId)}',
                                  ),
                                ),
                                const SizedBox(width: 8),
                                FilledButton.tonal(
                                  onPressed: () => _openSettleDialog(
                                    context,
                                    ref,
                                    group,
                                    transfer,
                                  ),
                                  style: FilledButton.styleFrom(
                                    visualDensity: VisualDensity.compact,
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 12,
                                      vertical: 6,
                                    ),
                                  ),
                                  child: const Text('Quitar'),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ] else if (expenses.isNotEmpty) ...[
                        const Divider(height: 24),
                        Row(
                          children: [
                            Icon(
                              Icons.check_circle_outline_rounded,
                              size: 18,
                              color: financialColors?.positive ?? Colors.green,
                            ),
                            const SizedBox(width: 8),
                            Text(
                              'Todas as contas deste grupo estão quitadas!',
                              style: theme.textTheme.bodySmall?.copyWith(
                                fontWeight: FontWeight.w600,
                                color:
                                    financialColors?.positive ?? Colors.green,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ],
                  ),
                ),
              ),

              // Histórico de Quitações (aparece quando houver registros)
              if (settlements.isNotEmpty) ...[
                const SizedBox(height: 16),
                Card(
                  child: ExpansionTile(
                    initiallyExpanded: false,
                    leading: Icon(
                      Icons.handshake_outlined,
                      color: financialColors?.positive ?? Colors.green,
                    ),
                    title: Text(
                      'Quitações registradas (${settlements.length})',
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    children: settlements.map((settlement) {
                      final fromName = group.memberName(
                        settlement.fromMemberId,
                      );
                      final toName = group.memberName(settlement.toMemberId);
                      final subtitleParts = <String>[
                        dateFormat.format(settlement.date),
                        if (settlement.paymentMethodName != null)
                          settlement.paymentMethodName!,
                        if (settlement.notes != null &&
                            settlement.notes!.isNotEmpty)
                          settlement.notes!,
                      ];

                      return ListTile(
                        dense: true,
                        title: Text('$fromName pagou para $toName'),
                        subtitle: Text(subtitleParts.join(' • ')),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              CurrencyUtils.formatCents(
                                settlement.amountInCents,
                              ),
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.bold,
                                color:
                                    financialColors?.positive ?? Colors.green,
                              ),
                            ),
                            IconButton(
                              tooltip: 'Estornar quitação',
                              icon: const Icon(Icons.undo_rounded, size: 18),
                              onPressed: () => _confirmDeleteSettlement(
                                context,
                                ref,
                                group,
                                settlement,
                              ),
                            ),
                          ],
                        ),
                      );
                    }).toList(),
                  ),
                ),
              ],
              const SizedBox(height: 20),

              Builder(
                builder: (context) {
                  final groupedItems = GroupExpenseGrouper.group(expenses);
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text(
                        'Despesas (${groupedItems.length})',
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      const SizedBox(height: 10),
                      if (groupedItems.isEmpty)
                        Card(
                          child: Padding(
                            padding: const EdgeInsets.all(24),
                            child: Text(
                              'Nenhuma despesa lançada neste grupo ainda. Toque em "Nova despesa" para dividir o primeiro gasto.',
                              textAlign: TextAlign.center,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                        )
                      else
                        Card(
                          clipBehavior: Clip.antiAlias,
                          child: Column(
                            children: [
                              for (var i = 0; i < groupedItems.length; i++) ...[
                                if (i > 0)
                                  Divider(
                                    height: 1,
                                    color: AppTheme.stripeDividerColor(
                                      theme.brightness,
                                    ),
                                  ),
                                Builder(
                                  builder: (context) {
                                    final listItem = groupedItems[i];
                                    if (listItem is InstallmentGroupExpenseItem) {
                                      return GroupInstallmentAccordionTile(
                                        key: ValueKey(
                                          'inst_${listItem.installmentGroupId}',
                                        ),
                                        item: listItem,
                                        group: group,
                                        isStriped: i.isOdd,
                                        onOpenPurchaseDetails: () =>
                                            context.push(
                                              '/expense-detail',
                                              extra: ExpenseDetailArgs(
                                                expense: listItem
                                                    .representativeExpense,
                                                group: group,
                                              ),
                                            ),
                                        onOpenInstallmentDetails: (inst) =>
                                            context.push(
                                              '/expense-detail',
                                              extra: ExpenseDetailArgs(
                                                expense: inst,
                                                group: group,
                                              ),
                                            ),
                                        onEditInstallment: (inst) =>
                                            context.push(
                                              '/expense-form',
                                              extra: ExpenseFormArgs(
                                                group: group,
                                                existing: inst,
                                              ),
                                            ),
                                        onDeleteInstallment: (inst) =>
                                            handleGroupExpenseDeletion(
                                              context: context,
                                              ref: ref,
                                              group: group,
                                              expense: inst,
                                              allGroupExpenses: expenses,
                                            ),
                                      );
                                    }

                                    final expense =
                                        (listItem as SingleGroupExpenseItem)
                                            .expense;
                                    final isStriped = i.isOdd;
                                    final isDark =
                                        theme.brightness == Brightness.dark;
                                    final rowBgColor = isStriped
                                        ? AppTheme.stripeColor(theme.brightness)
                                        : theme.colorScheme.surface;
                                    final statusBorderColor =
                                        AppTheme.expenseStatusBorderColor(
                                          isPaid: expense.isPaid,
                                          isInstallment: expense.isInstallment,
                                          brightness: theme.brightness,
                                        );
                                    final payerName = group.memberName(
                                      expense.paidByUserId,
                                    );
                                    final subtitle = [
                                      'Pago por $payerName',
                                      if (expense.isInstallment)
                                        'Parcela ${expense.installmentLabel}',
                                      expense.splitType.label,
                                      dateFormat.format(expense.date),
                                      if (expense.paymentMethodName != null)
                                        expense.paymentMethodName!,
                                    ].join(' • ');

                                    return Material(
                                      color: rowBgColor,
                                      child: InkWell(
                                        onTap: () => context.push(
                                          '/expense-detail',
                                          extra: ExpenseDetailArgs(
                                            expense: expense,
                                            group: group,
                                          ),
                                        ),
                                        child: Container(
                                          decoration: BoxDecoration(
                                            border: Border(
                                              left: BorderSide(
                                                color: statusBorderColor,
                                                width: 4,
                                              ),
                                            ),
                                          ),
                                          padding: const EdgeInsets.fromLTRB(
                                            10,
                                            12,
                                            6,
                                            12,
                                          ),
                                          child: Row(
                                            crossAxisAlignment:
                                                CrossAxisAlignment.start,
                                    children: [
                                      Container(
                                        width: 38,
                                        height: 38,
                                        decoration: BoxDecoration(
                                          color: statusBorderColor.withValues(
                                            alpha: isDark ? 0.22 : 0.15,
                                          ),
                                          borderRadius: BorderRadius.circular(
                                            10,
                                          ),
                                        ),
                                        child: Icon(
                                          expense.categoryIcon,
                                          size: 20,
                                          color: statusBorderColor,
                                        ),
                                      ),
                                      const SizedBox(width: 12),
                                      Expanded(
                                        child: Column(
                                          crossAxisAlignment:
                                              CrossAxisAlignment.start,
                                          children: [
                                            Row(
                                              children: [
                                                Expanded(
                                                  child: Text(
                                                    expense.title,
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: theme
                                                        .textTheme
                                                        .bodyMedium
                                                        ?.copyWith(
                                                          fontWeight:
                                                              FontWeight.w700,
                                                        ),
                                                  ),
                                                ),
                                                if (expense.isInstallment)
                                                  Container(
                                                    margin:
                                                        const EdgeInsets.only(
                                                          left: 6,
                                                        ),
                                                    padding:
                                                        const EdgeInsets.symmetric(
                                                          horizontal: 6,
                                                          vertical: 2,
                                                        ),
                                                    decoration: BoxDecoration(
                                                      color: theme
                                                          .colorScheme
                                                          .secondaryContainer,
                                                      borderRadius:
                                                          BorderRadius.circular(
                                                            8,
                                                          ),
                                                    ),
                                                    child: Text(
                                                      expense.installmentLabel!,
                                                      style: theme
                                                          .textTheme
                                                          .labelSmall
                                                          ?.copyWith(
                                                            fontWeight:
                                                                FontWeight.bold,
                                                            color: theme
                                                                .colorScheme
                                                                .onSecondaryContainer,
                                                          ),
                                                    ),
                                                  ),
                                                const SizedBox(width: 8),
                                                Container(
                                                  padding:
                                                      const EdgeInsets.symmetric(
                                                        horizontal: 8,
                                                        vertical: 3,
                                                      ),
                                                  decoration: BoxDecoration(
                                                    color:
                                                        AppTheme.amountPillColor(
                                                          theme.brightness,
                                                        ),
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                          8,
                                                        ),
                                                  ),
                                                  child: Text(
                                                    CurrencyUtils.formatCents(
                                                      expense
                                                          .totalAmountInCents,
                                                    ),
                                                    maxLines: 1,
                                                    style: theme
                                                        .textTheme
                                                        .bodyMedium
                                                        ?.copyWith(
                                                          fontWeight:
                                                              FontWeight.w800,
                                                          fontFeatures: const [
                                                            FontFeature.tabularFigures(),
                                                          ],
                                                        ),
                                                  ),
                                                ),
                                              ],
                                            ),
                                            const SizedBox(height: 3),
                                            Text(
                                              subtitle,
                                              maxLines: 2,
                                              overflow: TextOverflow.ellipsis,
                                              style: theme.textTheme.bodySmall
                                                  ?.copyWith(
                                                    color: theme
                                                        .colorScheme
                                                        .onSurfaceVariant,
                                                  ),
                                            ),
                                            if (expense.hasLocation)
                                              Padding(
                                                padding: const EdgeInsets.only(
                                                  top: 4,
                                                ),
                                                child: InkWell(
                                                  borderRadius:
                                                      BorderRadius.circular(6),
                                                  onTap: () => ref
                                                      .read(
                                                        locationServiceProvider,
                                                      )
                                                      .openInMaps(
                                                        expense.location!,
                                                      ),
                                                  child: Row(
                                                    mainAxisSize:
                                                        MainAxisSize.min,
                                                    children: [
                                                      Icon(
                                                        expense
                                                                .location!
                                                                .isAddressPending
                                                            ? Icons
                                                                  .gps_fixed_rounded
                                                            : Icons
                                                                  .location_on_outlined,
                                                        size: 14,
                                                        color: theme
                                                            .colorScheme
                                                            .primary,
                                                      ),
                                                      const SizedBox(width: 4),
                                                      Flexible(
                                                        child: Text(
                                                          expense
                                                              .location!
                                                              .displayTitle,
                                                          maxLines: 1,
                                                          overflow: TextOverflow
                                                              .ellipsis,
                                                          style: theme
                                                              .textTheme
                                                              .labelSmall
                                                              ?.copyWith(
                                                                color: theme
                                                                    .colorScheme
                                                                    .primary,
                                                                fontWeight:
                                                                    FontWeight
                                                                        .w600,
                                                              ),
                                                        ),
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                              ),
                                            if (expense.hasDeletionRequest) ...[
                                              const SizedBox(height: 5),
                                              Builder(
                                                builder: (context) {
                                                  final req =
                                                      expense.deletionRequest!;
                                                  final approvedCount = group
                                                      .memberIds
                                                      .where(req.isApprovedBy)
                                                      .length;
                                                  final totalRequired =
                                                      group.memberIds.length;
                                                  return InkWell(
                                                    borderRadius:
                                                        BorderRadius.circular(
                                                          8,
                                                        ),
                                                    onTap: () =>
                                                        handleGroupExpenseDeletion(
                                                          context: context,
                                                          ref: ref,
                                                          group: group,
                                                          expense: expense,
                                                          allGroupExpenses:
                                                              expenses,
                                                        ),
                                                    child: Container(
                                                      padding:
                                                          const EdgeInsets.symmetric(
                                                            horizontal: 8,
                                                            vertical: 3,
                                                          ),
                                                      decoration: BoxDecoration(
                                                        color: theme
                                                            .colorScheme
                                                            .errorContainer,
                                                        borderRadius:
                                                            BorderRadius.circular(
                                                              8,
                                                            ),
                                                      ),
                                                      child: Text(
                                                        'Exclusão pendente ($approvedCount/$totalRequired) · Responder',
                                                        style: theme
                                                            .textTheme
                                                            .labelSmall
                                                            ?.copyWith(
                                                              color: theme
                                                                  .colorScheme
                                                                  .onErrorContainer,
                                                              fontWeight:
                                                                  FontWeight
                                                                      .w800,
                                                            ),
                                                      ),
                                                    ),
                                                  );
                                                },
                                              ),
                                            ],
                                          ],
                                        ),
                                      ),
                                      const SizedBox(width: 2),
                                      Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          IconButton(
                                            tooltip: 'Visualizar detalhes',
                                            visualDensity:
                                                VisualDensity.compact,
                                            constraints: const BoxConstraints(
                                              minWidth: 30,
                                              minHeight: 30,
                                            ),
                                            padding: EdgeInsets.zero,
                                            icon: Icon(
                                              Icons.visibility_outlined,
                                              size: 18,
                                              color: theme.colorScheme.primary,
                                            ),
                                            onPressed: () => context.push(
                                              '/expense-detail',
                                              extra: ExpenseDetailArgs(
                                                expense: expense,
                                                group: group,
                                              ),
                                            ),
                                          ),
                                          IconButton(
                                            tooltip: 'Editar despesa',
                                            visualDensity:
                                                VisualDensity.compact,
                                            constraints: const BoxConstraints(
                                              minWidth: 30,
                                              minHeight: 30,
                                            ),
                                            padding: EdgeInsets.zero,
                                            icon: Icon(
                                              Icons.edit_outlined,
                                              size: 18,
                                              color: theme
                                                  .colorScheme
                                                  .onSurfaceVariant,
                                            ),
                                            onPressed: () => context.push(
                                              '/expense-form',
                                              extra: ExpenseFormArgs(
                                                group: group,
                                                existing: expense,
                                              ),
                                            ),
                                          ),
                                          IconButton(
                                            tooltip: expense.hasDeletionRequest
                                                ? 'Responder pedido de exclusão'
                                                : 'Excluir despesa',
                                            visualDensity:
                                                VisualDensity.compact,
                                            constraints: const BoxConstraints(
                                              minWidth: 30,
                                              minHeight: 30,
                                            ),
                                            padding: EdgeInsets.zero,
                                            icon: Icon(
                                              expense.hasDeletionRequest
                                                  ? Icons.how_to_vote_outlined
                                                  : Icons.delete_outline,
                                              size: 18,
                                              color: theme.colorScheme.error,
                                            ),
                                            onPressed: () =>
                                                handleGroupExpenseDeletion(
                                                  context: context,
                                                  ref: ref,
                                                  group: group,
                                                  expense: expense,
                                                  allGroupExpenses: expenses,
                                                ),
                                          ),
                                        ],
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                      ],
                    ],
                  ),
                ),
                    ],
                  );
                },
              ),
            ],
          ),
        );
      },
    );
  }
}

class _RecordSettlementDialog extends StatefulWidget {
  const _RecordSettlementDialog({
    required this.group,
    required this.transfer,
    required this.currentUserId,
    required this.paymentMethods,
  });

  final Group group;
  final DebtTransfer transfer;
  final String currentUserId;
  final List<PaymentMethod> paymentMethods;

  @override
  State<_RecordSettlementDialog> createState() =>
      _RecordSettlementDialogState();
}

class _RecordSettlementDialogState extends State<_RecordSettlementDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _amountController;
  final _notesController = TextEditingController();
  String? _selectedPaymentMethodId;

  @override
  void initState() {
    super.initState();
    _amountController = TextEditingController(
      text: CurrencyUtils.formatCentsForInput(widget.transfer.amountInCents),
    );
  }

  @override
  void dispose() {
    _amountController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  void _confirm() {
    if (!_formKey.currentState!.validate()) return;

    final amountCents = CurrencyUtils.parseToCents(_amountController.text);
    if (amountCents == null || amountCents <= 0) return;

    PaymentMethod? selectedMethod;
    for (final method in widget.paymentMethods) {
      if (method.id == _selectedPaymentMethodId) {
        selectedMethod = method;
        break;
      }
    }

    Navigator.pop(
      context,
      Settlement(
        id: '',
        groupId: widget.group.id,
        fromMemberId: widget.transfer.fromMemberId,
        toMemberId: widget.transfer.toMemberId,
        amountInCents: amountCents,
        date: DateTime.now(),
        createdBy: widget.currentUserId,
        paymentMethodId: selectedMethod?.id,
        paymentMethodName: selectedMethod?.name,
        notes: _notesController.text.trim(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final fromName = widget.group.memberName(widget.transfer.fromMemberId);
    final toName = widget.group.memberName(widget.transfer.toMemberId);

    return AlertDialog(
      title: const Text('Registrar quitação'),
      content: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                '$fromName pagou para $toName',
                style: Theme.of(context).textTheme.titleSmall
                    ?.copyWith(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _amountController,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(
                  labelText: 'Valor pago (total ou parcial)',
                  prefixText: 'R\$ ',
                ),
                validator: (value) {
                  final parsed = CurrencyUtils.parseToCents(value ?? '');
                  if (parsed == null || parsed <= 0) {
                    return 'Informe um valor maior que zero.';
                  }
                  return null;
                },
              ),
              if (widget.paymentMethods.isNotEmpty) ...[
                const SizedBox(height: 16),
                DropdownButtonFormField<String?>(
                  isExpanded: true,
                  initialValue: _selectedPaymentMethodId,
                  decoration: const InputDecoration(
                    labelText: 'Forma de pagamento (opcional)',
                    prefixIcon: Icon(Icons.credit_card_outlined),
                  ),
                  items: [
                    const DropdownMenuItem<String?>(
                      value: null,
                      child: Text('Não informada'),
                    ),
                    ...widget.paymentMethods.map(
                      (method) => DropdownMenuItem<String?>(
                        value: method.id,
                        child: Text(
                          '${method.name} (${method.type.label})',
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                  ],
                  onChanged: (value) =>
                      setState(() => _selectedPaymentMethodId = value),
                ),
              ],
              const SizedBox(height: 16),
              TextFormField(
                controller: _notesController,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  labelText: 'Observação (opcional)',
                  hintText: 'Ex: Pix enviado hoje',
                ),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: _confirm,
          child: const Text('Confirmar pagamento'),
        ),
      ],
    );
  }
}

class _AddMemberDialog extends StatefulWidget {
  const _AddMemberDialog();

  @override
  State<_AddMemberDialog> createState() => _AddMemberDialogState();
}

class _AddMemberDialogState extends State<_AddMemberDialog> {
  final _nameController = TextEditingController();

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Adicionar participante'),
      content: TextField(
        controller: _nameController,
        textCapitalization: TextCapitalization.words,
        decoration: const InputDecoration(
          labelText: 'Nome do participante',
          hintText: 'Ex: Ana',
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, _nameController.text.trim()),
          child: const Text('Adicionar'),
        ),
      ],
    );
  }
}
