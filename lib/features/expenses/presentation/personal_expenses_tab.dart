import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/location/location_providers.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/ui/web_desktop_helpers.dart';
import '../../../core/utils/currency_utils.dart';
import '../../../core/utils/financial_period.dart';
import '../../auth/presentation/auth_providers.dart';
import '../../finance/presentation/finance_providers.dart';
import '../../settings/presentation/local_settings_providers.dart';
import '../../settings/presentation/settings_providers.dart';
import '../domain/expense.dart';
import 'expense_category_ui.dart';
import 'expense_delete_helper.dart';
import 'expense_detail_screen.dart';
import 'expense_form_screen.dart';
import 'expense_providers.dart';
import 'widgets/personal_expenses_desktop_view.dart';

enum _MonthFilter { all, open, paid, installments }

enum _SearchScope { allMonths, currentMonth }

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

const List<String> _ptBrMonthsShort = [
  'Jan',
  'Fev',
  'Mar',
  'Abr',
  'Mai',
  'Jun',
  'Jul',
  'Ago',
  'Set',
  'Out',
  'Nov',
  'Dez',
];

String _monthKeyFor(DateTime date) =>
    '${date.year}-${date.month.toString().padLeft(2, '0')}';

String _formatMonthKeyFull(String key) {
  final parts = key.split('-');
  if (parts.length != 2) return key;
  final year = int.tryParse(parts[0]) ?? DateTime.now().year;
  final month = (int.tryParse(parts[1]) ?? 1).clamp(1, 12);
  return '${_ptBrMonths[month - 1]} $year';
}

String _formatMonthKeyShort(String key) {
  final parts = key.split('-');
  if (parts.length != 2) return key;
  final yearShort = parts[0].length >= 4 ? parts[0].substring(2) : parts[0];
  final month = (int.tryParse(parts[1]) ?? 1).clamp(1, 12);
  return '${_ptBrMonthsShort[month - 1]}/$yearShort';
}

