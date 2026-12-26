import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/ui/web_desktop_helpers.dart';
import '../../../../core/utils/currency_utils.dart';
import '../../../../core/utils/dashboard_calculator.dart';
import '../../../../core/utils/installment_calculator.dart';
import '../../../expenses/presentation/expense_detail_screen.dart';
import '../../../expenses/presentation/expense_form_screen.dart';
import '../../../finance/presentation/extra_incomes_screen.dart';
import 'card_statement_sheet.dart';
import 'dashboard_settlement_card.dart';

enum CardsOverviewFilter { all, myCards, memberCards }

/// 1. Detalhamento da Renda do Mês (Salário + Entradas Extras + Ações rápidas).
Future<void> showIncomeDetailSheet(
  BuildContext context, {
  required DashboardSummary summary,
}) {
  return showDashboardDetailPanel<void>(
    context: context,
    builder: (ctx) => _IncomeDetailPanel(summary: summary),
  );
}

/// 2. Análise da Sobra Prevista & Meta de Economia do Mês.
Future<void> showSavingsDetailSheet(
  BuildContext context, {
  required DashboardSummary summary,
}) {
  return showDashboardDetailPanel<void>(
    context: context,
    builder: (ctx) => _SavingsDetailPanel(summary: summary),
  );
}

/// 3. Resumo Consolidado de Cartões no Mês (clicável para abrir cada fatura).
Future<void> showCardsOverviewSheet(
  BuildContext context, {
  required DashboardSummary summary,
  CardsOverviewFilter filter = CardsOverviewFilter.all,
}) {
  return showDashboardDetailPanel<void>(
    context: context,
    desktopWidth: 500,
    builder: (ctx) => _CardsOverviewPanel(summary: summary, filter: filter),
  );
}

/// 4. Panorama Completo de Parcelas Devidas no Mês (pessoal + grupos + previsão de término).
Future<void> showInstallmentsOverviewSheet(
  BuildContext context, {
  required DashboardSummary summary,
}) {
  return showDashboardDetailPanel<void>(
    context: context,
    desktopWidth: 500,
    builder: (ctx) => _InstallmentsOverviewPanel(summary: summary),
  );
}

/// 5. Detalhe rápido de uma parcela específica da lista "Parcelas Devidas no Mês".
Future<void> showInstallmentItemDetailSheet(
  BuildContext context, {
  required MonthlyInstallmentSummaryItem item,
}) {
  return showDashboardDetailPanel<void>(
    context: context,
    builder: (ctx) => _InstallmentItemDetailPanel(item: item),
  );
}

/// 6. Detalhamento de Acertos Pendentes nos Grupos (filtrado por "Você deve" / "Você recebe").
Future<void> showGroupBalancesDetailSheet(
  BuildContext context, {
  required DashboardSummary summary,
  required bool isMonthScope,
  required bool onlyIOwe,
}) {
  return showDashboardDetailPanel<void>(
    context: context,
    builder: (ctx) => _GroupBalancesDetailPanel(
      summary: summary,
      isMonthScope: isMonthScope,
      onlyIOwe: onlyIOwe,
    ),
  );
}

// ---------------------------------------------------------------------------
// Componentes compartilhados do painel
// ---------------------------------------------------------------------------

class _DetailPanelScaffold extends StatelessWidget {
  const _DetailPanelScaffold({
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.children,
  });

  final IconData icon;
  final String title;
  final String subtitle;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDesktop = isWebDesktopLayout(context);

    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: isDesktop
            ? double.infinity
            : MediaQuery.sizeOf(context).height * 0.85,
      ),
      child: Column(
        mainAxisSize: isDesktop ? MainAxisSize.max : MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 14, 14, 12),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: theme.colorScheme.primaryContainer,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    icon,
                    color: theme.colorScheme.onPrimaryContainer,
                    size: 20,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        title,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(
                        subtitle,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Fechar',
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Flexible(
            child: ListView(
              shrinkWrap: !isDesktop,
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 24),
              children: children,
            ),
          ),
        ],
      ),
    );
  }
}

class _HighlightBox extends StatelessWidget {
  const _HighlightBox({
    required this.label,
    required this.value,
    this.subtitle,
    this.valueColor,
    this.progress,
    this.progressColor,
  });

