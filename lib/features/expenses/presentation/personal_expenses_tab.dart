import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/location/location_providers.dart';
import '../../../core/storage/receipt_providers.dart';
import '../../../core/utils/currency_utils.dart';
import '../../auth/presentation/auth_providers.dart';
import '../../settings/presentation/local_settings_providers.dart';
import '../domain/expense.dart';
import 'expense_category_ui.dart';
import 'expense_form_screen.dart';
import 'expense_providers.dart';

class PersonalExpensesTab extends ConsumerStatefulWidget {
  const PersonalExpensesTab({super.key});

  @override
  ConsumerState<PersonalExpensesTab> createState() =>
      _PersonalExpensesTabState();
}

class _PersonalExpensesTabState extends ConsumerState<PersonalExpensesTab> {
  final _searchController = TextEditingController();
  String _searchQuery = '';
  String _selectedFilter = 'all'; // 'all' | 'installments' | <categoryKey>

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  Future<void> _confirmDelete(
    BuildContext context,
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

  String _daySectionLabel(DateTime date, DateFormat dateFormat) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final target = DateTime(date.year, date.month, date.day);
    final diff = today.difference(target).inDays;
    if (diff == 0) return 'Hoje';
    if (diff == 1) return 'Ontem';
    return dateFormat.format(date);
  }

  @override
  Widget build(BuildContext context) {
    final expensesAsync = ref.watch(personalExpensesProvider);
    final datePattern = ref.watch(
      localSettingsProvider.select((s) => s.dateFormat.pattern),
    );
    final dateFormat = DateFormat(datePattern);
    final theme = Theme.of(context);

    return expensesAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (error, _) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text('Erro ao carregar despesas: $error'),
        ),
      ),
      data: (expenses) {
        // Categorias distintas presentes para montar chips de filtro dinâmicos.
        final categoryLabels = <String, String>{};
        var hasInstallments = false;
        for (final e in expenses) {
          categoryLabels[e.categoryKey] = e.categoryLabel;
          if (e.isInstallment) hasInstallments = true;
        }

        final activeFilter =
            (_selectedFilter == 'all' ||
                (_selectedFilter == 'installments' && hasInstallments) ||
                categoryLabels.containsKey(_selectedFilter))
            ? _selectedFilter
            : 'all';

        final query = _searchQuery.trim().toLowerCase();
        final filtered = expenses.where((e) {
          if (activeFilter == 'installments' && !e.isInstallment) return false;
          if (activeFilter != 'all' &&
              activeFilter != 'installments' &&
              e.categoryKey != activeFilter) {
            return false;
          }
          if (query.isEmpty) return true;
          return e.title.toLowerCase().contains(query) ||
              e.categoryLabel.toLowerCase().contains(query) ||
              (e.paymentMethodName?.toLowerCase().contains(query) ?? false) ||
              (e.location?.displayLabel.toLowerCase().contains(query) ?? false);
        }).toList();

        final filteredTotalCents = filtered.fold<int>(
          0,
          (sum, item) => sum + item.totalAmountInCents,
        );

        // Agrupa despesas filtradas por dia preservando a ordem cronológica.
        final grouped = <String, List<Expense>>{};
        for (final exp in filtered) {
          final label = _daySectionLabel(exp.date, dateFormat);
          grouped.putIfAbsent(label, () => []).add(exp);
        }

        return Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
              children: [
                // Resumo compacto responsivo
                Card(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 14,
                    ),
                    child: Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                activeFilter == 'all' && query.isEmpty
                                    ? 'Total em Contas Individuais'
                                    : 'Total filtrado',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.labelMedium?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                ),
                              ),
                              const SizedBox(height: 4),
                              FittedBox(
                                fit: BoxFit.scaleDown,
                                alignment: Alignment.centerLeft,
                                child: Text(
                                  CurrencyUtils.formatCents(filteredTotalCents),
                                  maxLines: 1,
                                  style: theme.textTheme.headlineSmall?.copyWith(
                                    fontWeight: FontWeight.w800,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 12),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 10,
                            vertical: 6,
                          ),
                          decoration: BoxDecoration(
                            color: theme.colorScheme.primaryContainer,
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Text(
                            '${filtered.length} ${filtered.length == 1 ? 'item' : 'itens'}',
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: theme.colorScheme.onPrimaryContainer,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                if (expenses.isNotEmpty) ...[
                  const SizedBox(height: 12),
                  TextField(
                    controller: _searchController,
                    onChanged: (value) => setState(() => _searchQuery = value),
                    decoration: InputDecoration(
                      hintText: 'Buscar por descrição, cartão ou local...',
                      prefixIcon: const Icon(Icons.search_rounded, size: 20),
                      isDense: true,
                      suffixIcon: _searchQuery.isNotEmpty
                          ? IconButton(
                              tooltip: 'Limpar busca',
                              icon: const Icon(Icons.close, size: 18),
                              onPressed: () {
                                _searchController.clear();
                                setState(() => _searchQuery = '');
                              },
                            )
                          : null,
                    ),
                  ),
                  const SizedBox(height: 10),
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        ChoiceChip(
                          label: const Text('Todas'),
                          selected: activeFilter == 'all',
                          onSelected: (_) =>
                              setState(() => _selectedFilter = 'all'),
                        ),
                        if (hasInstallments) ...[
                          const SizedBox(width: 8),
                          ChoiceChip(
                            label: const Text('Parceladas'),
                            selected: activeFilter == 'installments',
                            onSelected: (_) => setState(
                              () => _selectedFilter = 'installments',
                            ),
                          ),
                        ],
                        for (final entry in categoryLabels.entries) ...[
                          const SizedBox(width: 8),
                          ChoiceChip(
                            label: Text(entry.value),
                            selected: activeFilter == entry.key,
                            onSelected: (_) =>
                                setState(() => _selectedFilter = entry.key),
                          ),
                        ],
                      ],
                    ),
                  ),
                ],
                const SizedBox(height: 14),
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
                          textAlign: TextAlign.center,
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
                else if (filtered.isEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 40),
                    child: Column(
                      children: [
                        Icon(
                          Icons.search_off_rounded,
                          size: 48,
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                        const SizedBox(height: 10),
                        Text(
                          'Nenhuma despesa encontrada para esse filtro.',
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  )
                else
                  for (final section in grouped.entries) ...[
                    Padding(
                      padding: const EdgeInsets.fromLTRB(4, 6, 4, 8),
                      child: Text(
                        section.key.toUpperCase(),
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.6,
                        ),
                      ),
                    ),
                    for (final expense in section.value)
                      _PersonalExpenseCard(
                        expense: expense,
                        onTap: () => context.push(
                          '/expense-form',
                          extra: ExpenseFormArgs(existing: expense),
                        ),
                        onDelete: () =>
                            _confirmDelete(context, expense, expenses),
                        onOpenReceipt: expense.hasReceipt
                            ? () =>
                                  context.push('/receipt-viewer', extra: expense)
                            : null,
                        onOpenLocation: expense.hasLocation
                            ? () => ref
                                  .read(locationServiceProvider)
                                  .openInMaps(expense.location!)
                            : null,
                      ),
                  ],
              ],
            ),
          ),
        );
      },
    );
  }
}

