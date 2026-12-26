import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/ui/web_desktop_helpers.dart';
import '../../../core/utils/currency_utils.dart';
import '../../../core/utils/dashboard_calculator.dart';
import 'dashboard_providers.dart';
import 'widgets/dashboard_chart_detail_sheets.dart';
import 'widgets/dashboard_charts.dart';
import 'widgets/dashboard_debt_cards.dart';
import 'widgets/dashboard_detail_sheets.dart';
import 'widgets/dashboard_group_debt_alert.dart';
import 'widgets/dashboard_overview_cards.dart';
import 'widgets/dashboard_settlement_card.dart';

/// Aba "Resumo": monta o Dashboard financeiro mensal do usuário.
class DashboardTab extends ConsumerWidget {
  const DashboardTab({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final summaryAsync = ref.watch(dashboardSummaryProvider);

    return summaryAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (error, _) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text('Erro ao carregar o resumo: $error'),
        ),
      ),
      data: (summary) => _DashboardContent(summary: summary),
    );
  }
}

class _DashboardContent extends ConsumerWidget {
  const _DashboardContent({required this.summary});

  final DashboardSummary summary;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final categoriesTotal = summary.categoryTotals.fold<int>(
      0,
      (sum, c) => sum + c.amountInCents,
    );
    final isDesktop = isWebDesktopLayout(context);

    final categoryChartCard = _ChartCard(
      icon: Icons.donut_large_rounded,
      title: 'Gastos por Categoria',
      onExpand: summary.categoryTotals.isEmpty
          ? null
          : () => showCategoryChartDetailSheet(
              context,
              summary: summary,
            ),
      child: summary.categoryTotals.isEmpty
          ? const _EmptyChartMessage(
              'Nenhuma despesa categorizada neste mês.',
            )
          : CategoryDonutChart(
              categories: summary.categoryTotals,
              totalInCents: categoriesTotal,
            ),
    );

    final forecastChartCard = _ChartCard(
      icon: Icons.bar_chart_rounded,
      title: 'Previsão dos Próximos Meses',
      onExpand: summary.monthlyForecast.isEmpty
          ? null
          : () => showForecastChartDetailSheet(
              context,
              summary: summary,
              onSelectMonth: (year, month) => ref
                  .read(selectedDashboardMonthProvider.notifier)
                  .selectMonth(year, month),
            ),
      child: MonthlyForecastBarChart(
        points: summary.monthlyForecast,
        selectedYear: summary.year,
        selectedMonth: summary.month,
        monthlySalaryInCents: summary.monthlySalaryInCents,
        onSelectMonth: (year, month) => ref
            .read(selectedDashboardMonthProvider.notifier)
            .selectMonth(year, month),
      ),
    );

    if (isDesktop) {
      return Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1360),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(24, 18, 24, 48),
            children: [
              // Linha 1: Seletor de mês + Ações rápidas
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  const Expanded(flex: 5, child: DashboardMonthSelector()),
                  const SizedBox(width: 16),
                  Expanded(
                    flex: 5,
                    child: _DashboardQuickActions(
                      year: summary.year,
                      month: summary.month,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),

              // Linha 2: 4 KPI Cards lado a lado (blindados contra overflow)
              _DesktopKpiStrip(summary: summary),
              const SizedBox(height: 16),

              // Linha 3: Alertas de grupo + Quitação do mês
              DashboardGroupDebtAlert(summary: summary),
              DashboardSettlementCard(summary: summary),
              const SizedBox(height: 16),

              // Linha 4: Gráficos em 2 colunas
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(flex: 12, child: forecastChartCard),
                  const SizedBox(width: 16),
                  Expanded(flex: 10, child: categoryChartCard),
                ],
              ),
              const SizedBox(height: 16),

