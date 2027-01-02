import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/ui/web_desktop_helpers.dart';
import '../../auth/presentation/auth_providers.dart';
import '../../expenses/presentation/expense_providers.dart';
import '../../payment_methods/presentation/payment_method_providers.dart';
import '../data/group_repository.dart';
import '../domain/group.dart';
import '../domain/group_member_transfer.dart';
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
          decoration: const InputDecoration(
            labelText: 'Código de convite do grupo',
            hintText: 'Cole o código completo compartilhado',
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
      final userName = appUser?.name ?? authUser.displayName ?? 'Usuário';
      final groupId = await ref
          .read(groupRepositoryProvider)
          .joinGroupByCode(
            inviteCode: codeController.text,
            userId: authUser.uid,
            userName: userName,
            userEmail: appUser?.email ?? authUser.email ?? '',
          );

      // Força reavaliação imediata dos streams do grupo com a chave recém-salva
      ref.invalidate(groupExpensesProvider(groupId));
      ref.invalidate(groupPaymentMethodsProvider(groupId));

      if (context.mounted) {
        await _maybeOfferGuestReplacement(
          context: context,
          ref: ref,
          groupId: groupId,
          userId: authUser.uid,
          userName: userName,
        );
      }

      if (context.mounted) {
        if (isWebDesktopLayout(context)) {
          context.go('/groups/$groupId');
        } else {
          context.push('/groups/$groupId');
        }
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

  /// Se o grupo recém-ingressado tiver participantes convidados manuais
  /// (`isGuest == true`), pergunta se o usuário já estava cadastrado
  /// manualmente (ex.: "Raquel" -> "Raquel Costa") para substituir e transferir
  /// automaticamente todas as contas antigas.
  Future<void> _maybeOfferGuestReplacement({
    required BuildContext context,
    required WidgetRef ref,
    required String groupId,
    required String userId,
    required String userName,
  }) async {
    Group? group;
    try {
      group = await ref
          .read(groupRepositoryProvider)
          .watchGroup(groupId)
          .first
          .timeout(const Duration(seconds: 4));
    } catch (_) {
      return;
    }

    if (group == null || !context.mounted) return;
    final guests = group.guestMembers;
    if (guests.isEmpty) return;

    final suggested = GroupMemberTransferHelper.findSuggestedGuestMatch(
      userName: userName,
      guests: guests,
    );

    final orderedGuests = <GroupMember>[
      ?suggested,
      ...guests.where((g) => g.id != suggested?.id),
    ];

    final chosenGuest = await showDialog<GroupMember?>(
      context: context,
      builder: (dialogContext) {
        final theme = Theme.of(dialogContext);
        return AlertDialog(
          title: const Text('Você já estava neste grupo?'),
          content: SizedBox(
            width: 380,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Se você já havia sido adicionado(a) manualmente, selecione seu nome abaixo para substituir o convidado e vincular todas as contas à sua conta ($userName).',
                  style: theme.textTheme.bodyMedium,
                ),
                const SizedBox(height: 12),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxHeight: 240),
                  child: ListView.separated(
                    shrinkWrap: true,
                    itemCount: orderedGuests.length,
                    separatorBuilder: (_, _) => const Divider(height: 1),
                    itemBuilder: (_, index) {
                      final guest = orderedGuests[index];
                      final isSuggested = guest.id == suggested?.id;
                      return ListTile(
                        contentPadding: const EdgeInsets.symmetric(
                          horizontal: 6,
                        ),
                        leading: Icon(
                          isSuggested
                              ? Icons.auto_awesome_rounded
                              : Icons.person_outline_rounded,
                          color: isSuggested ? theme.colorScheme.primary : null,
                        ),
                        title: Text(guest.name),
                        subtitle: isSuggested
                            ? const Text('Sugestão pelo seu nome')
                            : const Text('Participante manual'),
                        trailing: const Icon(Icons.swap_horiz_rounded),
                        onTap: () => Navigator.pop(dialogContext, guest),
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, null),
              child: const Text('Não, sou novo participante'),
            ),
          ],
        );
      },
    );

    if (chosenGuest == null || !context.mounted) return;

    try {
      final result = await ref
          .read(groupRepositoryProvider)
          .mergeGuestIntoMember(
            groupId: groupId,
            guestId: chosenGuest.id,
            targetMemberId: userId,
            targetMemberName: userName,
            actorUserId: userId,
          );
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '"${chosenGuest.name}" substituído por "$userName" (${result.expensesUpdated} despesa(s) transferida(s)).',
            ),
          ),
        );
      }
    } catch (e) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Não foi possível vincular as contas agora: $e'),
          ),
        );
      }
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
        return Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 96),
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
                  ...groups.map((group) {
                    final members = group.sortedMembers;
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Card(
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          onTap: () {
                            if (isWebDesktopLayout(context)) {
                              context.go('/groups/${group.id}');
                            } else {
                              context.push('/groups/${group.id}');
                            }
                          },
                          child: Padding(
                            padding: const EdgeInsets.all(16),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Container(
                                      width: 44,
                                      height: 44,
                                      decoration: BoxDecoration(
                                        color:
                                            theme.colorScheme.primaryContainer,
                                        borderRadius: BorderRadius.circular(14),
                                      ),
                                      child: Icon(
                                        Icons.groups_rounded,
                                        color: theme
                                            .colorScheme
                                            .onPrimaryContainer,
                                      ),
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            group.name,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: theme.textTheme.titleSmall
                                                ?.copyWith(
                                                  fontWeight: FontWeight.w700,
                                                ),
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            '${members.length} ${members.length == 1 ? 'membro' : 'membros'} • Código: ${group.inviteCode}',
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: theme.textTheme.bodySmall
                                                ?.copyWith(
                                                  color: theme
                                                      .colorScheme
                                                      .onSurfaceVariant,
                                                ),
                                          ),
                                        ],
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    _MemberAvatarStack(
                                      names: members
                                          .map((m) => m.name)
                                          .toList(),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 12),
                                Divider(
                                  height: 1,
                                  color: theme.colorScheme.outlineVariant,
                                ),
                                const SizedBox(height: 10),
                                Row(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    Expanded(
                                      child: Text(
                                        group.description?.trim().isNotEmpty ==
                                                true
                                            ? group.description!.trim()
                                            : 'Toque para ver despesas e acertos',
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: theme.textTheme.bodySmall
                                            ?.copyWith(
                                              color: theme
                                                  .colorScheme
                                                  .onSurfaceVariant,
                                            ),
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        Text(
                                          'Abrir',
                                          style: theme.textTheme.labelMedium
                                              ?.copyWith(
                                                color:
                                                    theme.colorScheme.primary,
                                                fontWeight: FontWeight.w700,
                                              ),
                                        ),
                                        Icon(
                                          Icons.chevron_right_rounded,
                                          size: 18,
                                          color: theme.colorScheme.primary,
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    );
                  }),
              ],
            ),
          ),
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
    if (isWebDesktopLayout(context)) {
      context.go('/groups/$groupId');
    } else {
      context.push('/groups/$groupId');
    }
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

class _MemberAvatarStack extends StatelessWidget {
  const _MemberAvatarStack({required this.names});

  final List<String> names;

  static const List<Color> _palette = [
    Color(0xFF1D4ED8),
    Color(0xFF059669),
    Color(0xFF7C3AED),
    Color(0xFFD97706),
    Color(0xFFDB2777),
  ];

  @override
  Widget build(BuildContext context) {
    if (names.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final visible = names.take(3).toList();
    final extra = names.length - visible.length;
    final totalCircles = visible.length + (extra > 0 ? 1 : 0);
    const double size = 26;
    const double overlap = 18;
    final width = size + (totalCircles - 1) * overlap;

    return SizedBox(
      width: width,
      height: size,
      child: Stack(
        children: [
          for (var i = 0; i < visible.length; i++)
            Positioned(
              left: i * overlap,
              child: Container(
                width: size,
                height: size,
                decoration: BoxDecoration(
                  color: _palette[i % _palette.length],
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: theme.colorScheme.surface,
                    width: 2,
                  ),
                ),
                alignment: Alignment.center,
                child: Text(
                  visible[i].trim().isNotEmpty
                      ? visible[i].trim()[0].toUpperCase()
                      : '?',
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
          if (extra > 0)
            Positioned(
              left: visible.length * overlap,
              child: Container(
                width: size,
                height: size,
                decoration: BoxDecoration(
                  color: theme.colorScheme.surfaceContainerHighest,
                  shape: BoxShape.circle,
                  border: Border.all(
                    color: theme.colorScheme.surface,
                    width: 2,
                  ),
                ),
                alignment: Alignment.center,
                child: Text(
                  '+$extra',
                  style: TextStyle(
                    color: theme.colorScheme.onSurfaceVariant,
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
