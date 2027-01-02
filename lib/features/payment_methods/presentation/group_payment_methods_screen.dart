import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../../auth/presentation/auth_providers.dart';
import '../../groups/domain/group.dart';
import '../../groups/presentation/group_providers.dart';
import '../domain/payment_method.dart';
import '../domain/payment_method_deduplicator.dart';
import 'payment_method_providers.dart';

/// Abre o BottomSheet para cadastrar ou editar uma forma de pagamento do grupo.
/// Retorna o ID criado/salvo caso o usuário confirme.
Future<String?> showGroupPaymentMethodFormSheet(
  BuildContext context, {
  required Group group,
  String? initialOwnerMemberId,
  PaymentMethod? existing,
}) {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (_) => _GroupPaymentMethodFormSheet(
      group: group,
      initialOwnerMemberId: initialOwnerMemberId,
      existing: existing,
    ),
  );
}

class GroupPaymentMethodsScreen extends ConsumerWidget {
  const GroupPaymentMethodsScreen({super.key, required this.groupId});

  final String groupId;

  IconData _iconForType(PaymentMethodType type) => switch (type) {
    PaymentMethodType.creditCard => Icons.credit_card_rounded,
    PaymentMethodType.debitCard => Icons.payment_rounded,
    PaymentMethodType.pix => Icons.pix_rounded,
    PaymentMethodType.cash => Icons.payments_outlined,
    PaymentMethodType.bankAccount => Icons.account_balance_rounded,
  };

