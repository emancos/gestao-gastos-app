import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/ui/web_desktop_helpers.dart';
import '../../../../core/utils/currency_utils.dart';
import '../../../../core/utils/dashboard_calculator.dart';
import 'dashboard_charts.dart';

/// Abre o modal expandido do gráfico "Gastos por Categoria" com ranking,
/// percentual sobre os gastos e impacto sobre a renda do mês.
Future<void> showCategoryChartDetailSheet(
  BuildContext context, {
  required DashboardSummary summary,
}) {
  return showDashboardDetailPanel<void>(
    context: context,
    desktopWidth: 540,
    showDragHandle: false,
    builder: (context) => _CategoryChartDetailSheet(summary: summary),
  );
}

/// Abre o modal expandido do gráfico "Previsão dos Próximos Meses" com
/// estatísticas da projeção e detalhamento mês a mês.
Future<void> showForecastChartDetailSheet(
  BuildContext context, {
  required DashboardSummary summary,
  required void Function(int year, int month) onSelectMonth,
}) {
  return showDashboardDetailPanel<void>(
    context: context,
    desktopWidth: 540,
    showDragHandle: false,
    builder: (context) => _ForecastChartDetailSheet(
      summary: summary,
      onSelectMonth: onSelectMonth,
    ),
  );
}

/// Abre o modal expandido da "Composição do Mês" (Fixos, Individuais e Grupos).
Future<void> showCompositionDetailSheet(
  BuildContext context, {
  required DashboardSummary summary,
}) {
  return showDashboardDetailPanel<void>(
    context: context,
    desktopWidth: 520,
    showDragHandle: false,
    builder: (context) => _CompositionDetailSheet(summary: summary),
  );
}

class _SheetHeader extends StatelessWidget {
  const _SheetHeader({
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  final IconData icon;
  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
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
            children: [
              Text(
                title,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.bold,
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
          onPressed: () => Navigator.pop(context),
          icon: const Icon(Icons.close_rounded),
        ),
      ],
    );
  }
}

class _KpiMiniCard extends StatelessWidget {
  const _KpiMiniCard({
    required this.label,
    required this.value,
    this.caption,
  });

