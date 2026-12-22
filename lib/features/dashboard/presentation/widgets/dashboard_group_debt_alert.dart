import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/utils/currency_utils.dart';
import '../../../../core/utils/dashboard_calculator.dart';
import '../../../auth/presentation/auth_providers.dart';
import '../../../groups/domain/settlement.dart';
import '../../../groups/presentation/group_providers.dart';
import '../../../settings/presentation/local_settings_providers.dart';
import '../../../settings/presentation/settings_providers.dart';

/// Aviso inteligente de pagamentos de grupo devidos no mês (parcela + nº da
/// prestação ou pagamento único).
///
/// Regras:
/// - Fora da janela crítica (`daysUntilDue > groupDebtLeadDays`): exibe botão
///   `X` para dispensar temporariamente (salvo localmente no aparelho).
/// - Dentro da janela crítica (`daysUntilDue <= groupDebtLeadDays`) ou vencido:
///   reaparece automaticamente em destaque e oculta o `X` até ser quitado.
class DashboardGroupDebtAlert extends ConsumerWidget {
  const DashboardGroupDebtAlert({super.key, required this.summary});

  final DashboardSummary summary;

  String _urgencyLabel(int days) {
    if (days < 0) {
      final overdue = days.abs();
      return overdue == 1 ? 'Venceu ontem' : 'Venceu há ${overdue}d';
    }
    if (days == 0) return 'Vence hoje';
    if (days == 1) return 'Vence amanhã';
    return 'Vence em ${days}d';
  }

