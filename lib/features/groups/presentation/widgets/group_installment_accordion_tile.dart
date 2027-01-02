import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/currency_utils.dart';
import '../../../expenses/domain/expense.dart';
import '../../../expenses/presentation/expense_category_ui.dart';
import '../../domain/group.dart';
import '../../domain/group_expense_grouping.dart';

/// Card acordeon para compras parceladas em grupo:
/// - Exibe o resumo da compra (título, total, valor da parcela, progresso).
/// - Possui ícone de detalhes (olho) no cabeçalho para abrir os detalhes da compra.
/// - Ao tocar no cabeçalho do card, expande/recolhe a lista completa de parcelas.
class GroupInstallmentAccordionTile extends StatefulWidget {
  const GroupInstallmentAccordionTile({
    super.key,
    required this.item,
    required this.group,
    required this.isStriped,
    required this.onOpenPurchaseDetails,
    required this.onOpenInstallmentDetails,
    required this.onEditInstallment,
    required this.onDeleteInstallment,
    this.initiallyExpanded = false,
  });

  final InstallmentGroupExpenseItem item;
  final Group group;
  final bool isStriped;
  final VoidCallback onOpenPurchaseDetails;
  final ValueChanged<Expense> onOpenInstallmentDetails;
  final ValueChanged<Expense> onEditInstallment;
  final ValueChanged<Expense> onDeleteInstallment;
  final bool initiallyExpanded;

  @override
  State<GroupInstallmentAccordionTile> createState() =>
      _GroupInstallmentAccordionTileState();
}

