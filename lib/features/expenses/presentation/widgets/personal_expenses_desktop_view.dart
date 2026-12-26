import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/app_theme.dart';
import '../../../../core/ui/web_desktop_helpers.dart';
import '../../../../core/utils/currency_utils.dart';
import '../../domain/expense.dart';
import '../expense_category_ui.dart';
import '../expense_detail_screen.dart';
import '../expense_form_screen.dart';

/// Layout Web/Desktop (SaaS) para a aba Despesas Pessoais:
/// Toolbar de busca/filtros + Tabela striped à esquerda + Painel Master-Detail à direita.
class PersonalExpensesDesktopView extends StatefulWidget {
  const PersonalExpensesDesktopView({
    super.key,
    required this.searchController,
    required this.searchFocusNode,
    required this.searchQuery,
    required this.onSearchChanged,
    required this.onClearSearch,
    required this.activeMonthLabel,
    required this.isMonthSettled,
    required this.canGoPrevMonth,
    required this.canGoNextMonth,
    required this.onPrevMonth,
    required this.onNextMonth,
    required this.isSearching,
    required this.displayedExpenses,
    required this.filterChips,
    required this.monthTotalCents,
    required this.monthRemainingCents,
    required this.dateFormat,
    required this.onTogglePaid,
    required this.onDelete,
    required this.onOpenLocation,
  });

  final TextEditingController searchController;
  final FocusNode searchFocusNode;
  final String searchQuery;
  final ValueChanged<String> onSearchChanged;
  final VoidCallback onClearSearch;
  final String activeMonthLabel;
  final bool isMonthSettled;
  final bool canGoPrevMonth;
  final bool canGoNextMonth;
  final VoidCallback onPrevMonth;
  final VoidCallback onNextMonth;
  final bool isSearching;
  final List<Expense> displayedExpenses;
  final List<Widget> filterChips;
  final int monthTotalCents;
  final int monthRemainingCents;
  final DateFormat dateFormat;
  final ValueChanged<Expense> onTogglePaid;
  final ValueChanged<Expense> onDelete;
  final ValueChanged<Expense> onOpenLocation;

  @override
  State<PersonalExpensesDesktopView> createState() =>
      _PersonalExpensesDesktopViewState();
}