  Future<void> _openQuickSettleDialog(
    BuildContext context,
    WidgetRef ref,
    MonthlyGroupDebtItem item,
  ) async {
    final user = ref.read(authStateProvider).value;
    if (user == null) return;

    final autoNote = '${item.paymentTypeLabel} — ${item.title}';
    final noteController = TextEditingController(text: autoNote);

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) {
        final theme = Theme.of(dialogContext);
        return AlertDialog(
          title: const Text('Quitar pagamento do grupo'),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _DialogInfoRow(label: 'Grupo', value: item.groupName),
                const SizedBox(height: 6),
                _DialogInfoRow(
                  label: 'Referência',
                  value: '${item.title} (${item.paymentTypeLabel})',
                ),
                const SizedBox(height: 6),
                _DialogInfoRow(label: 'Pagar para', value: item.creditorName),
                const SizedBox(height: 6),
                _DialogInfoRow(
                  label: 'Valor a quitar',
                  value: CurrencyUtils.formatCents(item.amountDueInCents),
                  highlightColor: theme.colorScheme.primary,
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: noteController,
                  decoration: const InputDecoration(
                    labelText: 'Observação do acerto',
                    isDense: true,
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: const Text('Cancelar'),
            ),
            FilledButton.icon(
              onPressed: () => Navigator.pop(dialogContext, true),
              icon: const Icon(Icons.check_rounded, size: 18),
              label: const Text('Confirmar quitação'),
            ),
          ],
        );
      },
    );

    final finalNote = noteController.text.trim();
    noteController.dispose();

    if (confirmed != true) return;

    final settlement = Settlement(
      id: '',
      groupId: item.groupId,
      fromMemberId: user.uid,
      toMemberId: item.creditorId,
      amountInCents: item.amountDueInCents,
      date: DateTime.now(),
      createdBy: user.uid,
      notes: finalNote.isEmpty ? autoNote : finalNote,
    );

    ref.read(settlementRepositoryProvider).recordSettlement(settlement);

    if (!context.mounted) return;

    final amountStr = CurrencyUtils.formatCents(item.amountDueInCents);
    final shareText =
        'Paguei $amountStr para ${item.creditorName} referente a '
        '${item.paymentTypeLabel} — ${item.title} (Grupo ${item.groupName}).';

    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('Quitação de $amountStr registrada!'),
          action: SnackBarAction(
            label: 'Copiar resumo',
            onPressed: () {
              Clipboard.setData(ClipboardData(text: shareText));
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text('Resumo copiado para colar no WhatsApp!'),
                  duration: Duration(seconds: 2),
                ),
              );
            },
          ),
        ),
      );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final items = summary.monthlyGroupDebtItems;
    if (items.isEmpty) return const SizedBox.shrink();

    final leadDays = ref.watch(
      appSettingsProvider.select((s) => s.groupDebtLeadDays),
    );
    final dismissedKeys = ref.watch(dismissedGroupDebtAlertsProvider);
    final today = DateTime.now();

    final hasLockedItem = items.any((i) => !i.canDismiss(today, leadDays));
    final hasOverdueItem = items.any((i) => i.daysUntilDue(today) < 0);
    final allDismissed = items.every((i) => dismissedKeys.contains(i.alertKey));

    // Oculto apenas enquanto TODOS os itens puderem ser dispensados e estiverem fechados.
    if (allDismissed && !hasLockedItem) {
      return const SizedBox.shrink();
    }

    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final dateFormat = DateFormat('dd/MM');

    final Color bgColor;
    final Color borderColor;
    final Color titleColor;

    if (hasOverdueItem) {
      bgColor = isDark
          ? const Color(0xFFEF4444).withValues(alpha: 0.16)
          : const Color(0xFFFEF2F2);
      borderColor = isDark ? const Color(0xFFF87171) : const Color(0xFFDC2626);
      titleColor = isDark ? const Color(0xFFFCA5A5) : const Color(0xFF991B1B);
    } else if (hasLockedItem) {
      bgColor = isDark
          ? const Color(0xFFF59E0B).withValues(alpha: 0.16)
          : const Color(0xFFFFFBEB);
      borderColor = isDark ? const Color(0xFFFBBF24) : const Color(0xFFD97706);
      titleColor = isDark ? const Color(0xFFFDE68A) : const Color(0xFF92400E);
    } else {
      bgColor = theme.colorScheme.surface;
      borderColor = theme.colorScheme.outlineVariant;
      titleColor = theme.colorScheme.onSurface;
    }

    final minDays = items
        .map((i) => i.daysUntilDue(today))
        .reduce((a, b) => a < b ? a : b);
    final totalDue = summary.monthlyGroupDebtAlertTotalInCents;

    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Container(
        decoration: BoxDecoration(
          color: bgColor,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: borderColor,
            width: hasLockedItem ? 1.3 : 1,
          ),
        ),
        padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(
                  hasOverdueItem
                      ? Icons.error_outline_rounded
                      : hasLockedItem
                      ? Icons.notifications_active_outlined
                      : Icons.groups_outlined,
                  size: 19,
                  color: hasLockedItem ? titleColor : theme.colorScheme.primary,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Pagamentos de grupo no mês (${CurrencyUtils.formatCents(totalDue)})',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: titleColor,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                if (!hasLockedItem)
                  IconButton(
                    tooltip: leadDays == 0
                        ? 'Fechar até o dia do vencimento'
                        : 'Fechar até faltar $leadDays ${leadDays == 1 ? 'dia' : 'dias'}',
                    visualDensity: VisualDensity.compact,
                    constraints: const BoxConstraints(
                      minWidth: 30,
                      minHeight: 30,
                    ),
                    padding: EdgeInsets.zero,
                    icon: Icon(
                      Icons.close_rounded,
                      size: 18,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                    onPressed: () {
                      ref
                          .read(dismissedGroupDebtAlertsProvider.notifier)
                          .dismissAll(items.map((i) => i.alertKey));
                    },
                  )
                else
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: borderColor.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.lock_clock_outlined,
                          size: 12,
                          color: titleColor,
                        ),
                        const SizedBox(width: 4),
                        Text(
                          _urgencyLabel(minDays),
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: titleColor,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 8),
            for (var i = 0; i < items.length; i++) ...[
              if (i > 0) const SizedBox(height: 8),
              _GroupDebtAlertRow(
                item: items[i],
                today: today,
                leadDays: leadDays,
                dateFormat: dateFormat,
                urgencyText: _urgencyLabel(items[i].daysUntilDue(today)),
                onTapGroup: () => context.push('/groups/${items[i].groupId}'),
                onQuickSettle: () =>
                    _openQuickSettleDialog(context, ref, items[i]),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _GroupDebtAlertRow extends StatelessWidget {
  const _GroupDebtAlertRow({
    required this.item,
    required this.today,
    required this.leadDays,
    required this.dateFormat,
    required this.urgencyText,
    required this.onTapGroup,
    required this.onQuickSettle,
  });

  final MonthlyGroupDebtItem item;
  final DateTime today;
  final int leadDays;
  final DateFormat dateFormat;
  final String urgencyText;
  final VoidCallback onTapGroup;
  final VoidCallback onQuickSettle;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final days = item.daysUntilDue(today);
    final isOverdue = days < 0;
    final isUrgent = days <= leadDays;

    final urgencyBg = isOverdue
        ? (isDark
              ? const Color(0xFFEF4444).withValues(alpha: 0.22)
              : const Color(0xFFFEE2E2))
        : isUrgent
        ? (isDark
              ? const Color(0xFFF59E0B).withValues(alpha: 0.22)
              : const Color(0xFFFEF3C7))
        : theme.colorScheme.surfaceContainerHigh;

    final urgencyFg = isOverdue
        ? (isDark ? const Color(0xFFFCA5A5) : const Color(0xFF991B1B))
        : isUrgent
        ? (isDark ? const Color(0xFFFDE68A) : const Color(0xFF92400E))
        : theme.colorScheme.onSurfaceVariant;

    return Material(
      color: theme.colorScheme.surface,
      borderRadius: BorderRadius.circular(14),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTapGroup,
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: theme.colorScheme.outlineVariant),
          ),
          padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 9),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            item.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w700,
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
                            color: item.isInstallment
                                ? theme.colorScheme.primaryContainer
                                : theme.colorScheme.surfaceContainerHigh,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            item.paymentTypeLabel,
                            maxLines: 1,
                            style: theme.textTheme.labelSmall?.copyWith(
                              fontWeight: FontWeight.w800,
                              color: item.isInstallment
                                  ? theme.colorScheme.onPrimaryContainer
                                  : theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          '${item.groupName} · Pagar p/ ${item.creditorName} · ${dateFormat.format(item.dueDate)}',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 1.5,
                          ),
                          decoration: BoxDecoration(
                            color: urgencyBg,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            urgencyText,
                            style: theme.textTheme.labelSmall?.copyWith(
                              fontSize: 10.5,
                              fontWeight: FontWeight.w700,
                              color: urgencyFg,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 10),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    CurrencyUtils.formatCents(item.amountDueInCents),
                    maxLines: 1,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: theme.colorScheme.error,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  const SizedBox(height: 4),
                  FilledButton.tonal(
                    onPressed: onQuickSettle,
                    style: FilledButton.styleFrom(
                      visualDensity: VisualDensity.compact,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      minimumSize: const Size(0, 28),
                    ),
                    child: const Text(
                      'Quitar',
                      style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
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

class _DialogInfoRow extends StatelessWidget {
  const _DialogInfoRow({
    required this.label,
    required this.value,
    this.highlightColor,
  });

  final String label;
  final String value;
  final Color? highlightColor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 96,
          child: Text(
            label,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        Expanded(
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: theme.textTheme.bodyMedium?.copyWith(
              fontWeight: FontWeight.w700,
              color: highlightColor,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ],
    );
  }
}
