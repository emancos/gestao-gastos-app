import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/utils/dashboard_calculator.dart';
import 'dashboard_providers.dart';
import 'widgets/dashboard_charts.dart';
import 'widgets/dashboard_debt_cards.dart';
import 'widgets/dashboard_overview_cards.dart';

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

    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
      children: [
        const DashboardMonthSelector(),
        const SizedBox(height: 12),
        DashboardSalaryCard(summary: summary),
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
    );
  }
}

class _ChartCard extends StatelessWidget {
  const _ChartCard({
    required this.icon,
    required this.title,
    required this.child,
  });

  final IconData icon;
  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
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
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            child,
          ],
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
