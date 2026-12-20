import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/app_theme.dart';
import '../../../core/utils/currency_utils.dart';
import '../../auth/presentation/auth_providers.dart';
import '../../expenses/domain/custom_expense_category.dart';
import '../../expenses/domain/expense.dart';
import '../../expenses/presentation/expense_category_ui.dart';
import '../../payment_methods/domain/payment_method.dart';
import '../../payment_methods/presentation/payment_method_providers.dart';
import '../../settings/presentation/expense_categories_screen.dart';
import '../../settings/presentation/settings_providers.dart';
import '../domain/fixed_expense.dart';
import 'finance_providers.dart';

/// Abre o diálogo para cadastrar, atualizar ou remover o salário mensal.
/// Reutilizado tanto nesta tela quanto no Dashboard.
Future<void> showSalaryEditDialog(
  BuildContext context,
  WidgetRef ref, {
  int? currentSalaryInCents,
}) async {
  final user = ref.read(authStateProvider).value;
  if (user == null) return;

  final result = await showDialog<_SalaryDialogResult>(
    context: context,
    builder: (_) =>
        _SalaryEditDialog(currentSalaryInCents: currentSalaryInCents),
  );

  if (result == null) return;

  ref
      .read(financeRepositoryProvider)
      .saveMonthlySalaryInCents(
        userId: user.uid,
        salaryInCents: result.salaryInCents,
      );
}

class FixedExpensesScreen extends ConsumerWidget {
  const FixedExpensesScreen({super.key});

