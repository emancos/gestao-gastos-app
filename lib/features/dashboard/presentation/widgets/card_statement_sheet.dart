import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/ui/web_desktop_helpers.dart';
import '../../../../core/utils/currency_utils.dart';
import '../../../../core/utils/dashboard_calculator.dart';
import '../../../expenses/presentation/expense_category_ui.dart';
import '../../../expenses/presentation/expense_detail_screen.dart';
import 'dashboard_settlement_card.dart';

/// Abre o Bottom Sheet com o extrato completo de despesas vinculadas a um
/// cartão específico no mês selecionado no Dashboard.
Future<void> showCardStatementSheet(
  BuildContext context, {
  required CardDebtItem card,
  required int year,
  required int month,
}) {
  return showDashboardDetailPanel<void>(
    context: context,
    desktopWidth: 520,
    builder: (ctx) => _CardStatementSheet(card: card, year: year, month: month),
  );
}

class _CardStatementSheet extends StatelessWidget {
  const _CardStatementSheet({
    required this.card,
    required this.year,
    required this.month,
  });

  final CardDebtItem card;
  final int year;
  final int month;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final dateFormat = DateFormat('dd/MM/yyyy');
    final monthLabel = '${ptBrMonthFull(month)} $year';

    final subtitleParts = <String>[
      if (card.isMyCard) card.cardType.label else 'Titular: ${card.ownerName}',
      if (card.dueDay != null) 'Vence dia ${card.dueDay}',
      if (card.limitInCents != null)
        'Limite ${CurrencyUtils.formatCents(card.limitInCents!)}',
      if (!card.isMyCard && card.groupName != null) 'Grupo ${card.groupName}',
    ];

    final mainAmount = card.isMyCard
        ? card.totalChargedInCents
        : card.myShareInCents;

