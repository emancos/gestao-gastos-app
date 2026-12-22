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
import '../../settings/presentation/local_settings_providers.dart';
import '../../settings/presentation/settings_providers.dart';
import '../domain/expense.dart';
import 'expense_category_ui.dart';
import 'expense_detail_screen.dart';
import 'expense_form_screen.dart';
import 'expense_providers.dart';

enum _PersonalGroupBy { month, category }

enum _PersonalStatusTab { open, settled }

/// Separa os meses (`YYYY-MM`) entre:
/// - `openMonthKeys`: meses com pelo menos uma despesa em aberto, em ordem
///   cronológica crescente (mês mais próximo em aberto no topo).
/// - `settledMonthKeys`: meses 100% quitados, em ordem decrescente (mais
///   recente no topo para consulta histórica).
({List<String> openMonthKeys, List<String> settledMonthKeys})
partitionAndSortExpenseMonths(List<Expense> expenses) {
  final buckets = <String, List<Expense>>{};
  for (final e in expenses) {
    final key = '${e.date.year}-${e.date.month.toString().padLeft(2, '0')}';
    buckets.putIfAbsent(key, () => []).add(e);
  }

  final openKeys = <String>[];
  final settledKeys = <String>[];

  for (final entry in buckets.entries) {
    final hasOpen = entry.value.any((e) => !e.isPaid);
    if (hasOpen) {
      openKeys.add(entry.key);
    } else {
      settledKeys.add(entry.key);
    }
  }

  openKeys.sort((a, b) => a.compareTo(b));
  settledKeys.sort((a, b) => b.compareTo(a));

  return (openMonthKeys: openKeys, settledMonthKeys: settledKeys);
}

const List<String> _ptBrMonths = [
  'Janeiro',
  'Fevereiro',
  'Março',
  'Abril',
  'Maio',
  'Junho',
  'Julho',
  'Agosto',
  'Setembro',
  'Outubro',
  'Novembro',
  'Dezembro',
];

class _ExpenseAccordionGroup {
  const _ExpenseAccordionGroup({
    required this.id,
    required this.title,
    required this.subtitle,
    required this.icon,
    required this.totalCents,
    required this.expenses,
  });

  final String id;
  final String title;
  final String subtitle;
  final IconData icon;
  final int totalCents;
  final List<Expense> expenses;
}

class PersonalExpensesTab extends ConsumerStatefulWidget {
  const PersonalExpensesTab({super.key});

  @override
  ConsumerState<PersonalExpensesTab> createState() =>
      _PersonalExpensesTabState();
}

class _PersonalExpensesTabState extends ConsumerState<PersonalExpensesTab> {
  final _searchController = TextEditingController();
  String _searchQuery = '';
  String _selectedFilter = 'all'; // 'all' | 'installments'
  _PersonalStatusTab _statusTab = _PersonalStatusTab.open;
  _PersonalGroupBy _groupBy = _PersonalGroupBy.month;
  String? _expandedGroupId;
  bool _userCollapsedAll = false;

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