  Future<void> _openFormSheet(
    BuildContext context, {
    FixedExpense? existing,
    String? suggestedTitle,
    ExpenseCategory? suggestedCategory,
  }) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => _FixedExpenseFormSheet(
        existing: existing,
        suggestedTitle: suggestedTitle,
        suggestedCategory: suggestedCategory,
      ),
    );
  }

  Future<void> _confirmDelete(
    BuildContext context,
    WidgetRef ref,
    FixedExpense expense,
  ) async {
    final user = ref.read(authStateProvider).value;
    if (user == null) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Remover gasto fixo'),
        content: Text(
          'Deseja remover "${expense.title}" dos seus gastos fixos?',
        ),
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
          .deleteFixedExpense(userId: user.uid, fixedExpenseId: expense.id);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final salaryAsync = ref.watch(monthlySalaryInCentsProvider);
    final fixedAsync = ref.watch(fixedExpensesProvider);
    final activeTotalCents = ref.watch(activeFixedExpensesTotalProvider);
    final user = ref.watch(authStateProvider).value;

    final theme = Theme.of(context);
    final financialColors = theme.extension<FinancialColors>();
    final salaryCents = salaryAsync.value;

    final double? fixedRatio = (salaryCents != null && salaryCents > 0)
        ? activeTotalCents / salaryCents
        : null;
    final int? percentCommitted = fixedRatio != null
        ? (fixedRatio * 100).round()
        : null;

    return Scaffold(
      appBar: AppBar(title: const Text('Salário e Gastos Fixos')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openFormSheet(context),
        icon: const Icon(Icons.add),
        label: const Text('Novo gasto fixo'),
      ),
      body: fixedAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text('Erro ao carregar gastos fixos: $error'),
          ),
        ),
        data: (expenses) {
          final activeCount = expenses.where((e) => e.isActive).length;

          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
            children: [
              // Card de Salário Mensal
              Card(
                color: theme.colorScheme.primaryContainer,
                child: Padding(
                  padding: const EdgeInsets.all(20),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            Icons.payments_rounded,
                            color: theme.colorScheme.onPrimaryContainer,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'Salário Mensal',
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.bold,
                                color: theme.colorScheme.onPrimaryContainer,
                              ),
                            ),
                          ),
                          FilledButton.tonalIcon(
                            onPressed: () => showSalaryEditDialog(
                              context,
                              ref,
                              currentSalaryInCents: salaryCents,
                            ),
                            icon: Icon(
                              salaryCents == null
                                  ? Icons.add_rounded
                                  : Icons.edit_outlined,
                              size: 18,
                            ),
                            label: Text(
                              salaryCents == null ? 'Definir' : 'Alterar',
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Text(
                        salaryCents != null
                            ? CurrencyUtils.formatCents(salaryCents)
                            : 'Não informado',
                        style: theme.textTheme.headlineMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                          color: theme.colorScheme.onPrimaryContainer,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        salaryCents != null
                            ? 'Total em gastos fixos ativos: ${CurrencyUtils.formatCents(activeTotalCents)}'
                                  '${percentCommitted != null ? ' ($percentCommitted% do salário)' : ''}'
                            : 'Informe seu salário para acompanhar no Resumo o quanto da sua renda já está comprometido.',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onPrimaryContainer,
                        ),
                      ),
                      if (fixedRatio != null) ...[
                        const SizedBox(height: 12),
                        ClipRRect(
                          borderRadius: BorderRadius.circular(8),
                          child: LinearProgressIndicator(
                            value: fixedRatio.clamp(0.0, 1.0),
                            minHeight: 8,
                            backgroundColor: theme
                                .colorScheme
                                .onPrimaryContainer
                                .withValues(alpha: 0.18),
                            color: fixedRatio > 0.8
                                ? (financialColors?.negative ??
                                      theme.colorScheme.error)
                                : theme.colorScheme.primary,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),

              // Resumo dos gastos fixos
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    'Gastos Fixos Mensais ($activeCount ativo(s))',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  Text(
                    CurrencyUtils.formatCents(activeTotalCents),
                    style: theme.textTheme.titleSmall?.copyWith(
                      fontWeight: FontWeight.bold,
                      color: theme.colorScheme.primary,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),

              if (expenses.isEmpty) ...[
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      children: [
                        Icon(
                          Icons.event_repeat_rounded,
                          size: 52,
                          color: theme.colorScheme.primary,
                        ),
                        const SizedBox(height: 12),
                        Text(
                          'Nenhum gasto fixo cadastrado',
                          style: theme.textTheme.titleMedium?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          'Cadastre contas recorrentes como aluguel, internet, água ou energia para entrar automaticamente no total de cada mês.',
                          textAlign: TextAlign.center,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: theme.colorScheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 16),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          alignment: WrapAlignment.center,
                          children: _quickSuggestions.map((item) {
                            return ActionChip(
                              avatar: Icon(item.category.icon, size: 16),
                              label: Text(item.title),
                              onPressed: () => _openFormSheet(
                                context,
                                suggestedTitle: item.title,
                                suggestedCategory: item.category,
                              ),
                            );
                          }).toList(),
                        ),
                      ],
                    ),
                  ),
                ),
              ] else
                ...expenses.map((expense) {
                  final subtitleParts = <String>[
                    expense.categoryLabel,
                    'Dia ${expense.dueDay}',
                    if (expense.paymentMethodName != null)
                      expense.paymentMethodName!,
                    if (!expense.isActive) 'Pausado',
                  ];

                  return Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Opacity(
                      opacity: expense.isActive ? 1.0 : 0.6,
                      child: Card(
                        child: ListTile(
                          leading: CircleAvatar(
                            backgroundColor: expense.isActive
                                ? theme.colorScheme.primaryContainer
                                : theme.colorScheme.surfaceContainerHighest,
                            foregroundColor: expense.isActive
                                ? theme.colorScheme.onPrimaryContainer
                                : theme.colorScheme.onSurfaceVariant,
                            child: Icon(
                              expense.hasCustomCategory
                                  ? iconForCustomCategory(
                                      expense.customCategoryIconKey,
                                    )
                                  : expense.category.icon,
                            ),
                          ),
                          title: Text(
                            expense.title,
                            style: const TextStyle(fontWeight: FontWeight.w600),
                          ),
                          subtitle: Text(subtitleParts.join(' • ')),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                CurrencyUtils.formatCents(
                                  expense.amountInCents,
                                ),
                                style: theme.textTheme.titleSmall?.copyWith(
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              const SizedBox(width: 4),
                              Switch(
                                value: expense.isActive,
                                onChanged: user == null
                                    ? null
                                    : (value) {
                                        ref
                                            .read(financeRepositoryProvider)
                                            .toggleFixedExpenseActive(
                                              userId: user.uid,
                                              fixedExpenseId: expense.id,
                                              isActive: value,
                                            );
                                      },
                              ),
                              IconButton(
                                tooltip: 'Remover',
                                icon: const Icon(
                                  Icons.delete_outline,
                                  size: 20,
                                ),
                                onPressed: () =>
                                    _confirmDelete(context, ref, expense),
                              ),
                            ],
                          ),
                          onTap: () =>
                              _openFormSheet(context, existing: expense),
                        ),
                      ),
                    ),
                  );
                }),
            ],
          );
        },
      ),
    );
  }
}