class _PersonalExpensesDesktopViewState
    extends State<PersonalExpensesDesktopView> {
  String? _selectedExpenseId;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final list = widget.displayedExpenses;

    Expense? selected;
    if (list.isNotEmpty) {
      selected = list.firstWhere(
        (e) => e.id == _selectedExpenseId,
        orElse: () => list.first,
      );
    }

    final successBg = isDark
        ? const Color(0xFF10B981).withValues(alpha: 0.18)
        : const Color(0xFFD1FAE5);
    final successFg = isDark
        ? const Color(0xFF6EE7B7)
        : const Color(0xFF065F46);
    final warningBg = isDark
        ? const Color(0xFFF59E0B).withValues(alpha: 0.18)
        : const Color(0xFFFEF3C7);
    final warningFg = isDark
        ? const Color(0xFFFCD34D)
        : const Color(0xFFB45309);

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1360),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 16, 24, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // ── Toolbar horizontal fixa (Busca + Seletor de Mês + Resumo rápido) ──
              Row(
                children: [
                  Expanded(
                    flex: 5,
                    child: TextField(
                      key: const ValueKey('personal_expenses_search_field'),
                      controller: widget.searchController,
                      focusNode: widget.searchFocusNode,
                      textInputAction: TextInputAction.search,
                      onChanged: widget.onSearchChanged,
                      decoration: InputDecoration(
                        hintText:
                            'Buscar em todos os meses (título, cartão, local)...',
                        prefixIcon: const Icon(Icons.search_rounded, size: 20),
                        isDense: true,
                        suffixIcon: widget.searchQuery.isNotEmpty
                            ? IconButton(
                                tooltip: 'Limpar busca',
                                icon: const Icon(Icons.close, size: 18),
                                onPressed: widget.onClearSearch,
                              )
                            : null,
                      ),
                    ),
                  ),
                  if (!widget.isSearching) ...[
                    const SizedBox(width: 14),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 6,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.surface,
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: theme.colorScheme.outlineVariant,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            tooltip: 'Mês anterior',
                            visualDensity: VisualDensity.compact,
                            onPressed: widget.canGoPrevMonth
                                ? widget.onPrevMonth
                                : null,
                            icon: const Icon(Icons.chevron_left_rounded),
                          ),
                          ConstrainedBox(
                            constraints: const BoxConstraints(maxWidth: 170),
                            child: Text(
                              widget.activeMonthLabel,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.titleSmall?.copyWith(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          IconButton(
                            tooltip: 'Próximo mês',
                            visualDensity: VisualDensity.compact,
                            onPressed: widget.canGoNextMonth
                                ? widget.onNextMonth
                                : null,
                            icon: const Icon(Icons.chevron_right_rounded),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 12),
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 9,
                      ),
                      decoration: BoxDecoration(
                        color: widget.isMonthSettled ? successBg : warningBg,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        widget.isMonthSettled
                            ? 'Quitado • ${CurrencyUtils.formatCents(widget.monthTotalCents)}'
                            : 'Falta ${CurrencyUtils.formatCents(widget.monthRemainingCents)}',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: widget.isMonthSettled ? successFg : warningFg,
                          fontSize: 12.5,
                          fontWeight: FontWeight.w800,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 12),

              // ── Chips de filtro ──
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(children: widget.filterChips),
              ),
              const SizedBox(height: 14),

              // ── Master-Detail (Tabela à esquerda + Detalhes à direita) ──
              Expanded(
                child: list.isEmpty
                    ? Card(
                        child: Center(
                          child: Padding(
                            padding: const EdgeInsets.all(32),
                            child: Text(
                              widget.isSearching
                                  ? 'Nenhuma despesa encontrada para "${widget.searchQuery}".'
                                  : 'Nenhuma despesa encontrada neste filtro em ${widget.activeMonthLabel}.',
                              textAlign: TextAlign.center,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ),
                      )
                    : Row(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          // ── Tabela Web Striped ──
                          Expanded(
                            child: Card(
                              margin: EdgeInsets.zero,
                              clipBehavior: Clip.antiAlias,
                              child: Column(
                                children: [
                                  // Cabeçalho da Tabela
                                  Container(
                                    padding: const EdgeInsets.symmetric(
                                      horizontal: 14,
                                      vertical: 11,
                                    ),
                                    decoration: BoxDecoration(
                                      color: theme
                                          .colorScheme
                                          .surfaceContainerHighest
                                          .withValues(alpha: 0.55),
                                      border: Border(
                                        bottom: BorderSide(
                                          color:
                                              theme.colorScheme.outlineVariant,
                                        ),
                                      ),
                                    ),
                                    child: Row(
                                      children: [
                                        const SizedBox(
                                          width: 44,
                                          child: _TableHeaderCell('PAGO'),
                                        ),
                                        const SizedBox(
                                          width: 88,
                                          child: _TableHeaderCell('DATA'),
                                        ),
                                        const Expanded(
                                          flex: 4,
                                          child: _TableHeaderCell('DESCRIÇÃO'),
                                        ),
                                        const SizedBox(width: 8),
                                        const Expanded(
                                          flex: 2,
                                          child: _TableHeaderCell('CATEGORIA'),
                                        ),
                                        const SizedBox(width: 8),
                                        const Expanded(
                                          flex: 2,
                                          child: _TableHeaderCell('PAGAMENTO'),
                                        ),
                                        const SizedBox(width: 8),
                                        const SizedBox(
                                          width: 92,
                                          child: _TableHeaderCell('STATUS'),
                                        ),
                                        const SizedBox(width: 8),
                                        const SizedBox(
                                          width: 108,
                                          child: _TableHeaderCell(
                                            'VALOR',
                                            alignRight: true,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),

                                  // Linhas roláveis da Tabela
                                  Expanded(
                                    child: ListView.separated(
                                      keyboardDismissBehavior:
                                          ScrollViewKeyboardDismissBehavior
                                              .onDrag,
                                      itemCount: list.length,
                                      separatorBuilder: (_, _) => Divider(
                                        height: 1,
                                        color: AppTheme.stripeDividerColor(
                                          theme.brightness,
                                        ),
                                      ),
                                      itemBuilder: (context, index) {
                                        final exp = list[index];
                                        final isSelected =
                                            selected?.id == exp.id;
                                        final statusBorderColor =
                                            AppTheme.expenseStatusBorderColor(
                                              isPaid: exp.isPaid,
                                              isInstallment: exp.isInstallment,
                                              brightness: theme.brightness,
                                            );
                                        final rowBg = isSelected
                                            ? theme.colorScheme.primary
                                                  .withValues(alpha: 0.16)
                                            : (index.isOdd
                                                  ? AppTheme.stripeColor(
                                                      theme.brightness,
                                                    )
                                                  : theme.colorScheme.surface);

                                        return Material(
                                          color: rowBg,
                                          child: InkWell(
                                            onTap: () => setState(
                                              () => _selectedExpenseId = exp.id,
                                            ),
                                            child: Container(
                                              decoration: BoxDecoration(
                                                border: Border(
                                                  left: BorderSide(
                                                    color: statusBorderColor,
                                                    width: 4,
                                                  ),
                                                ),
                                              ),
                                              padding:
                                                  const EdgeInsets.fromLTRB(
                                                    10,
                                                    10,
                                                    14,
                                                    10,
                                                  ),
                                              child: Row(
                                                children: [
                                                  SizedBox(
                                                    width: 44,
                                                    child: Checkbox(
                                                      value: exp.isPaid,
                                                      visualDensity:
                                                          VisualDensity.compact,
                                                      onChanged: (_) => widget
                                                          .onTogglePaid(exp),
                                                    ),
                                                  ),
                                                  SizedBox(
                                                    width: 88,
                                                    child: Text(
                                                      widget.dateFormat.format(
                                                        exp.date,
                                                      ),
                                                      maxLines: 1,
                                                      overflow:
                                                          TextOverflow.ellipsis,
                                                      style: theme
                                                          .textTheme
                                                          .bodySmall
                                                          ?.copyWith(
                                                            color: theme
                                                                .colorScheme
                                                                .onSurfaceVariant,
                                                            fontWeight:
                                                                FontWeight.w600,
                                                          ),
                                                    ),
                                                  ),
                                                  Expanded(
                                                    flex: 4,
                                                    child: Row(
                                                      children: [
                                                        Container(
                                                          width: 32,
                                                          height: 32,
                                                          decoration:
                                                              BoxDecoration(
                                                                color: statusBorderColor
                                                                    .withValues(
                                                                      alpha:
                                                                          isDark
                                                                          ? 0.22
                                                                          : 0.15,
                                                                    ),
                                                                borderRadius:
                                                                    BorderRadius.circular(
                                                                      9,
                                                                    ),
                                                              ),
                                                          child: Icon(
                                                            exp.categoryIcon,
                                                            size: 16,
                                                            color:
                                                                statusBorderColor,
                                                          ),
                                                        ),
                                                        const SizedBox(
                                                          width: 10,
                                                        ),
                                                        Expanded(
                                                          child: Column(
                                                            crossAxisAlignment:
                                                                CrossAxisAlignment
                                                                    .start,
                                                            mainAxisSize:
                                                                MainAxisSize
                                                                    .min,
                                                            children: [
                                                              Text(
                                                                exp.title,
                                                                maxLines: 1,
                                                                overflow:
                                                                    TextOverflow
                                                                        .ellipsis,
                                                                style: theme
                                                                    .textTheme
                                                                    .bodyMedium
                                                                    ?.copyWith(
                                                                      fontWeight:
                                                                          FontWeight
                                                                              .w700,
                                                                    ),
                                                              ),
                                                              if (exp
                                                                  .isInstallment)
                                                                Text(
                                                                  'Parcela ${exp.installmentLabel}',
                                                                  maxLines: 1,
                                                                  overflow:
                                                                      TextOverflow
                                                                          .ellipsis,
                                                                  style: theme
                                                                      .textTheme
                                                                      .labelSmall
                                                                      ?.copyWith(
                                                                        color: theme
                                                                            .colorScheme
                                                                            .primary,
                                                                        fontWeight:
                                                                            FontWeight.w700,
                                                                      ),
                                                                ),
                                                            ],
                                                          ),
                                                        ),
                                                      ],
                                                    ),
                                                  ),
                                                  const SizedBox(width: 8),
                                                  Expanded(
                                                    flex: 2,
                                                    child: Text(
                                                      exp.categoryLabel,
                                                      maxLines: 1,
                                                      overflow:
                                                          TextOverflow.ellipsis,
                                                      style: theme
                                                          .textTheme
                                                          .bodySmall
                                                          ?.copyWith(
                                                            fontWeight:
                                                                FontWeight.w600,
                                                          ),
                                                    ),
                                                  ),
                                                  const SizedBox(width: 8),
                                                  Expanded(
                                                    flex: 2,
                                                    child: Text(
                                                      exp.paymentMethodName ??
                                                          '—',
                                                      maxLines: 1,
                                                      overflow:
                                                          TextOverflow.ellipsis,
                                                      style: theme
                                                          .textTheme
                                                          .bodySmall
                                                          ?.copyWith(
                                                            color: theme
                                                                .colorScheme
                                                                .onSurfaceVariant,
                                                          ),
                                                    ),
                                                  ),
                                                  const SizedBox(width: 8),
                                                  SizedBox(
                                                    width: 92,
                                                    child: Align(
                                                      alignment:
                                                          Alignment.centerLeft,
                                                      child: Container(
                                                        padding:
                                                            const EdgeInsets.symmetric(
                                                              horizontal: 8,
                                                              vertical: 3,
                                                            ),
                                                        decoration: BoxDecoration(
                                                          color: exp.isPaid
                                                              ? successBg
                                                              : warningBg,
                                                          borderRadius:
                                                              BorderRadius.circular(
                                                                999,
                                                              ),
                                                        ),
                                                        child: Text(
                                                          exp.isPaid
                                                              ? 'Paga'
                                                              : 'Em aberto',
                                                          maxLines: 1,
                                                          overflow: TextOverflow
                                                              .ellipsis,
                                                          style: TextStyle(
                                                            color: exp.isPaid
                                                                ? successFg
                                                                : warningFg,
                                                            fontSize: 11,
                                                            fontWeight:
                                                                FontWeight.w700,
                                                          ),
                                                        ),
                                                      ),
                                                    ),
                                                  ),
                                                  const SizedBox(width: 8),
                                                  SizedBox(
                                                    width: 108,
                                                    child: Align(
                                                      alignment:
                                                          Alignment.centerRight,
                                                      child: Container(
                                                        padding:
                                                            const EdgeInsets.symmetric(
                                                              horizontal: 8,
                                                              vertical: 4,
                                                            ),
                                                        decoration: BoxDecoration(
                                                          color:
                                                              AppTheme.amountPillColor(
                                                                theme
                                                                    .brightness,
                                                              ),
                                                          borderRadius:
                                                              BorderRadius.circular(
                                                                8,
                                                              ),
                                                        ),
                                                        child: FittedBox(
                                                          fit: BoxFit.scaleDown,
                                                          alignment: Alignment
                                                              .centerRight,
                                                          child: Text(
                                                            CurrencyUtils.formatCents(
                                                              exp.totalAmountInCents,
                                                            ),
                                                            maxLines: 1,
                                                            style: theme
                                                                .textTheme
                                                                .bodyMedium
                                                                ?.copyWith(
                                                                  fontWeight:
                                                                      FontWeight
                                                                          .w800,
                                                                  fontFeatures: const [
                                                                    FontFeature.tabularFigures(),
                                                                  ],
                                                                ),
                                                          ),
                                                        ),
                                                      ),
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ),
                                        );
                                      },
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          const SizedBox(width: 16),

                          // ── Painel Lateral Direito (Master-Detail) ──
                          if (selected != null)
                            SizedBox(
                              width: 350,
                              child: _DesktopExpenseDetailPanel(
                                expense: selected,
                                dateFormat: widget.dateFormat,
                                successBg: successBg,
                                successFg: successFg,
                                warningBg: warningBg,
                                warningFg: warningFg,
                                onTogglePaid: () =>
                                    widget.onTogglePaid(selected!),
                                onEdit: () => openExpenseFormAdaptive(
                                  context,
                                  args: ExpenseFormArgs(existing: selected),
                                ),
                                onFullDetail: () => context.push(
                                  '/expense-detail',
                                  extra: ExpenseDetailArgs(expense: selected!),
                                ),
                                onDelete: () => widget.onDelete(selected!),
                                onOpenLocation: selected.hasLocation
                                    ? () => widget.onOpenLocation(selected!)
                                    : null,
                              ),
                            ),
                        ],
                      ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TableHeaderCell extends StatelessWidget {
  const _TableHeaderCell(this.text, {this.alignRight = false});

  final String text;
  final bool alignRight;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Text(
      text,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      textAlign: alignRight ? TextAlign.right : TextAlign.left,
      style: theme.textTheme.labelSmall?.copyWith(
        color: theme.colorScheme.onSurfaceVariant,
        fontWeight: FontWeight.w800,
        letterSpacing: 0.4,
      ),
    );
  }
}

class _DesktopExpenseDetailPanel extends StatelessWidget {
  const _DesktopExpenseDetailPanel({
    required this.expense,
    required this.dateFormat,
    required this.successBg,
    required this.successFg,
    required this.warningBg,
    required this.warningFg,
    required this.onTogglePaid,
    required this.onEdit,
    required this.onFullDetail,
    required this.onDelete,
    this.onOpenLocation,
  });

  final Expense expense;
  final DateFormat dateFormat;
  final Color successBg;
  final Color successFg;
  final Color warningBg;
  final Color warningFg;
  final VoidCallback onTogglePaid;
  final VoidCallback onEdit;
  final VoidCallback onFullDetail;
  final VoidCallback onDelete;
  final VoidCallback? onOpenLocation;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final categoryColor = theme.colorScheme.primary;
    final categoryIcon = expense.categoryIcon;

    return Card(
      margin: EdgeInsets.zero,
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(18),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 4,
                  ),
                  decoration: BoxDecoration(
                    color: expense.isPaid ? successBg : warningBg,
                    borderRadius: BorderRadius.circular(999),
                  ),
                  child: Text(
                    expense.isPaid ? '✓ Conta paga' : '● Em aberto',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: expense.isPaid ? successFg : warningFg,
                      fontSize: 11.5,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                const Spacer(),
                if (expense.isInstallment)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: theme.colorScheme.primaryContainer,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      expense.installmentLabel ?? '',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: theme.colorScheme.onPrimaryContainer,
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            Text(
              expense.title,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.w800,
              ),
            ),
            const SizedBox(height: 4),
            SizedBox(
              height: 32,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  CurrencyUtils.formatCents(expense.totalAmountInCents),
                  maxLines: 1,
                  style: theme.textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                    color: theme.colorScheme.primary,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 14),
            const Divider(height: 1),
            _DetailKvRow(
              label: 'Categoria',
              value: expense.categoryLabel,
              leadingIcon: Icon(categoryIcon, size: 15, color: categoryColor),
            ),
            _DetailKvRow(
              label: 'Pagamento',
              value: expense.paymentMethodName ?? 'Não informado',
            ),
            _DetailKvRow(
              label: 'Vencimento',
              value: dateFormat.format(expense.date),
            ),
            if (expense.purchaseDate != null)
              _DetailKvRow(
                label: 'Data da compra',
                value: dateFormat.format(expense.purchaseDate!),
              ),
            if (expense.hasLocation)
              _DetailKvRow(
                label: 'Local',
                value: expense.location!.displayLabel,
              ),
            if ((expense.notes ?? '').trim().isNotEmpty)
              _DetailKvRow(
                label: 'Observações',
                value: expense.notes!.trim(),
              ),
            const SizedBox(height: 14),
            if (onOpenLocation != null) ...[
              OutlinedButton.icon(
                onPressed: onOpenLocation,
                icon: const Icon(Icons.location_on_outlined, size: 17),
                label: const Text(
                  'Abrir localização no mapa',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(height: 8),
            ],
            if (expense.hasReceipt) ...[
              OutlinedButton.icon(
                onPressed: onFullDetail,
                icon: const Icon(Icons.receipt_long_outlined, size: 17),
                label: const Text(
                  'Ver comprovante / detalhes',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(height: 8),
            ],
            Row(
              children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: onEdit,
                    icon: const Icon(Icons.edit_outlined, size: 17),
                    label: const Text(
                      'Editar',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton(
                  onPressed: onTogglePaid,
                  child: Text(
                    expense.isPaid ? 'Reabrir' : 'Quitar',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
                const SizedBox(width: 6),
                IconButton(
                  tooltip: 'Excluir despesa',
                  color: theme.colorScheme.error,
                  onPressed: onDelete,
                  icon: const Icon(Icons.delete_outline_rounded),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _DetailKvRow extends StatelessWidget {
  const _DetailKvRow({
    required this.label,
    required this.value,
    this.leadingIcon,
  });

  final String label;
  final String value;
  final Widget? leadingIcon;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 10),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(
            color: theme.colorScheme.outlineVariant.withValues(alpha: 0.6),
          ),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: theme.textTheme.bodySmall?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                if (leadingIcon != null) ...[
                  leadingIcon!,
                  const SizedBox(width: 5),
                ],
                Flexible(
                  child: Text(
                    value,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.right,
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