  Future<void> _openImportPersonalSheet(
    BuildContext context,
    WidgetRef ref,
    Group group,
  ) async {
    final personalMethods = ref.read(paymentMethodsProvider).value ?? const [];
    final authUser = ref.read(authStateProvider).value;
    final appUser = ref.read(currentAppUserProvider).value;
    if (authUser == null) return;

    if (personalMethods.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Você ainda não cadastrou formas de pagamento pessoais para importar.',
          ),
        ),
      );
      return;
    }

    final ownerName =
        group.members[authUser.uid]?.name ??
        appUser?.name ??
        authUser.displayName ??
        'Você';

    await showModalBottomSheet<void>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      builder: (_) => _SharePersonalMethodsSheet(
        group: group,
        personalMethods: personalMethods,
        ownerMemberId: authUser.uid,
        ownerMemberName: ownerName,
        iconForType: _iconForType,
      ),
    );
  }

  Future<void> _confirmDelete(
    BuildContext context,
    WidgetRef ref,
    PaymentMethod method,
  ) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Remover forma do grupo'),
        content: Text('Deseja remover "${method.name}" deste grupo?'),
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
          .read(paymentMethodRepositoryProvider)
          .deleteForGroup(groupId: groupId, methodId: method.id);
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final groupAsync = ref.watch(groupByIdProvider(groupId));
    final methodsAsync = ref.watch(groupPaymentMethodsProvider(groupId));
    final theme = Theme.of(context);

    return groupAsync.when(
      loading: () =>
          const Scaffold(body: Center(child: CircularProgressIndicator())),
      error: (error, _) => Scaffold(
        appBar: AppBar(title: const Text('Cartões do Grupo')),
        body: Center(child: Text('Erro ao carregar grupo: $error')),
      ),
      data: (group) {
        if (group == null) {
          return Scaffold(
            appBar: AppBar(title: const Text('Cartões do Grupo')),
            body: const Center(child: Text('Grupo não encontrado.')),
          );
        }

        return Scaffold(
          appBar: AppBar(
            title: Text('Cartões • ${group.name}'),
            actions: [
              IconButton(
                tooltip: 'Importar das minhas formas pessoais',
                icon: const Icon(Icons.download_outlined),
                onPressed: () => _openImportPersonalSheet(context, ref, group),
              ),
            ],
          ),
          floatingActionButton: FloatingActionButton.extended(
            onPressed: () =>
                showGroupPaymentMethodFormSheet(context, group: group),
            icon: const Icon(Icons.add),
            label: const Text('Nova forma'),
          ),
          body: methodsAsync.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (error, _) => Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text('Erro ao carregar formas do grupo: $error'),
              ),
            ),
            data: (methods) {
              return ListView(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
                children: [
                  OutlinedButton.icon(
                    onPressed: () =>
                        _openImportPersonalSheet(context, ref, group),
                    icon: const Icon(Icons.download_outlined),
                    label: const Text('Importar um dos meus cartões pessoais'),
                  ),
                  const SizedBox(height: 16),
                  if (methods.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 40),
                      child: Column(
                        children: [
                          Icon(
                            Icons.credit_card_outlined,
                            size: 60,
                            color: theme.colorScheme.primary,
                          ),
                          const SizedBox(height: 12),
                          Text(
                            'Nenhuma forma cadastrada no grupo',
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Text(
                            'Cadastre os cartões dos membros pagantes (ou uma conta conjunta) para acompanhar os gastos por cartão.',
                            textAlign: TextAlign.center,
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    )
                  else
                    ...methods.map((method) {
                      final ownerLabel = method.ownerMemberId != null
                          ? 'Titular: ${group.memberName(method.ownerMemberId!)}'
                          : 'Compartilhada do grupo';

                      final details = <String>[
                        '${method.type.label} • $ownerLabel',
                        if (method.type == PaymentMethodType.creditCard &&
                            (method.closingDay != null ||
                                method.dueDay != null))
                          [
                            if (method.closingDay != null)
                              'Fecha dia ${method.closingDay}',
                            if (method.dueDay != null)
                              'Vence dia ${method.dueDay}',
                          ].join(' • '),
                      ];

                      return Padding(
                        padding: const EdgeInsets.only(bottom: 12),
                        child: Card(
                          child: ListTile(
                            leading: CircleAvatar(
                              backgroundColor:
                                  theme.colorScheme.primaryContainer,
                              foregroundColor:
                                  theme.colorScheme.onPrimaryContainer,
                              child: Icon(_iconForType(method.type)),
                            ),
                            title: Text(
                              method.name,
                              style: const TextStyle(
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            subtitle: Text(details.join('\n')),
                            isThreeLine: details.length > 1,
                            onTap: () => showGroupPaymentMethodFormSheet(
                              context,
                              group: group,
                              existing: method,
                            ),
                            trailing: IconButton(
                              tooltip: 'Remover',
                              icon: const Icon(Icons.delete_outline),
                              onPressed: () =>
                                  _confirmDelete(context, ref, method),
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
      },
    );
  }
}

class _GroupPaymentMethodFormSheet extends ConsumerStatefulWidget {
  const _GroupPaymentMethodFormSheet({
    required this.group,
    this.initialOwnerMemberId,
    this.existing,
  });

  final Group group;
  final String? initialOwnerMemberId;
  final PaymentMethod? existing;

  @override
  ConsumerState<_GroupPaymentMethodFormSheet> createState() =>
      _GroupPaymentMethodFormSheetState();
}

class _GroupPaymentMethodFormSheetState
    extends ConsumerState<_GroupPaymentMethodFormSheet> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameController;
  late final TextEditingController _closingDayController;
  late final TextEditingController _dueDayController;
  late PaymentMethodType _selectedType;
  String? _ownerMemberId;

  @override
  void initState() {
    super.initState();
    final existing = widget.existing;
    final memberIds = widget.group.members.keys.toSet();

    _selectedType = existing?.type ?? PaymentMethodType.creditCard;
    _nameController = TextEditingController(text: existing?.name ?? '');
    _closingDayController = TextEditingController(
      text: existing?.closingDay?.toString() ?? '',
    );
    _dueDayController = TextEditingController(
      text: existing?.dueDay?.toString() ?? '',
    );

    final candidateOwner = existing != null
        ? existing.ownerMemberId
        : widget.initialOwnerMemberId;
    _ownerMemberId =
        candidateOwner != null && memberIds.contains(candidateOwner)
        ? candidateOwner
        : null;
  }

  @override
  void dispose() {
    _nameController.dispose();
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

    final isCredit = _selectedType == PaymentMethodType.creditCard;
    final ownerName = _ownerMemberId != null
        ? widget.group.memberName(_ownerMemberId!)
        : null;

    final method = PaymentMethod(
      id: widget.existing?.id ?? '',
      name: _nameController.text.trim(),
      type: _selectedType,
      closingDay: isCredit
          ? int.tryParse(_closingDayController.text.trim())
          : null,
      dueDay: isCredit ? int.tryParse(_dueDayController.text.trim()) : null,
      groupId: widget.group.id,
      ownerMemberId: _ownerMemberId,
      ownerMemberName: ownerName,
      sourceMethodId: widget.existing?.sourceMethodId,
    );

    final existingGroupMethods =
        ref.read(groupPaymentMethodsProvider(widget.group.id)).value ??
        const <PaymentMethod>[];
    final duplicate = PaymentMethodDeduplicator.findDuplicate(
      candidate: method,
      existing: existingGroupMethods,
      ignoreMethodId: widget.existing?.id,
    );
    if (duplicate != null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Já existe "${duplicate.name}" cadastrado para ${ownerName ?? 'o grupo'}.',
          ),
          backgroundColor: Theme.of(context).colorScheme.error,
        ),
      );
      return;
    }

    final savedId = ref
        .read(paymentMethodRepositoryProvider)
        .saveForGroup(
          groupId: widget.group.id,
          method: method,
          isNew: widget.existing == null,
        );

    Navigator.pop(context, savedId);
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
                    ? 'Editar forma do grupo'
                    : 'Nova forma de pagamento do grupo',
                style: Theme.of(context).textTheme.titleLarge
                    ?.copyWith(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 20),
              TextFormField(
                controller: _nameController,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(
                  labelText: 'Nome (ex: Nubank Maria, Inter João)',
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
              const SizedBox(height: 16),
              DropdownButtonFormField<String?>(
                initialValue: _ownerMemberId,
                decoration: const InputDecoration(
                  labelText: 'Titular (dono do cartão/conta)',
                  prefixIcon: Icon(Icons.person_outline),
                ),
                items: [
                  const DropdownMenuItem<String?>(
                    value: null,
                    child: Text('Compartilhada do grupo'),
                  ),
                  ...widget.group.sortedMembers.map(
                    (member) => DropdownMenuItem<String?>(
                      value: member.id,
                      child: Text(member.name),
                    ),
                  ),
                ],
                onChanged: (value) => setState(() => _ownerMemberId = value),
              ),
              if (isCredit) ...[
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
                          labelText: 'Dia fechamento (opcional)',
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
                          labelText: 'Dia vencimento (opcional)',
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

class _SharePersonalMethodsSheet extends ConsumerWidget {
  const _SharePersonalMethodsSheet({
    required this.group,
    required this.personalMethods,
    required this.ownerMemberId,
    required this.ownerMemberName,
    required this.iconForType,
  });

  final Group group;
  final List<PaymentMethod> personalMethods;
  final String ownerMemberId;
  final String ownerMemberName;
  final IconData Function(PaymentMethodType) iconForType;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final groupMethods =
        ref.watch(groupPaymentMethodsProvider(group.id)).value ??
        const <PaymentMethod>[];
    final repo = ref.read(paymentMethodRepositoryProvider);

    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'Meus cartões neste grupo',
              style: theme.textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 6),
            Text(
              'Ative os cartões que deseja compartilhar com o grupo (sem duplicidade). Seu limite privado nunca é compartilhado.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 12),
            Flexible(
              child: ListView.separated(
                shrinkWrap: true,
                itemCount: personalMethods.length,
                separatorBuilder: (_, _) => const Divider(height: 1),
                itemBuilder: (context, index) {
                  final method = personalMethods[index];
                  final linked = PaymentMethodDeduplicator.findLinkedGroupMethod(
                    personalMethod: method,
                    ownerMemberId: ownerMemberId,
                    groupMethods: groupMethods,
                  );
                  final isShared = linked != null;

                  return SwitchListTile(
                    secondary: Icon(iconForType(method.type)),
                    title: Text(
                      method.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(
                      isShared
                          ? '${method.type.label} · Compartilhado no grupo'
                          : method.type.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                    value: isShared,
                    onChanged: (enable) {
                      if (enable) {
                        repo.sharePersonalToGroup(
                          groupId: group.id,
                          personalMethod: method,
                          ownerMemberId: ownerMemberId,
                          ownerMemberName: ownerMemberName,
                          existingGroupMethods: groupMethods,
                        );
                      } else {
                        repo.unsharePersonalFromGroup(
                          groupId: group.id,
                          personalMethod: method,
                          ownerMemberId: ownerMemberId,
                          existingGroupMethods: groupMethods,
                        );
                      }
                    },
                  );
                },
              ),
            ),
            const SizedBox(height: 12),
            FilledButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Concluir'),
            ),
          ],
        ),
      ),
    );
  }
}
