import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/utils/dashboard_calculator.dart';
import 'dashboard_providers.dart';
import 'widgets/dashboard_chart_detail_sheets.dart';
import 'widgets/dashboard_charts.dart';
import 'widgets/dashboard_debt_cards.dart';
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
            _ChartCard(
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
            ),
            const SizedBox(height: 12),
            _ChartCard(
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
            ),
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
