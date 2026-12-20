import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../auth/presentation/auth_providers.dart';
import '../data/group_repository.dart';
import 'group_providers.dart';

class GroupsTab extends ConsumerWidget {
  const GroupsTab({super.key});

  Future<void> _openJoinDialog(BuildContext context, WidgetRef ref) async {
    final codeController = TextEditingController();

    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Entrar em um grupo'),
        content: TextField(
          controller: codeController,
          textCapitalization: TextCapitalization.characters,
          decoration: const InputDecoration(
            labelText: 'Código de convite (ex: A7K9P2)',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Entrar'),
          ),
        ],
      ),
    );

    if (confirmed != true || codeController.text.trim().isEmpty) {
      codeController.dispose();
      return;
    }

    final authUser = ref.read(authStateProvider).value;
    final appUser = ref.read(currentAppUserProvider).value;
    if (authUser == null) {
      codeController.dispose();
      return;
    }

    try {
      final groupId = await ref
          .read(groupRepositoryProvider)
          .joinGroupByCode(
            inviteCode: codeController.text,
            userId: authUser.uid,
            userName: appUser?.name ?? authUser.displayName ?? 'Usuário',
            userEmail: appUser?.email ?? authUser.email ?? '',
          );

      if (context.mounted) {
        context.push('/groups/$groupId');
      }
    } on GroupActionException catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(e.message),
            backgroundColor: Theme.of(context).colorScheme.error,
          ),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Erro ao entrar no grupo: $e')));
      }
    } finally {
      codeController.dispose();
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final groupsAsync = ref.watch(userGroupsProvider);
    final theme = Theme.of(context);

    return groupsAsync.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (error, _) => Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Text('Erro ao carregar grupos: $error'),
        ),
      ),
      data: (groups) {
        return ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
          children: [
            OutlinedButton.icon(
              onPressed: () => _openJoinDialog(context, ref),
              icon: const Icon(Icons.group_add_outlined),
              label: const Text('Entrar em um grupo com código'),
            ),
            const SizedBox(height: 16),
            if (groups.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 48),
                child: Column(
                  children: [
                    Icon(
                      Icons.groups_outlined,
                      size: 60,
                      color: theme.colorScheme.primary,
                    ),
                    const SizedBox(height: 12),
                    Text(
                      'Nenhum grupo criado',
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      'Crie um grupo para dividir contas de casa, viagens ou eventos com divisão igual ou personalizada.',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              )
            else
              ...groups.map(
                (group) => Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Card(
                    child: ListTile(
                      leading: CircleAvatar(
                        backgroundColor: theme.colorScheme.primaryContainer,
                        foregroundColor: theme.colorScheme.onPrimaryContainer,
                        child: const Icon(Icons.groups_rounded),
                      ),
                      title: Text(
                        group.name,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      subtitle: Text(
                        '${group.members.length} participante(s) • Código: ${group.inviteCode}',
                      ),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => context.push('/groups/${group.id}'),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

/// BottomSheet reutilizado pelo FAB da HomeScreen para criar um novo grupo.
class CreateGroupSheet extends ConsumerStatefulWidget {
  const CreateGroupSheet({super.key});

  @override
  ConsumerState<CreateGroupSheet> createState() => _CreateGroupSheetState();
}

class _CreateGroupSheetState extends ConsumerState<CreateGroupSheet> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _descriptionController = TextEditingController();
  final _guestsController = TextEditingController();

  @override
  void dispose() {
    _nameController.dispose();
    _descriptionController.dispose();
    _guestsController.dispose();
    super.dispose();
  }

  void _create() {
    if (!_formKey.currentState!.validate()) return;

    final authUser = ref.read(authStateProvider).value;
    final appUser = ref.read(currentAppUserProvider).value;
    if (authUser == null) return;

    final guestNames = _guestsController.text
        .split(',')
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();

    final groupId = ref
        .read(groupRepositoryProvider)
        .createGroup(
          creatorId: authUser.uid,
          creatorName: appUser?.name ?? authUser.displayName ?? 'Você',
          creatorEmail: appUser?.email ?? authUser.email ?? '',
          name: _nameController.text,
          description: _descriptionController.text,
          initialGuestNames: guestNames,
        );

    Navigator.pop(context);
    context.push('/groups/$groupId');
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.of(context).viewInsets.bottom;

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
                'Novo Grupo',
                style: Theme.of(context).textTheme.titleLarge
                    ?.copyWith(fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 20),
              TextFormField(
                controller: _nameController,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  labelText: 'Nome do grupo (ex: Apartamento, Viagem)',
                  prefixIcon: Icon(Icons.groups_outlined),
                ),
                validator: (value) {
                  if (value == null || value.trim().length < 2) {
                    return 'Informe um nome para o grupo.';
                  }
                  return null;
                },
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _descriptionController,
                textCapitalization: TextCapitalization.sentences,
                decoration: const InputDecoration(
                  labelText: 'Descrição (opcional)',
                  prefixIcon: Icon(Icons.info_outline),
                ),
              ),
              const SizedBox(height: 16),
              TextFormField(
                controller: _guestsController,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(
                  labelText: 'Participantes iniciais (opcional)',
                  hintText: 'Ex: Maria, João, Pedro (separados por vírgula)',
                  prefixIcon: Icon(Icons.person_add_alt_1_outlined),
                ),
              ),
              const SizedBox(height: 24),
              FilledButton(
                onPressed: _create,
                style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(vertical: 14),
                ),
                child: const Text('Criar grupo'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
