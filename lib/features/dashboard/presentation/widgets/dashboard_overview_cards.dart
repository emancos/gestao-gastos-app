import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/currency_utils.dart';
import '../../../../core/utils/dashboard_calculator.dart';
import '../../../../core/utils/financial_period.dart';
import '../../../finance/domain/monthly_closure.dart';
import '../../../finance/presentation/extra_incomes_screen.dart';
import '../../../finance/presentation/fixed_expenses_screen.dart';
import '../../../settings/presentation/local_settings_providers.dart';
import '../../../settings/presentation/settings_providers.dart';
import '../dashboard_providers.dart';
import 'dashboard_chart_detail_sheets.dart';
import 'dashboard_charts.dart';
import 'dashboard_detail_sheets.dart';
import 'dashboard_settlement_card.dart';

const List<String> _ptBrMonthFull = [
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

/// Seletor de mês do Dashboard (anterior / próximo) com botão "Hoje".
class DashboardMonthSelector extends ConsumerWidget {
  const DashboardMonthSelector({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final selected = ref.watch(selectedDashboardMonthProvider);
    final isCurrent = ref.watch(isViewingCurrentMonthProvider);
    final autoAdvancedFrom = ref.watch(autoAdvancedFromMonthProvider);
    final dismissedBanners = ref.watch(dismissedSettledBannerMonthsProvider);
    final autoAdvancedKey = autoAdvancedFrom == null
        ? null
        : MonthlyClosure.monthKeyFor(
            autoAdvancedFrom.year,
            autoAdvancedFrom.month,
          );
    final showAutoBanner =
        autoAdvancedFrom != null &&
        !dismissedBanners.contains(autoAdvancedKey);
    final notifier = ref.read(selectedDashboardMonthProvider.notifier);
    final startDay = ref.watch(
      appSettingsProvider.select((s) => s.financialMonthStartDay),
    );
    final isDark = theme.brightness == Brightness.dark;
    final bannerBg = isDark
        ? const Color(0xFF10B981).withValues(alpha: 0.16)
        : const Color(0xFFD1FAE5);
    final bannerFg = isDark
        ? const Color(0xFF6EE7B7)
        : const Color(0xFF065F46);

    return Card(
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
            child: Row(
              children: [
                IconButton(
                  tooltip: 'Mês anterior',
                  onPressed: notifier.previousMonth,
                  icon: const Icon(Icons.chevron_left_rounded),
                ),
                Expanded(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        _ptBrMonthFull[selected.month - 1],
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                      Text(
                        startDay == 1
                            ? '${selected.year}'
                            : '${selected.year} · ${FinancialPeriod.rangeLabel(selected.year, selected.month, startDay)}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                if (!isCurrent && !showAutoBanner)
                  TextButton.icon(
                    onPressed: notifier.goToCurrentMonth,
                    style: TextButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                    ),
                    icon: const Icon(Icons.today_rounded, size: 16),
                    label: const Text('Hoje'),
                  ),
                IconButton(
                  tooltip: 'Próximo mês',
                  onPressed: notifier.nextMonth,
                  icon: const Icon(Icons.chevron_right_rounded),
                ),
              ],
            ),
          ),
          if (showAutoBanner)
            Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(12, 6, 6, 6),
              decoration: BoxDecoration(
                color: bannerBg,
                border: Border(
                  top: BorderSide(color: theme.colorScheme.outlineVariant),
                ),
              ),
              child: Row(
                children: [
                  Icon(Icons.check_circle_rounded, size: 15, color: bannerFg),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      '${ptBrMonthFull(autoAdvancedFrom.month)} 100% quitado · Exibindo próximo mês',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: bannerFg,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  const SizedBox(width: 4),
                  InkWell(
                    borderRadius: BorderRadius.circular(6),
                    onTap: () => notifier.selectMonth(
                      autoAdvancedFrom.year,
                      autoAdvancedFrom.month,
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 4,
                        vertical: 2,
                      ),
                      child: Text(
                        'Ver ${ptBrMonthShort(autoAdvancedFrom.month)}',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: bannerFg,
                          fontWeight: FontWeight.w800,
                          decoration: TextDecoration.underline,
                          decorationColor: bannerFg,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 2),
                  IconButton(
                    tooltip: 'Fechar aviso',
                    visualDensity: VisualDensity.compact,
                    constraints: const BoxConstraints(
                      minWidth: 26,
                      minHeight: 26,
                    ),
                    padding: EdgeInsets.zero,
                    icon: Icon(Icons.close_rounded, size: 16, color: bannerFg),
                    onPressed: () {
                      ref
                          .read(dismissedSettledBannerMonthsProvider.notifier)
                          .dismissMonth(autoAdvancedKey!);
                    },
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// Card Hero de Renda & Comprometimento do mês (salário + saldo extra).
class DashboardSalaryCard extends ConsumerWidget {
  const DashboardSalaryCard({super.key, required this.summary});

  final DashboardSummary summary;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final alertRatio = ref.watch(appSettingsProvider).commitmentAlertRatio;

    final salary = summary.monthlySalaryInCents;
    final extra = summary.extraIncomeInCents;
    final totalIncome = summary.totalIncomeInCents;
    final hasIncome = totalIncome > 0;
    final ratio = summary.salaryCommittedRatio;
    final remaining = summary.salaryRemainingInCents;
    final overspent = remaining != null && remaining < 0;
    final goalGap = summary.savingsGoalGapInCents;
    final goalMet = goalGap != null && goalGap >= 0;

    final barColor = overspent
        ? const Color(0xFFF87171)
        : (ratio != null && ratio >= alertRatio)
        ? const Color(0xFFFBBF24)
        : const Color(0xFF34D399);

    return Container(
      decoration: BoxDecoration(
        gradient: AppTheme.heroGradient(theme.brightness),
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF1D4ED8).withValues(
              alpha: theme.brightness == Brightness.dark ? 0.28 : 0.22,
            ),
            blurRadius: 20,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        borderRadius: BorderRadius.circular(24),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => showSavingsDetailSheet(context, summary: summary),
          child: Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    !hasIncome
                        ? 'Renda & Comprometimento'
                        : overspent
                        ? 'Faltam no mês'
                        : 'Sobra estimada do mês',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelLarge?.copyWith(
                      color: Colors.white.withValues(alpha: 0.85),
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ),
                if (goalGap != null) ...[
                  const SizedBox(width: 8),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 9,
                      vertical: 4,
                    ),
                    decoration: BoxDecoration(
                      color:
                          (goalMet
                                  ? const Color(0xFF34D399)
                                  : const Color(0xFFFBBF24))
                              .withValues(alpha: 0.2),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(
                        color:
                            (goalMet
                                    ? const Color(0xFF34D399)
                                    : const Color(0xFFFBBF24))
                                .withValues(alpha: 0.45),
                      ),
                    ),
                    child: Text(
                      goalMet ? 'Meta atingida ✓' : 'Abaixo da meta',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
                IconButton(
                  tooltip: salary == null
                      ? 'Informar salário'
                      : 'Editar salário',
                  visualDensity: VisualDensity.compact,
                  onPressed: () => showSalaryEditDialog(
                    context,
                    ref,
                    currentSalaryInCents: salary,
                  ),
                  icon: Icon(
                    salary == null ? Icons.add_rounded : Icons.edit_outlined,
                    color: Colors.white,
                    size: 20,
                  ),
                ),
              ],
            ),
            if (!hasIncome) ...[
              const SizedBox(height: 8),
              Text(
                'Informe seu salário mensal ou lance um saldo extra para '
                'acompanhar quanto da renda está comprometida e quanto sobra '
                'no mês.',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: Colors.white.withValues(alpha: 0.85),
                ),
              ),
              const SizedBox(height: 14),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: Colors.white,
                      foregroundColor: const Color(0xFF1E3A8A),
                    ),
                    onPressed: () => showSalaryEditDialog(context, ref),
                    icon: const Icon(Icons.payments_rounded, size: 18),
                    label: const Text('Informar salário'),
                  ),
                  OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(
                      foregroundColor: Colors.white,
                      side: BorderSide(
                        color: Colors.white.withValues(alpha: 0.4),
                      ),
                    ),
                    onPressed: () => showExtraIncomeFormSheet(
                      context,
                      year: summary.year,
                      month: summary.month,
                    ),
                    icon: const Icon(Icons.add_circle_outline_rounded, size: 18),
                    label: const Text('Saldo extra'),
                  ),
                ],
              ),
            ] else ...[
              const SizedBox(height: 4),
              Align(
                alignment: Alignment.centerLeft,
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    overspent
                        ? '- ${CurrencyUtils.formatCents((remaining).abs())}'
                        : CurrencyUtils.formatCents(remaining ?? 0),
                    maxLines: 1,
                    style: theme.textTheme.headlineLarge?.copyWith(
                      color: Colors.white,
                      fontWeight: FontWeight.w800,
                      letterSpacing: -0.8,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ),
              if (ratio != null) ...[
                const SizedBox(height: 14),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Renda comprometida',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: Colors.white.withValues(alpha: 0.82),
                      ),
                    ),
                    Text(
                      '${(ratio * 100).toStringAsFixed(0)}%',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: LinearProgressIndicator(
                    value: ratio.clamp(0.0, 1.0),
                    minHeight: 8,
                    color: barColor,
                    backgroundColor: Colors.white.withValues(alpha: 0.18),
                  ),
                ),
              ],
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            extra > 0
                                ? 'Receitas (+${summary.extraIncomesCount})'
                                : 'Receitas',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: Colors.white.withValues(alpha: 0.8),
                            ),
                          ),
                          const SizedBox(height: 2),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Text(
                              CurrencyUtils.formatCents(totalIncome),
                              maxLines: 1,
                              style: theme.textTheme.titleSmall?.copyWith(
                                color: Colors.white,
                                fontWeight: FontWeight.w700,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 10,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Total a pagar',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: Colors.white.withValues(alpha: 0.8),
                            ),
                          ),
                          const SizedBox(height: 2),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            alignment: Alignment.centerLeft,
                            child: Text(
                              CurrencyUtils.formatCents(
                                summary.totalMonthlyDueInCents,
                              ),
                              maxLines: 1,
                              style: theme.textTheme.titleSmall?.copyWith(
                                color: Colors.white,
                                fontWeight: FontWeight.w700,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
              if (goalGap != null) ...[
                const SizedBox(height: 10),
                Text(
                  goalMet
                      ? 'Meta de ${CurrencyUtils.formatCents(summary.monthlySavingsGoalInCents!)} atingida (+${CurrencyUtils.formatCents(goalGap)} além da meta)'
                      : 'Faltam ${CurrencyUtils.formatCents(goalGap.abs())} para a meta de ${CurrencyUtils.formatCents(summary.monthlySavingsGoalInCents!)}',
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: Colors.white.withValues(alpha: 0.86),
                  ),
                ),
              ],
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  TextButton.icon(
                    style: TextButton.styleFrom(
                      foregroundColor: Colors.white,
                      backgroundColor: Colors.white.withValues(alpha: 0.12),
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 6,
                      ),
                    ),
                    onPressed: () => showExtraIncomeFormSheet(
                      context,
                      year: summary.year,
                      month: summary.month,
                    ),
                    icon: const Icon(Icons.add_circle_outline_rounded, size: 16),
                    label: const Text('Saldo extra'),
                  ),
                  if (summary.extraIncomesCount > 0)
                    TextButton.icon(
                      style: TextButton.styleFrom(
                        foregroundColor: Colors.white,
                        backgroundColor: Colors.white.withValues(alpha: 0.12),
                        visualDensity: VisualDensity.compact,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 6,
                        ),
                      ),
                      onPressed: () => context.push(
                        '/extra-incomes',
                        extra: DateTime(summary.year, summary.month),
                      ),
                      icon: const Icon(Icons.list_alt_rounded, size: 16),
                      label: Text('Entradas (${summary.extraIncomesCount})'),
                    ),
                ],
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