              // Linha 5: Cartões + Composição à esquerda; Parcelas + Grupos à direita
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      children: [
                        DashboardCardsDebtSection(summary: summary),
                        const SizedBox(height: 16),
                        DashboardCompositionCard(summary: summary),
                      ],
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      children: [
                        DashboardInstallmentsSection(summary: summary),
                        const SizedBox(height: 16),
                        DashboardGroupBalancesSection(summary: summary),
                      ],
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      );
    }

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 720),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
          children: [
            const DashboardMonthSelector(),
            const SizedBox(height: 12),
            DashboardSalaryCard(summary: summary),
            const SizedBox(height: 12),
            _DashboardQuickActions(year: summary.year, month: summary.month),
            const SizedBox(height: 12),
            DashboardGroupDebtAlert(summary: summary),
            DashboardSettlementCard(summary: summary),
            const SizedBox(height: 12),
            DashboardCompositionCard(summary: summary),
            const SizedBox(height: 12),
            DashboardCardsDebtSection(summary: summary),
            const SizedBox(height: 12),
            DashboardInstallmentsSection(summary: summary),
            const SizedBox(height: 12),
            DashboardGroupBalancesSection(summary: summary),
            const SizedBox(height: 12),
            categoryChartCard,
            const SizedBox(height: 12),
            forecastChartCard,
          ],
        ),
      ),
    );
  }
}

class _DashboardQuickActions extends StatelessWidget {
  const _DashboardQuickActions({required this.year, required this.month});

  final int year;
  final int month;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final items = [
      (
        icon: Icons.repeat_rounded,
        label: 'Fixos',
        onTap: () => context.push('/fixed-expenses'),
      ),
      (
        icon: Icons.credit_card_rounded,
        label: 'Cartões',
        onTap: () => context.push('/payment-methods'),
      ),
      (
        icon: Icons.savings_outlined,
        label: 'Extras',
        onTap: () => context.push('/extra-incomes', extra: DateTime(year, month)),
      ),
      (
        icon: Icons.category_outlined,
        label: 'Categorias',
        onTap: () => context.push('/expense-categories'),
      ),
    ];

    return Row(
      children: [
        for (var i = 0; i < items.length; i++) ...[
          if (i > 0) const SizedBox(width: 8),
          Expanded(
            child: Card(
              clipBehavior: Clip.antiAlias,
              child: InkWell(
                onTap: items[i].onTap,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 12,
                  ),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 36,
                        height: 36,
                        decoration: BoxDecoration(
                          color: theme.colorScheme.primaryContainer,
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Icon(
                          items[i].icon,
                          size: 19,
                          color: theme.colorScheme.onPrimaryContainer,
                        ),
                      ),
                      const SizedBox(height: 6),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          items[i].label,
                          maxLines: 1,
                          style: theme.textTheme.labelSmall?.copyWith(
                            fontWeight: FontWeight.w600,
                            color: theme.colorScheme.onSurface,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }
}

class _ChartCard extends StatelessWidget {
  const _ChartCard({
    required this.icon,
    required this.title,
    required this.child,
    this.onExpand,
  });

  final IconData icon;
  final String title;
  final Widget child;
  final VoidCallback? onExpand;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onExpand,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(icon, color: theme.colorScheme.primary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  if (onExpand != null) ...[
                    const SizedBox(width: 8),
                    IconButton(
                      tooltip: 'Expandir detalhes',
                      visualDensity: VisualDensity.compact,
                      onPressed: onExpand,
                      icon: Icon(
                        Icons.open_in_full_rounded,
                        size: 18,
                        color: theme.colorScheme.primary,
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 12),
              child,
            ],
          ),
        ),
      ),
    );
  }
}

class _EmptyChartMessage extends StatelessWidget {
  const _EmptyChartMessage(this.message);

  final String message;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 16),
      child: Text(
        message,
        textAlign: TextAlign.center,
        style: theme.textTheme.bodyMedium?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }
}

class _DesktopKpiStrip extends StatelessWidget {
  const _DesktopKpiStrip({required this.summary});

  final DashboardSummary summary;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final finColors = theme.extension<FinancialColors>();
    final positive = finColors?.positive ?? const Color(0xFF059669);
    final negative = finColors?.negative ?? theme.colorScheme.error;

    final hasIncome = summary.totalIncomeInCents > 0;
    final remaining = summary.salaryRemainingInCents;
    final ratio = summary.salaryCommittedRatio;
    final ratioPct = ratio != null ? '${(ratio * 100).round()}% da renda' : null;