class _GroupInstallmentAccordionTileState
    extends State<GroupInstallmentAccordionTile> {
  late bool _expanded;
  static final _dateFormat = DateFormat('dd/MM/yyyy');

  @override
  void initState() {
    super.initState();
    _expanded = widget.initiallyExpanded;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final financialColors = theme.extension<FinancialColors>();
    final isDark = theme.brightness == Brightness.dark;
    final item = widget.item;
    final rep = item.representativeExpense;

    final statusBorderColor = AppTheme.expenseStatusBorderColor(
      isPaid: item.isAllPaid,
      isInstallment: true,
      brightness: theme.brightness,
    );
    final headerBgColor = widget.isStriped
        ? AppTheme.stripeColor(theme.brightness)
        : theme.colorScheme.surface;

    final payerName = widget.group.memberName(item.paidByUserId);
    final badgeText = item.isAllPaid
        ? '${item.totalInstallmentsCount}x · Quitada'
        : '${item.totalInstallmentsCount}x · ${item.paidInstallmentsCount}/${item.installments.length} pagas';

    final subtitleParts = <String>[
      'Pago por $payerName',
      if (item.paymentMethodName != null && item.paymentMethodName!.isNotEmpty)
        item.paymentMethodName!,
      rep.splitType.label,
    ];

    // Resumo do rateio por membro na parcela representativa
    final splitSummaryParts = <String>[];
    for (final entry in rep.splits.entries) {
      if (entry.value <= 0) continue;
      splitSummaryParts.add(
        '${widget.group.memberName(entry.key)}: ${CurrencyUtils.formatCents(entry.value)}',
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Material(
          color: headerBgColor,
          child: InkWell(
            onTap: () => setState(() => _expanded = !_expanded),
            child: Container(
              decoration: BoxDecoration(
                border: Border(
                  left: BorderSide(color: statusBorderColor, width: 4),
                ),
              ),
              padding: const EdgeInsets.fromLTRB(10, 12, 6, 12),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Container(
                    width: 38,
                    height: 38,
                    decoration: BoxDecoration(
                      color: statusBorderColor.withValues(
                        alpha: isDark ? 0.22 : 0.15,
                      ),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Icon(
                      rep.categoryIcon,
                      size: 20,
                      color: statusBorderColor,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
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
                                horizontal: 7,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: item.isAllPaid
                                    ? (financialColors?.positive ??
                                              Colors.green)
                                          .withValues(alpha: 0.16)
                                    : theme.colorScheme.secondaryContainer,
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                badgeText,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.labelSmall?.copyWith(
                                  fontWeight: FontWeight.w700,
                                  color: item.isAllPaid
                                      ? (financialColors?.positive ??
                                            Colors.green)
                                      : theme.colorScheme.onSecondaryContainer,
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 3),
                        Text(
                          subtitleParts.join(' • '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: AppTheme.amountPillColor(
                                  theme.brightness,
                                ),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Text(
                                CurrencyUtils.formatCents(
                                  item.totalPurchaseCents,
                                ),
                                maxLines: 1,
                                style: theme.textTheme.bodySmall?.copyWith(
                                  fontWeight: FontWeight.w800,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                '${item.totalInstallmentsCount}x de ${CurrencyUtils.formatCents(item.perInstallmentCents)}',
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: theme.colorScheme.onSurfaceVariant,
                                  fontWeight: FontWeight.w600,
                                  fontFeatures: const [
                                    FontFeature.tabularFigures(),
                                  ],
                                ),
                              ),
                            ),
                          ],
                        ),
                        if (item.hasAnyDeletionRequest) ...[
                          const SizedBox(height: 4),
                          Text(
                            'Exclusão pendente em parcela(s) · Expanda para responder',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: theme.colorScheme.error,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(width: 4),
                  IconButton(
                    tooltip: 'Detalhes da compra',
                    visualDensity: VisualDensity.compact,
                    constraints: const BoxConstraints(
                      minWidth: 34,
                      minHeight: 34,
                    ),
                    padding: EdgeInsets.zero,
                    icon: Icon(
                      Icons.visibility_outlined,
                      size: 19,
                      color: theme.colorScheme.primary,
                    ),
                    onPressed: widget.onOpenPurchaseDetails,
                  ),
                  AnimatedRotation(
                    turns: _expanded ? 0.5 : 0.0,
                    duration: const Duration(milliseconds: 180),
                    child: Icon(
                      Icons.expand_more_rounded,
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
        AnimatedCrossFade(
          firstChild: const SizedBox.shrink(),
          secondChild: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Divider(
                height: 1,
                color: AppTheme.stripeDividerColor(theme.brightness),
              ),
              if (splitSummaryParts.isNotEmpty)
                Container(
                  color: theme.colorScheme.primary.withValues(
                    alpha: isDark ? 0.14 : 0.08,
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 8,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Por parcela: ${splitSummaryParts.join(' • ')}',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: theme.colorScheme.onSurface,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              for (var idx = 0; idx < item.installments.length; idx++) ...[
                if (idx > 0)
                  Divider(
                    height: 1,
                    color: AppTheme.stripeDividerColor(theme.brightness),
                  ),
                _InstallmentChildRow(
                  expense: item.installments[idx],
                  isStriped: idx.isOdd,
                  dateLabel: _dateFormat.format(item.installments[idx].date),
                  positiveColor: financialColors?.positive ?? Colors.green,
                  onTap: () =>
                      widget.onOpenInstallmentDetails(item.installments[idx]),
                  onEdit: () =>
                      widget.onEditInstallment(item.installments[idx]),
                  onDelete: () =>
                      widget.onDeleteInstallment(item.installments[idx]),
                ),
              ],
            ],
          ),
          crossFadeState: _expanded
              ? CrossFadeState.showSecond
              : CrossFadeState.showFirst,
          duration: const Duration(milliseconds: 180),
        ),
      ],
    );
  }
}

class _InstallmentChildRow extends StatelessWidget {
  const _InstallmentChildRow({
    required this.expense,
    required this.isStriped,
    required this.dateLabel,
    required this.positiveColor,
    required this.onTap,
    required this.onEdit,
    required this.onDelete,
  });

  final Expense expense;
  final bool isStriped;
  final String dateLabel;
  final Color positiveColor;
  final VoidCallback onTap;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final rowBg = isStriped
        ? AppTheme.stripeColor(theme.brightness)
        : theme.colorScheme.surface;
    final borderColor = AppTheme.expenseStatusBorderColor(
      isPaid: expense.isPaid,
      isInstallment: true,
      brightness: theme.brightness,
    );

    return Material(
      color: rowBg,
      child: InkWell(
        onTap: onTap,
        child: Container(
          decoration: BoxDecoration(
            border: Border(left: BorderSide(color: borderColor, width: 4)),
          ),
          padding: const EdgeInsets.fromLTRB(16, 10, 6, 10),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerHighest,
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  expense.installmentLabel ?? '-',
                  style: theme.textTheme.labelSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      dateLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.bodySmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      expense.hasDeletionRequest
                          ? 'Exclusão pendente'
                          : (expense.isPaid ? 'Paga' : 'Em aberto'),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: expense.hasDeletionRequest
                            ? theme.colorScheme.error
                            : (expense.isPaid
                                  ? positiveColor
                                  : theme.colorScheme.onSurfaceVariant),
                        fontWeight: expense.isPaid || expense.hasDeletionRequest
                            ? FontWeight.w700
                            : FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 6),
              Text(
                CurrencyUtils.formatCents(expense.totalAmountInCents),
                style: theme.textTheme.bodySmall?.copyWith(
                  fontWeight: FontWeight.w800,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
              const SizedBox(width: 4),
              IconButton(
                tooltip: 'Visualizar parcela',
                visualDensity: VisualDensity.compact,
                constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
                padding: EdgeInsets.zero,
                icon: Icon(
                  Icons.visibility_outlined,
                  size: 17,
                  color: theme.colorScheme.primary,
                ),
                onPressed: onTap,
              ),
              IconButton(
                tooltip: 'Editar parcela',
                visualDensity: VisualDensity.compact,
                constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
                padding: EdgeInsets.zero,
                icon: Icon(
                  Icons.edit_outlined,
                  size: 17,
                  color: theme.colorScheme.onSurfaceVariant,
                ),
                onPressed: onEdit,
              ),
              IconButton(
                tooltip: expense.hasDeletionRequest
                    ? 'Responder pedido de exclusão'
                    : 'Excluir parcela',
                visualDensity: VisualDensity.compact,
                constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
                padding: EdgeInsets.zero,
                icon: Icon(
                  expense.hasDeletionRequest
                      ? Icons.how_to_vote_outlined
                      : Icons.delete_outline,
                  size: 17,
                  color: theme.colorScheme.error,
                ),
                onPressed: onDelete,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