  List<_ExpenseAccordionGroup> _buildGroups(
    List<Expense> expenses, {
    required _PersonalStatusTab statusTab,
  }) {
    if (_groupBy == _PersonalGroupBy.month) {
      final buckets = <String, List<Expense>>{};
      for (final e in expenses) {
        final key = '${e.date.year}-${e.date.month.toString().padLeft(2, '0')}';
        buckets.putIfAbsent(key, () => []).add(e);
      }

      final partitioned = partitionAndSortExpenseMonths(expenses);
      final sortedKeys = statusTab == _PersonalStatusTab.open
          ? partitioned.openMonthKeys
          : partitioned.settledMonthKeys;

      return sortedKeys.map((key) {
        final list = buckets[key]!..sort((a, b) => a.date.compareTo(b.date));
        final first = list.first;
        final totalCents = list.fold<int>(
          0,
          (sum, item) => sum + item.totalAmountInCents,
        );
        final installmentsCount = list.where((e) => e.isInstallment).length;
        final paidCount = list.where((e) => e.isPaid).length;
        final subtitleParts = <String>[
          '${list.length} ${list.length == 1 ? 'lançamento' : 'lançamentos'}',
          if (paidCount == list.length)
            'Todas pagas ✓'
          else if (paidCount > 0)
            '$paidCount/${list.length} pagas',
          if (installmentsCount > 0)
            '$installmentsCount ${installmentsCount == 1 ? 'parcelado' : 'parcelados'}',
        ];
        return _ExpenseAccordionGroup(
          id: 'month_$key',
          title: '${_ptBrMonths[first.date.month - 1]} ${first.date.year}',
          subtitle: subtitleParts.join(' • '),
          icon: Icons.calendar_month_rounded,
          totalCents: totalCents,
          expenses: list,
        );
      }).toList();
    }

    // Agrupamento por Categoria dentro da aba selecionada (Em aberto vs Quitados).
    final partitioned = partitionAndSortExpenseMonths(expenses);
    final allowedKeys = statusTab == _PersonalStatusTab.open
        ? partitioned.openMonthKeys.toSet()
        : partitioned.settledMonthKeys.toSet();

    final buckets = <String, List<Expense>>{};
    for (final e in expenses) {
      final monthKey =
          '${e.date.year}-${e.date.month.toString().padLeft(2, '0')}';
      if (!allowedKeys.contains(monthKey)) continue;
      buckets.putIfAbsent(e.categoryKey, () => []).add(e);
    }

    final groups = buckets.entries.map((entry) {
      final list = entry.value;
      final first = list.first;
      final totalCents = list.fold<int>(
        0,
        (sum, item) => sum + item.totalAmountInCents,
      );
      final installmentsCount = list.where((e) => e.isInstallment).length;
      final subtitleParts = <String>[
        '${list.length} ${list.length == 1 ? 'lançamento' : 'lançamentos'}',
        if (installmentsCount > 0)
          '$installmentsCount ${installmentsCount == 1 ? 'parcelado' : 'parcelados'}',
      ];
      return _ExpenseAccordionGroup(
        id: 'cat_${entry.key}',
        title: first.categoryLabel,
        subtitle: subtitleParts.join(' • '),
        icon: first.categoryIcon,
        totalCents: totalCents,
        expenses: list,
      );
    }).toList()..sort((a, b) => b.totalCents.compareTo(a.totalCents));

    return groups;
  }