    final cards = [
      _DesktopKpiCard(
        label: 'Renda do mês',
        value: hasIncome
            ? CurrencyUtils.formatCents(summary.totalIncomeInCents)
            : 'Não informada',
        subtitle: summary.extraIncomeInCents > 0
            ? 'Inclui ${CurrencyUtils.formatCents(summary.extraIncomeInCents)} extras'
            : (summary.monthlySalaryInCents != null
                  ? 'Salário mensal configurado'
                  : 'Configure em Financeiro'),
        badgeText: hasIncome ? 'Ativa' : 'Opcional',
        badgeColor: hasIncome ? positive : theme.colorScheme.onSurfaceVariant,
        onTap: () => showIncomeDetailSheet(context, summary: summary),
      ),
      _DesktopKpiCard(
        label: 'Total comprometido',
        value: CurrencyUtils.formatCents(summary.totalMonthlyDueInCents),
        subtitle:
            '${summary.personalExpensesCount} pessoais • ${summary.activeFixedCount} fixos',
        badgeText: ratioPct ?? 'Mês atual',
        badgeColor: (ratio ?? 0) > 0.85
            ? negative
            : theme.colorScheme.primary,
        onTap: () => showCompositionDetailSheet(context, summary: summary),
      ),
      _DesktopKpiCard(
        label: 'Sobra prevista',
        value: remaining != null
            ? CurrencyUtils.formatCents(remaining)
            : '—',
        valueColor: remaining == null
            ? null
            : (remaining >= 0 ? positive : negative),
        subtitle: remaining == null
            ? 'Informe sua renda para calcular'
            : (remaining >= 0 ? 'Saldo positivo no mês' : 'Acima da renda'),
        badgeText: remaining == null
            ? 'Sem renda'
            : (remaining >= 0 ? 'Positivo' : 'Atenção'),
        badgeColor: remaining == null
            ? theme.colorScheme.onSurfaceVariant
            : (remaining >= 0 ? positive : negative),
        onTap: () => showSavingsDetailSheet(context, summary: summary),
      ),
      _DesktopKpiCard(
        label: 'Dívidas em cartões',
        value: CurrencyUtils.formatCents(summary.myCardsTotalChargedInCents),
        subtitle: summary.myCards.isEmpty
            ? 'Nenhuma fatura neste mês'
            : '${summary.myCards.length} cartão(ões) com lançamentos',
        badgeText: '${summary.myCards.length} cartão(ões)',
        badgeColor: theme.colorScheme.secondary,
        onTap: () => showCardsOverviewSheet(context, summary: summary),
      ),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= 920) {
          return Row(
            children: [
              for (var i = 0; i < cards.length; i++) ...[
                if (i > 0) const SizedBox(width: 14),
                Expanded(child: cards[i]),
              ],
            ],
          );
        }
        return Column(
          children: [
            Row(
              children: [
                Expanded(child: cards[0]),
                const SizedBox(width: 14),
                Expanded(child: cards[1]),
              ],
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Expanded(child: cards[2]),
                const SizedBox(width: 14),
                Expanded(child: cards[3]),
              ],
            ),
          ],
        );
      },
    );
  }
}

class _DesktopKpiCard extends StatelessWidget {
  const _DesktopKpiCard({
    required this.label,
    required this.value,
    required this.subtitle,
    required this.badgeText,
    required this.badgeColor,
    required this.onTap,
    this.valueColor,
  });

  final String label;
  final String value;
  final String subtitle;
  final String badgeText;
  final Color badgeColor;
  final VoidCallback onTap;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 8,
                        vertical: 3,
                      ),
                      decoration: BoxDecoration(
                        color: badgeColor.withValues(alpha: 0.14),
                        borderRadius: BorderRadius.circular(999),
                      ),
                      child: Text(
                        badgeText,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: badgeColor,
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),
              SizedBox(
                height: 30,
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
              const SizedBox(height: 4),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      subtitle,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  Icon(
                    Icons.chevron_right_rounded,
                    size: 16,
                    color: theme.colorScheme.primary,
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