/// Card de resumo: Individual vs. Grupo vs. Fixos.
class DashboardCompositionCard extends StatelessWidget {
  const DashboardCompositionCard({super.key, required this.summary});

  final DashboardSummary summary;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final brightness = theme.brightness;

    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => showCompositionDetailSheet(context, summary: summary),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(Icons.pie_chart_rounded, color: theme.colorScheme.primary),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      'Resumo do Mês',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Expandir detalhes',
                    visualDensity: VisualDensity.compact,
                    onPressed: () =>
                        showCompositionDetailSheet(context, summary: summary),
                    icon: Icon(
                      Icons.open_in_full_rounded,
                      size: 18,
                      color: theme.colorScheme.primary,
                    ),
                  ),
                ],
              ),
            const SizedBox(height: 4),
            Text(
              CurrencyUtils.formatCents(summary.totalMonthlyDueInCents),
              style: theme.textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            Text(
              'Total a pagar (Individuais + Minha parte nos Grupos + Fixos)',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 14),
            ExpenseCompositionBar(
              fixedInCents: summary.fixedTotalInCents,
              personalInCents: summary.personalTotalInCents,
              groupShareInCents: summary.myGroupShareInCents,
            ),
            const SizedBox(height: 14),
            _CompositionRow(
              color: DashboardCompositionColors.personal(brightness),
              icon: Icons.person_rounded,
              label: 'Individuais',
              detail: '${summary.personalExpensesCount} despesa(s)',
              valueInCents: summary.personalTotalInCents,
            ),
            const SizedBox(height: 8),
            _CompositionRow(
              color: DashboardCompositionColors.group(brightness),
              icon: Icons.groups_rounded,
              label: 'Grupos (minha parte)',
              detail:
                  '${summary.groupExpensesCount} despesa(s) · volume '
                  '${CurrencyUtils.formatCents(summary.groupTotalVolumeInCents)}',
              valueInCents: summary.myGroupShareInCents,
            ),
            const SizedBox(height: 8),
            _CompositionRow(
              color: DashboardCompositionColors.fixed(brightness),
              icon: Icons.repeat_rounded,
              label: 'Fixos',
              detail: '${summary.activeFixedCount} ativo(s)',
              valueInCents: summary.fixedTotalInCents,
            ),
          ],
        ),
        ),
      ),
    );
  }
}

class _CompositionRow extends StatelessWidget {
  const _CompositionRow({
    required this.color,
    required this.icon,
    required this.label,
    required this.detail,
    required this.valueInCents,
  });

  final Color color;
  final IconData icon;
  final String label;
  final String detail;
  final int valueInCents;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      children: [
        CircleAvatar(
          radius: 16,
          backgroundColor: color.withValues(alpha: 0.15),
          child: Icon(icon, size: 18, color: color),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
              Text(
                detail,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
        Text(
          CurrencyUtils.formatCents(valueInCents),
          style: theme.textTheme.bodyMedium?.copyWith(
            fontWeight: FontWeight.bold,
          ),
        ),
      ],
    );
  }
}
