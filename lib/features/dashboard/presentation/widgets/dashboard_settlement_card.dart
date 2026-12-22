import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/currency_utils.dart';
import '../../../../core/utils/dashboard_calculator.dart';
import '../../../../core/utils/installment_calculator.dart';
import '../../../../core/utils/monthly_settlement_calculator.dart';
import '../../../auth/presentation/auth_providers.dart';
import '../../../expenses/presentation/expense_providers.dart';
import '../../../finance/presentation/finance_providers.dart';
import '../../../settings/presentation/local_settings_providers.dart';
import '../../../settings/presentation/settings_providers.dart';
import '../dashboard_providers.dart';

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

/// Card de progresso da quitação mensal (Despesas Individuais + Gastos Fixos)
/// com ações "Marcar 1 a 1" e "Quitar tudo" / "Reabrir mês".
class DashboardSettlementCard extends ConsumerWidget {
  const DashboardSettlementCard({super.key, required this.summary});

  final DashboardSummary summary;

  void _settleAll(
    BuildContext context,
    WidgetRef ref,
    MonthlySettlementStatus status,
  ) {
    final user = ref.read(authStateProvider).value;
    if (user == null) return;

    final pendingExpenseIds = status.pendingPersonalExpenseIds;
    final previouslyPaidFixedIds = status.paidFixedIds.toList(growable: false);
    final isCurrentMonth = ref.read(isViewingCurrentMonthProvider);
    final autoAdvance = ref.read(appSettingsProvider).autoAdvanceSettledMonth;

    ref
        .read(monthlyClosureRepositoryProvider)
        .settleMonthBatch(
          userId: user.uid,
          year: status.year,
          month: status.month,
          pendingExpenseIds: pendingExpenseIds,
          allFixedExpenseIds: status.allFixedExpenseIds,
        );

    final monthName = _ptBrMonths[status.month - 1];
    String message = '$monthName 100% quitado!';

    if (isCurrentMonth && autoAdvance) {
      final next = InstallmentCalculator.addMonthsClamped(
        DateTime(status.year, status.month),
        1,
      );
      ref.read(selectedDashboardMonthProvider.notifier).followAutoMonth();
      message =
          '$monthName quitado! Exibindo ${_ptBrMonths[next.month - 1]}/${next.year}.';
    }

    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(message),
          action: SnackBarAction(
            label: 'Desfazer',
            onPressed: () {
              ref
                  .read(monthlyClosureRepositoryProvider)
                  .reopenMonthBatch(
                    userId: user.uid,
                    year: status.year,
                    month: status.month,
                    expenseIdsToReopen: pendingExpenseIds,
                    fixedIdsToKeepPaid: previouslyPaidFixedIds,
                  );
              ref
                  .read(selectedDashboardMonthProvider.notifier)
                  .selectMonth(status.year, status.month);
            },
          ),
        ),
      );
  }

  void _reopenMonth(
    BuildContext context,
    WidgetRef ref,
    MonthlySettlementStatus status,
  ) {
    final user = ref.read(authStateProvider).value;
    if (user == null) return;

    ref
        .read(monthlyClosureRepositoryProvider)
        .reopenMonthBatch(
          userId: user.uid,
          year: status.year,
          month: status.month,
          expenseIdsToReopen: status.allPersonalExpenseIds,
        );

    final monthName = _ptBrMonths[status.month - 1];
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text('$monthName reaberto.')));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(selectedMonthSettlementProvider);
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final monthName = _ptBrMonths[status.month - 1];

    final successColor = isDark
        ? const Color(0xFF34D399)
        : const Color(0xFF059669);
    final successBg = isDark
        ? const Color(0xFF10B981).withValues(alpha: 0.18)
        : const Color(0xFFD1FAE5);
    final successOnBg = isDark
        ? const Color(0xFF6EE7B7)
        : const Color(0xFF065F46);

    final warningBg = isDark
        ? const Color(0xFFF59E0B).withValues(alpha: 0.16)
        : const Color(0xFFFEF3C7);
    final warningOnBg = isDark
        ? const Color(0xFFFDE68A)
        : const Color(0xFF92400E);

    final pctText = '${(status.progressRatio * 100).round()}%';
    final groupDebt = summary.totalToPayInGroupsInCents;

    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    color: status.isSettled
                        ? successBg
                        : theme.colorScheme.primaryContainer,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    status.isSettled
                        ? Icons.check_circle_rounded
                        : Icons.fact_check_outlined,
                    size: 20,
                    color: status.isSettled
                        ? successOnBg
                        : theme.colorScheme.onPrimaryContainer,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        status.isSettled
                            ? '$monthName 100% quitado!'
                            : 'Quitação de $monthName',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 1),
                      Text(
                        status.totalCount == 0
                            ? (status.isSettled
                                  ? 'Mês fechado manualmente'
                                  : 'Nenhuma conta pessoal ou fixa neste mês')
                            : '${status.paidCount} de ${status.totalCount} contas pagas',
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
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 9,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: status.isSettled
                        ? successBg
                        : theme.colorScheme.primaryContainer,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    pctText,
                    style: theme.textTheme.labelSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: status.isSettled
                          ? successOnBg
                          : theme.colorScheme.onPrimaryContainer,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: LinearProgressIndicator(
                value: status.progressRatio,
                minHeight: 8,
                backgroundColor: theme.colorScheme.surfaceContainerHigh,
                color: status.isSettled
                    ? successColor
                    : theme.colorScheme.primary,
              ),
            ),
            if (status.totalCount > 0) ...[
              const SizedBox(height: 10),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Flexible(
                    child: Text(
                      'Pago: ${CurrencyUtils.formatCents(status.paidAmountInCents)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: successColor,
                        fontWeight: FontWeight.w700,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Text(
                      status.isSettled
                          ? 'Tudo quitado ✓'
                          : 'Falta: ${CurrencyUtils.formatCents(status.remainingAmountInCents)}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.end,
                      style: theme.textTheme.labelMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                        fontWeight: FontWeight.w600,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 12),
            Row(
              children: [
                if (status.totalCount > 0) ...[
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => showMonthlySettlementChecklistSheet(
                        context,
                        onMonthJustSettled: (settledYear, settledMonth) {
                          final autoAdvance = ref
                              .read(appSettingsProvider)
                              .autoAdvanceSettledMonth;
                          final isCurrent = ref.read(
                            isViewingCurrentMonthProvider,
                          );
                          if (isCurrent && autoAdvance) {
                            final next = InstallmentCalculator.addMonthsClamped(
                              DateTime(settledYear, settledMonth),
                              1,
                            );
                            ref
                                .read(selectedDashboardMonthProvider.notifier)
                                .followAutoMonth();
                            ScaffoldMessenger.of(context)
                              ..hideCurrentSnackBar()
                              ..showSnackBar(
                                SnackBar(
                                  content: Text(
                                    '${_ptBrMonths[settledMonth - 1]} 100% quitado! Exibindo ${_ptBrMonths[next.month - 1]}/${next.year}.',
                                  ),
                                ),
                              );
                          }
                        },
                      ),
                      icon: const Icon(Icons.checklist_rounded, size: 17),
                      label: const Text(
                        'Marcar 1 a 1',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                ],
                Expanded(
                  child: status.isSettled
                      ? OutlinedButton.icon(
                          onPressed: () => _reopenMonth(context, ref, status),
                          icon: const Icon(Icons.replay_rounded, size: 17),
                          label: const Text(
                            'Reabrir mês',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        )
                      : FilledButton.icon(
                          onPressed: () => _settleAll(context, ref, status),
                          icon: const Icon(Icons.done_all_rounded, size: 17),
                          label: Text(
                            status.totalCount == 0
                                ? 'Fechar mês'
                                : 'Quitar tudo',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                ),
              ],
            ),
            if (groupDebt > 0) ...[
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 8,
                ),
                decoration: BoxDecoration(
                  color: warningBg,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: [
                    Icon(
                      Icons.info_outline_rounded,
                      size: 16,
                      color: warningOnBg,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Aviso: você ainda tem ${CurrencyUtils.formatCents(groupDebt)} em acertos de grupo (opcional).',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: warningOnBg,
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
    );
  }
}

/// Abre o Bottom Sheet interativo com o checklist 1 a 1 das contas do mês
/// (Gastos Fixos + Despesas Individuais) em lista striped.
Future<void> showMonthlySettlementChecklistSheet(
  BuildContext context, {
  void Function(int year, int month)? onMonthJustSettled,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: true,
    builder: (ctx) => _MonthlySettlementChecklistSheet(
      onMonthJustSettled: onMonthJustSettled,
    ),
  );
}

class _MonthlySettlementChecklistSheet extends ConsumerWidget {
  const _MonthlySettlementChecklistSheet({this.onMonthJustSettled});

  final void Function(int year, int month)? onMonthJustSettled;

  void _checkAutoAdvance(
    BuildContext context,
    MonthlySettlementStatus beforeStatus,
    bool becamePaid,
  ) {
    if (!becamePaid) return;
    if (!beforeStatus.isSettled && beforeStatus.pendingCount == 1) {
      Navigator.of(context).pop();
      onMonthJustSettled?.call(beforeStatus.year, beforeStatus.month);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(selectedMonthSettlementProvider);
    final user = ref.watch(authStateProvider).value;
    final datePattern = ref.watch(
      localSettingsProvider.select((s) => s.dateFormat.pattern),
    );
    final dateFormat = DateFormat(datePattern);
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final successColor = isDark
        ? const Color(0xFF34D399)
        : const Color(0xFF059669);
    final monthName = _ptBrMonths[status.month - 1];

    return DraggableScrollableSheet(
      initialChildSize: 0.75,
      minChildSize: 0.45,
      maxChildSize: 0.94,
      expand: false,
      builder: (context, scrollController) {
        return Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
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
                              'Contas de $monthName ${status.year}',
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              '${status.paidCount} de ${status.totalCount} pagas · Falta ${CurrencyUtils.formatCents(status.remainingAmountInCents)}',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (user != null && !status.isSettled)
                        FilledButton.tonalIcon(
                          onPressed: () {
                            ref
                                .read(monthlyClosureRepositoryProvider)
                                .settleMonthBatch(
                                  userId: user.uid,
                                  year: status.year,
                                  month: status.month,
                                  pendingExpenseIds:
                                      status.pendingPersonalExpenseIds,
                                  allFixedExpenseIds: status.allFixedExpenseIds,
                                );
                            Navigator.of(context).pop();
                            onMonthJustSettled?.call(status.year, status.month);
                          },
                          icon: const Icon(Icons.done_all_rounded, size: 16),
                          label: const Text('Quitar tudo'),
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(999),
                    child: LinearProgressIndicator(
                      value: status.progressRatio,
                      minHeight: 7,
                      backgroundColor: theme.colorScheme.surfaceContainerHigh,
                      color: status.isSettled
                          ? successColor
                          : theme.colorScheme.primary,
                    ),
                  ),
                ],
              ),
            ),
            const Divider(height: 1),
            Expanded(
              child: ListView(
                controller: scrollController,
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                children: [
                  if (status.fixedExpenses.isNotEmpty) ...[
                    _SectionHeader(
                      title: 'Gastos Fixos do Mês',
                      trailing:
                          '${status.paidFixedCount}/${status.fixedExpenses.length} pagos',
                    ),
                    const SizedBox(height: 6),
                    Card(
                      clipBehavior: Clip.antiAlias,
                      child: Column(
                        children: [
                          for (
                            var i = 0;
                            i < status.fixedExpenses.length;
                            i++
                          ) ...[
                            if (i > 0)
                              Divider(
                                height: 1,
                                color: theme.colorScheme.outlineVariant
                                    .withValues(alpha: 0.65),
                              ),
                            Builder(
                              builder: (context) {
                                final fixed = status.fixedExpenses[i];
                                final isPaid = status.isFixedPaid(fixed.id);
                                final meta = [
                                  'Vence dia ${fixed.dueDay.toString().padLeft(2, '0')}',
                                  if (fixed.paymentMethodName != null)
                                    fixed.paymentMethodName!,
                                ].join(' • ');

                                return _ChecklistStripeRow(
                                  title: fixed.title,
                                  meta: meta,
                                  amountInCents: fixed.amountInCents,
                                  isPaid: isPaid,
                                  isStriped: i.isOdd,
                                  onToggle: user == null
                                      ? null
                                      : () {
                                          final nextPaid = !isPaid;
                                          ref
                                              .read(
                                                monthlyClosureRepositoryProvider,
                                              )
                                              .toggleFixedExpensePaid(
                                                userId: user.uid,
                                                year: status.year,
                                                month: status.month,
                                                fixedExpenseId: fixed.id,
                                                isPaid: nextPaid,
                                              );
                                          _checkAutoAdvance(
                                            context,
                                            status,
                                            nextPaid,
                                          );
                                        },
                                );
                              },
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),
                  ],
                  if (status.personalExpenses.isNotEmpty) ...[
                    _SectionHeader(
                      title: 'Despesas Individuais',
                      trailing:
                          '${status.paidPersonalCount}/${status.personalExpenses.length} pagas',
                    ),
                    const SizedBox(height: 6),
                    Card(
                      clipBehavior: Clip.antiAlias,
                      child: Column(
                        children: [
                          for (
                            var i = 0;
                            i < status.personalExpenses.length;
                            i++
                          ) ...[
                            if (i > 0)
                              Divider(
                                height: 1,
                                color: theme.colorScheme.outlineVariant
                                    .withValues(alpha: 0.65),
                              ),
                            Builder(
                              builder: (context) {
                                final expense = status.personalExpenses[i];
                                final isPaid = expense.isPaid;
                                final meta = [
                                  dateFormat.format(expense.date),
                                  if (expense.isInstallment)
                                    'Parcela ${expense.installmentLabel}',
                                  if (expense.paymentMethodName != null)
                                    expense.paymentMethodName!,
                                ].join(' • ');

                                return _ChecklistStripeRow(
                                  title: expense.title,
                                  meta: meta,
                                  amountInCents: expense.totalAmountInCents,
                                  isPaid: isPaid,
                                  isStriped: i.isOdd,
                                  onToggle: user == null
                                      ? null
                                      : () {
                                          final nextPaid = !isPaid;
                                          ref
                                              .read(expenseRepositoryProvider)
                                              .toggleExpensePaid(
                                                ownerId: user.uid,
                                                expenseId: expense.id,
                                                isPaid: nextPaid,
                                              );
                                          if (!nextPaid &&
                                              status.isManuallyClosed) {
                                            ref
                                                .read(
                                                  monthlyClosureRepositoryProvider,
                                                )
                                                .clearManualClosure(
                                                  userId: user.uid,
                                                  year: status.year,
                                                  month: status.month,
                                                );
                                          }
                                          _checkAutoAdvance(
                                            context,
                                            status,
                                            nextPaid,
                                          );
                                        },
                                );
                              },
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
        );
      },
    );
  }
}

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({required this.title, required this.trailing});

  final String title;
  final String trailing;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            title.toUpperCase(),
            style: theme.textTheme.labelSmall?.copyWith(
              fontWeight: FontWeight.w800,
              letterSpacing: 0.5,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          Text(
            trailing,
            style: theme.textTheme.labelSmall?.copyWith(
              fontWeight: FontWeight.w700,
              color: theme.colorScheme.onSurfaceVariant,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}

class _ChecklistStripeRow extends StatelessWidget {
  const _ChecklistStripeRow({
    required this.title,
    required this.meta,
    required this.amountInCents,
    required this.isPaid,
    required this.isStriped,
    this.onToggle,
  });

  final String title;
  final String meta;
  final int amountInCents;
  final bool isPaid;
  final bool isStriped;
  final VoidCallback? onToggle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final successColor = isDark
        ? const Color(0xFF34D399)
        : const Color(0xFF059669);
    final bgColor = isStriped
        ? AppTheme.stripeColor(theme.brightness)
        : theme.colorScheme.surface;

    return Material(
      color: bgColor,
      child: InkWell(
        onTap: onToggle,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
          child: Row(
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 160),
                width: 24,
                height: 24,
                decoration: BoxDecoration(
                  color: isPaid ? successColor : Colors.transparent,
                  borderRadius: BorderRadius.circular(7),
                  border: Border.all(
                    color: isPaid
                        ? successColor
                        : theme.colorScheme.onSurfaceVariant,
                    width: 2,
                  ),
                ),
                child: isPaid
                    ? Icon(
                        Icons.check_rounded,
                        size: 16,
                        color: isDark ? const Color(0xFF052E1E) : Colors.white,
                      )
                    : null,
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
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w700,
                        decoration: isPaid ? TextDecoration.lineThrough : null,
                        color: isPaid
                            ? theme.colorScheme.onSurface.withValues(alpha: 0.6)
                            : theme.colorScheme.onSurface,
                      ),
                    ),
                    const SizedBox(height: 1),
                    Text(
                      meta,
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
                CurrencyUtils.formatCents(amountInCents),
                maxLines: 1,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                  fontFeatures: const [FontFeature.tabularFigures()],
                  color: isPaid
                      ? theme.colorScheme.onSurface.withValues(alpha: 0.6)
                      : theme.colorScheme.onSurface,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Helper para abreviação de mês (ex: "Dez") usado no banner de avanço automático.
String ptBrMonthShort(int month) => _ptBrMonthsShort[(month - 1).clamp(0, 11)];

/// Helper para nome completo do mês (ex: "Dezembro").
String ptBrMonthFull(int month) => _ptBrMonths[(month - 1).clamp(0, 11)];
