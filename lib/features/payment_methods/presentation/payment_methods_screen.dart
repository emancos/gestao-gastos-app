import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/utils/currency_utils.dart';
import '../../auth/presentation/auth_providers.dart';
import '../domain/payment_method.dart';
import 'payment_method_providers.dart';

class PaymentMethodsScreen extends ConsumerWidget {
  const PaymentMethodsScreen({super.key});

  IconData _iconForType(PaymentMethodType type) => switch (type) {
        PaymentMethodType.creditCard => Icons.credit_card_rounded,
        PaymentMethodType.debitCard => Icons.payment_rounded,
        PaymentMethodType.pix => Icons.pix_rounded,
        PaymentMethodType.cash => Icons.payments_outlined,
        PaymentMethodType.bankAccount => Icons.account_balance_rounded,
      };

  Future<void> _openFormSheet(
    BuildContext context,
    WidgetRef ref, {
    PaymentMethod? existing,
  }) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => _PaymentMethodFormSheet(existing: existing),
    );
  }

  Future<void> _confirmDelete(
    BuildContext context,
    WidgetRef ref,
    PaymentMethod method,
  ) async {
    final user = ref.read(authStateProvider).value;
    if (user == null) return;

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Remover forma de pagamento'),
        content: Text('Deseja remover "${method.name}"?'),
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
      ref.read(paymentMethodRepositoryProvider).delete(
            userId: user.uid,
            methodId: method.id,
          );
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final methodsAsync = ref.watch(paymentMethodsProvider);
    final theme = Theme.of(context);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Formas de Pagamento'),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _openFormSheet(context, ref),
        icon: const Icon(Icons.add),
        label: const Text('Nova forma'),
      ),
      body: methodsAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (error, _) => Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Text('Erro ao carregar formas de pagamento: $error'),
          ),
        ),
        data: (methods) {
          if (methods.isEmpty) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      Icons.credit_card_off_outlined,
                      size: 64,
                      color: theme.colorScheme.primary,
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'Nenhuma forma cadastrada',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Cadastre seus cartões, Pix ou contas bancárias para vincular às suas despesas.',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            );
          }

          return ListView.separated(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
            itemCount: methods.length,
            separatorBuilder: (_, _) => const SizedBox(height: 12),
            itemBuilder: (context, index) {
              final method = methods[index];
              final details = <String>[method.type.label];

              if (method.type == PaymentMethodType.creditCard) {
                if (method.limitInCents != null) {
                  details.add(
                    'Limite ${CurrencyUtils.formatCents(method.limitInCents!)}',
                  );
                }
                if (method.closingDay != null && method.dueDay != null) {
                  details.add(
                    'Fecha dia ${method.closingDay} • Vence dia ${method.dueDay}',
                  );
                } else if (method.dueDay != null) {
                  details.add('Vence dia ${method.dueDay}');
                }
              }

              return Card(
                child: ListTile(
                  leading: CircleAvatar(
                    backgroundColor: theme.colorScheme.primaryContainer,
                    foregroundColor: theme.colorScheme.onPrimaryContainer,
                    child: Icon(_iconForType(method.type)),
                  ),
                  title: Text(
                    method.name,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  subtitle: Text(details.join('\n')),
                  isThreeLine: details.length > 2,
                  onTap: () => _openFormSheet(context, ref, existing: method),
                  trailing: IconButton(
                    tooltip: 'Remover',
                    icon: const Icon(Icons.delete_outline),
                    onPressed: () => _confirmDelete(context, ref, method),
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}

class _PaymentMethodFormSheet extends ConsumerStatefulWidget {
  const _PaymentMethodFormSheet({this.existing});

  final PaymentMethod? existing;

  @override
  ConsumerState<_PaymentMethodFormSheet> createState() =>
      _PaymentMethodFormSheetState();
}

class _PaymentMethodFormSheetState
    extends ConsumerState<_PaymentMethodFormSheet> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameController;
  late final TextEditingController _limitController;
  late final TextEditingController _closingDayController;
  late final TextEditingController _dueDayController;
  late PaymentMethodType _selectedType;

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    _selectedType = existing?.type ?? PaymentMethodType.creditCard;
    _nameController = TextEditingController(text: existing?.name ?? '');
    _limitController = TextEditingController(
      text: existing?.limitInCents != null
          ? CurrencyUtils.formatCentsForInput(existing!.limitInCents!)
          : '',
    );
    _closingDayController = TextEditingController(
      text: existing?.closingDay?.toString() ?? '',
    );
    _dueDayController = TextEditingController(
      text: existing?.dueDay?.toString() ?? '',
    );
  }

  @override
  void dispose() {
    _nameController.dispose();
    _limitController.dispose();
    _closingDayController.dispose();
    _dueDayController.dispose();
    super.dispose();
  }

  String? _validateDay(String? value) {
    if (value == null || value.trim().isEmpty) return null;
    final day = int.tryParse(value.trim());
    if (day == null || day < 1 || day > 31) {
      return 'Dia entre 1 e 31';
    }
    return null;
  }

  void _save() {
    if (!_formKey.currentState!.validate()) return;

    final user = ref.read(authStateProvider).value;
    if (user == null) return;

    final isCredit = _selectedType == PaymentMethodType.creditCard;
    final limitCents = isCredit && _limitController.text.trim().isNotEmpty
        ? CurrencyUtils.parseToCents(_limitController.text)
        : null;

    final method = PaymentMethod(
      id: widget.existing?.id ?? '',
      name: _nameController.text.trim(),
      type: _selectedType,
      limitInCents: limitCents,
      closingDay: isCredit ? int.tryParse(_closingDayController.text.trim()) : null,
      dueDay: isCredit ? int.tryParse(_dueDayController.text.trim()) : null,
    );

    ref.read(paymentMethodRepositoryProvider).save(
          userId: user.uid,
          method: method,
          isNew: widget.existing == null,
        );

    Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;
    final isEditing = widget.existing != null;
    final isCredit = _selectedType == PaymentMethodType.creditCard;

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
                isEditing
                    ? 'Editar forma de pagamento'
                    : 'Nova forma de pagamento',
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
              ),
              const SizedBox(height: 20),
              TextFormField(
                controller: _nameController,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(
                  labelText: 'Nome (ex: Nubank, Pix Inter, Carteira)',
                  prefixIcon: Icon(Icons.label_outline),
                ),
                validator: (value) {
                  if (value == null || value.trim().length < 2) {
                    return 'Informe um nome válido.';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 16),
              DropdownButtonFormField<PaymentMethodType>(
                initialValue: _selectedType,
                decoration: const InputDecoration(
                  labelText: 'Tipo',
                  prefixIcon: Icon(Icons.category_outlined),
                ),
                items: PaymentMethodType.values
                    .map(
                      (type) => DropdownMenuItem(
                        value: type,
                        child: Text(type.label),
                      ),
                    )
                    .toList(),
                onChanged: (value) {
                  if (value != null) {
                    setState(() => _selectedType = value);
                  }
                },
              ),
              if (isCredit) ...[
                const SizedBox(height: 16),
                TextFormField(
                  controller: _limitController,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'Limite do cartão (opcional)',
                    hintText: 'Ex: 3500,00',
                    prefixText: 'R\$ ',
                  ),
                  validator: (value) {
                    if (value == null || value.trim().isEmpty) return null;
                    final parsed = CurrencyUtils.parseToCents(value);
                    if (parsed == null || parsed <= 0) {
                      return 'Informe um valor válido (ex: 2500,00).';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: TextFormField(
                        controller: _closingDayController,
                        keyboardType: TextInputType.number,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                          LengthLimitingTextInputFormatter(2),
                        ],
                        decoration: const InputDecoration(
                          labelText: 'Dia fechamento',
                          hintText: 'Ex: 5',
                        ),
                        validator: _validateDay,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextFormField(
                        controller: _dueDayController,
                        keyboardType: TextInputType.number,
                        inputFormatters: [
                          FilteringTextInputFormatter.digitsOnly,
                          LengthLimitingTextInputFormatter(2),
                        ],
                        decoration: const InputDecoration(
                          labelText: 'Dia vencimento',
                          hintText: 'Ex: 12',
                        ),
                        validator: _validateDay,
                      ),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 24),
              FilledButton(
                onPressed: _save,
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                ),
                child: Text(isEditing ? 'Salvar alterações' : 'Adicionar'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}