  final String label;
  final String value;
  final String? subtitle;
  final Color? valueColor;
  final double? progress;
  final Color? progressColor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest.withValues(alpha: 0.55),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: theme.textTheme.labelMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          SizedBox(
            height: 32,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                value,
                maxLines: 1,
                style: theme.textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w800,
                  color: valueColor ?? theme.colorScheme.onSurface,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ),
          if (subtitle != null) ...[
            const SizedBox(height: 4),
            Text(
              subtitle!,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
          if (progress != null) ...[
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: LinearProgressIndicator(
                value: progress!.clamp(0.0, 1.0),
                minHeight: 8,
                color: progressColor ?? theme.colorScheme.primary,
                backgroundColor: theme.colorScheme.surfaceContainerHighest,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _KvRow extends StatelessWidget {
  const _KvRow({required this.label, required this.value, this.valueColor});

  final String label;
  final String value;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 11),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(
            color: theme.colorScheme.outlineVariant.withValues(alpha: 0.65),
          ),
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Flexible(
            child: Text(
              value,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.right,
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: FontWeight.w700,
                color: valueColor,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// 1. Detalhamento da Renda
// ---------------------------------------------------------------------------

class _IncomeDetailPanel extends StatelessWidget {
  const _IncomeDetailPanel({required this.summary});

  final DashboardSummary summary;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fin = theme.extension<FinancialColors>();
    final positive = fin?.positive ?? const Color(0xFF059669);
    final monthLabel = '${ptBrMonthFull(summary.month)} ${summary.year}';

    return _DetailPanelScaffold(
      icon: Icons.payments_outlined,
      title: 'Detalhamento da Renda',
      subtitle: '$monthLabel • Salário e entradas extras',
      children: [
        _HighlightBox(
          label: 'Renda total do mês',
          value: summary.totalIncomeInCents > 0
              ? CurrencyUtils.formatCents(summary.totalIncomeInCents)
              : 'Não informada',
          valueColor: summary.totalIncomeInCents > 0 ? positive : null,
          subtitle:
              'Base utilizada para calcular comprometimento, sobra prevista e meta de economia.',
        ),
        const SizedBox(height: 12),
        _KvRow(
          label: 'Salário mensal configurado',
          value: summary.monthlySalaryInCents != null
              ? CurrencyUtils.formatCents(summary.monthlySalaryInCents!)
              : 'Não definido',
        ),
        _KvRow(
          label: 'Entradas extras (${summary.extraIncomesCount})',
          value: summary.extraIncomeInCents > 0
              ? '+ ${CurrencyUtils.formatCents(summary.extraIncomeInCents)}'
              : 'Nenhuma neste mês',
          valueColor: summary.extraIncomeInCents > 0 ? positive : null,
        ),
        if (summary.salaryCommittedRatio != null)
          _KvRow(
            label: 'Comprometimento atual',
            value:
                '${(summary.salaryCommittedRatio! * 100).round()}% (${CurrencyUtils.formatCents(summary.totalMonthlyDueInCents)})',
          ),
        const SizedBox(height: 18),
        Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                onPressed: () {
                  Navigator.of(context).pop();
                  showExtraIncomeFormSheet(
                    context,
                    year: summary.year,
                    month: summary.month,
                  );
                },
                icon: const Icon(Icons.add_circle_outline_rounded, size: 18),
                label: const Text(
                  'Saldo extra',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () {
                  Navigator.of(context).pop();
                  context.push(
                    '/extra-incomes',
                    extra: DateTime(summary.year, summary.month),
                  );
                },
                icon: const Icon(Icons.list_alt_rounded, size: 18),
                label: const Text(
                  'Ver entradas',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
          ],
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// 2. Sobra Prevista & Meta de Economia
// ---------------------------------------------------------------------------

class _SavingsDetailPanel extends StatelessWidget {
  const _SavingsDetailPanel({required this.summary});

  final DashboardSummary summary;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fin = theme.extension<FinancialColors>();
    final positive = fin?.positive ?? const Color(0xFF059669);
    final negative = fin?.negative ?? theme.colorScheme.error;
    final monthLabel = '${ptBrMonthFull(summary.month)} ${summary.year}';

    final remaining = summary.salaryRemainingInCents;
    final goal = summary.monthlySavingsGoalInCents;
    final gap = summary.savingsGoalGapInCents;
    final goalProgress = (goal != null && goal > 0 && remaining != null)
        ? (remaining / goal).clamp(0.0, 1.0)
        : null;

    return _DetailPanelScaffold(
      icon: Icons.savings_outlined,
      title: 'Sobra Prevista & Meta',
      subtitle: '$monthLabel • Equação financeira do mês',
      children: [
        _HighlightBox(
          label: remaining == null
              ? 'Sobra prevista'
              : (remaining >= 0 ? 'Sobra estimada do mês' : 'Déficit estimado'),
          value: remaining != null
              ? CurrencyUtils.formatCents(remaining)
              : 'Renda não informada',
          valueColor: remaining == null
              ? null
              : (remaining >= 0 ? positive : negative),
          subtitle: goal != null && gap != null
              ? (gap >= 0
                    ? 'Meta de ${CurrencyUtils.formatCents(goal)} atingida (+${CurrencyUtils.formatCents(gap)} de folga)'
                    : 'Faltam ${CurrencyUtils.formatCents(gap.abs())} para atingir a meta de ${CurrencyUtils.formatCents(goal)}')
              : 'Defina uma meta de economia mensal nas Configurações para acompanhar o progresso.',
          progress: goalProgress,
          progressColor: (gap ?? -1) >= 0 ? positive : theme.colorScheme.primary,
        ),
        const SizedBox(height: 12),
        _KvRow(
          label: 'Renda total (salário + extras)',
          value: CurrencyUtils.formatCents(summary.totalIncomeInCents),
          valueColor: summary.totalIncomeInCents > 0 ? positive : null,
        ),
        _KvRow(
          label: '(−) Despesas pessoais',
          value: '− ${CurrencyUtils.formatCents(summary.personalTotalInCents)}',
        ),
        _KvRow(
          label: '(−) Gastos fixos mensais',
          value: '− ${CurrencyUtils.formatCents(summary.fixedTotalInCents)}',
        ),
        _KvRow(
          label: '(−) Minha parte nos grupos',
          value: '− ${CurrencyUtils.formatCents(summary.myGroupShareInCents)}',
        ),
        _KvRow(
          label: '(=) Total comprometido',
          value: CurrencyUtils.formatCents(summary.totalMonthlyDueInCents),
          valueColor: negative,
        ),
        if (remaining != null)
          _KvRow(
            label: '(=) Sobra prevista',
            value: CurrencyUtils.formatCents(remaining),
            valueColor: remaining >= 0 ? positive : negative,
          ),
        const SizedBox(height: 16),
        OutlinedButton.icon(
          onPressed: () {
            Navigator.of(context).pop();
            context.push('/settings');
          },
          icon: const Icon(Icons.tune_rounded, size: 18),
          label: const Text(
            'Ajustar salário ou meta de economia',
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// 3. Resumo Consolidado de Cartões
// ---------------------------------------------------------------------------

class _CardsOverviewPanel extends StatelessWidget {
  const _CardsOverviewPanel({required this.summary, required this.filter});

  final DashboardSummary summary;
  final CardsOverviewFilter filter;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final monthLabel = '${ptBrMonthFull(summary.month)} ${summary.year}';

    final showMy = filter != CardsOverviewFilter.memberCards;
    final showMembers = filter != CardsOverviewFilter.myCards;

    final title = switch (filter) {
      CardsOverviewFilter.myCards => 'Meus Cartões no Mês',
      CardsOverviewFilter.memberCards => 'Cartões de Membros no Mês',
      CardsOverviewFilter.all => 'Resumo de Cartões no Mês',
    };

    final totalCents = switch (filter) {
      CardsOverviewFilter.myCards => summary.myCardsTotalChargedInCents,
      CardsOverviewFilter.memberCards => summary.memberCardsTotalOwedInCents,
      CardsOverviewFilter.all =>
        summary.myCardsTotalChargedInCents +
            summary.memberCardsTotalOwedInCents,
    };

    final cards = <CardDebtItem>[
      if (showMy) ...summary.myCards,
      if (showMembers) ...summary.memberCards,
    ];

    return _DetailPanelScaffold(
      icon: Icons.credit_card_rounded,
      title: title,
      subtitle: '$monthLabel • Toque em um cartão para abrir a fatura',
      children: [
        _HighlightBox(
          label: 'Total consolidado',
          value: CurrencyUtils.formatCents(totalCents),
          valueColor: theme.colorScheme.primary,
          subtitle: cards.isEmpty
              ? 'Nenhum cartão com lançamentos neste mês.'
              : '${cards.length} cartão(ões) listado(s)',
        ),
        const SizedBox(height: 14),
        for (final card in cards)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Material(
              color: theme.colorScheme.surfaceContainerHighest.withValues(
                alpha: 0.55,
              ),
              borderRadius: BorderRadius.circular(12),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () {
                  Navigator.of(context).pop();
                  showCardStatementSheet(
                    context,
                    card: card,
                    year: summary.year,
                    month: summary.month,
                  );
                },
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              card.cardName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              [
                                if (!card.isMyCard)
                                  'Titular: ${card.ownerName}',
                                '${card.itemsCount} lançamento(s)',
                                if (card.dueDay != null)
                                  'Vence dia ${card.dueDay}',
                              ].join(' • '),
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
                      Text(
                        CurrencyUtils.formatCents(
                          card.isMyCard
                              ? card.totalChargedInCents
                              : card.myShareInCents,
                        ),
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w800,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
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
          ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// 4. Panorama de Parcelas Devidas no Mês
// ---------------------------------------------------------------------------

class _InstallmentsOverviewPanel extends StatelessWidget {
  const _InstallmentsOverviewPanel({required this.summary});

  final DashboardSummary summary;

  String _estimatedEndLabel(MonthlyInstallmentSummaryItem item) {
    final exp = item.expense;
    final current = exp.installmentNumber;
    final total = exp.installmentTotal;
    if (current == null || total == null || total <= current) {
      return 'Última parcela neste mês';
    }
    final remaining = total - current;
    final endDate = InstallmentCalculator.addMonthsClamped(exp.date, remaining);
    return 'Termina em ${ptBrMonthShort(endDate.month)}/${endDate.year} (faltam $remaining)';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final monthLabel = '${ptBrMonthFull(summary.month)} ${summary.year}';
    final items = summary.installmentItemsInMonth;

    final personalTotal = items
        .where((i) => i.groupName == null)
        .fold<int>(0, (s, i) => s + i.myShareInCents);
    final groupTotal = items
        .where((i) => i.groupName != null)
        .fold<int>(0, (s, i) => s + i.myShareInCents);

    return _DetailPanelScaffold(
      icon: Icons.calendar_month_rounded,
      title: 'Parcelas Devidas no Mês',
      subtitle: '$monthLabel • ${items.length} parcelamento(s) ativo(s)',
      children: [
        _HighlightBox(
          label: 'Total em parcelas neste mês',
          value: CurrencyUtils.formatCents(summary.installmentsDueInMonthCents),
          valueColor: theme.colorScheme.primary,
          subtitle:
              'Pessoal: ${CurrencyUtils.formatCents(personalTotal)} • Grupos: ${CurrencyUtils.formatCents(groupTotal)}',
        ),
        const SizedBox(height: 14),
        if (items.isEmpty)
          Text(
            'Nenhuma parcela com vencimento neste mês.',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          )
        else
          for (final item in items)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Material(
                color: theme.colorScheme.surfaceContainerHighest.withValues(
                  alpha: 0.55,
                ),
                borderRadius: BorderRadius.circular(12),
                clipBehavior: Clip.antiAlias,
                child: InkWell(
                  onTap: () {
                    Navigator.of(context).pop();
                    showInstallmentItemDetailSheet(context, item: item);
                  },
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Row(
                      children: [
                        if (item.expense.installmentLabel != null)
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 8,
                              vertical: 4,
                            ),
                            decoration: BoxDecoration(
                              color: theme.colorScheme.secondaryContainer,
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Text(
                              item.expense.installmentLabel!,
                              style: theme.textTheme.labelSmall?.copyWith(
                                fontWeight: FontWeight.w800,
                                color: theme.colorScheme.onSecondaryContainer,
                              ),
                            ),
                          ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                item.expense.title,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                _estimatedEndLabel(item),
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
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w800,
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
              ),
            ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// 5. Detalhe de uma Parcela Individual
// ---------------------------------------------------------------------------

class _InstallmentItemDetailPanel extends StatelessWidget {
  const _InstallmentItemDetailPanel({required this.item});

  final MonthlyInstallmentSummaryItem item;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final exp = item.expense;
    final dateFmt = DateFormat('dd/MM/yyyy');
    final isGroup = item.groupName != null;

    final current = exp.installmentNumber ?? 1;
    final total = exp.installmentTotal ?? 1;
    final remainingCount = (total - current).clamp(0, total);
    final remainingEstimateCents = remainingCount * item.myShareInCents;

    return _DetailPanelScaffold(
      icon: Icons.receipt_long_rounded,
      title: exp.title,
      subtitle:
          'Parcela ${exp.installmentLabel ?? '$current/$total'} • ${isGroup ? 'Grupo: ${item.groupName}' : 'Despesa Pessoal'}',
      children: [
        _HighlightBox(
          label: isGroup ? 'Sua parte nesta parcela' : 'Valor desta parcela',
          value: CurrencyUtils.formatCents(item.myShareInCents),
          valueColor: theme.colorScheme.primary,
          subtitle: remainingCount == 0
              ? 'Esta é a última parcela do parcelamento.'
              : 'Após esta, restam $remainingCount parcela(s) (~${CurrencyUtils.formatCents(remainingEstimateCents)}).',
          progress: total > 0 ? current / total : null,
        ),
        const SizedBox(height: 12),
        if (exp.purchaseTotalInCents != null)
          _KvRow(
            label: 'Valor total da compra ($total x)',
            value: CurrencyUtils.formatCents(exp.purchaseTotalInCents!),
          ),
        if (isGroup)
          _KvRow(
            label: 'Total desta parcela no grupo',
            value: CurrencyUtils.formatCents(exp.totalAmountInCents),
          ),
        _KvRow(label: 'Vencimento', value: dateFmt.format(exp.date)),
        if (exp.purchaseDate != null)
          _KvRow(
            label: 'Data da compra',
            value: dateFmt.format(exp.purchaseDate!),
          ),
        if (exp.paymentMethodName != null)
          _KvRow(label: 'Pagamento', value: exp.paymentMethodName!),
        _KvRow(label: 'Categoria', value: exp.categoryLabel),
        const SizedBox(height: 18),
        Row(
          children: [
            Expanded(
              child: FilledButton.icon(
                onPressed: () {
                  Navigator.of(context).pop();
                  if (isGroup && exp.groupId != null) {
                    context.push('/groups/${exp.groupId}');
                  } else {
                    context.push(
                      '/expense-detail',
                      extra: ExpenseDetailArgs(expense: exp),
                    );
                  }
                },
                icon: Icon(
                  isGroup ? Icons.groups_rounded : Icons.visibility_outlined,
                  size: 18,
                ),
                label: Text(
                  isGroup ? 'Abrir grupo' : 'Ver detalhe completo',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
            if (!isGroup) ...[
              const SizedBox(width: 10),
              OutlinedButton.icon(
                onPressed: () {
                  Navigator.of(context).pop();
                  openExpenseFormAdaptive(
                    context,
                    args: ExpenseFormArgs(existing: exp),
                  );
                },
                icon: const Icon(Icons.edit_outlined, size: 17),
                label: const Text('Editar'),
              ),
            ],
          ],
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// 6. Detalhamento de Acertos nos Grupos (Você deve / Você recebe)
// ---------------------------------------------------------------------------

class _GroupBalancesDetailPanel extends StatelessWidget {
  const _GroupBalancesDetailPanel({
    required this.summary,
    required this.isMonthScope,
    required this.onlyIOwe,
  });

  final DashboardSummary summary;
  final bool isMonthScope;
  final bool onlyIOwe;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fin = theme.extension<FinancialColors>();
    final accent = onlyIOwe
        ? (fin?.negative ?? theme.colorScheme.error)
        : (fin?.positive ?? const Color(0xFF059669));

    final allDebts = isMonthScope
        ? summary.monthlyPendingGroupDebts
        : summary.pendingGroupDebts;
    final filtered = allDebts.where((d) => d.iOwe == onlyIOwe).toList();
    final total = filtered.fold<int>(0, (s, d) => s + d.amountInCents);

    final scopeLabel = isMonthScope
        ? 'Até ${ptBrMonthFull(summary.month)} ${summary.year}'
        : 'Saldo total (incl. parcelas futuras)';

    return _DetailPanelScaffold(
      icon: onlyIOwe ? Icons.arrow_upward_rounded : Icons.arrow_downward_rounded,
      title: onlyIOwe ? 'Acertos a Pagar nos Grupos' : 'Acertos a Receber',
      subtitle: scopeLabel,
      children: [
        _HighlightBox(
          label: onlyIOwe ? 'Total que você deve' : 'Total que você recebe',
          value: CurrencyUtils.formatCents(total),
          valueColor: filtered.isEmpty ? null : accent,
          subtitle: filtered.isEmpty
              ? 'Nenhum acerto pendente nesta categoria.'
              : '${filtered.length} acerto(s) pendente(s) • Toque para abrir o grupo',
        ),
        const SizedBox(height: 14),
        for (final debt in filtered)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Material(
              color: theme.colorScheme.surfaceContainerHighest.withValues(
                alpha: 0.55,
              ),
              borderRadius: BorderRadius.circular(12),
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: () {
                  Navigator.of(context).pop();
                  context.push('/groups/${debt.groupId}');
                },
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Row(
                    children: [
                      Icon(
                        onlyIOwe
                            ? Icons.arrow_upward_rounded
                            : Icons.arrow_downward_rounded,
                        color: accent,
                        size: 20,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              onlyIOwe
                                  ? 'Você deve a ${debt.counterpartyName}'
                                  : '${debt.counterpartyName} deve a você',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            Text(
                              'Grupo: ${debt.groupName}',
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
                        CurrencyUtils.formatCents(debt.amountInCents),
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w800,
                          color: accent,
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
            ),
          ),
      ],
    );
  }
}
