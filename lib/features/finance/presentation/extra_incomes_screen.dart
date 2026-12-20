import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/utils/currency_utils.dart';
import '../../../core/utils/financial_period.dart';
import '../../auth/presentation/auth_providers.dart';
import '../../settings/presentation/settings_providers.dart';
import '../domain/extra_income.dart';
import 'finance_providers.dart';

const List<String> _monthNames = [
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

const List<String> _quickSuggestions = [
  'Freelance',
  'Bônus',
  '13º salário',
  'Venda',
  'Reembolso',
  'Presente',
];

/// Abre o formulário de criação/edição de uma entrada extra.
/// Reutilizável por outras telas (ex: atalho no Dashboard).
///
/// Para uma nova entrada, informe o mês inicial em [year]/[month]
/// (o usuário ainda poderá trocá-lo dentro do formulário).
Future<void> showExtraIncomeFormSheet(
  BuildContext context, {
  required int year,
  required int month,
  ExtraIncome? existing,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) =>
        _ExtraIncomeFormSheet(year: year, month: month, existing: existing),
  );
}

/// Tela de entradas extras (saldo adicional) organizadas por mês.
class ExtraIncomesScreen extends ConsumerStatefulWidget {
  const ExtraIncomesScreen({super.key, this.initialMonth});

  /// Mês exibido ao abrir a tela. Se nulo, usa o mês atual.
  final DateTime? initialMonth;

  @override
  ConsumerState<ExtraIncomesScreen> createState() => _ExtraIncomesScreenState();
}

class _ExtraIncomesScreenState extends ConsumerState<ExtraIncomesScreen> {
  late DateTime _month;

  @override
  void initState() {
    super.initState();
    final base = widget.initialMonth ?? _currentFinancialMonth();
    _month = DateTime(base.year, base.month);
  }

  /// Mês financeiro atual (respeita o dia de início configurado).
  DateTime _currentFinancialMonth() {
    final startDay = ref.read(appSettingsProvider).financialMonthStartDay;
    return FinancialPeriod.currentMonth(DateTime.now(), startDay);
  }

  bool get _isCurrentMonth {
    final current = _currentFinancialMonth();
    return _month.year == current.year && _month.month == current.month;
  }

  void _shiftMonth(int delta) {
    // DateTime normaliza meses fora de 1..12 (ex: mês 13 -> janeiro do ano seguinte).
    setState(() => _month = DateTime(_month.year, _month.month + delta));
  }

  void _goToCurrentMonth() {
    setState(() => _month = _currentFinancialMonth());
  }