  final String label;
  final String value;
  final String? caption;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHigh,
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
            style: theme.textTheme.labelSmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              value,
              maxLines: 1,
              style: theme.textTheme.titleSmall?.copyWith(
                fontWeight: FontWeight.w800,
                fontFeatures: const [FontFeature.tabularFigures()],
              ),
            ),
          ),
          if (caption != null) ...[
            const SizedBox(height: 2),
            Text(
              caption!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _CategoryChartDetailSheet extends StatelessWidget {
  const _CategoryChartDetailSheet({required this.summary});

  final DashboardSummary summary;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final brightness = theme.brightness;
    final categories = summary.categoryTotals;
    final totalCents = categories.fold<int>(
      0,
      (sum, c) => sum + c.amountInCents,
    );
    final totalIncome = summary.totalIncomeInCents;
    final top = categories.isNotEmpty ? categories.first : null;
    final avgCents = categories.isNotEmpty
        ? (totalCents / categories.length).round()
        : 0;

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.85,
      minChildSize: 0.55,
      maxChildSize: 0.95,
      builder: (context, scrollController) {
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
          child: Column(
            children: [
              _SheetHeader(
                icon: Icons.donut_large_rounded,
                title: 'Gastos por Categoria',
                subtitle:
                    '${shortMonthLabel(summary.month)}/${summary.year} • Detalhamento completo',
              ),
              const SizedBox(height: 12),
              Expanded(
                child: ListView(
                  controller: scrollController,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: _KpiMiniCard(
                            label: 'Total no mês',
                            value: CurrencyUtils.formatCents(totalCents),
                            caption:
                                '${categories.length} ${categories.length == 1 ? 'categoria' : 'categorias'}',
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _KpiMiniCard(
                            label: 'Maior gasto',
                            value: top?.label ?? '—',
                            caption: top != null
                                ? '${(top.percentage * 100).toStringAsFixed(1)}% do mês'
                                : null,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _KpiMiniCard(
                            label: 'Média / categ.',
                            value: CurrencyUtils.formatCents(avgCents),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: CategoryDonutChart(
                          categories: categories,
                          totalInCents: totalCents,
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'Ranking detalhado',
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 8),
                    for (var i = 0; i < categories.length; i++) ...[
                      Builder(
                        builder: (context) {
                          final item = categories[i];
                          final color = colorForCategoryTotal(item, brightness);
                          final sharePct = (item.percentage * 100)
                              .toStringAsFixed(1);
                          final incomePct = totalIncome > 0
                              ? (item.amountInCents / totalIncome * 100)
                                    .toStringAsFixed(1)
                              : null;

                          return Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: Card(
                              child: Padding(
                                padding: const EdgeInsets.all(12),
                                child: Row(
                                  children: [
                                    SizedBox(
                                      width: 24,
                                      child: Text(
                                        '#${i + 1}',
                                        style: theme.textTheme.labelMedium
                                            ?.copyWith(
                                              fontWeight: FontWeight.w800,
                                              color: theme
                                                  .colorScheme
                                                  .onSurfaceVariant,
                                            ),
                                      ),
                                    ),
                                    Container(
                                      width: 34,
                                      height: 34,
                                      decoration: BoxDecoration(
                                        color: color.withValues(alpha: 0.16),
                                        borderRadius: BorderRadius.circular(10),
                                      ),
                                      child: Icon(
                                        iconForCategoryTotal(item),
                                        size: 18,
                                        color: color,
                                      ),
                                    ),
                                    const SizedBox(width: 10),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            item.label,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: theme.textTheme.bodyMedium
                                                ?.copyWith(
                                                  fontWeight: FontWeight.w700,
                                                ),
                                          ),
                                          Text(
                                            incomePct != null
                                                ? '$sharePct% dos gastos • $incomePct% da renda'
                                                : '$sharePct% dos gastos do mês',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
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
                                    const SizedBox(width: 8),
                                    Text(
                                      CurrencyUtils.formatCents(
                                        item.amountInCents,
                                      ),
                                      style: theme.textTheme.titleSmall
                                          ?.copyWith(
                                            fontWeight: FontWeight.w800,
                                            fontFeatures: const [
                                              FontFeature.tabularFigures(),
                                            ],
                                          ),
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
          ),
        );
      },
    );
  }
}

class _ForecastChartDetailSheet extends StatelessWidget {
  const _ForecastChartDetailSheet({
    required this.summary,
    required this.onSelectMonth,
  });

  final DashboardSummary summary;
  final void Function(int year, int month) onSelectMonth;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<FinancialColors>();
    final positive = colors?.positive ?? Colors.green;
    final negative = colors?.negative ?? Colors.red;

    final points = summary.monthlyForecast;
    final totalForecast = points.fold<int>(0, (s, p) => s + p.totalInCents);
    final avgMonthly = points.isNotEmpty
        ? (totalForecast / points.length).round()
        : 0;
    MonthlyForecastPoint? peak;
    for (final p in points) {
      if (peak == null || p.totalInCents > peak.totalInCents) {
        peak = p;
      }
    }

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.88,
      minChildSize: 0.55,
      maxChildSize: 0.96,
      builder: (context, scrollController) {
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
          child: Column(
            children: [
              _SheetHeader(
                icon: Icons.bar_chart_rounded,
                title: 'Previsão dos Próximos Meses',
                subtitle: '${points.length} meses projetados • toque em um mês para abrir',
              ),
              const SizedBox(height: 12),
              Expanded(
                child: ListView(
                  controller: scrollController,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: _KpiMiniCard(
                            label: 'Média mensal',
                            value: CurrencyUtils.formatCents(avgMonthly),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _KpiMiniCard(
                            label: 'Maior mês',
                            value: peak != null
                                ? CurrencyUtils.formatCents(peak.totalInCents)
                                : '—',
                            caption: peak != null
                                ? '${shortMonthLabel(peak.month)}/${peak.year}'
                                : null,
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: _KpiMiniCard(
                            label: 'Total (${points.length}m)',
                            value: CurrencyUtils.formatCents(totalForecast),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(14),
                        child: MonthlyForecastBarChart(
                          points: points,
                          selectedYear: summary.year,
                          selectedMonth: summary.month,
                          monthlySalaryInCents: summary.monthlySalaryInCents,
                          onSelectMonth: (year, month) {
                            onSelectMonth(year, month);
                            Navigator.pop(context);
                          },
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'Detalhamento mês a mês',
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 8),
                    for (final point in points) ...[
                      Builder(
                        builder: (context) {
                          final isSelected =
                              point.year == summary.year &&
                              point.month == summary.month;
                          final monthIncome =
                              (summary.monthlySalaryInCents ?? 0) +
                              point.extraIncomeInCents;
                          final gap = monthIncome > 0
                              ? monthIncome - point.totalInCents
                              : null;

                          return Padding(
                            padding: const EdgeInsets.only(bottom: 10),
                            child: Card(
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(18),
                                side: BorderSide(
                                  color: isSelected
                                      ? theme.colorScheme.primary
                                      : theme.colorScheme.outlineVariant,
                                  width: isSelected ? 1.5 : 1,
                                ),
                              ),
                              child: InkWell(
                                borderRadius: BorderRadius.circular(18),
                                onTap: () {
                                  onSelectMonth(point.year, point.month);
                                  Navigator.pop(context);
                                },
                                child: Padding(
                                  padding: const EdgeInsets.all(14),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Expanded(
                                            child: Text(
                                              '${shortMonthLabel(point.month)}/${point.year}${isSelected ? ' • Atual' : ''}',
                                              style: theme.textTheme.titleSmall
                                                  ?.copyWith(
                                                    fontWeight: FontWeight.bold,
                                                    color: isSelected
                                                        ? theme
                                                              .colorScheme
                                                              .primary
                                                        : null,
                                                  ),
                                            ),
                                          ),
                                          Text(
                                            CurrencyUtils.formatCents(
                                              point.totalInCents,
                                            ),
                                            style: theme.textTheme.titleSmall
                                                ?.copyWith(
                                                  fontWeight: FontWeight.w800,
                                                  fontFeatures: const [
                                                    FontFeature.tabularFigures(),
                                                  ],
                                                ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 8),
                                      Wrap(
                                        spacing: 8,
                                        runSpacing: 6,
                                        children: [
                                          _BreakdownChip(
                                            label: 'Fixos',
                                            value: CurrencyUtils.formatCents(
                                              point.fixedInCents,
                                            ),
                                          ),
                                          _BreakdownChip(
                                            label: 'Individuais',
                                            value: CurrencyUtils.formatCents(
                                              point.personalInCents,
                                            ),
                                          ),
                                          _BreakdownChip(
                                            label: 'Grupos',
                                            value: CurrencyUtils.formatCents(
                                              point.groupShareInCents,
                                            ),
                                          ),
                                          if (point.installmentsInCents > 0)
                                            _BreakdownChip(
                                              label: 'Parcelas',
                                              value: CurrencyUtils.formatCents(
                                                point.installmentsInCents,
                                              ),
                                            ),
                                          if (point.extraIncomeInCents > 0)
                                            _BreakdownChip(
                                              label: 'Extra',
                                              value:
                                                  '+ ${CurrencyUtils.formatCents(point.extraIncomeInCents)}',
                                              accentColor: positive,
                                            ),
                                        ],
                                      ),
                                      if (gap != null) ...[
                                        const SizedBox(height: 8),
                                        Text(
                                          gap >= 0
                                              ? 'Sobra estimada: ${CurrencyUtils.formatCents(gap)}'
                                              : 'Acima da renda em ${CurrencyUtils.formatCents(gap.abs())}',
                                          style: theme.textTheme.labelSmall
                                              ?.copyWith(
                                                color: gap >= 0
                                                    ? positive
                                                    : negative,
                                                fontWeight: FontWeight.w700,
                                              ),
                                        ),
                                      ],
                                    ],
                                  ),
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
          ),
        );
      },
    );
  }
}

class _CompositionDetailSheet extends StatelessWidget {
  const _CompositionDetailSheet({required this.summary});

  final DashboardSummary summary;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final brightness = theme.brightness;
    final total = summary.totalMonthlyDueInCents;
    final income = summary.totalIncomeInCents;

    String pctOf(int part, int whole) {
      if (whole <= 0) return '0%';
      return '${(part / whole * 100).toStringAsFixed(1)}%';
    }

    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.72,
      minChildSize: 0.5,
      maxChildSize: 0.92,
      builder: (context, scrollController) {
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 20),
          child: Column(
            children: [
              _SheetHeader(
                icon: Icons.pie_chart_rounded,
                title: 'Composição do Mês',
                subtitle:
                    '${shortMonthLabel(summary.month)}/${summary.year} • Total ${CurrencyUtils.formatCents(total)}',
              ),
              const SizedBox(height: 14),
              Expanded(
                child: ListView(
                  controller: scrollController,
                  children: [
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: ExpenseCompositionBar(
                          fixedInCents: summary.fixedTotalInCents,
                          personalInCents: summary.personalTotalInCents,
                          groupShareInCents: summary.myGroupShareInCents,
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                    _CompositionDetailTile(
                      color: DashboardCompositionColors.fixed(brightness),
                      icon: Icons.repeat_rounded,
                      title: 'Gastos Fixos Mensais',
                      subtitle:
                          '${summary.activeFixedCount} ativos • ${pctOf(summary.fixedTotalInCents, total)} do mês'
                          '${income > 0 ? ' • ${pctOf(summary.fixedTotalInCents, income)} da renda' : ''}',
                      amount: CurrencyUtils.formatCents(
                        summary.fixedTotalInCents,
                      ),
                      actionLabel: 'Gerenciar fixos',
                      onAction: () {
                        Navigator.pop(context);
                        context.push('/fixed-expenses');
                      },
                    ),
                    const SizedBox(height: 10),
                    _CompositionDetailTile(
                      color: DashboardCompositionColors.personal(brightness),
                      icon: Icons.account_balance_wallet_outlined,
                      title: 'Despesas Individuais',
                      subtitle:
                          '${summary.personalExpensesCount} lançamentos • ${pctOf(summary.personalTotalInCents, total)} do mês'
                          '${income > 0 ? ' • ${pctOf(summary.personalTotalInCents, income)} da renda' : ''}',
                      amount: CurrencyUtils.formatCents(
                        summary.personalTotalInCents,
                      ),
                    ),
                    const SizedBox(height: 10),
                    _CompositionDetailTile(
                      color: DashboardCompositionColors.group(brightness),
                      icon: Icons.groups_outlined,
                      title: 'Grupos (Minha parte)',
                      subtitle:
                          '${summary.groupExpensesCount} despesas (volume total ${CurrencyUtils.formatCents(summary.groupTotalVolumeInCents)}) • ${pctOf(summary.myGroupShareInCents, total)} do mês',
                      amount: CurrencyUtils.formatCents(
                        summary.myGroupShareInCents,
                      ),
                    ),
                    if (summary.installmentsDueInMonthCents > 0) ...[
                      const SizedBox(height: 10),
                      _CompositionDetailTile(
                        color: theme.colorScheme.primary,
                        icon: Icons.calendar_month_rounded,
                        title: 'Parcelas dentro deste mês',
                        subtitle:
                            '${summary.installmentItemsInMonth.length} parcelas • representa ${pctOf(summary.installmentsDueInMonthCents, total)} das saídas',
                        amount: CurrencyUtils.formatCents(
                          summary.installmentsDueInMonthCents,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _CompositionDetailTile extends StatelessWidget {
  const _CompositionDetailTile({
    required this.color,
    required this.icon,
    required this.title,
    required this.subtitle,
    required this.amount,
    this.actionLabel,
    this.onAction,
  });

  final Color color;
  final IconData icon;
  final String title;
  final String subtitle;
  final String amount;
  final String? actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  width: 36,
                  height: 36,
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(icon, size: 18, color: color),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    title,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Text(
                  amount,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              subtitle,
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            if (actionLabel != null && onAction != null) ...[
              const SizedBox(height: 6),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  style: TextButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                  ),
                  onPressed: onAction,
                  child: Text(actionLabel!),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _BreakdownChip extends StatelessWidget {
  const _BreakdownChip({
    required this.label,
    required this.value,
    this.accentColor,
  });

  final String label;
  final String value;
  final Color? accentColor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHigh,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        '$label: $value',
        style: theme.textTheme.labelSmall?.copyWith(
          color: accentColor ?? theme.colorScheme.onSurfaceVariant,
          fontWeight: FontWeight.w600,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
      ),
    );
  }
}
