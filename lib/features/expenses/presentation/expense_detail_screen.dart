import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/location/location_providers.dart';
import '../../../core/storage/receipt_providers.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/utils/currency_utils.dart';
import '../../../core/utils/financial_period.dart';
import '../../auth/presentation/auth_providers.dart';
import '../../finance/presentation/finance_providers.dart';
import '../../groups/domain/group.dart';
import '../../settings/presentation/local_settings_providers.dart';
import '../../settings/presentation/settings_providers.dart';
import '../domain/expense.dart';
import 'expense_category_ui.dart';
import 'expense_form_screen.dart';
import 'expense_providers.dart';

class ExpenseDetailArgs {
  const ExpenseDetailArgs({required this.expense, this.group});

  final Expense expense;
  final Group? group;
}

/// Tela somente leitura com todos os detalhes de uma despesa (individual ou em grupo),
/// separada do formulário de edição para evitar alterações acidentais.
class ExpenseDetailScreen extends ConsumerWidget {
  const ExpenseDetailScreen({super.key, required this.args});

  final ExpenseDetailArgs args;

  Future<void> _confirmDelete(
    BuildContext context,
    WidgetRef ref,
    Expense expense,
    List<Expense> allExpenses,
  ) async {
    final user = ref.read(authStateProvider).value;
    if (user == null) return;

    final syncService = ref.read(receiptSyncServiceProvider);
    final expenseRepo = ref.read(expenseRepositoryProvider);
    final groupId = args.group?.id ?? expense.groupId;

    if (expense.isInstallment && expense.installmentGroupId != null) {
      final siblingInstallments = allExpenses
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
          groupId: groupId,
          expenseIds: siblingInstallments.map((e) => e.id).toList(),
        );
        if (context.mounted) context.pop();
      } else if (choice == 'single') {
        if (expense.receiptStorageKey != null &&
            expense.receiptStorageKey!.isNotEmpty) {
          unawaited(syncService.enqueueDelete(expense.receiptStorageKey!));
        }
        expenseRepo.deleteExpense(
          ownerId: user.uid,
          groupId: groupId,
          expenseId: expense.id,
        );
        if (context.mounted) context.pop();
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
      expenseRepo.deleteExpense(
        ownerId: user.uid,
        groupId: groupId,
        expenseId: expense.id,
      );
      if (context.mounted) context.pop();
    }
  }

  void _togglePaid(WidgetRef ref, Expense expense) {
    final user = ref.read(authStateProvider).value;
    if (user == null) return;
    final nextPaid = !expense.isPaid;

    ref
        .read(expenseRepositoryProvider)
        .toggleExpensePaid(
          ownerId: user.uid,
          expenseId: expense.id,
          isPaid: nextPaid,
        );

    if (!nextPaid) {
      final startDay = ref.read(appSettingsProvider).financialMonthStartDay;
      final period = FinancialPeriod.currentMonth(expense.date, startDay);
      ref
          .read(monthlyClosureRepositoryProvider)
          .clearManualClosure(
            userId: user.uid,
            year: period.year,
            month: period.month,
          );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final group = args.group;
    final isGroup = group != null;

    final allExpenses = isGroup
        ? (ref.watch(groupExpensesProvider(group.id)).value ??
              const <Expense>[])
        : (ref.watch(personalExpensesProvider).value ?? const <Expense>[]);

    // Mantém a tela reativa quando o usuário edita ou alterna quitação.
    final expense = allExpenses.firstWhere(
      (e) => e.id == args.expense.id,
      orElse: () => args.expense,
    );

    final datePattern = ref.watch(
      localSettingsProvider.select((s) => s.dateFormat.pattern),
    );
    final dateFormat = DateFormat(datePattern);
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final financialColors = theme.extension<FinancialColors>();
    final currentUserId = ref.watch(authStateProvider).value?.uid;

    final paymentLabel = expense.paymentMethodName != null
        ? (expense.paymentMethodOwnerName != null &&
                  expense.paymentMethodOwnerName!.trim().isNotEmpty
              ? '${expense.paymentMethodName} (${expense.paymentMethodOwnerName})'
              : expense.paymentMethodName!)
        : 'Não informada';

    return Scaffold(
      appBar: AppBar(
        title: Text(isGroup ? 'Detalhes (${group.name})' : 'Detalhes da Despesa'),
        actions: [
          IconButton(
            tooltip: 'Editar despesa',
            icon: const Icon(Icons.edit_outlined),
            onPressed: () => context.push(
              '/expense-form',
              extra: ExpenseFormArgs(group: group, existing: expense),
            ),
          ),
        ],
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 720),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
            children: [
              // ── Hero Card ──
              Container(
                decoration: BoxDecoration(
                  gradient: AppTheme.heroGradient(theme.brightness),
                  borderRadius: BorderRadius.circular(24),
                  boxShadow: [
                    BoxShadow(
                      color: const Color(0xFF1D4ED8).withValues(
                        alpha: isDark ? 0.28 : 0.20,
                      ),
                      blurRadius: 18,
                      offset: const Offset(0, 8),
                    ),
                  ],
                ),
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 5,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.16),
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(
                                expense.categoryIcon,
                                size: 15,
                                color: Colors.white,
                              ),
                              const SizedBox(width: 6),
                              Text(
                                expense.categoryLabel,
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                        ),
                        const Spacer(),
                        if (!isGroup)
                          Material(
                            color: expense.isPaid
                                ? const Color(0xFF10B981)
                                : Colors.white.withValues(alpha: 0.18),
                            borderRadius: BorderRadius.circular(999),
                            child: InkWell(
                              borderRadius: BorderRadius.circular(999),
                              onTap: () => _togglePaid(ref, expense),
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 11,
                                  vertical: 5,
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Icon(
                                      expense.isPaid
                                          ? Icons.check_circle_rounded
                                          : Icons.radio_button_unchecked_rounded,
                                      size: 14,
                                      color: Colors.white,
                                    ),
                                    const SizedBox(width: 5),
                                    Text(
                                      expense.isPaid
                                          ? 'Paga'
                                          : 'Em aberto · Quitar',
                                      style: const TextStyle(
                                        color: Colors.white,
                                        fontSize: 12,
                                        fontWeight: FontWeight.w800,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          )
                        else if (expense.isInstallment)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 10,
                              vertical: 5,
                            ),
                            decoration: BoxDecoration(
                              color: Colors.white.withValues(alpha: 0.18),
                              borderRadius: BorderRadius.circular(999),
                            ),
                            child: Text(
                              'Parcela ${expense.installmentLabel}',
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 14),
                    Text(
                      expense.title,
                      style: theme.textTheme.titleLarge?.copyWith(
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 6),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        CurrencyUtils.formatCents(expense.totalAmountInCents),
                        style: theme.textTheme.headlineMedium?.copyWith(
                          color: Colors.white,
                          fontWeight: FontWeight.w900,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      expense.isInstallment
                          ? 'Parcela ${expense.installmentLabel}'
                                '${expense.purchaseTotalInCents != null ? ' · Valor total da compra: ${CurrencyUtils.formatCents(expense.purchaseTotalInCents!)}' : ''}'
                          : 'Pagamento único (à vista)',
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.88),
                        fontSize: 12.5,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 14),

              // ── Informações Gerais ──
              Card(
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 16,
                    vertical: 6,
                  ),
                  child: Column(
                    children: [
                      if (expense.paymentMethodType == 'creditCard') ...[
                        if (expense.purchaseDate != null) ...[
                          _DetailInfoRow(
                            icon: Icons.shopping_bag_outlined,
                            label: 'Data da compra',
                            value: dateFormat.format(expense.purchaseDate!),
                          ),
                          const Divider(height: 1),
                        ],
                        _DetailInfoRow(
                          icon: Icons.calendar_today_outlined,
                          label: 'Data de vencimento',
                          value: dateFormat.format(expense.date),
                        ),
                      ] else ...[
                        _DetailInfoRow(
                          icon: Icons.payments_outlined,
                          label: 'Data do pagamento',
                          value: dateFormat.format(
                            expense.purchaseDate ?? expense.date,
                          ),
                        ),
                        if (expense.purchaseDate != null &&
                            (expense.purchaseDate!.year != expense.date.year ||
                                expense.purchaseDate!.month !=
                                    expense.date.month ||
                                expense.purchaseDate!.day !=
                                    expense.date.day)) ...[
                          const Divider(height: 1),
                          _DetailInfoRow(
                            icon: Icons.calendar_today_outlined,
                            label: 'Data / Vencimento',
                            value: dateFormat.format(expense.date),
                          ),
                        ],
                      ],
                      const Divider(height: 1),
                      _DetailInfoRow(
                        icon: Icons.credit_card_outlined,
                        label: 'Forma de pagamento',
                        value: paymentLabel,
                      ),
                      if (expense.isInstallment) ...[
                        const Divider(height: 1),
                        _DetailInfoRow(
                          icon: Icons.layers_outlined,
                          label: 'Parcelamento',
                          value:
                              '${expense.installmentNumber}ª de ${expense.installmentTotal} parcelas',
                        ),
                        if (expense.purchaseTotalInCents != null) ...[
                          const Divider(height: 1),
                          _DetailInfoRow(
                            icon: Icons.shopping_bag_outlined,
                            label: 'Valor total da compra',
                            value: CurrencyUtils.formatCents(
                              expense.purchaseTotalInCents!,
                            ),
                          ),
                        ],
                      ],
                      if (isGroup) ...[
                        const Divider(height: 1),
                        _DetailInfoRow(
                          icon: Icons.person_outline_rounded,
                          label: 'Pago por',
                          value: group.memberName(expense.paidByUserId),
                        ),
                        const Divider(height: 1),
                        _DetailInfoRow(
                          icon: Icons.pie_chart_outline_rounded,
                          label: 'Tipo de divisão',
                          value: expense.splitType.label,
                        ),
                      ],
                      if (expense.notes != null &&
                          expense.notes!.trim().isNotEmpty) ...[
                        const Divider(height: 1),
                        _DetailInfoRow(
                          icon: Icons.notes_rounded,
                          label: 'Observações',
                          value: expense.notes!.trim(),
                        ),
                      ],
                    ],
                  ),
                ),
              ),

              // ── Divisão entre Membros (Grupo) ──
              if (isGroup && expense.splits.isNotEmpty) ...[
                const SizedBox(height: 12),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          'Divisão entre membros',
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 10),
                        for (final entry in expense.splits.entries) ...[
                          Builder(
                            builder: (context) {
                              final memberName = group.memberName(entry.key);
                              final isPayer = entry.key == expense.paidByUserId;
                              final isMe = entry.key == currentUserId;
                              final totalForMember =
                                  expense.isInstallment &&
                                      expense.installmentTotal != null
                                  ? entry.value * expense.installmentTotal!
                                  : null;

                              return Padding(
                                padding: const EdgeInsets.symmetric(
                                  vertical: 6,
                                ),
                                child: Row(
                                  children: [
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            '${isMe ? '$memberName (Você)' : memberName}${isPayer ? ' · Pagou' : ''}',
                                            style: theme.textTheme.bodyMedium
                                                ?.copyWith(
                                                  fontWeight: FontWeight.w700,
                                                ),
                                          ),
                                          if (totalForMember != null)
                                            Text(
                                              'Total na compra: ${CurrencyUtils.formatCents(totalForMember)}',
                                              style: theme.textTheme.bodySmall
                                                  ?.copyWith(
                                                    color: theme
                                                        .colorScheme
                                                        .onSurfaceVariant,
                                                  ),
                                            ),
                                        ],
                                      ),
                                    ),
                                    Text(
                                      expense.isInstallment
                                          ? '${CurrencyUtils.formatCents(entry.value)}/mês'
                                          : CurrencyUtils.formatCents(
                                              entry.value,
                                            ),
                                      style: theme.textTheme.bodyMedium
                                          ?.copyWith(
                                            fontWeight: FontWeight.w800,
                                            color: isPayer
                                                ? (financialColors?.positive ??
                                                      Colors.green)
                                                : theme.colorScheme.onSurface,
                                            fontFeatures: const [
                                              FontFeature.tabularFigures(),
                                            ],
                                          ),
                                    ),
                                  ],
                                ),
                              );
                            },
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ],

              // ── Localização e Comprovante ──
              if (expense.hasLocation || expense.hasReceipt) ...[
                const SizedBox(height: 12),
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (expense.hasLocation) ...[
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Icon(
                                expense.location!.isAddressPending
                                    ? Icons.gps_fixed_rounded
                                    : Icons.location_on_outlined,
                                color: theme.colorScheme.primary,
                                size: 20,
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      expense.location!.displayTitle,
                                      style: theme.textTheme.bodyMedium
                                          ?.copyWith(
                                            fontWeight: FontWeight.w700,
                                          ),
                                    ),
                                    if (expense.location!.hasName &&
                                        expense.location!.address
                                            .trim()
                                            .isNotEmpty &&
                                        expense.location!.address.trim() !=
                                            expense.location!.displayTitle)
                                      Text(
                                        expense.location!.address,
                                        style: theme.textTheme.bodySmall
                                            ?.copyWith(
                                              color: theme
                                                  .colorScheme
                                                  .onSurfaceVariant,
                                            ),
                                      ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 10),
                          OutlinedButton.icon(
                            onPressed: () => ref
                                .read(locationServiceProvider)
                                .openInMaps(expense.location!),
                            icon: const Icon(Icons.map_outlined, size: 18),
                            label: const Text('Abrir no Mapa'),
                          ),
                        ],
                        if (expense.hasLocation && expense.hasReceipt)
                          const Divider(height: 24),
                        if (expense.hasReceipt)
                          OutlinedButton.icon(
                            onPressed: () => context.push(
                              '/receipt-viewer',
                              extra: expense,
                            ),
                            icon: Icon(
                              expense.isReceiptPending
                                  ? Icons.cloud_upload_outlined
                                  : Icons.receipt_long_rounded,
                              size: 18,
                            ),
                            label: Text(
                              expense.isReceiptPending
                                  ? 'Ver nota fiscal (pendente de envio)'
                                  : 'Ver nota fiscal',
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
              ],

              const SizedBox(height: 16),

              // ── Botões Editar & Excluir ──
              Row(
                children: [
                  Expanded(
                    flex: 2,
                    child: FilledButton.icon(
                      onPressed: () => context.push(
                        '/expense-form',
                        extra: ExpenseFormArgs(group: group, existing: expense),
                      ),
                      icon: const Icon(Icons.edit_outlined, size: 18),
                      label: const Text('Editar despesa'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () =>
                          _confirmDelete(context, ref, expense, allExpenses),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: theme.colorScheme.error,
                      ),
                      icon: const Icon(Icons.delete_outline, size: 18),
                      label: const Text('Excluir'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _DetailInfoRow extends StatelessWidget {
  const _DetailInfoRow({
    required this.icon,
    required this.label,
    required this.value,
  });

  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 11),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 18, color: theme.colorScheme.onSurfaceVariant),
          const SizedBox(width: 10),
          Expanded(
            flex: 4,
            child: Text(
              label,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            flex: 5,
            child: Text(
              value,
              textAlign: TextAlign.end,
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