class _PersonalExpenseCard extends StatelessWidget {
  const _PersonalExpenseCard({
    required this.expense,
    required this.onTap,
    required this.onDelete,
    this.onOpenReceipt,
    this.onOpenLocation,
  });

  final Expense expense;
  final VoidCallback onTap;
  final VoidCallback onDelete;
  final VoidCallback? onOpenReceipt;
  final VoidCallback? onOpenLocation;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final metaParts = <String>[
      expense.categoryLabel,
      if (expense.paymentMethodName != null) expense.paymentMethodName!,
    ];

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Card(
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 8, 12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: theme.colorScheme.primaryContainer,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Icon(
                    expense.categoryIcon,
                    size: 20,
                    color: theme.colorScheme.onPrimaryContainer,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              expense.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            CurrencyUtils.formatCents(
                              expense.totalAmountInCents,
                            ),
                            maxLines: 1,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w800,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 3),
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                              metaParts.join(' • '),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                          if (expense.isInstallment) ...[
                            const SizedBox(width: 6),
                            Container(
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
                        ],
                      ),
                      if (expense.hasLocation) ...[
                        const SizedBox(height: 5),
                        InkWell(
                          borderRadius: BorderRadius.circular(6),
                          onTap: onOpenLocation,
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
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    color: theme.colorScheme.primary,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                const SizedBox(width: 4),
                Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (onOpenReceipt != null)
                      IconButton(
                        tooltip: expense.isReceiptPending
                            ? 'Nota pendente de sincronização'
                            : 'Ver nota fiscal',
                        visualDensity: VisualDensity.compact,
                        icon: Icon(
                          expense.isReceiptPending
                              ? Icons.cloud_upload_outlined
                              : Icons.receipt_long_rounded,
                          size: 19,
                          color: theme.colorScheme.primary,
                        ),
                        onPressed: onOpenReceipt,
                      ),
                    IconButton(
                      tooltip: 'Excluir',
                      visualDensity: VisualDensity.compact,
                      icon: Icon(
                        Icons.delete_outline,
                        size: 19,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                      onPressed: onDelete,
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