  Future<void> _confirmDelete(ExtraIncome income) async {
    final user = ref.read(authStateProvider).value;
    if (user == null) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Remover entrada'),
        content: Text('Deseja remover "${income.title}" deste mês?'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Remover'),
          ),
        ],
      ),
    );

    if (confirmed == true) {
      ref
          .read(financeRepositoryProvider)
          .deleteExtraIncome(userId: user.uid, extraIncomeId: income.id);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final positive =
        theme.extension<FinancialColors>()?.positive ?? Colors.green;
    final incomesAsync = ref.watch(extraIncomesProvider);

    return Scaffold(
      appBar: AppBar(title: const Text('Saldo Extra')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => showExtraIncomeFormSheet(
          context,
          year: _month.year,
          month: _month.month,
        ),
        icon: const Icon(Icons.add),
        label: const Text('Nova entrada'),
      ),
      body: incomesAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text('Erro ao carregar entradas extras: $error'),
          ),
        ),
        data: (all) {
          final items = all
              .where((i) => i.appliesToMonth(_month.year, _month.month))
              .toList();
          final total = items.fold<int>(0, (sum, i) => sum + i.amountInCents);

          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
            children: [
              _MonthNavigator(
                month: _month,
                showTodayButton: !_isCurrentMonth,
                onPrevious: () => _shiftMonth(-1),
                onNext: () => _shiftMonth(1),
                onToday: _goToCurrentMonth,
              ),
              const SizedBox(height: 12),
              Card(
                color: theme.colorScheme.primaryContainer,
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Row(
                    children: [
                      Icon(
                        Icons.savings_rounded,
                        color: theme.colorScheme.onPrimaryContainer,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Total extra em ${_monthNames[_month.month - 1]}',
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: theme.colorScheme.onPrimaryContainer,
                              ),
                            ),
                            Text(
                              CurrencyUtils.formatCents(total),
                              style: theme.textTheme.headlineSmall?.copyWith(
                                fontWeight: FontWeight.bold,
                                color: theme.colorScheme.onPrimaryContainer,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 12),
              if (items.isEmpty)
                _EmptyState(
                  monthLabel: '${_monthNames[_month.month - 1]}/${_month.year}',
                  onAdd: () => showExtraIncomeFormSheet(
                    context,
                    year: _month.year,
                    month: _month.month,
                  ),
                )
              else
                ...items.map(
                  (income) => Card(
                    child: ListTile(
                      onTap: () => showExtraIncomeFormSheet(
                        context,
                        year: income.year,
                        month: income.month,
                        existing: income,
                      ),
                      leading: CircleAvatar(
                        backgroundColor: positive.withValues(alpha: 0.15),
                        child: Icon(Icons.add_rounded, color: positive),
                      ),
                      title: Text(
                        income.title,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      subtitle:
                          (income.notes != null && income.notes!.isNotEmpty)
                          ? Text(
                              income.notes!,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                            )
                          : null,
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            '+ ${CurrencyUtils.formatCents(income.amountInCents)}',
                            style: theme.textTheme.titleSmall?.copyWith(
                              color: positive,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          IconButton(
                            tooltip: 'Remover',
                            icon: const Icon(Icons.delete_outline_rounded),
                            onPressed: () => _confirmDelete(income),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _MonthNavigator extends StatelessWidget {
  const _MonthNavigator({
    required this.month,
    required this.showTodayButton,
    required this.onPrevious,
    required this.onNext,
    required this.onToday,
  });

  final DateTime month;
  final bool showTodayButton;
  final VoidCallback onPrevious;
  final VoidCallback onNext;
  final VoidCallback onToday;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
        child: Row(
          children: [
            IconButton(
              tooltip: 'Mês anterior',
              onPressed: onPrevious,
              icon: const Icon(Icons.chevron_left_rounded),
            ),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    _monthNames[month.month - 1],
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  Text(
                    '${month.year}',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
            if (showTodayButton)
              TextButton.icon(
                onPressed: onToday,
                icon: const Icon(Icons.today_rounded, size: 18),
                label: const Text('Hoje'),
              ),
            IconButton(
              tooltip: 'Próximo mês',
              onPressed: onNext,
              icon: const Icon(Icons.chevron_right_rounded),
            ),
          ],
        ),
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState({required this.monthLabel, required this.onAdd});

  final String monthLabel;
  final VoidCallback onAdd;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 40, horizontal: 16),
      child: Column(
        children: [
          Icon(
            Icons.savings_outlined,
            size: 56,
            color: theme.colorScheme.onSurfaceVariant,
          ),
          const SizedBox(height: 12),
          Text(
            'Nenhuma entrada extra em $monthLabel',
            textAlign: TextAlign.center,
            style: theme.textTheme.titleMedium,
          ),
          const SizedBox(height: 4),
          Text(
            'Lance dinheiro extra que entrou neste mês, como freelance, '
            'bônus ou vendas. Ele soma ao seu salário no cálculo do mês.',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 16),
          FilledButton.tonalIcon(
            onPressed: onAdd,
            icon: const Icon(Icons.add_rounded),
            label: const Text('Adicionar entrada'),
          ),
        ],
      ),
    );
  }
}

class _ExtraIncomeFormSheet extends ConsumerStatefulWidget {
  const _ExtraIncomeFormSheet({
    required this.year,
    required this.month,
    this.existing,
  });

  final int year;
  final int month;
  final ExtraIncome? existing;

  @override
  ConsumerState<_ExtraIncomeFormSheet> createState() =>
      _ExtraIncomeFormSheetState();
}

class _ExtraIncomeFormSheetState extends ConsumerState<_ExtraIncomeFormSheet> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _titleController;
  late final TextEditingController _amountController;
  late final TextEditingController _notesController;
  late int _year;
  late int _month;

  bool get _isEditing => widget.existing != null;

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    _titleController = TextEditingController(text: existing?.title ?? '');
    _amountController = TextEditingController(
      text: existing != null
          ? CurrencyUtils.formatCentsForInput(existing.amountInCents)
          : '',
    );
    _notesController = TextEditingController(text: existing?.notes ?? '');
    _year = widget.year;
    _month = widget.month.clamp(1, 12);
  }

  @override
  void dispose() {
    _titleController.dispose();
    _amountController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  void _setMonth(DateTime target) {
    setState(() {
      _year = target.year;
      _month = target.month;
    });
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) return;

    final user = ref.read(authStateProvider).value;
    if (user == null) return;

    final cents = CurrencyUtils.parseToCents(_amountController.text);
    if (cents == null || cents <= 0) return;

    final income = ExtraIncome(
      id: widget.existing?.id ?? '',
      title: _titleController.text.trim(),
      amountInCents: cents,
      year: _year,
      month: _month,
      notes: _notesController.text,
      createdAt: widget.existing?.createdAt,
    );

    ref
        .read(financeRepositoryProvider)
        .saveExtraIncome(userId: user.uid, income: income, isNew: !_isEditing);

    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final startDay = ref.watch(appSettingsProvider).financialMonthStartDay;
    final now = FinancialPeriod.currentMonth(DateTime.now(), startDay);

    final firstYear = _year < now.year - 2 ? _year : now.year - 2;
    final lastYear = _year > now.year + 5 ? _year : now.year + 5;
    final years = [for (var y = firstYear; y <= lastYear; y++) y];

    final currentMonthSelected = _year == now.year && _month == now.month;
    final next = DateTime(now.year, now.month + 1);
    final nextMonthSelected = _year == next.year && _month == next.month;

    return Padding(
      padding: EdgeInsets.fromLTRB(24, 24, 24, 24 + bottomInset),
      child: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                _isEditing ? 'Editar entrada extra' : 'Nova entrada extra',
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.bold,
                ),
              ),
              if (!_isEditing) ...[
                const SizedBox(height: 12),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: _quickSuggestions.map((label) {
                    return ActionChip(
                      visualDensity: VisualDensity.compact,
                      label: Text(label),
                      onPressed: () =>
                          setState(() => _titleController.text = label),
                    );
                  }).toList(),
                ),
              ],
              const SizedBox(height: 16),
              TextFormField(
                controller: _titleController,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  labelText: 'Descrição (ex: Freelance, Bônus)',
                  prefixIcon: Icon(Icons.savings_outlined),
                ),
                validator: (value) {
                  if (value == null || value.trim().length < 2) {
                    return 'Informe uma descrição válida.';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _amountController,
                autofocus: !_isEditing,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(
                  labelText: 'Valor',
                  hintText: '0,00',
                  prefixText: 'R\$ ',
                ),
                validator: (value) {
                  final parsed = CurrencyUtils.parseToCents(value ?? '');
                  if (parsed == null || parsed <= 0) {
                    return 'Informe um valor maior que zero.';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 16),
              Text('Mês de entrada', style: theme.textTheme.labelLarge),
              const SizedBox(height: 8),
              Wrap(
                spacing: 6,
                runSpacing: 6,
                children: [
                  ChoiceChip(
                    label: const Text('Este mês'),
                    selected: currentMonthSelected,
                    onSelected: (_) => _setMonth(DateTime(now.year, now.month)),
                  ),
                  ChoiceChip(
                    label: const Text('Próximo mês'),
                    selected: nextMonthSelected,
                    onSelected: (_) => _setMonth(next),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    flex: 3,
                    child: DropdownButtonFormField<int>(
                      key: ValueKey('month_$_month'),
                      initialValue: _month,
                      decoration: const InputDecoration(labelText: 'Mês'),
                      items: [
                        for (var m = 1; m <= 12; m++)
                          DropdownMenuItem(
                            value: m,
                            child: Text(_monthNames[m - 1]),
                          ),
                      ],
                      onChanged: (value) {
                        if (value != null) setState(() => _month = value);
                      },
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    flex: 2,
                    child: DropdownButtonFormField<int>(
                      key: ValueKey('year_$_year'),
                      initialValue: _year,
                      decoration: const InputDecoration(labelText: 'Ano'),
                      items: [
                        for (final y in years)
                          DropdownMenuItem(value: y, child: Text('$y')),
                      ],
                      onChanged: (value) {
                        if (value != null) setState(() => _year = value);
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _notesController,
                textCapitalization: TextCapitalization.sentences,
                maxLines: 2,
                decoration: const InputDecoration(
                  labelText: 'Observações (opcional)',
                  prefixIcon: Icon(Icons.notes_rounded),
                ),
              ),
              const SizedBox(height: 24),
              FilledButton.icon(
                onPressed: _submit,
                icon: const Icon(Icons.check_rounded),
                label: Text(_isEditing ? 'Salvar alterações' : 'Adicionar'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
