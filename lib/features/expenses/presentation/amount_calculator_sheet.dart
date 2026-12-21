import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/utils/currency_utils.dart';
import '../../../core/utils/installment_calculator.dart';

class AmountCalculatorResult {
  const AmountCalculatorResult({
    required this.totalAmountInCents,
    this.installmentAmountInCents,
    this.installmentCount,
    this.fromInstallmentTab = false,
  });

  final int totalAmountInCents;
  final int? installmentAmountInCents;
  final int? installmentCount;
  final bool fromInstallmentTab;
}

/// Abre a calculadora de apoio diretamente a partir do campo de valor da despesa.
Future<AmountCalculatorResult?> showAmountCalculatorSheet(
  BuildContext context, {
  required bool isInstallment,
  required int installmentCount,
  int? initialInstallmentCents,
  int? initialExpressionCents,
}) {
  return showModalBottomSheet<AmountCalculatorResult>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (context) => _AmountCalculatorSheet(
      initialTab: isInstallment ? _CalcTab.installment : _CalcTab.expression,
      initialInstallmentCount: installmentCount,
      initialInstallmentCents: initialInstallmentCents,
      initialExpressionCents: initialExpressionCents,
    ),
  );
}

enum _CalcTab { installment, expression }

class _AmountCalculatorSheet extends StatefulWidget {
  const _AmountCalculatorSheet({
    required this.initialTab,
    required this.initialInstallmentCount,
    this.initialInstallmentCents,
    this.initialExpressionCents,
  });

  final _CalcTab initialTab;
  final int initialInstallmentCount;
  final int? initialInstallmentCents;
  final int? initialExpressionCents;

  @override
  State<_AmountCalculatorSheet> createState() => _AmountCalculatorSheetState();
}

class _AmountCalculatorSheetState extends State<_AmountCalculatorSheet> {
  late _CalcTab _tab;
  late int _count;
  late final TextEditingController _installmentValueController;
  late final TextEditingController _countController;
  late final TextEditingController _expressionController;

  @override
  void initState() {
    super.initState();
    _tab = widget.initialTab;
    _count = widget.initialInstallmentCount.clamp(
      InstallmentCalculator.minInstallments,
      InstallmentCalculator.maxInstallments,
    );
    _installmentValueController = TextEditingController(
      text:
          widget.initialInstallmentCents != null &&
              widget.initialInstallmentCents! > 0
          ? CurrencyUtils.formatCentsForInput(widget.initialInstallmentCents!)
          : '',
    );
    _countController = TextEditingController(text: '$_count');
    _expressionController = TextEditingController(
      text:
          widget.initialExpressionCents != null &&
              widget.initialExpressionCents! > 0
          ? CurrencyUtils.formatCentsForInput(widget.initialExpressionCents!)
          : '',
    );
  }

  @override
  void dispose() {
    _installmentValueController.dispose();
    _countController.dispose();
    _expressionController.dispose();
    super.dispose();
  }

  void _setCount(int value) {
    final clamped = value.clamp(
      InstallmentCalculator.minInstallments,
      InstallmentCalculator.maxInstallments,
    );
    setState(() {
      _count = clamped;
      _countController.text = '$clamped';
    });
  }

  int get _installmentCents =>
      CurrencyUtils.parseToCents(_installmentValueController.text) ?? 0;

  int get _computedInstallmentTotal =>
      InstallmentCalculator.totalFromInstallmentAmount(
        installmentAmountInCents: _installmentCents,
        installmentCount: _count,
      );

  int? get _evaluatedExpressionCents =>
      AmountExpressionEvaluator.evaluateToCents(_expressionController.text);

  void _appendOperator(String op) {
    final current = _expressionController.text.trimRight();
    if (current.isEmpty) return;
    setState(() {
      _expressionController.text = '$current $op ';
      _expressionController.selection = TextSelection.fromPosition(
        TextPosition(offset: _expressionController.text.length),
      );
    });
  }