    final isDesktop = isWebDesktopLayout(context);
    return DraggableScrollableSheet(
      initialChildSize: isDesktop ? 1.0 : 0.72,
      minChildSize: isDesktop ? 1.0 : 0.45,
      maxChildSize: isDesktop ? 1.0 : 0.94,
      expand: false,
      builder: (context, scrollController) {
        return ListView(
          controller: scrollController,
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 28),
          children: [
            // ── Hero Card da Fatura ──
            Container(
              decoration: BoxDecoration(
                gradient: AppTheme.heroGradient(theme.brightness),
                borderRadius: BorderRadius.circular(22),
              ),
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              card.cardName,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.titleMedium?.copyWith(
                                color: Colors.white,
                                fontWeight: FontWeight.w900,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              subtitleParts.join(' • '),
                              style: TextStyle(
                                color: Colors.white.withValues(alpha: 0.85),
                                fontSize: 12,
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
                          color: Colors.white.withValues(alpha: 0.18),
                          borderRadius: BorderRadius.circular(999),
                        ),
                        child: Text(
                          monthLabel,
                          style: const TextStyle(
                            color: Colors.white,
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  Text(
                    card.isMyCard ? 'Total na fatura' : 'Sua parte devida',
                    style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.82),
                      fontSize: 11.5,
                    ),
                  ),
                  const SizedBox(height: 2),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      CurrencyUtils.formatCents(mainAmount),
                      style: theme.textTheme.headlineSmall?.copyWith(
                        color: Colors.white,
                        fontWeight: FontWeight.w900,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ),
                  if (card.isMyCard && card.othersShareInCents > 0) ...[
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 14,
                      runSpacing: 4,
                      children: [
                        Text(
                          'Sua parte: ${CurrencyUtils.formatCents(card.myShareInCents)}',
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.92),
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          'Outros membros: ${CurrencyUtils.formatCents(card.othersShareInCents)}',
                          style: const TextStyle(
                            color: Color(0xFF6EE7B7),
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(height: 14),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'LANÇAMENTOS DO MÊS',
                    style: theme.textTheme.labelSmall?.copyWith(
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.5,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                  Text(
                    '${card.entries.length} ${card.entries.length == 1 ? 'item' : 'itens'}',
                    style: theme.textTheme.labelSmall?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 6),
            if (card.entries.isEmpty)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(
                    'Nenhum lançamento detalhado encontrado para este cartão neste mês.',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              )
            else
              Card(
                clipBehavior: Clip.antiAlias,
                child: Column(
                  children: [
                    for (var i = 0; i < card.entries.length; i++) ...[
                      if (i > 0)
                        Divider(
                          height: 1,
                          color: theme.colorScheme.outlineVariant.withValues(
                            alpha: 0.65,
                          ),
                        ),
                      _CardStatementRow(
                        entry: card.entries[i],
                        isMyCard: card.isMyCard,
                        isStriped: i.isOdd,
                        isDark: isDark,
                        dateFormat: dateFormat,
                        onTap: card.entries[i].expense != null
                            ? () {
                                final exp = card.entries[i].expense!;
                                final grp = card.entries[i].group;
                                Navigator.of(context).pop();
                                context.push(
                                  '/expense-detail',
                                  extra: ExpenseDetailArgs(
                                    expense: exp,
                                    group: grp,
                                  ),
                                );
                              }
                            : null,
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

class _CardStatementRow extends StatelessWidget {
  const _CardStatementRow({
    required this.entry,
    required this.isMyCard,
    required this.isStriped,
    required this.isDark,
    required this.dateFormat,
    this.onTap,
  });

  final CardDebtExpenseEntry entry;
  final bool isMyCard;
  final bool isStriped;
  final bool isDark;
  final DateFormat dateFormat;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final bgColor = isStriped
        ? AppTheme.stripeColor(theme.brightness)
        : theme.colorScheme.surface;

    final (badgeText, badgeBg, badgeFg) = switch (entry.source) {
      CardDebtEntrySource.personal => (
        'Pessoal',
        theme.colorScheme.primaryContainer,
        theme.colorScheme.onPrimaryContainer,
      ),
      CardDebtEntrySource.fixed => (
        'Fixo',
        isDark
            ? const Color(0xFF10B981).withValues(alpha: 0.18)
            : const Color(0xFFD1FAE5),
        isDark ? const Color(0xFF6EE7B7) : const Color(0xFF065F46),
      ),
      CardDebtEntrySource.group => (
        'Grupo: ${entry.group?.name ?? 'Grupo'}',
        isDark
            ? const Color(0xFF8B5CF6).withValues(alpha: 0.22)
            : const Color(0xFFEDE9FE),
        isDark ? const Color(0xFFC4B5FD) : const Color(0xFF6D28D9),
      ),
    };

    final installmentLabel = entry.expense?.installmentLabel;
    final displayAmount = isMyCard
        ? entry.chargedInCents
        : entry.myShareInCents;
    final showShareHint =
        entry.source == CardDebtEntrySource.group &&
        entry.myShareInCents != entry.chargedInCents;

    final iconData = entry.expense != null
        ? entry.expense!.categoryIcon
        : entry.category.icon;

    return Material(
      color: bgColor,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
          child: Row(
            children: [
              Container(
                width: 36,
                height: 36,
                decoration: BoxDecoration(
                  color: isStriped
                      ? theme.colorScheme.surface
                      : theme.colorScheme.surfaceContainerHigh,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  iconData,
                  size: 18,
                  color: theme.colorScheme.primary,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            entry.title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        if (installmentLabel != null) ...[
                          const SizedBox(width: 6),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 1.5,
                            ),
                            decoration: BoxDecoration(
                              color: theme.colorScheme.secondaryContainer,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Text(
                              installmentLabel,
                              style: theme.textTheme.labelSmall?.copyWith(
                                fontSize: 10.5,
                                fontWeight: FontWeight.w800,
                                color: theme.colorScheme.onSecondaryContainer,
                              ),
                            ),
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 3),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 1.5,
                          ),
                          decoration: BoxDecoration(
                            color: badgeBg,
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            badgeText,
                            style: theme.textTheme.labelSmall?.copyWith(
                              fontSize: 10,
                              fontWeight: FontWeight.w800,
                              color: badgeFg,
                            ),
                          ),
                        ),
                        Text(
                          '${dateFormat.format(entry.date)} • ${entry.categoryLabel}',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    CurrencyUtils.formatCents(displayAmount),
                    maxLines: 1,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                      fontFeatures: const [FontFeature.tabularFigures()],
                    ),
                  ),
                  if (showShareHint)
                    Text(
                      isMyCard
                          ? 'Sua parte: ${CurrencyUtils.formatCents(entry.myShareInCents)}'
                          : 'Total: ${CurrencyUtils.formatCents(entry.chargedInCents)}',
                      style: theme.textTheme.labelSmall?.copyWith(
                        fontSize: 10.5,
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
              if (onTap != null) ...[
                const SizedBox(width: 2),
                Icon(
                  Icons.chevron_right_rounded,
                  size: 18,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