class _FixedSuggestion {
  const _FixedSuggestion(this.title, this.category);
  final String title;
  final ExpenseCategory category;
}

const _quickSuggestions = [
  _FixedSuggestion('Aluguel', ExpenseCategory.housing),
  _FixedSuggestion('Internet', ExpenseCategory.bills),
  _FixedSuggestion('Conta de Água', ExpenseCategory.bills),
  _FixedSuggestion('Energia Elétrica', ExpenseCategory.bills),
  _FixedSuggestion('Condomínio', ExpenseCategory.housing),
  _FixedSuggestion('Streaming', ExpenseCategory.leisure),
];

class _SalaryDialogResult {
  const _SalaryDialogResult(this.salaryInCents);
  final int? salaryInCents;
}

class _SalaryEditDialog extends StatefulWidget {
  const _SalaryEditDialog({this.currentSalaryInCents});

  final int? currentSalaryInCents;

  @override
  State<_SalaryEditDialog> createState() => _SalaryEditDialogState();
}

class _SalaryEditDialogState extends State<_SalaryEditDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _controller;

  @override
  void initState() {
    super.initState();
    _controller = TextEditingController(
      text: widget.currentSalaryInCents != null
          ? CurrencyUtils.formatCentsForInput(widget.currentSalaryInCents!)
          : '',
    );
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    if (!_formKey.currentState!.validate()) return;
    final raw = _controller.text.trim();
    if (raw.isEmpty) {
      Navigator.pop(context, const _SalaryDialogResult(null));
      return;
    }
    final parsed = CurrencyUtils.parseToCents(raw);
    Navigator.pop(context, _SalaryDialogResult(parsed));
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Salário mensal'),
      content: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Usamos esse valor para calcular o percentual do seu salário comprometido em cada mês.',
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _controller,
              autofocus: true,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(
                labelText: 'Valor líquido mensal',
                hintText: 'Ex: 4500,00',
                prefixText: 'R\$ ',
              ),
              validator: (value) {
                if (value == null || value.trim().isEmpty) return null;
                final parsed = CurrencyUtils.parseToCents(value);
                if (parsed == null || parsed <= 0) {
                  return 'Informe um valor maior que zero.';
                }
                return null;
              },
              onFieldSubmitted: (_) => _submit(),
            ),
          ],
        ),
      ),
      actions: [
        if (widget.currentSalaryInCents != null)
          TextButton(
            onPressed: () =>
                Navigator.pop(context, const _SalaryDialogResult(null)),
            child: const Text('Limpar'),
          ),
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancelar'),
        ),
        FilledButton(onPressed: _submit, child: const Text('Salvar')),
      ],
    );
  }
}

class _FixedExpenseFormSheet extends ConsumerStatefulWidget {
  const _FixedExpenseFormSheet({
    this.existing,
    this.suggestedTitle,
    this.suggestedCategory,
  });

  final FixedExpense? existing;
  final String? suggestedTitle;
  final ExpenseCategory? suggestedCategory;

  @override
  ConsumerState<_FixedExpenseFormSheet> createState() =>
      _FixedExpenseFormSheetState();
}

