import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/ui/web_desktop_helpers.dart';
import '../../../core/utils/currency_utils.dart';
import '../../../core/utils/installment_calculator.dart';
import '../../auth/presentation/auth_providers.dart';
import '../../expenses/domain/expense.dart';
import '../../expenses/presentation/expense_detail_screen.dart';
import '../../expenses/presentation/expense_providers.dart';
import '../../groups/domain/group.dart';
import '../../groups/presentation/group_providers.dart';
import '../../payment_methods/domain/payment_method.dart';
import '../../payment_methods/presentation/payment_method_providers.dart';
import '../../settings/presentation/settings_providers.dart';
import '../domain/monthly_conference_calculator.dart';
import 'dashboard_providers.dart';

class MonthlyConferenceScreen extends ConsumerStatefulWidget {
  const MonthlyConferenceScreen({super.key, this.initialMonth});

  final DateTime? initialMonth;

  @override
  ConsumerState<MonthlyConferenceScreen> createState() =>
      _MonthlyConferenceScreenState();
}

class _MonthlyConferenceScreenState
    extends ConsumerState<MonthlyConferenceScreen> {
  late DateTime _selectedMonth;

  @override
  void initState() {
    super.initState();
    final DateTime base =
        widget.initialMonth ?? ref.read(selectedDashboardMonthProvider);
    _selectedMonth = DateTime(base.year, base.month);
  }

  void _shiftMonth(int delta) {
    final shifted = InstallmentCalculator.addMonthsClamped(
      _selectedMonth,
      delta,
    );
    setState(() {
      _selectedMonth = DateTime(shifted.year, shifted.month);
    });
  }

  void _toggleItemPaid(MonthlyConferenceItem item, bool isPaid) {
    final currentUid = ref.read(authStateProvider).value?.uid;
    if (currentUid == null) return;
    ref
        .read(expenseRepositoryProvider)
        .toggleExpensePaid(
          ownerId: item.expense.ownerId.isNotEmpty
              ? item.expense.ownerId
              : currentUid,
          expenseId: item.expense.id,
          isPaid: isPaid,
          groupId: item.group?.id,
        );
  }

  void _markAllPaid(List<MonthlyConferenceItem> items) {
    for (final item in items) {
      if (!item.isPaid) {
        _toggleItemPaid(item, true);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final authUser = ref.watch(authStateProvider).value;
    final appUser = ref.watch(currentAppUserProvider).value;
    final currentUserId = authUser?.uid ?? '';
    final currentUserName =
        appUser?.name ?? authUser?.displayName ?? 'Você';

    final personalExpenses =
        ref.watch(personalExpensesProvider).value ?? const <Expense>[];
    final personalMethods =
        ref.watch(paymentMethodsProvider).value ?? const <PaymentMethod>[];
    final groups = ref.watch(userGroupsProvider).value ?? const <Group>[];
    final startDay = ref.watch(
      appSettingsProvider.select((s) => s.financialMonthStartDay),
    );

    final groupExpensesByGroupId = <String, List<Expense>>{};
    for (final group in groups) {
      groupExpensesByGroupId[group.id] =
          ref.watch(groupExpensesProvider(group.id)).value ?? const <Expense>[];
    }

    final summary = MonthlyConferenceCalculator.build(
      year: _selectedMonth.year,
      month: _selectedMonth.month,
      currentUserId: currentUserId,
      currentUserName: currentUserName,
      personalExpenses: personalExpenses,
      personalPaymentMethods: personalMethods,
      groups: groups,
      groupExpensesByGroupId: groupExpensesByGroupId,
      financialMonthStartDay: startDay,
    );

    return Scaffold(
      appBar: isWebDesktopLayout(context)
          ? null
          : AppBar(title: const Text('Conferência Mensal')),
      body: MonthlyConferenceBody(
        summary: summary,
        onPreviousMonth: () => _shiftMonth(-1),
        onNextMonth: () => _shiftMonth(1),
        onTogglePaid: _toggleItemPaid,
        onMarkSectionPaid: _markAllPaid,
        onOpenDetail: (item) => context.push(
          '/expense-detail',
          extra: ExpenseDetailArgs(expense: item.expense, group: item.group),
        ),
      ),
    );
  }
}

/// Corpo interativo da tela de Conferência Mensal (isolado para testes de widget).
class MonthlyConferenceBody extends StatefulWidget {
  const MonthlyConferenceBody({
    super.key,
    required this.summary,
    required this.onPreviousMonth,
    required this.onNextMonth,
    required this.onTogglePaid,
    required this.onMarkSectionPaid,
    required this.onOpenDetail,
  });

  final MonthlyConferenceSummary summary;
  final VoidCallback onPreviousMonth;
  final VoidCallback onNextMonth;
  final void Function(MonthlyConferenceItem item, bool isPaid) onTogglePaid;
  final ValueChanged<List<MonthlyConferenceItem>> onMarkSectionPaid;
  final ValueChanged<MonthlyConferenceItem> onOpenDetail;

  @override
  State<MonthlyConferenceBody> createState() => _MonthlyConferenceBodyState();
}

class _MonthlyConferenceBodyState extends State<MonthlyConferenceBody> {
  ConferenceStatusFilter _statusFilter = ConferenceStatusFilter.all;
  String? _selectedCardOwner;

  static final _dateFormat = DateFormat('dd/MM/yyyy');

  String _monthTitle(int year, int month) {
    const names = [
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
    return '${names[(month - 1).clamp(0, 11)]} de $year';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final financialColors = theme.extension<FinancialColors>();
    final positiveColor = financialColors?.positive ?? Colors.green;
    final warningColor = Colors.amber.shade700;

    final owners = widget.summary.availableCardOwners;
    final effectiveOwner =
        (_selectedCardOwner != null && owners.contains(_selectedCardOwner))
        ? _selectedCardOwner
        : null;

    final view = widget.summary.filter(
      statusFilter: _statusFilter,
      cardOwnerName: effectiveOwner,
    );

    final personalItems = view.personalCardItems;
    final groupItems = view.groupItems;
    final showPersonalSection =
        personalItems.isNotEmpty ||
        _statusFilter == ConferenceStatusFilter.all ||
        _statusFilter == ConferenceStatusFilter.onlyCards;
    final showGroupSection =
        groupItems.isNotEmpty ||
        _statusFilter == ConferenceStatusFilter.all ||
        _statusFilter == ConferenceStatusFilter.onlyGroups;
    final pct = (view.progressRatio * 100).round();

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 920),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 40),
          children: [
            // Card de resumo do mês + seletor de mês
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        IconButton(
                          tooltip: 'Mês anterior',
                          onPressed: widget.onPreviousMonth,
                          icon: const Icon(Icons.chevron_left_rounded),
                        ),
                        Expanded(
                          child: Text(
                            _monthTitle(
                              widget.summary.year,
                              widget.summary.month,
                            ),
                            textAlign: TextAlign.center,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w800,
                            ),
                          ),
                        ),
                        IconButton(
                          tooltip: 'Próximo mês',
                          onPressed: widget.onNextMonth,
                          icon: const Icon(Icons.chevron_right_rounded),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: _KpiTile(
                            label: 'Total',
                            value: CurrencyUtils.formatCents(view.totalCents),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _KpiTile(
                            label: 'Quitado',
                            value: CurrencyUtils.formatCents(view.paidCents),
                            valueColor: positiveColor,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _KpiTile(
                            label: 'Falta quitar',
                            value: CurrencyUtils.formatCents(
                              view.remainingCents,
                            ),
                            valueColor: view.remainingCents > 0
                                ? warningColor
                                : positiveColor,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(999),
                      child: LinearProgressIndicator(
                        value: view.progressRatio,
                        minHeight: 8,
                        color: positiveColor,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          '${view.paidCount} de ${view.totalCount} dívidas quitadas',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        Text(
                          '$pct%',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: positiveColor,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),

            // Filtros de status / tipo
            Wrap(
              spacing: 8,
              runSpacing: 6,
              children: [
                _statusChip('Todas', ConferenceStatusFilter.all),
                _statusChip('Em aberto', ConferenceStatusFilter.open),
                _statusChip('Quitadas', ConferenceStatusFilter.paid),
                _statusChip('Só Cartões', ConferenceStatusFilter.onlyCards),
                _statusChip('Só Grupos', ConferenceStatusFilter.onlyGroups),
              ],
            ),

            // Filtro por titular do cartão ("Cartões de:")
            if (owners.isNotEmpty) ...[
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    'Cartões de:',
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  ChoiceChip(
                    label: const Text('Todas as pessoas'),
                    selected: effectiveOwner == null,
                    onSelected: (_) =>
                        setState(() => _selectedCardOwner = null),
                  ),
                  for (final owner in owners)
                    ChoiceChip(
                      label: Text(
                        owner,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      selected: effectiveOwner == owner,
                      onSelected: (_) => setState(
                        () => _selectedCardOwner = effectiveOwner == owner
                            ? null
                            : owner,
                      ),
                    ),
                ],
              ),
            ],

            // Seção 1: Individuais em Cartões
            if (showPersonalSection) ...[
              const SizedBox(height: 16),
              _SectionBar(
                icon: Icons.credit_card_rounded,
                title:
                    'Individuais em Cartões (${CurrencyUtils.formatCents(view.personalCardsSubtotalCents)})',
                showMarkAll: personalItems.any((i) => !i.isPaid),
                onMarkAll: () => widget.onMarkSectionPaid(personalItems),
              ),
              const SizedBox(height: 8),
              if (personalItems.isEmpty)
                const _EmptyConferenceCard(
                  message: 'Nenhuma dívida individual em cartão neste filtro.',
                )
              else
                Card(
                  clipBehavior: Clip.antiAlias,
                  child: Column(
                    children: [
                      for (var i = 0; i < personalItems.length; i++) ...[
                        if (i > 0)
                          Divider(
                            height: 1,
                            color: AppTheme.stripeDividerColor(
                              theme.brightness,
                            ),
                          ),
                        _ConferenceRow(
                          item: personalItems[i],
                          isStriped: i.isOdd,
                          dateLabel: _dateFormat.format(
                            personalItems[i].expense.date,
                          ),
                          positiveColor: positiveColor,
                          onToggle: () => widget.onTogglePaid(
                            personalItems[i],
                            !personalItems[i].isPaid,
                          ),
                          onOpenDetail: () =>
                              widget.onOpenDetail(personalItems[i]),
                        ),
                      ],
                    ],
                  ),
                ),
            ],

            // Seção 2: Dívidas em Grupos
            if (showGroupSection) ...[
              const SizedBox(height: 18),
              _SectionBar(
                icon: Icons.groups_rounded,
                title:
                    'Dívidas em Grupos (${CurrencyUtils.formatCents(view.groupsSubtotalCents)})',
                showMarkAll: groupItems.any((i) => !i.isPaid),
                onMarkAll: () => widget.onMarkSectionPaid(groupItems),
              ),
              const SizedBox(height: 8),
              if (groupItems.isEmpty)
                const _EmptyConferenceCard(
                  message: 'Nenhuma dívida de grupo neste filtro.',
                )
              else
                Card(
                  clipBehavior: Clip.antiAlias,
                  child: Column(
                    children: [
                      for (var i = 0; i < groupItems.length; i++) ...[
                        if (i > 0)
                          Divider(
                            height: 1,
                            color: AppTheme.stripeDividerColor(
                              theme.brightness,
                            ),
                          ),
                        _ConferenceRow(
                          item: groupItems[i],
                          isStriped: i.isOdd,
                          dateLabel: _dateFormat.format(
                            groupItems[i].expense.date,
                          ),
                          positiveColor: positiveColor,
                          onToggle: () => widget.onTogglePaid(
                            groupItems[i],
                            !groupItems[i].isPaid,
                          ),
                          onOpenDetail: () =>
                              widget.onOpenDetail(groupItems[i]),
                        ),
                      ],
                    ],
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _statusChip(String label, ConferenceStatusFilter value) {
    return ChoiceChip(
      label: Text(label),
      selected: _statusFilter == value,
      onSelected: (_) => setState(() => _statusFilter = value),
    );
  }
}

class _KpiTile extends StatelessWidget {
  const _KpiTile({
    required this.label,
    required this.value,
    this.valueColor,
  });

  final String label;
  final String value;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.labelSmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w800,
              color: valueColor,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

class _SectionBar extends StatelessWidget {
  const _SectionBar({
    required this.icon,
    required this.title,
    required this.showMarkAll,
    required this.onMarkAll,
  });

  final IconData icon;
  final String title;
  final bool showMarkAll;
  final VoidCallback onMarkAll;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      children: [
        Icon(icon, size: 18, color: theme.colorScheme.primary),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            title,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w800,
            ),
          ),
        ),
        if (showMarkAll) ...[
          const SizedBox(width: 8),
          TextButton(
            onPressed: onMarkAll,
            style: TextButton.styleFrom(
              visualDensity: VisualDensity.compact,
            ),
            child: const Text('Quitar todas'),
          ),
        ],
      ],
    );
  }
}

class _EmptyConferenceCard extends StatelessWidget {
  const _EmptyConferenceCard({required this.message});

  final String message;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Text(
          message,
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyMedium?.copyWith(
            color: theme.colorScheme.onSurfaceVariant,
          ),
        ),
      ),
    );
  }
}

class _ConferenceRow extends StatelessWidget {
  const _ConferenceRow({
    required this.item,
    required this.isStriped,
    required this.dateLabel,
    required this.positiveColor,
    required this.onToggle,
    required this.onOpenDetail,
  });

  final MonthlyConferenceItem item;
  final bool isStriped;
  final String dateLabel;
  final Color positiveColor;
  final VoidCallback onToggle;
  final VoidCallback onOpenDetail;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final bgColor = isStriped
        ? AppTheme.stripeColor(theme.brightness)
        : theme.colorScheme.surface;
    final borderColor = AppTheme.expenseStatusBorderColor(
      isPaid: item.isPaid,
      isInstallment: item.expense.isInstallment,
      brightness: theme.brightness,
    );

    final badgeText = item.kind == ConferenceItemKind.group
        ? (item.group?.name ?? 'Grupo')
        : (item.cardName ?? 'Cartão');

    final subtitleParts = <String>[
      dateLabel,
      if (item.cardName != null && item.cardName!.isNotEmpty) item.cardName!,
      'Titular: ${item.cardOwnerName}',
      if (item.expense.isInstallment)
        'Parcela ${item.expense.installmentLabel}',
    ];

    return Material(
      color: bgColor,
      child: InkWell(
        onTap: onToggle,
        child: Container(
          decoration: BoxDecoration(
            border: Border(left: BorderSide(color: borderColor, width: 4)),
          ),
          padding: const EdgeInsets.fromLTRB(6, 10, 8, 10),
          child: Row(
            children: [
              Checkbox(
                value: item.isPaid,
                activeColor: positiveColor,
                onChanged: (_) => onToggle(),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            item.expense.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                              decoration: item.isPaid
                                  ? TextDecoration.lineThrough
                                  : null,
                              color: item.isPaid
                                  ? theme.colorScheme.onSurfaceVariant
                                  : null,
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 2,
                          ),
                          decoration: BoxDecoration(
                            color: item.kind == ConferenceItemKind.group
                                ? theme.colorScheme.tertiaryContainer
                                : theme.colorScheme.secondaryContainer,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            badgeText,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.labelSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                              color: item.kind == ConferenceItemKind.group
                                  ? theme.colorScheme.onTertiaryContainer
                                  : theme.colorScheme.onSecondaryContainer,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitleParts.join(' • '),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    CurrencyUtils.formatCents(item.userAmountInCents),
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: item.isPaid ? positiveColor : null,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  Text(
                    item.isPaid ? 'Quitada' : 'Em aberto',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: item.isPaid
                          ? positiveColor
                          : theme.colorScheme.onSurfaceVariant,
                      fontWeight: item.isPaid ? FontWeight.w700 : null,
                    ),
                  ),
                ],
              ),
              IconButton(
                tooltip: 'Ver detalhes',
                visualDensity: VisualDensity.compact,
                constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                padding: EdgeInsets.zero,
                icon: Icon(
                  Icons.visibility_outlined,
                  size: 18,
                  color: theme.colorScheme.primary,
                ),
                onPressed: onOpenDetail,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
