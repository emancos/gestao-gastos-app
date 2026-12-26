import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/currency_utils.dart';
import '../../../../core/utils/dashboard_calculator.dart';
import 'card_statement_sheet.dart';
import 'dashboard_detail_sheets.dart';

/// Card consolidado com o detalhamento dos SEUS cartões e dos cartões de MEMBROS dos grupos no mês.
class DashboardCardsDebtSection extends StatelessWidget {
  const DashboardCardsDebtSection({super.key, required this.summary});

  final DashboardSummary summary;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final financialColors = theme.extension<FinancialColors>();
    final hasAnyCard =
        summary.myCards.isNotEmpty || summary.memberCards.isNotEmpty;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(
                  Icons.credit_card_rounded,
                  color: theme.colorScheme.primary,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Dívidas em Cartões no Mês',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                TextButton(
                  onPressed: () => context.push('/payment-methods'),
                  child: const Text('Gerenciar'),
                ),
              ],
            ),
            const SizedBox(height: 8),
            // Mini-resumo: Meus Cartões vs. Cartões de Membros
            Row(
              children: [
                Expanded(
                  child: _MiniMetricBox(
                    label: 'Nos meus cartões',
                    value: CurrencyUtils.formatCents(
                      summary.myCardsTotalChargedInCents,
                    ),
                    helper:
                        summary.myCardsTotalChargedInCents !=
                            summary.myCardsMyShareInCents
                        ? 'Sua parte: ${CurrencyUtils.formatCents(summary.myCardsMyShareInCents)}'
                        : 'Fatura no mês',
                    accentColor: theme.colorScheme.primary,
                    onTap: () => showCardsOverviewSheet(
                      context,
                      summary: summary,
                      filter: CardsOverviewFilter.myCards,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _MiniMetricBox(
                    label: 'Cartões de membros',
                    value: CurrencyUtils.formatCents(
                      summary.memberCardsTotalOwedInCents,
                    ),
                    helper: 'Sua parte devida',
                    accentColor: summary.memberCardsTotalOwedInCents > 0
                        ? (financialColors?.negative ?? theme.colorScheme.error)
                        : (financialColors?.neutral ??
                              theme.colorScheme.onSurfaceVariant),
                    onTap: () => showCardsOverviewSheet(
                      context,
                      summary: summary,
                      filter: CardsOverviewFilter.memberCards,
                    ),
                  ),
                ),
              ],
            ),
            if (!hasAnyCard) ...[
              const SizedBox(height: 14),
              Text(
                'Nenhum gasto em cartão registrado neste mês. Vincule uma forma de pagamento às despesas para ver o detalhamento por cartão.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
            if (summary.myCards.isNotEmpty) ...[
              const SizedBox(height: 16),
              Text(
                'Meus Cartões',
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 8),
              ...summary.myCards.map(
                (card) => _MyCardTile(
                  card: card,
                  onTap: () => showCardStatementSheet(
                    context,
                    card: card,
                    year: summary.year,
                    month: summary.month,
                  ),
                ),
              ),
            ],
            if (summary.memberCards.isNotEmpty) ...[
              const SizedBox(height: 16),
              Text(
                'Cartões de Membros dos Grupos',
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 8),
              ...summary.memberCards.map(
                (card) => _MemberCardTile(
                  card: card,
                  onTap: () => showCardStatementSheet(
                    context,
                    card: card,
                    year: summary.year,
                    month: summary.month,
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _MyCardTile extends StatelessWidget {
  const _MyCardTile({required this.card, required this.onTap});

  final CardDebtItem card;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final financialColors = theme.extension<FinancialColors>();
    final usageRatio = card.limitUsageRatio;

    final details = <String>[
      card.cardType.label,
      '${card.itemsCount} lançamento(s)',
      if (card.dueDay != null) 'Vence dia ${card.dueDay}',
    ];

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: theme.colorScheme.surfaceContainerHighest.withValues(
          alpha: 0.55,
        ),
        borderRadius: BorderRadius.circular(12),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            card.cardName,
                            style: theme.textTheme.bodyLarge?.copyWith(
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                          Text(
                            details.join(' • '),
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          CurrencyUtils.formatCents(card.totalChargedInCents),
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.bold,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                        Text(
                          'Total na fatura',
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(width: 4),
                    Icon(
                      Icons.chevron_right_rounded,
                      size: 20,
                      color: theme.colorScheme.primary,
                    ),
                  ],
                ),
          if (card.othersShareInCents > 0) ...[
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  'Sua parte: ${CurrencyUtils.formatCents(card.myShareInCents)}',
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
                Text(
                  'Repasse do grupo: ${CurrencyUtils.formatCents(card.othersShareInCents)}',
                  style: theme.textTheme.bodySmall?.copyWith(
                    fontWeight: FontWeight.w600,
                    color: financialColors?.positive ?? Colors.green,
                  ),
                ),
              ],
            ),
          ],
          if (usageRatio != null && card.limitInCents != null) ...[
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(
                value: usageRatio.clamp(0.0, 1.0),
                minHeight: 6,
                backgroundColor: theme.colorScheme.surfaceContainerHighest,
                color: usageRatio > 0.85
                    ? (financialColors?.negative ?? theme.colorScheme.error)
                    : theme.colorScheme.primary,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              '${(usageRatio * 100).round()}% do limite de ${CurrencyUtils.formatCents(card.limitInCents!)}',
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ],
      ),
          ),
        ),
      ),
    );
  }
}

class _MemberCardTile extends StatelessWidget {
  const _MemberCardTile({required this.card, required this.onTap});

  final CardDebtItem card;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final financialColors = theme.extension<FinancialColors>();

    final details = <String>[
      'Titular: ${card.ownerName}',
      if (card.groupName != null) card.groupName!,
      '${card.itemsCount} item(ns)',
    ];

    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: theme.colorScheme.surfaceContainerHighest.withValues(
          alpha: 0.55,
        ),
        borderRadius: BorderRadius.circular(12),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                CircleAvatar(
                  radius: 18,
                  backgroundColor: theme.colorScheme.secondaryContainer,
                  foregroundColor: theme.colorScheme.onSecondaryContainer,
                  child: const Icon(Icons.credit_card_outlined, size: 18),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        card.cardName,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      Text(
                        details.join(' • '),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Text(
                      CurrencyUtils.formatCents(card.myShareInCents),
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                        color:
                            financialColors?.negative ??
                            theme.colorScheme.error,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    Text(
                      'Você deve',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
                const SizedBox(width: 4),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 20,
                  color: theme.colorScheme.primary,
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Card de parcelas com vencimento no mês selecionado (individuais + grupo).
class DashboardInstallmentsSection extends StatelessWidget {
  const DashboardInstallmentsSection({super.key, required this.summary});

  final DashboardSummary summary;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dateFormat = DateFormat('dd/MM');
    final items = summary.installmentItemsInMonth;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            InkWell(
              borderRadius: BorderRadius.circular(10),
              onTap: () =>
                  showInstallmentsOverviewSheet(context, summary: summary),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(
                  children: [
                    Icon(
                      Icons.calendar_month_rounded,
                      color: theme.colorScheme.primary,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Parcelas Devidas no Mês',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Text(
                      CurrencyUtils.formatCents(
                        summary.installmentsDueInMonthCents,
                      ),
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                        color: theme.colorScheme.primary,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                    const SizedBox(width: 4),
                    Icon(
                      Icons.chevron_right_rounded,
                      size: 18,
                      color: theme.colorScheme.primary,
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 10),
            if (items.isEmpty)
              Text(
                'Nenhuma parcela com vencimento neste mês.',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              )
            else
              ...items.map((item) {
                final expense = item.expense;
                final subtitleParts = <String>[
                  dateFormat.format(expense.date),
                  if (item.groupName != null)
                    'Grupo: ${item.groupName}'
                  else
                    'Pessoal',
                  if (expense.paymentMethodName != null)
                    expense.paymentMethodName!,
                ];

                return Padding(
                  padding: const EdgeInsets.only(bottom: 6),
                  child: Material(
                    color: Colors.transparent,
                    borderRadius: BorderRadius.circular(10),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: () =>
                          showInstallmentItemDetailSheet(context, item: item),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 6,
                          vertical: 7,
                        ),
                        child: Row(
                          children: [
                            if (expense.installmentLabel != null)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 7,
                                  vertical: 3,
                                ),
                                decoration: BoxDecoration(
                                  color: theme.colorScheme.secondaryContainer,
                                  borderRadius: BorderRadius.circular(8),
                                ),
                                child: Text(
                                  expense.installmentLabel!,
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    fontWeight: FontWeight.bold,
                                    color:
                                        theme.colorScheme.onSecondaryContainer,
                                  ),
                                ),
                              ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    expense.title,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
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
                            Text(
                              CurrencyUtils.formatCents(item.myShareInCents),
                              style: theme.textTheme.bodyMedium?.copyWith(
                                fontWeight: FontWeight.bold,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                            const SizedBox(width: 2),
                            Icon(
                              Icons.chevron_right_rounded,
                              size: 16,
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                );
              }),
          ],
        ),
      ),
    );
  }
}

enum _GroupBalanceScope { month, total }

/// Card consolidado de acertos líquidos pendentes nos grupos (já abatendo quitações),
/// com alternador entre "Neste Mês" (sem parcelas futuras) e "Saldo Total".
class DashboardGroupBalancesSection extends StatefulWidget {
  const DashboardGroupBalancesSection({super.key, required this.summary});

  final DashboardSummary summary;

  @override
  State<DashboardGroupBalancesSection> createState() =>
      _DashboardGroupBalancesSectionState();
}

class _DashboardGroupBalancesSectionState
    extends State<DashboardGroupBalancesSection> {
  _GroupBalanceScope _scope = _GroupBalanceScope.month;

  @override
  Widget build(BuildContext context) {
    final summary = widget.summary;
    final theme = Theme.of(context);
    final financialColors = theme.extension<FinancialColors>();
    final isMonthScope = _scope == _GroupBalanceScope.month;

    final debts = isMonthScope
        ? summary.monthlyPendingGroupDebts
        : summary.pendingGroupDebts;
    final toPayCents = isMonthScope
        ? summary.monthlyToPayInGroupsInCents
        : summary.totalToPayInGroupsInCents;
    final toReceiveCents = isMonthScope
        ? summary.monthlyToReceiveInGroupsInCents
        : summary.totalToReceiveInGroupsInCents;
    final helperLabel = isMonthScope
        ? 'Até este mês'
        : 'Incl. parcelas futuras';

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(
                  Icons.handshake_outlined,
                  color: theme.colorScheme.primary,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Acertos Pendentes nos Grupos',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            SegmentedButton<_GroupBalanceScope>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(
                  value: _GroupBalanceScope.month,
                  label: Text('Neste Mês'),
                ),
                ButtonSegment(
                  value: _GroupBalanceScope.total,
                  label: Text('Saldo Total'),
                ),
              ],
              selected: {_scope},
              onSelectionChanged: (sel) => setState(() => _scope = sel.first),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: _MiniMetricBox(
                    label: 'Você deve',
                    value: CurrencyUtils.formatCents(toPayCents),
                    helper: helperLabel,
                    accentColor: toPayCents > 0
                        ? (financialColors?.negative ?? theme.colorScheme.error)
                        : (financialColors?.neutral ??
                              theme.colorScheme.onSurfaceVariant),
                    onTap: () => showGroupBalancesDetailSheet(
                      context,
                      summary: summary,
                      isMonthScope: isMonthScope,
                      onlyIOwe: true,
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: _MiniMetricBox(
                    label: 'Você recebe',
                    value: CurrencyUtils.formatCents(toReceiveCents),
                    helper: helperLabel,
                    accentColor: toReceiveCents > 0
                        ? (financialColors?.positive ?? Colors.green)
                        : (financialColors?.neutral ??
                              theme.colorScheme.onSurfaceVariant),
                    onTap: () => showGroupBalancesDetailSheet(
                      context,
                      summary: summary,
                      isMonthScope: isMonthScope,
                      onlyIOwe: false,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (debts.isEmpty)
              Row(
                children: [
                  Icon(
                    Icons.check_circle_outline_rounded,
                    size: 18,
                    color: financialColors?.positive ?? Colors.green,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      isMonthScope
                          ? 'Nenhum acerto pendente nos grupos até este mês!'
                          : 'Nenhum acerto pendente nos seus grupos!',
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontWeight: FontWeight.w600,
                        color: financialColors?.positive ?? Colors.green,
                      ),
                    ),
                  ),
                ],
              )
            else
              ...debts.map((debt) {
                final color = debt.iOwe
                    ? (financialColors?.negative ?? theme.colorScheme.error)
                    : (financialColors?.positive ?? Colors.green);

                return ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: Icon(
                    debt.iOwe
                        ? Icons.arrow_upward_rounded
                        : Icons.arrow_downward_rounded,
                    color: color,
                    size: 20,
                  ),
                  title: Text(
                    debt.iOwe
                        ? 'Você deve a ${debt.counterpartyName}'
                        : '${debt.counterpartyName} deve a você',
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  subtitle: Text(
                    'Grupo: ${debt.groupName} • Toque para abrir',
                  ),
                  trailing: Text(
                    CurrencyUtils.formatCents(debt.amountInCents),
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.bold,
                      color: color,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  onTap: () => context.push('/groups/${debt.groupId}'),
                );
              }),
          ],
        ),
      ),
    );
  }
}

class _MiniMetricBox extends StatelessWidget {
  const _MiniMetricBox({
    required this.label,
    required this.value,
    required this.helper,
    required this.accentColor,
    this.onTap,
  });

  final String label;
  final String value;
  final String helper;
  final Color accentColor;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Material(
      color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.55),
      borderRadius: BorderRadius.circular(12),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  if (onTap != null)
                    Icon(
                      Icons.chevron_right_rounded,
                      size: 15,
                      color: theme.colorScheme.primary,
                    ),
                ],
              ),
              const SizedBox(height: 4),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  value,
                  maxLines: 1,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                    color: accentColor,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              const SizedBox(height: 2),
              Text(
                helper,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