  void _apply() {
    if (_tab == _CalcTab.installment) {
      final total = _computedInstallmentTotal;
      if (total <= 0) return;
      Navigator.pop(
        context,
        AmountCalculatorResult(
          totalAmountInCents: total,
          installmentAmountInCents: _installmentCents,
          installmentCount: _count,
          fromInstallmentTab: true,
        ),
      );
      return;
    }

    final result = _evaluatedExpressionCents;
    if (result == null || result <= 0) return;
    Navigator.pop(
      context,
      AmountCalculatorResult(
        totalAmountInCents: result,
        fromInstallmentTab: false,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

    final canApply = _tab == _CalcTab.installment
        ? _computedInstallmentTotal > 0
        : (_evaluatedExpressionCents != null && _evaluatedExpressionCents! > 0);

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 16, 20, 20 + bottomInset),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.calculate_outlined, color: theme.colorScheme.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    'Calculadora de valor',
                    style: theme.textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            const SizedBox(height: 12),
            SegmentedButton<_CalcTab>(
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(
                  value: _CalcTab.installment,
                  icon: Icon(Icons.calendar_view_month_rounded, size: 16),
                  label: Text('Parcela × Qtd'),
                ),
                ButtonSegment(
                  value: _CalcTab.expression,
                  icon: Icon(Icons.calculate_outlined, size: 16),
                  label: Text('Somar / Calcular'),
                ),
              ],
              selected: {_tab},
              onSelectionChanged: (sel) => setState(() => _tab = sel.first),
            ),
            const SizedBox(height: 16),
            if (_tab == _CalcTab.installment) ...[
              TextField(
                controller: _installmentValueController,
                autofocus: true,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                onChanged: (_) => setState(() {}),
                decoration: const InputDecoration(
                  labelText: 'Valor de cada parcela',
                  hintText: '0,00',
                  prefixText: 'R\$ ',
                ),
              ),
              const SizedBox(height: 12),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Quantidade de parcelas',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  IconButton.outlined(
                    visualDensity: VisualDensity.compact,
                    onPressed: _count > InstallmentCalculator.minInstallments
                        ? () => _setCount(_count - 1)
                        : null,
                    icon: const Icon(Icons.remove, size: 18),
                  ),
                  const SizedBox(width: 8),
                  SizedBox(
                    width: 64,
                    child: TextField(
                      controller: _countController,
                      textAlign: TextAlign.center,
                      keyboardType: TextInputType.number,
                      inputFormatters: [
                        FilteringTextInputFormatter.digitsOnly,
                        LengthLimitingTextInputFormatter(2),
                      ],
                      onChanged: (value) {
                        final parsed = int.tryParse(value);
                        if (parsed != null &&
                            parsed >= InstallmentCalculator.minInstallments &&
                            parsed <= InstallmentCalculator.maxInstallments) {
                          setState(() => _count = parsed);
                        }
                      },
                      decoration: const InputDecoration(
                        isDense: true,
                        suffixText: 'x',
                        contentPadding: EdgeInsets.symmetric(
                          horizontal: 8,
                          vertical: 10,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.outlined(
                    visualDensity: VisualDensity.compact,
                    onPressed: _count < InstallmentCalculator.maxInstallments
                        ? () => _setCount(_count + 1)
                        : null,
                    icon: const Icon(Icons.add, size: 18),
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: theme.colorScheme.primaryContainer,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Total da compra (${_count}x)',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onPrimaryContainer,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          CurrencyUtils.formatCents(_computedInstallmentTotal),
                          style: theme.textTheme.titleMedium?.copyWith(
                            color: theme.colorScheme.onPrimaryContainer,
                            fontWeight: FontWeight.w800,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ] else ...[
              TextField(
                controller: _expressionController,
                autofocus: true,
                keyboardType: TextInputType.text,
                onChanged: (_) => setState(() {}),
                onSubmitted: (_) => _apply(),
                decoration: InputDecoration(
                  labelText: 'Expressão (ex: 45,90 + 32,50 ou 3 x 29,90)',
                  prefixIcon: const Icon(Icons.calculate_outlined),
                  suffixIcon: _expressionController.text.isNotEmpty
                      ? IconButton(
                          tooltip: 'Limpar',
                          icon: const Icon(Icons.clear, size: 18),
                          onPressed: () =>
                              setState(() => _expressionController.clear()),
                        )
                      : null,
                ),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final op in const ['+', '-', '×', '÷'])
                    ActionChip(
                      label: Text(
                        op,
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      onPressed: () => _appendOperator(op),
                    ),
                ],
              ),
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: theme.colorScheme.primaryContainer,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'Resultado',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onPrimaryContainer,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Flexible(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          _evaluatedExpressionCents != null
                              ? CurrencyUtils.formatCents(
                                  _evaluatedExpressionCents!,
                                )
                              : '—',
                          style: theme.textTheme.titleMedium?.copyWith(
                            color: theme.colorScheme.onPrimaryContainer,
                            fontWeight: FontWeight.w800,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 18),
            FilledButton.icon(
              onPressed: canApply ? _apply : null,
              icon: const Icon(Icons.check_rounded),
              label: Text(
                _tab == _CalcTab.installment
                    ? 'Aplicar ${CurrencyUtils.formatCents(_computedInstallmentTotal)}'
                    : _evaluatedExpressionCents != null
                    ? 'Aplicar ${CurrencyUtils.formatCents(_evaluatedExpressionCents!)}'
                    : 'Aplicar valor',
              ),
            ),
          ],
        ),
      ),
    );
  }
}