/// Separa os meses (`YYYY-MM`) entre:
/// - `openMonthKeys`: meses com pelo menos uma despesa em aberto, em ordem
///   cronológica crescente (mês mais próximo em aberto no topo).
/// - `settledMonthKeys`: meses 100% quitados, em ordem decrescente (mais
///   recente no topo para consulta histórica).
({List<String> openMonthKeys, List<String> settledMonthKeys})
partitionAndSortExpenseMonths(List<Expense> expenses) {
  final buckets = <String, List<Expense>>{};
  for (final e in expenses) {
    final key = _monthKeyFor(e.date);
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

class PersonalExpensesTab extends ConsumerStatefulWidget {
  const PersonalExpensesTab({super.key});

  @override
  ConsumerState<PersonalExpensesTab> createState() =>
      _PersonalExpensesTabState();
}

class _PersonalExpensesTabState extends ConsumerState<PersonalExpensesTab> {
  final _searchController = TextEditingController();
  final _searchFocusNode = FocusNode();
  String _searchQuery = '';
  String? _selectedMonthKey;
  bool _showMonthDrawer = false;
  _MonthFilter _monthFilter = _MonthFilter.all;
  _SearchScope _searchScope = _SearchScope.allMonths;

  @override
  void dispose() {
    _searchController.dispose();
    _searchFocusNode.dispose();
    super.dispose();
  }

  void _togglePaid(Expense expense) {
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

  String _resolveActiveMonthKey(
    List<String> chronologicalKeys,
    ({List<String> openMonthKeys, List<String> settledMonthKeys}) partitioned,
  ) {
    if (_selectedMonthKey != null &&
        chronologicalKeys.contains(_selectedMonthKey)) {
      return _selectedMonthKey!;
    }
    if (partitioned.openMonthKeys.isNotEmpty) {
      return partitioned.openMonthKeys.first;
    }
    if (partitioned.settledMonthKeys.isNotEmpty) {
      return partitioned.settledMonthKeys.first;
    }
    return _monthKeyFor(DateTime.now());
  }

  @override
  Widget build(BuildContext context) {
    final expensesAsync = ref.watch(personalExpensesProvider);
    final datePattern = ref.watch(
      localSettingsProvider.select((s) => s.dateFormat.pattern),
    );
    final dateFormat = DateFormat(datePattern);
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;

    return expensesAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (error, _) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text('Erro ao carregar despesas: $error'),
        ),
      ),
      data: (expenses) {
        if (expenses.isEmpty) {
          return Center(
            child: Padding(
              padding: const EdgeInsets.all(32),
              child: Column(
                mainAxisSize: MainAxisSize.min,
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
            ),
          );
        }

        final buckets = <String, List<Expense>>{};
        for (final e in expenses) {
          buckets.putIfAbsent(_monthKeyFor(e.date), () => []).add(e);
        }
        final chronologicalKeys = buckets.keys.toList()
          ..sort((a, b) => a.compareTo(b));
        final partitioned = partitionAndSortExpenseMonths(expenses);
        final settledSet = partitioned.settledMonthKeys.toSet();

        final activeMonthKey = _resolveActiveMonthKey(
          chronologicalKeys,
          partitioned,
        );
        final activeIdx = chronologicalKeys.indexOf(activeMonthKey);
        final monthExpenses = List<Expense>.from(
          buckets[activeMonthKey] ?? const <Expense>[],
        )..sort((a, b) => a.date.compareTo(b.date));

        final isMonthSettled = settledSet.contains(activeMonthKey);
        final monthTotalCents = monthExpenses.fold<int>(
          0,
          (sum, e) => sum + e.totalAmountInCents,
        );
        final monthPaidItems = monthExpenses.where((e) => e.isPaid).toList();
        final monthPaidCents = monthPaidItems.fold<int>(
          0,
          (sum, e) => sum + e.totalAmountInCents,
        );
        final monthRemainingCents = monthTotalCents - monthPaidCents;
        final monthProgress = monthExpenses.isEmpty
            ? 0.0
            : (monthPaidItems.length / monthExpenses.length).clamp(0.0, 1.0);

        final query = _searchQuery.trim();
        final queryLower = query.toLowerCase();
        final isSearching = query.isNotEmpty;

        // Lista filtrada no modo Mês
        final visibleMonthExpenses = monthExpenses.where((e) {
          return switch (_monthFilter) {
            _MonthFilter.all => true,
            _MonthFilter.open => !e.isPaid,
            _MonthFilter.paid => e.isPaid,
            _MonthFilter.installments => e.isInstallment,
          };
        }).toList();

        // Resultados multi-mês no modo Pesquisa
        final searchGrouped = <String, List<Expense>>{};
        var searchTotalCents = 0;
        var searchTotalCount = 0;
        if (isSearching) {
          for (final e in expenses) {
            final mKey = _monthKeyFor(e.date);
            if (_searchScope == _SearchScope.currentMonth &&
                mKey != activeMonthKey) {
              continue;
            }
            final matches =
                e.title.toLowerCase().contains(queryLower) ||
                e.categoryLabel.toLowerCase().contains(queryLower) ||
                (e.paymentMethodName?.toLowerCase().contains(queryLower) ??
                    false) ||
                (e.location?.displayLabel.toLowerCase().contains(queryLower) ??
                    false);
            if (!matches) continue;

            searchGrouped.putIfAbsent(mKey, () => []).add(e);
            searchTotalCents += e.totalAmountInCents;
            searchTotalCount++;
          }
          for (final list in searchGrouped.values) {
            list.sort((a, b) => a.date.compareTo(b.date));
          }
        }
        final searchMonthKeys = searchGrouped.keys.toList()
          ..sort((a, b) => a.compareTo(b));

        final successBg = isDark
            ? const Color(0xFF10B981).withValues(alpha: 0.18)
            : const Color(0xFFD1FAE5);
        final successFg = isDark
            ? const Color(0xFF6EE7B7)
            : const Color(0xFF065F46);

        if (isWebDesktopLayout(context)) {
          final desktopExpenses = isSearching
              ? [
                  for (final k in searchMonthKeys) ...?searchGrouped[k],
                ]
              : visibleMonthExpenses;

          final desktopFilterChips = isSearching
              ? <Widget>[
                  ChoiceChip(
                    label: const Text('Todos os meses'),
                    selected: _searchScope == _SearchScope.allMonths,
                    onSelected: (_) =>
                        setState(() => _searchScope = _SearchScope.allMonths),
                  ),
                  const SizedBox(width: 8),
                  ChoiceChip(
                    label: Text('Só ${_formatMonthKeyFull(activeMonthKey)}'),
                    selected: _searchScope == _SearchScope.currentMonth,
                    onSelected: (_) => setState(
                      () => _searchScope = _SearchScope.currentMonth,
                    ),
                  ),
                ]
              : <Widget>[
                  ChoiceChip(
                    label: Text('Todas (${monthExpenses.length})'),
                    selected: _monthFilter == _MonthFilter.all,
                    onSelected: (_) =>
                        setState(() => _monthFilter = _MonthFilter.all),
                  ),
                  const SizedBox(width: 8),
                  ChoiceChip(
                    label: Text(
                      'Em aberto (${monthExpenses.where((e) => !e.isPaid).length})',
                    ),
                    selected: _monthFilter == _MonthFilter.open,
                    onSelected: (_) =>
                        setState(() => _monthFilter = _MonthFilter.open),
                  ),
                  const SizedBox(width: 8),
                  ChoiceChip(
                    label: Text('Pagas (${monthPaidItems.length})'),
                    selected: _monthFilter == _MonthFilter.paid,
                    onSelected: (_) =>
                        setState(() => _monthFilter = _MonthFilter.paid),
                  ),
                  const SizedBox(width: 8),
                  ChoiceChip(
                    label: Text(
                      'Parceladas (${monthExpenses.where((e) => e.isInstallment).length})',
                    ),
                    selected: _monthFilter == _MonthFilter.installments,
                    onSelected: (_) => setState(
                      () => _monthFilter = _MonthFilter.installments,
                    ),
                  ),
                ];

          return PersonalExpensesDesktopView(
            searchController: _searchController,
            searchFocusNode: _searchFocusNode,
            searchQuery: _searchQuery,
            onSearchChanged: (value) => setState(() => _searchQuery = value),
            onClearSearch: () {
              _searchController.clear();
              setState(() => _searchQuery = '');
            },
            activeMonthLabel: _formatMonthKeyFull(activeMonthKey),
            isMonthSettled: isMonthSettled,
            canGoPrevMonth: activeIdx > 0,
            canGoNextMonth: activeIdx < chronologicalKeys.length - 1,
            onPrevMonth: () => setState(() {
              _selectedMonthKey = chronologicalKeys[activeIdx - 1];
              _showMonthDrawer = false;
            }),
            onNextMonth: () => setState(() {
              _selectedMonthKey = chronologicalKeys[activeIdx + 1];
              _showMonthDrawer = false;
            }),
            isSearching: isSearching,
            displayedExpenses: desktopExpenses,
            filterChips: desktopFilterChips,
            monthTotalCents: monthTotalCents,
            monthRemainingCents: monthRemainingCents,
            dateFormat: dateFormat,
            onTogglePaid: _togglePaid,
            onDelete: (exp) => confirmAndDeletePersonalExpense(
              context: context,
              ref: ref,
              expense: exp,
              allPersonalExpenses: expenses,
            ),
            onOpenLocation: (exp) {
              if (exp.hasLocation) {
                ref.read(locationServiceProvider).openInMaps(exp.location!);
              }
            },
          );
        }

        return Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: Column(
              children: [
                // ── Barra de Pesquisa fixa no topo (não perde foco nem pula ao digitar) ──
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                  child: TextField(
                    key: const ValueKey('personal_expenses_search_field'),
                    controller: _searchController,
                    focusNode: _searchFocusNode,
                    textInputAction: TextInputAction.search,
                    onChanged: (value) => setState(() => _searchQuery = value),
                    decoration: InputDecoration(
                      hintText:
                          'Buscar em todos os meses (título, cartão, local)...',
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
                ),
                Expanded(
                  child: ListView(
                    keyboardDismissBehavior:
                        ScrollViewKeyboardDismissBehavior.onDrag,
                    padding: const EdgeInsets.fromLTRB(16, 4, 16, 96),
                    children: [
                      // ── Seletor de Mês estilo Dashboard ──
                      if (!isSearching) ...[
                  Card(
                    clipBehavior: Clip.antiAlias,
                    child: Column(
                      children: [
                        Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 6,
                          ),
                          child: Row(
                            children: [
                              IconButton(
                                tooltip: 'Mês anterior',
                                onPressed: activeIdx > 0
                                    ? () => setState(() {
                                        _selectedMonthKey =
                                            chronologicalKeys[activeIdx - 1];
                                        _showMonthDrawer = false;
                                      })
                                    : null,
                                icon: const Icon(Icons.chevron_left_rounded),
                              ),
                              Expanded(
                                child: InkWell(
                                  borderRadius: BorderRadius.circular(12),
                                  onTap: () => setState(
                                    () => _showMonthDrawer = !_showMonthDrawer,
                                  ),
                                  child: Padding(
                                    padding: const EdgeInsets.symmetric(
                                      vertical: 4,
                                    ),
                                    child: Column(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Row(
                                          mainAxisAlignment:
                                              MainAxisAlignment.center,
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            Flexible(
                                              child: Text(
                                                _formatMonthKeyFull(
                                                  activeMonthKey,
                                                ),
                                                maxLines: 1,
                                                overflow: TextOverflow.ellipsis,
                                                style: theme
                                                    .textTheme
                                                    .titleMedium
                                                    ?.copyWith(
                                                      fontWeight:
                                                          FontWeight.w800,
                                                    ),
                                              ),
                                            ),
                                            const SizedBox(width: 6),
                                            Container(
                                              padding:
                                                  const EdgeInsets.symmetric(
                                                    horizontal: 7,
                                                    vertical: 2,
                                                  ),
                                              decoration: BoxDecoration(
                                                color: isMonthSettled
                                                    ? successBg
                                                    : theme
                                                          .colorScheme
                                                          .primaryContainer,
                                                borderRadius:
                                                    BorderRadius.circular(999),
                                              ),
                                              child: Text(
                                                isMonthSettled
                                                    ? 'Quitado ✓'
                                                    : 'Em aberto',
                                                style: theme
                                                    .textTheme
                                                    .labelSmall
                                                    ?.copyWith(
                                                      fontSize: 10.5,
                                                      fontWeight:
                                                          FontWeight.w800,
                                                      color: isMonthSettled
                                                          ? successFg
                                                          : theme
                                                                .colorScheme
                                                                .onPrimaryContainer,
                                                    ),
                                              ),
                                            ),
                                          ],
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          _showMonthDrawer
                                              ? 'Ocultar lista de meses ▴'
                                              : 'Toque para pular para outro mês ▾',
                                          style: theme.textTheme.labelSmall
                                              ?.copyWith(
                                                color: theme
                                                    .colorScheme
                                                    .onSurfaceVariant,
                                              ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                              IconButton(
                                tooltip: 'Próximo mês',
                                onPressed:
                                    activeIdx >= 0 &&
                                        activeIdx < chronologicalKeys.length - 1
                                    ? () => setState(() {
                                        _selectedMonthKey =
                                            chronologicalKeys[activeIdx + 1];
                                        _showMonthDrawer = false;
                                      })
                                    : null,
                                icon: const Icon(Icons.chevron_right_rounded),
                              ),
                            ],
                          ),
                        ),
                        if (_showMonthDrawer) ...[
                          const Divider(height: 1),
                          Container(
                            width: double.infinity,
                            color: theme.colorScheme.surfaceContainerHigh
                                .withValues(alpha: 0.65),
                            padding: const EdgeInsets.all(10),
                            child: Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: [
                                for (final mKey in chronologicalKeys)
                                  ChoiceChip(
                                    label: Text(
                                      '${_formatMonthKeyShort(mKey)} ${settledSet.contains(mKey) ? '✓' : '•'}',
                                    ),
                                    selected: mKey == activeMonthKey,
                                    onSelected: (_) => setState(() {
                                      _selectedMonthKey = mKey;
                                      _showMonthDrawer = false;
                                    }),
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),

                  // ── Card Hero de Resumo do Mês ──
                  Container(
                    decoration: BoxDecoration(
                      gradient: AppTheme.heroGradient(theme.brightness),
                      borderRadius: BorderRadius.circular(22),
                      boxShadow: [
                        BoxShadow(
                          color: const Color(0xFF1D4ED8).withValues(
                            alpha: isDark ? 0.25 : 0.18,
                          ),
                          blurRadius: 16,
                          offset: const Offset(0, 8),
                        ),
                      ],
                    ),
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Total em ${_formatMonthKeyFull(activeMonthKey)}',
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: Colors.white.withValues(
                                        alpha: 0.85,
                                      ),
                                      fontSize: 12,
                                      fontWeight: FontWeight.w500,
                                    ),
                                  ),
                                  const SizedBox(height: 3),
                                  FittedBox(
                                    fit: BoxFit.scaleDown,
                                    alignment: Alignment.centerLeft,
                                    child: Text(
                                      CurrencyUtils.formatCents(
                                        monthTotalCents,
                                      ),
                                      style: theme.textTheme.headlineSmall
                                          ?.copyWith(
                                            color: Colors.white,
                                            fontWeight: FontWeight.w900,
                                            fontFeatures: const [
                                              FontFeature.tabularFigures(),
                                            ],
                                          ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            const SizedBox(width: 8),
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
                                '${monthExpenses.length} ${monthExpenses.length == 1 ? 'item' : 'itens'}',
                                style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(999),
                          child: LinearProgressIndicator(
                            value: monthProgress,
                            minHeight: 6,
                            backgroundColor: Colors.white.withValues(
                              alpha: 0.22,
                            ),
                            color: const Color(0xFF34D399),
                          ),
                        ),
                        const SizedBox(height: 7),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Flexible(
                              child: Text(
                                '${monthPaidItems.length}/${monthExpenses.length} pagas (${CurrencyUtils.formatCents(monthPaidCents)})',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  color: Colors.white.withValues(alpha: 0.9),
                                  fontSize: 11.5,
                                  fontWeight: FontWeight.w600,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Text(
                              isMonthSettled
                                  ? 'Tudo quitado ✓'
                                  : 'Falta ${CurrencyUtils.formatCents(monthRemainingCents)}',
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.92),
                                fontSize: 11.5,
                                fontWeight: FontWeight.w700,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                ],

                // ── Modo Pesquisa Multi-Mês ──
                if (isSearching) ...[
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        ChoiceChip(
                          label: const Text('Todos os meses'),
                          selected: _searchScope == _SearchScope.allMonths,
                          onSelected: (_) => setState(
                            () => _searchScope = _SearchScope.allMonths,
                          ),
                        ),
                        const SizedBox(width: 8),
                        ChoiceChip(
                          label: Text(
                            'Só ${_formatMonthKeyFull(activeMonthKey)}',
                          ),
                          selected: _searchScope == _SearchScope.currentMonth,
                          onSelected: (_) => setState(
                            () => _searchScope = _SearchScope.currentMonth,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 10),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 14,
                      vertical: 10,
                    ),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.primaryContainer,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Flexible(
                          child: Text(
                            '$searchTotalCount ${searchTotalCount == 1 ? 'resultado' : 'resultados'} '
                            'em ${searchMonthKeys.length} ${searchMonthKeys.length == 1 ? 'mês' : 'meses'}',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.labelMedium?.copyWith(
                              color: theme.colorScheme.onPrimaryContainer,
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          CurrencyUtils.formatCents(searchTotalCents),
                          style: theme.textTheme.labelLarge?.copyWith(
                            color: theme.colorScheme.onPrimaryContainer,
                            fontWeight: FontWeight.w900,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  if (searchMonthKeys.isEmpty)
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(28),
                        child: Column(
                          children: [
                            Icon(
                              Icons.search_off_rounded,
                              size: 44,
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                            const SizedBox(height: 8),
                            Text(
                              'Nenhum resultado encontrado para "$query".',
                              textAlign: TextAlign.center,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                    )
                  else
                    for (final mKey in searchMonthKeys) ...[
                      Padding(
                        padding: const EdgeInsets.fromLTRB(4, 6, 4, 6),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              '${_formatMonthKeyFull(mKey).toUpperCase()}'
                              '${settledSet.contains(mKey) ? ' · QUITADO ✓' : ''}',
                              style: theme.textTheme.labelSmall?.copyWith(
                                fontWeight: FontWeight.w800,
                                letterSpacing: 0.5,
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                            Text(
                              '${searchGrouped[mKey]!.length} ${searchGrouped[mKey]!.length == 1 ? 'item' : 'itens'}',
                              style: theme.textTheme.labelSmall?.copyWith(
                                fontWeight: FontWeight.w700,
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Card(
                        clipBehavior: Clip.antiAlias,
                        child: Column(
                          children: [
                            for (
                              var i = 0;
                              i < searchGrouped[mKey]!.length;
                              i++
                            ) ...[
                              if (i > 0)
                                Divider(
                                  height: 1,
                                  color: theme.colorScheme.outlineVariant
                                      .withValues(alpha: 0.65),
                                ),
                              _ExpenseStripeRow(
                                expense: searchGrouped[mKey]![i],
                                isStriped: i.isOdd,
                                dateFormat: dateFormat,
                                highlightQuery: query,
                                onTogglePaid: () =>
                                    _togglePaid(searchGrouped[mKey]![i]),
                                onView: () => context.push(
                                  '/expense-detail',
                                  extra: ExpenseDetailArgs(
                                    expense: searchGrouped[mKey]![i],
                                  ),
                                ),
                                onEdit: () => context.push(
                                  '/expense-form',
                                  extra: ExpenseFormArgs(
                                    existing: searchGrouped[mKey]![i],
                                  ),
                                ),
                                onDelete: () => confirmAndDeletePersonalExpense(
                                  context: context,
                                  ref: ref,
                                  expense: searchGrouped[mKey]![i],
                                  allPersonalExpenses: expenses,
                                ),
                                onOpenLocation:
                                    searchGrouped[mKey]![i].hasLocation
                                    ? () => ref
                                          .read(locationServiceProvider)
                                          .openInMaps(
                                            searchGrouped[mKey]![i].location!,
                                          )
                                    : null,
                              ),
                            ],
                          ],
                        ),
                      ),
                      const SizedBox(height: 8),
                    ],
                ] else ...[
                  // ── Modo Visualização Direta do Mês ──
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      children: [
                        ChoiceChip(
                          label: const Text('Todas'),
                          selected: _monthFilter == _MonthFilter.all,
                          onSelected: (_) =>
                              setState(() => _monthFilter = _MonthFilter.all),
                        ),
                        const SizedBox(width: 8),
                        ChoiceChip(
                          label: const Text('Em aberto'),
                          selected: _monthFilter == _MonthFilter.open,
                          onSelected: (_) =>
                              setState(() => _monthFilter = _MonthFilter.open),
                        ),
                        const SizedBox(width: 8),
                        ChoiceChip(
                          label: const Text('Pagas'),
                          selected: _monthFilter == _MonthFilter.paid,
                          onSelected: (_) =>
                              setState(() => _monthFilter = _MonthFilter.paid),
                        ),
                        const SizedBox(width: 8),
                        ChoiceChip(
                          label: const Text('Parceladas'),
                          selected: _monthFilter == _MonthFilter.installments,
                          onSelected: (_) => setState(
                            () => _monthFilter = _MonthFilter.installments,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 12),
                  if (visibleMonthExpenses.isEmpty)
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(28),
                        child: Text(
                          'Nenhuma despesa encontrada neste filtro em ${_formatMonthKeyFull(activeMonthKey)}.',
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
                          for (
                            var i = 0;
                            i < visibleMonthExpenses.length;
                            i++
                          ) ...[
                            if (i > 0)
                              Divider(
                                height: 1,
                                color: AppTheme.stripeDividerColor(
                                  theme.brightness,
                                ),
                              ),
                            _ExpenseStripeRow(
                              expense: visibleMonthExpenses[i],
                              isStriped: i.isOdd,
                              dateFormat: dateFormat,
                              onTogglePaid: () =>
                                  _togglePaid(visibleMonthExpenses[i]),
                              onView: () => context.push(
                                '/expense-detail',
                                extra: ExpenseDetailArgs(
                                  expense: visibleMonthExpenses[i],
                                ),
                              ),
                              onEdit: () => context.push(
                                '/expense-form',
                                extra: ExpenseFormArgs(
                                  existing: visibleMonthExpenses[i],
                                ),
                              ),
                              onDelete: () => confirmAndDeletePersonalExpense(
                                context: context,
                                ref: ref,
                                expense: visibleMonthExpenses[i],
                                allPersonalExpenses: expenses,
                              ),
                              onOpenLocation:
                                  visibleMonthExpenses[i].hasLocation
                                  ? () => ref
                                        .read(locationServiceProvider)
                                        .openInMaps(
                                          visibleMonthExpenses[i].location!,
                                        )
                                  : null,
                            ),
                          ],
                        ],
                      ),
                    ),
                ],
                    ],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _ExpenseStripeRow extends StatelessWidget {
  const _ExpenseStripeRow({
    required this.expense,
    required this.isStriped,
    required this.dateFormat,
    required this.onTogglePaid,
    required this.onView,
    required this.onEdit,
    required this.onDelete,
    this.highlightQuery = '',
    this.onOpenLocation,
  });

  final Expense expense;
  final bool isStriped;
  final DateFormat dateFormat;
  final VoidCallback onTogglePaid;
  final VoidCallback onView;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final String highlightQuery;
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
    final metaText = [
      expense.categoryLabel,
      dateFormat.format(expense.date),
      if (expense.paymentMethodName != null) expense.paymentMethodName!,
    ].join(' • ');

    final statusBorderColor = AppTheme.expenseStatusBorderColor(
      isPaid: expense.isPaid,
      isInstallment: expense.isInstallment,
      brightness: theme.brightness,
    );

    return Material(
      color: rowBgColor,
      child: InkWell(
        onTap: onView,
        child: Container(
          decoration: BoxDecoration(
            border: Border(
              left: BorderSide(color: statusBorderColor, width: 4),
            ),
          ),
          padding: const EdgeInsets.fromLTRB(8, 11, 6, 11),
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
                    padding: const EdgeInsets.all(5),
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
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: statusBorderColor.withValues(
                    alpha: isDark ? 0.22 : 0.15,
                  ),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  expense.categoryIcon,
                  size: 18,
                  color: statusBorderColor,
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
                          child: _HighlightedText(
                            text: expense.title,
                            query: highlightQuery,
                            maxLines: 1,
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
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: AppTheme.amountPillColor(theme.brightness),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: Text(
                            CurrencyUtils.formatCents(
                              expense.totalAmountInCents,
                            ),
                            maxLines: 1,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w800,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                              color: expense.isPaid
                                  ? theme.colorScheme.onSurface.withValues(
                                      alpha: 0.6,
                                    )
                                  : theme.colorScheme.onSurface,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Row(
                      children: [
                        Expanded(
                          child: _HighlightedText(
                            text: metaText,
                            query: highlightQuery,
                            maxLines: 1,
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
                              child: _HighlightedText(
                                text: expense.location!.displayTitle,
                                query: highlightQuery,
                                maxLines: 1,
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
                      minWidth: 30,
                      minHeight: 30,
                    ),
                    padding: EdgeInsets.zero,
                    icon: Icon(
                      Icons.edit_outlined,
                      size: 18,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                    onPressed: onEdit,
                  ),
                  IconButton(
                    tooltip: 'Excluir despesa',
                    visualDensity: VisualDensity.compact,
                    constraints: const BoxConstraints(
                      minWidth: 30,
                      minHeight: 30,
                    ),
                    padding: EdgeInsets.zero,
                    icon: Icon(
                      Icons.delete_outline,
                      size: 18,
                      color: theme.colorScheme.error,
                    ),
                    onPressed: onDelete,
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

class _HighlightedText extends StatelessWidget {
  const _HighlightedText({
    required this.text,
    required this.query,
    required this.style,
    this.maxLines = 1,
  });

  final String text;
  final String query;
  final TextStyle? style;
  final int maxLines;

  @override
  Widget build(BuildContext context) {
    final trimmed = query.trim();
    if (trimmed.isEmpty) {
      return Text(
        text,
        maxLines: maxLines,
        overflow: TextOverflow.ellipsis,
        style: style,
      );
    }

    final lowerText = text.toLowerCase();
    final lowerQuery = trimmed.toLowerCase();
    final matchIndex = lowerText.indexOf(lowerQuery);
    if (matchIndex < 0) {
      return Text(
        text,
        maxLines: maxLines,
        overflow: TextOverflow.ellipsis,
        style: style,
      );
    }

    final isDark = Theme.of(context).brightness == Brightness.dark;
    final highlightBg = isDark
        ? const Color(0xFFFACC15).withValues(alpha: 0.28)
        : const Color(0xFFFEF08A);
    final highlightFg = isDark
        ? const Color(0xFFFEF08A)
        : const Color(0xFF713F12);

    final spans = <TextSpan>[];
    var start = 0;
    var index = matchIndex;
    while (index >= 0) {
      if (index > start) {
        spans.add(TextSpan(text: text.substring(start, index)));
      }
      spans.add(
        TextSpan(
          text: text.substring(index, index + trimmed.length),
          style: TextStyle(
            backgroundColor: highlightBg,
            color: highlightFg,
            fontWeight: FontWeight.w800,
          ),
        ),
      );
      start = index + trimmed.length;
      index = lowerText.indexOf(lowerQuery, start);
    }
    if (start < text.length) {
      spans.add(TextSpan(text: text.substring(start)));
    }

    return Text.rich(
      TextSpan(style: style, children: spans),
      maxLines: maxLines,
      overflow: TextOverflow.ellipsis,
    );
  }
}