class _FixedExpenseFormSheetState
    extends ConsumerState<_FixedExpenseFormSheet> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _titleController;
  late final TextEditingController _amountController;
  late final TextEditingController _dueDayController;
  late final TextEditingController _notesController;

  late ExpenseCategory _category;
  CustomExpenseCategory? _selectedCustomCategory;
  late bool _isActive;
  String? _selectedPaymentMethodId;

  String get _selectedCategoryKey =>
      _selectedCustomCategory?.id ?? _category.name;

  bool get _isEditing => widget.existing != null;

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    _titleController = TextEditingController(
      text: existing?.title ?? widget.suggestedTitle ?? '',
    );
    _amountController = TextEditingController(
      text: existing != null
          ? CurrencyUtils.formatCentsForInput(existing.amountInCents)
          : '',
    );
    _dueDayController = TextEditingController(
      text: (existing?.dueDay ?? 10).toString(),
    );
    _notesController = TextEditingController(text: existing?.notes ?? '');
    _category =
        existing?.category ?? widget.suggestedCategory ?? ExpenseCategory.bills;
    if (existing != null && existing.hasCustomCategory) {
      final customList = ref.read(appSettingsProvider).customCategories;
      CustomExpenseCategory? matched;
      for (final item in customList) {
        if (item.id == existing.customCategoryId) {
          matched = item;
          break;
        }
      }
      _selectedCustomCategory =
          matched ??
          CustomExpenseCategory(
            id: existing.customCategoryId!,
            name: existing.categoryLabel,
            iconKey:
                existing.customCategoryIconKey ??
                CustomExpenseCategory.defaultIconKey,
            colorKey: existing.customCategoryColorKey,
          );
    }
    _isActive = existing?.isActive ?? true;
    _selectedPaymentMethodId = existing?.paymentMethodId;
  }

  @override
  void dispose() {
    _titleController.dispose();
    _amountController.dispose();
    _dueDayController.dispose();
    _notesController.dispose();
    super.dispose();
  }

  Future<void> _quickAddCategory() async {
    final created = await showCustomCategoryFormSheet(context);
    if (created != null && mounted) {
      setState(() {
        _category = ExpenseCategory.other;
        _selectedCustomCategory = created;
      });
    }
  }

  void _save(List<PaymentMethod> paymentMethods) {
    if (!_formKey.currentState!.validate()) return;

    final user = ref.read(authStateProvider).value;
    if (user == null) return;

    final amountCents = CurrencyUtils.parseToCents(_amountController.text);
    final dueDay = int.tryParse(_dueDayController.text.trim()) ?? 1;
    if (amountCents == null || amountCents <= 0) return;

    PaymentMethod? selectedMethod;
    for (final method in paymentMethods) {
      if (method.id == _selectedPaymentMethodId) {
        selectedMethod = method;
        break;
      }
    }

    final expense = FixedExpense(
      id: widget.existing?.id ?? '',
      title: _titleController.text.trim(),
      amountInCents: amountCents,
      dueDay: dueDay.clamp(1, 31),
      category: _category,
      customCategoryId: _selectedCustomCategory?.id,
      customCategoryName: _selectedCustomCategory?.name,
      customCategoryIconKey: _selectedCustomCategory?.iconKey,
      customCategoryColorKey: _selectedCustomCategory?.colorKey,
      isActive: _isActive,
      startDate: widget.existing?.startDate,
      paymentMethodId: selectedMethod?.id,
      paymentMethodName: selectedMethod?.name,
      paymentMethodType: selectedMethod?.type.name,
      notes: _notesController.text.trim(),
    );

    ref
        .read(financeRepositoryProvider)
        .saveFixedExpense(
          userId: user.uid,
          expense: expense,
          isNew: !_isEditing,
        );

    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final paymentMethods = ref.watch(paymentMethodsProvider).value ?? const [];

    final validPaymentMethodId =
        paymentMethods.any((m) => m.id == _selectedPaymentMethodId)
        ? _selectedPaymentMethodId
        : null;

    final baseCategoryOptions = ref.watch(expenseCategoryOptionsProvider);
    final categoryOptions = <ExpenseCategoryOption>[
      ...baseCategoryOptions,
      if (_selectedCustomCategory != null &&
          !baseCategoryOptions.any((o) => o.key == _selectedCustomCategory!.id))
        ExpenseCategoryOption.custom(_selectedCustomCategory!),
    ];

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
                _isEditing ? 'Editar gasto fixo' : 'Novo gasto fixo mensal',
                style: Theme.of(context).textTheme.titleLarge
                    ?.copyWith(fontWeight: FontWeight.bold),
              ),
              if (!_isEditing) ...[
                const SizedBox(height: 12),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: _quickSuggestions.map((item) {
                    return ActionChip(
                      visualDensity: VisualDensity.compact,
                      label: Text(item.title),
                      onPressed: () {
                        setState(() {
                          _titleController.text = item.title;
                          _category = item.category;
                          _selectedCustomCategory = null;
                        });
                      },
                    );
                  }).toList(),
                ),
              ],
              const SizedBox(height: 16),
              TextFormField(
                controller: _titleController,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  labelText: 'Descrição (ex: Aluguel, Internet, Água)',
                  prefixIcon: Icon(Icons.event_repeat_rounded),
                ),
                validator: (value) {
                  if (value == null || value.trim().length < 2) {
                    return 'Informe um nome válido.';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 16),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    flex: 3,
                    child: TextFormField(
                      controller: _amountController,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: const InputDecoration(
                        labelText: 'Valor mensal',
                        hintText: '0,00',
                        prefixText: 'R\$ ',
                      ),
                      validator: (value) {
                        final parsed = CurrencyUtils.parseToCents(value ?? '');
                        if (parsed == null || parsed <= 0) {
                          return 'Valor inválido.';
                        }
                        return null;
                      },
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    flex: 2,
                    child: TextFormField(
                      controller: _dueDayController,
                      keyboardType: TextInputType.number,
                      inputFormatters: [
                        FilteringTextInputFormatter.digitsOnly,
                        LengthLimitingTextInputFormatter(2),
                      ],
                      decoration: const InputDecoration(
                        labelText: 'Dia venc.',
                        hintText: '1 a 31',
                      ),
                      validator: (value) {
                        final day = int.tryParse(value?.trim() ?? '');
                        if (day == null || day < 1 || day > 31) {
                          return '1 a 31';
                        }
                        return null;
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      key: ValueKey(
                        'fcat_${categoryOptions.length}_$_selectedCategoryKey',
                      ),
                      isExpanded: true,
                      initialValue: _selectedCategoryKey,
                      decoration: const InputDecoration(
                        labelText: 'Categoria',
                        prefixIcon: Icon(Icons.category_outlined),
                      ),
                      items: categoryOptions
                          .map(
                            (option) => DropdownMenuItem<String>(
                              value: option.key,
                              child: Row(
                                children: [
                                  Icon(option.icon, size: 18),
                                  const SizedBox(width: 10),
                                  Expanded(
                                    child: Text(
                                      option.label,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          )
                          .toList(),
                      onChanged: (value) {
                        if (value == null) return;
                        final selected = categoryOptions.firstWhere(
                          (o) => o.key == value,
                        );
                        setState(() {
                          _category = selected.builtInCategory;
                          _selectedCustomCategory = selected.customCategory;
                        });
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: OutlinedButton.icon(
                      onPressed: _quickAddCategory,
                      style: OutlinedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 14,
                        ),
                      ),
                      icon: const Icon(Icons.add, size: 18),
                      label: const Text('Nova'),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              DropdownButtonFormField<String?>(
                key: ValueKey(
                  'fpm_${paymentMethods.length}_$validPaymentMethodId',
                ),
                isExpanded: true,
                initialValue: validPaymentMethodId,
                decoration: const InputDecoration(
                  labelText: 'Forma de pagamento (opcional)',
                  prefixIcon: Icon(Icons.credit_card_outlined),
                ),
                items: [
                  const DropdownMenuItem<String?>(
                    value: null,
                    child: Text('Não informada'),
                  ),
                  ...paymentMethods.map(
                    (method) => DropdownMenuItem<String?>(
                      value: method.id,
                      child: Text(
                        '${method.name} (${method.type.label})',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ),
                ],
                onChanged: (value) =>
                    setState(() => _selectedPaymentMethodId = value),
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _notesController,
                maxLines: 2,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  labelText: 'Observações (opcional)',
                  prefixIcon: Icon(Icons.notes_outlined),
                ),
              ),
              const SizedBox(height: 8),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Ativo no cálculo mensal'),
                subtitle: const Text(
                  'Desative para pausar temporariamente sem apagar',
                ),
                value: _isActive,
                onChanged: (value) => setState(() => _isActive = value),
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: () => _save(paymentMethods),
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                ),
                child: Text(
                  _isEditing ? 'Salvar alterações' : 'Adicionar gasto fixo',
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