  String? _resolveExpandedGroupId(List<_ExpenseAccordionGroup> groups) {
    if (groups.isEmpty || _userCollapsedAll) return null;
    if (_expandedGroupId != null &&
        groups.any((g) => g.id == _expandedGroupId)) {
      return _expandedGroupId;
    }
    // Abre automaticamente o primeiro card: em "Em aberto", é o mês mais
    // próximo com contas pendentes; em "Quitados", o mês quitado mais recente.
    return groups.first.id;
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
        final hasInstallments = expenses.any((e) => e.isInstallment);
        final activeFilter =
            (_selectedFilter == 'installments' && hasInstallments)
            ? 'installments'
            : 'all';

        final query = _searchQuery.trim().toLowerCase();
        final filtered = expenses.where((e) {
          if (activeFilter == 'installments' && !e.isInstallment) return false;
          if (query.isEmpty) return true;
          return e.title.toLowerCase().contains(query) ||
              e.categoryLabel.toLowerCase().contains(query) ||
              (e.paymentMethodName?.toLowerCase().contains(query) ?? false) ||
              (e.location?.displayLabel.toLowerCase().contains(query) ?? false);
        }).toList();

        final partitionedAll = partitionAndSortExpenseMonths(filtered);
        final groups = _buildGroups(filtered, statusTab: _statusTab);
        final tabExpensesCount = groups.fold<int>(
          0,
          (sum, g) => sum + g.expenses.length,
        );
        final filteredTotalCents = groups.fold<int>(
          0,
          (sum, g) => sum + g.totalCents,
        );
        final activeExpandedId = _resolveExpandedGroupId(groups);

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
                                _statusTab == _PersonalStatusTab.open
                                    ? 'Total em Meses em Aberto'
                                    : 'Total em Meses Quitados',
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
                            '$tabExpensesCount ${tabExpensesCount == 1 ? 'item' : 'itens'}',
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
                  SegmentedButton<_PersonalStatusTab>(
                    showSelectedIcon: false,
                    segments: [
                      ButtonSegment(
                        value: _PersonalStatusTab.open,
                        icon: const Icon(Icons.pending_actions_rounded, size: 16),
                        label: Text(
                          'Em aberto (${partitionedAll.openMonthKeys.length})',
                        ),
                      ),
                      ButtonSegment(
                        value: _PersonalStatusTab.settled,
                        icon: const Icon(Icons.inventory_2_outlined, size: 16),
                        label: Text(
                          'Quitados (${partitionedAll.settledMonthKeys.length})',
                        ),
                      ),
                    ],
                    selected: {_statusTab},
                    onSelectionChanged: (sel) => setState(() {
                      _statusTab = sel.first;
                      _expandedGroupId = null;
                      _userCollapsedAll = false;
                    }),
                  ),
                  const SizedBox(height: 10),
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
                  SegmentedButton<_PersonalGroupBy>(
                    showSelectedIcon: false,
                    segments: const [
                      ButtonSegment(
                        value: _PersonalGroupBy.month,
                        icon: Icon(Icons.calendar_month_outlined, size: 16),
                        label: Text('Por Mês'),
                      ),
                      ButtonSegment(
                        value: _PersonalGroupBy.category,
                        icon: Icon(Icons.category_outlined, size: 16),
                        label: Text('Por Categoria'),
                      ),
                    ],
                    selected: {_groupBy},
                    onSelectionChanged: (sel) => setState(() {
                      _groupBy = sel.first;
                      _expandedGroupId = null;
                      _userCollapsedAll = false;
                    }),
                  ),
                  if (hasInstallments) ...[
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        ChoiceChip(
                          label: const Text('Todas'),
                          selected: activeFilter == 'all',
                          onSelected: (_) =>
                              setState(() => _selectedFilter = 'all'),
                        ),
                        const SizedBox(width: 8),
                        ChoiceChip(
                          label: const Text('Somente parceladas'),
                          selected: activeFilter == 'installments',
                          onSelected: (_) =>
                              setState(() => _selectedFilter = 'installments'),
                        ),
                      ],
                    ),
                  ],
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
                else if (groups.isEmpty)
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
                          _statusTab == _PersonalStatusTab.open
                              ? 'Nenhum mês com despesas em aberto!'
                              : 'Nenhum mês 100% quitado ainda.',
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  )
                else
                  for (var groupIdx = 0; groupIdx < groups.length; groupIdx++)
                    _AccordionGroupCard(
                      group: groups[groupIdx],
                      isStriped: groupIdx.isOdd,
                      isExpanded: activeExpandedId == groups[groupIdx].id,
                      groupBy: _groupBy,
                      dateFormat: dateFormat,
                      onToggle: () {
                        final groupId = groups[groupIdx].id;
                        setState(() {
                          if (activeExpandedId == groupId) {
                            _expandedGroupId = null;
                            _userCollapsedAll = true;
                          } else {
                            _expandedGroupId = groupId;
                            _userCollapsedAll = false;
                          }
                        });
                      },
                      onViewExpense: (expense) => context.push(
                        '/expense-detail',
                        extra: ExpenseDetailArgs(expense: expense),
                      ),
                      onEditExpense: (expense) => context.push(
                        '/expense-form',
                        extra: ExpenseFormArgs(existing: expense),
                      ),
                      onTogglePaidExpense: (expense) {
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
                          final startDay = ref
                              .read(appSettingsProvider)
                              .financialMonthStartDay;
                          final period = FinancialPeriod.currentMonth(
                            expense.date,
                            startDay,
                          );
                          ref
                              .read(monthlyClosureRepositoryProvider)
                              .clearManualClosure(
                                userId: user.uid,
                                year: period.year,
                                month: period.month,
                              );
                        }
                      },
                      onDeleteExpense: (expense) =>
                          _confirmDelete(context, expense, expenses),
                      onOpenReceipt: (expense) =>
                          context.push('/receipt-viewer', extra: expense),
                      onOpenLocation: (expense) => ref
                          .read(locationServiceProvider)
                          .openInMaps(expense.location!),
                    ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _AccordionGroupCard extends StatelessWidget {
  const _AccordionGroupCard({
    required this.group,
    required this.isStriped,
    required this.isExpanded,
    required this.groupBy,
    required this.dateFormat,
    required this.onToggle,
    required this.onViewExpense,
    required this.onEditExpense,
    required this.onTogglePaidExpense,
    required this.onDeleteExpense,
    required this.onOpenReceipt,
    required this.onOpenLocation,
  });

  final _ExpenseAccordionGroup group;
  final bool isStriped;
  final bool isExpanded;
  final _PersonalGroupBy groupBy;
  final DateFormat dateFormat;
  final VoidCallback onToggle;
  final ValueChanged<Expense> onViewExpense;
  final ValueChanged<Expense> onEditExpense;
  final ValueChanged<Expense> onTogglePaidExpense;
  final ValueChanged<Expense> onDeleteExpense;
  final ValueChanged<Expense> onOpenReceipt;
  final ValueChanged<Expense> onOpenLocation;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final headerBgColor = isStriped
        ? AppTheme.stripeColor(theme.brightness)
        : theme.colorScheme.surface;

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Card(
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(
            color: isExpanded
                ? theme.colorScheme.primary.withValues(alpha: 0.65)
                : theme.colorScheme.outlineVariant,
            width: isExpanded ? 1.4 : 1,
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Material(
              color: headerBgColor,
              child: InkWell(
                onTap: onToggle,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 14,
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 42,
                        height: 42,
                        decoration: BoxDecoration(
                          color: isExpanded
                              ? theme.colorScheme.primaryContainer
                              : (isStriped
                                    ? theme.colorScheme.surface
                                    : theme.colorScheme.surfaceContainerHigh),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Icon(
                          group.icon,
                          size: 20,
                          color: isExpanded
                              ? theme.colorScheme.onPrimaryContainer
                              : theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              group.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              group.subtitle,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 10),
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            CurrencyUtils.formatCents(group.totalCents),
                            maxLines: 1,
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w800,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                          const SizedBox(height: 2),
                          AnimatedRotation(
                            turns: isExpanded ? 0.5 : 0.0,
                            duration: const Duration(milliseconds: 200),
                            child: Icon(
                              Icons.expand_more_rounded,
                              size: 20,
                              color: theme.colorScheme.primary,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
            AnimatedSize(
              duration: const Duration(milliseconds: 220),
              curve: Curves.easeInOut,
              alignment: Alignment.topCenter,
              child: isExpanded
                  ? Column(
                      children: [
                        Divider(
                          height: 1,
                          color: theme.colorScheme.outlineVariant,
                        ),
                        for (var i = 0; i < group.expenses.length; i++) ...[
                          if (i > 0)
                            Divider(
                              height: 1,
                              color: theme.colorScheme.outlineVariant
                                  .withValues(alpha: 0.65),
                            ),
                          _AccordionExpenseRow(
                            expense: group.expenses[i],
                            isStriped: i.isOdd,
                            showCategory: groupBy == _PersonalGroupBy.month,
                            dateFormat: dateFormat,
                            onView: () => onViewExpense(group.expenses[i]),
                            onEdit: () => onEditExpense(group.expenses[i]),
                            onTogglePaid: () =>
                                onTogglePaidExpense(group.expenses[i]),
                            onDelete: () => onDeleteExpense(group.expenses[i]),
                            onOpenReceipt: group.expenses[i].hasReceipt
                                ? () => onOpenReceipt(group.expenses[i])
                                : null,
                            onOpenLocation: group.expenses[i].hasLocation
                                ? () => onOpenLocation(group.expenses[i])
                                : null,
                          ),
                        ],
                      ],
                    )
                  : const SizedBox.shrink(),
            ),
          ],
        ),
      ),
    );
  }
}

class _AccordionExpenseRow extends StatelessWidget {
  const _AccordionExpenseRow({
    required this.expense,
    required this.isStriped,
    required this.showCategory,
    required this.dateFormat,
    required this.onView,
    required this.onEdit,
    required this.onTogglePaid,
    required this.onDelete,
    this.onOpenReceipt,
    this.onOpenLocation,
  });

  final Expense expense;
  final bool isStriped;
  final bool showCategory;
  final DateFormat dateFormat;
  final VoidCallback onView;
  final VoidCallback onEdit;
  final VoidCallback onTogglePaid;
  final VoidCallback onDelete;
  final VoidCallback? onOpenReceipt;
  final VoidCallback? onOpenLocation;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final successColor = isDark
        ? const Color(0xFF34D399)
        : const Color(0xFF059669);
    final rowBgColor = isStriped
        ? AppTheme.stripeColor(theme.brightness)
        : theme.colorScheme.surface;
    final metaParts = <String>[
      if (showCategory) expense.categoryLabel,
      dateFormat.format(expense.date),
      if (expense.paymentMethodName != null) expense.paymentMethodName!,
    ];

    return Material(
      color: rowBgColor,
      child: InkWell(
        onTap: onView,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(10, 10, 6, 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Tooltip(
                message: expense.isPaid
                    ? 'Paga (toque para reabrir)'
                    : 'Marcar como paga',
                child: InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: onTogglePaid,
                  child: Padding(
                    padding: const EdgeInsets.all(6),
                    child: AnimatedContainer(
                      duration: const Duration(milliseconds: 150),
                      width: 22,
                      height: 22,
                      decoration: BoxDecoration(
                        color: expense.isPaid
                            ? successColor
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(7),
                        border: Border.all(
                          color: expense.isPaid
                              ? successColor
                              : theme.colorScheme.onSurfaceVariant,
                          width: 2,
                        ),
                      ),
                      child: expense.isPaid
                          ? Icon(
                              Icons.check_rounded,
                              size: 14,
                              color: isDark
                                  ? const Color(0xFF052E1E)
                                  : Colors.white,
                            )
                          : null,
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 4),
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(
                  color: isStriped
                      ? theme.colorScheme.surface
                      : theme.colorScheme.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  expense.categoryIcon,
                  size: 17,
                  color: expense.isPaid
                      ? theme.colorScheme.primary.withValues(alpha: 0.55)
                      : theme.colorScheme.primary,
                ),
              ),
            const SizedBox(width: 10),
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
                            decoration: expense.isPaid
                                ? TextDecoration.lineThrough
                                : null,
                            color: expense.isPaid
                                ? theme.colorScheme.onSurface.withValues(
                                    alpha: 0.6,
                                  )
                                : theme.colorScheme.onSurface,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        CurrencyUtils.formatCents(expense.totalAmountInCents),
                        maxLines: 1,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w800,
                          fontFeatures: const [FontFeature.tabularFigures()],
                          color: expense.isPaid
                              ? theme.colorScheme.onSurface.withValues(
                                  alpha: 0.6,
                                )
                              : theme.colorScheme.onSurface,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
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
                    const SizedBox(height: 4),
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
                            size: 13,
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
            const SizedBox(width: 2),
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  tooltip: 'Visualizar detalhes',
                  visualDensity: VisualDensity.compact,
                  constraints: const BoxConstraints(
                    minWidth: 32,
                    minHeight: 32,
                  ),
                  padding: EdgeInsets.zero,
                  icon: Icon(
                    Icons.visibility_outlined,
                    size: 18,
                    color: theme.colorScheme.primary,
                  ),
                  onPressed: onView,
                ),
                IconButton(
                  tooltip: 'Editar despesa',
                  visualDensity: VisualDensity.compact,
                  constraints: const BoxConstraints(
                    minWidth: 32,
                    minHeight: 32,
                  ),
                  padding: EdgeInsets.zero,
                  icon: Icon(
                    Icons.edit_outlined,
                    size: 18,
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                  onPressed: onEdit,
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
