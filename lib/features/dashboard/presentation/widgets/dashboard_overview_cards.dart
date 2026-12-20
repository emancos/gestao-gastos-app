import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/currency_utils.dart';
import '../../../../core/utils/dashboard_calculator.dart';
import '../../../../core/utils/financial_period.dart';
import '../../../finance/presentation/extra_incomes_screen.dart';
import '../../../finance/presentation/fixed_expenses_screen.dart';
import '../../../settings/presentation/local_settings_providers.dart';
import '../../../settings/presentation/settings_providers.dart';
import '../dashboard_providers.dart';
import 'dashboard_charts.dart';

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
    final notifier = ref.read(selectedDashboardMonthProvider.notifier);
    final hideValues = ref.watch(hideValuesProvider);
    final startDay = ref.watch(
      appSettingsProvider.select((s) => s.financialMonthStartDay),
    );

    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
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
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  Text(
                    startDay == 1
                        ? '${selected.year}'
                        : '${selected.year} · ${FinancialPeriod.rangeLabel(selected.year, selected.month, startDay)}',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            if (!isCurrent)
              TextButton.icon(
                onPressed: notifier.goToCurrentMonth,
                icon: const Icon(Icons.today_rounded, size: 18),
                label: const Text('Hoje'),
              ),
            IconButton(
              tooltip: 'Próximo mês',
              onPressed: notifier.nextMonth,
              icon: const Icon(Icons.chevron_right_rounded),
            ),
            IconButton(
              tooltip: hideValues ? 'Mostrar valores' : 'Ocultar valores',
              onPressed: () =>
                  ref.read(localSettingsProvider.notifier).toggleHideValues(),
              icon: Icon(
                hideValues
                    ? Icons.visibility_off_outlined
                    : Icons.visibility_outlined,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Card de Renda & Comprometimento do mês (salário + saldo extra).
class DashboardSalaryCard extends ConsumerWidget {
  const DashboardSalaryCard({super.key, required this.summary});

  final DashboardSummary summary;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final alertRatio = ref.watch(appSettingsProvider).commitmentAlertRatio;
    final colors = theme.extension<FinancialColors>();
    final positive = colors?.positive ?? Colors.green;
    final negative = colors?.negative ?? Colors.red;

    final salary = summary.monthlySalaryInCents;
    final extra = summary.extraIncomeInCents;
    final totalIncome = summary.totalIncomeInCents;
    final hasIncome = totalIncome > 0;
    final ratio = summary.salaryCommittedRatio;
    final remaining = summary.salaryRemainingInCents;
    final overspent = remaining != null && remaining < 0;
    final statusColor = overspent
        ? negative
        : (ratio != null && ratio >= alertRatio)
        ? theme.colorScheme.tertiary
        : positive;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(
                  Icons.account_balance_wallet_rounded,
                  color: theme.colorScheme.primary,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Renda & Comprometimento',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: salary == null
                      ? 'Informar salário'
                      : 'Editar salário',
                  onPressed: () => showSalaryEditDialog(
                    context,
                    ref,
                    currentSalaryInCents: salary,
                  ),
                  icon: Icon(
                    salary == null ? Icons.add_rounded : Icons.edit_rounded,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (!hasIncome) ...[
              Text(
                'Informe seu salário mensal ou lance um saldo extra para '
                'acompanhar quanto da renda está comprometida e quanto sobra '
                'no mês.',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 12),
              FilledButton.tonalIcon(
                onPressed: () => showSalaryEditDialog(context, ref),
                icon: const Icon(Icons.payments_rounded),
                label: const Text('Informar salário'),
              ),
            ] else ...[
              if (salary != null)
                _InfoRow(
                  label: 'Salário mensal',
                  value: CurrencyUtils.formatCents(salary),
                ),
              if (extra > 0) ...[
                if (salary != null) const SizedBox(height: 6),
                _InfoRow(
                  label: 'Saldo extra no mês (${summary.extraIncomesCount})',
                  value: '+ ${CurrencyUtils.formatCents(extra)}',
                  valueColor: positive,
                ),
              ],
              if (salary != null && extra > 0) ...[
                const SizedBox(height: 6),
                _InfoRow(
                  label: 'Renda total do mês',
                  value: CurrencyUtils.formatCents(totalIncome),
                  emphasize: true,
                ),
              ],
              const SizedBox(height: 6),
              _InfoRow(
                label: 'Total a pagar no mês',
                value: CurrencyUtils.formatCents(
                  summary.totalMonthlyDueInCents,
                ),
              ),
              const SizedBox(height: 12),
              if (ratio != null) ...[
                ClipRRect(
                  borderRadius: BorderRadius.circular(8),
                  child: LinearProgressIndicator(
                    value: ratio.clamp(0.0, 1.0),
                    minHeight: 10,
                    color: statusColor,
                    backgroundColor: theme.colorScheme.surfaceContainerHighest,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  '${(ratio * 100).toStringAsFixed(0)}% da renda comprometida',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: statusColor,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: statusColor.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: [
                    Icon(
                      overspent
                          ? Icons.warning_amber_rounded
                          : Icons.savings_rounded,
                      color: statusColor,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        overspent ? 'Faltam no mês' : 'Sobra no mês',
                        style: theme.textTheme.bodyMedium,
                      ),
                    ),
                    Text(
                      CurrencyUtils.formatCents((remaining ?? 0).abs()),
                      style: theme.textTheme.titleMedium?.copyWith(
                        color: statusColor,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ],
                ),
              ),
              if (summary.savingsGoalGapInCents != null) ...[
                const SizedBox(height: 8),
                _SavingsGoalRow(summary: summary),
              ],
            ],
            const SizedBox(height: 8),
            Wrap(
              alignment: WrapAlignment.end,
              spacing: 4,
              children: [
                TextButton.icon(
                  onPressed: () => showExtraIncomeFormSheet(
                    context,
                    year: summary.year,
                    month: summary.month,
                  ),
                  icon: const Icon(Icons.add_circle_outline_rounded, size: 18),
                  label: const Text('Adicionar saldo extra'),
                ),
                if (summary.extraIncomesCount > 0)
                  TextButton.icon(
                    onPressed: () => context.push(
                      '/extra-incomes',
                      extra: DateTime(summary.year, summary.month),
                    ),
                    icon: const Icon(Icons.list_alt_rounded, size: 18),
                    label: Text('Ver entradas (${summary.extraIncomesCount})'),
                  ),
                TextButton.icon(
                  onPressed: () => context.push('/fixed-expenses'),
                  icon: const Icon(Icons.repeat_rounded, size: 18),
                  label: Text(
                    'Gastos fixos (${summary.activeFixedCount} ativos)',
                  ),
                ),
              ],
            ),
          ],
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
    );
  }
}

/// Situação da meta de economia mensal: atingida ou quanto falta.
class _SavingsGoalRow extends StatelessWidget {
  const _SavingsGoalRow({required this.summary});

  final DashboardSummary summary;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.extension<FinancialColors>();
    final reached = summary.savingsGoalReached;
    final gap = (summary.savingsGoalGapInCents ?? 0).abs();
    final color = reached
        ? (colors?.positive ?? Colors.green)
        : theme.colorScheme.onSurfaceVariant;

    return Row(
      children: [
        Icon(
          reached ? Icons.flag_rounded : Icons.outlined_flag,
          size: 18,
          color: color,
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            'Meta de economia: ${CurrencyUtils.formatCents(summary.monthlySavingsGoalInCents ?? 0)}',
            style: theme.textTheme.bodySmall,
          ),
        ),
        Text(
          reached
              ? 'Atingida (+${CurrencyUtils.formatCents(gap)})'
              : 'Faltam ${CurrencyUtils.formatCents(gap)}',
          style: theme.textTheme.bodySmall?.copyWith(
            color: color,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({
    required this.label,
    required this.value,
    this.valueColor,
    this.emphasize = false,
  });

  final String label;
  final String value;
  final Color? valueColor;
  final bool emphasize;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Flexible(
          child: Text(
            label,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
              fontWeight: emphasize ? FontWeight.w600 : null,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Text(
          value,
          style: theme.textTheme.bodyMedium?.copyWith(
            fontWeight: emphasize ? FontWeight.bold : FontWeight.w600,
            color: valueColor,
          ),
        ),
      ],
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
