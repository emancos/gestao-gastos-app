import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/backup/auto_backup_scheduler.dart';
import '../../../core/config/app_info.dart';
import '../../../core/location/location_providers.dart';
import '../../../core/security/personal_vault_service.dart';
import '../../../core/storage/receipt_providers.dart';
import '../../../core/ui/web_desktop_helpers.dart';
import '../../../core/ui/web_desktop_shell.dart';
import '../../dashboard/presentation/dashboard_tab.dart';
import '../../expenses/presentation/personal_expenses_tab.dart';
import '../../groups/presentation/groups_tab.dart';
import '../../notifications/presentation/notification_providers.dart';
import '../../settings/presentation/local_settings_providers.dart';
import 'auth_providers.dart';

class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  static const int _summaryTab = 0;
  static const int _personalTab = 1;
  static const int _groupsTab = 2;

  String _titleFor(int index, String displayName) => switch (index) {
    _summaryTab => 'Resumo Financeiro',
    _personalTab => 'Olá, $displayName',
    _ => 'Meus Grupos',
  };

  Widget? _buildFab(BuildContext context, int selectedIndex) {
    return switch (selectedIndex) {
      _personalTab => FloatingActionButton.extended(
        onPressed: () => openExpenseFormAdaptive(context),
        icon: const Icon(Icons.add),
        label: const Text('Nova despesa'),
      ),
      _groupsTab => FloatingActionButton.extended(
        onPressed: () => _openCreateGroupSheet(context),
        icon: const Icon(Icons.group_add_rounded),
        label: const Text('Novo grupo'),
      ),
      _ => null,
    };
  }

  void _openCreateGroupSheet(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => const CreateGroupSheet(),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Mantém o serviço de fila offline ativo enquanto o usuário estiver logado
    ref.watch(receiptSyncServiceProvider);
    // Resolve endereços pendentes de despesas registradas offline apenas com GPS
    ref.watch(locationAddressSyncServiceProvider);
    // Mantém lembretes e alertas de notificação em dia.
    ref.watch(notificationCoordinatorProvider);
    // Verifica e executa backup automático do Google Drive quando vencido.
    ref.watch(autoBackupCoordinatorProvider);
    // Ao alternar "Ocultar valores", as abas são recriadas para reformatar os valores.
    final hideValues = ref.watch(hideValuesProvider);
    final selectedIndex = ref.watch(homeTabIndexProvider);

    final tabContent = IndexedStack(
      key: ValueKey('tabs_hide_$hideValues'),
      index: selectedIndex,
      children: const [DashboardTab(), PersonalExpensesTab(), GroupsTab()],
    );

    // No Desktop (`>= 1024px`), a Sidebar e Topbar persistentes são fornecidas
    // pelo `WebDesktopShell` (ShellRoute), então aqui renderizamos apenas o conteúdo.
    if (isWebDesktopLayout(context)) {
      return tabContent;
    }

    final pendingSyncCount =
        ref.watch(pendingReceiptSyncCountProvider).value ?? 0;
    final theme = Theme.of(context);
    final appUser = ref.watch(currentAppUserProvider).value;
    final firebaseUser = ref.watch(authStateProvider).value;
    final displayName =
        appUser?.name ?? firebaseUser?.displayName ?? AppInfo.name;

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (selectedIndex == 0)
              Text(
                'Olá, ${displayName.split(' ').first}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            Text(
              selectedIndex == 0
                  ? AppInfo.name
                  : _titleFor(selectedIndex, displayName),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
        actions: [
          if (pendingSyncCount > 0)
            IconButton(
              tooltip: '$pendingSyncCount anexo(s) aguardando sincronização',
              icon: Badge(
                label: Text('$pendingSyncCount'),
                child: const Icon(Icons.cloud_upload_outlined),
              ),
              onPressed: () {
                ref
                    .read(receiptSyncServiceProvider)
                    .syncPending(forceMobileData: true);
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('Sincronizando notas fiscais pendentes...'),
                  ),
                );
              },
            ),
          IconButton(
            tooltip: 'Conferência Mensal',
            icon: const Icon(Icons.fact_check_outlined),
            onPressed: () => context.push('/monthly-conference'),
          ),
          IconButton(
            tooltip: hideValues ? 'Mostrar valores' : 'Ocultar valores',
            icon: Icon(
              hideValues
                  ? Icons.visibility_off_outlined
                  : Icons.visibility_outlined,
            ),
            onPressed: () =>
                ref.read(localSettingsProvider.notifier).toggleHideValues(),
          ),
          IconButton(
            tooltip: 'Configurações',
            icon: const Icon(Icons.settings_outlined),
            onPressed: () => context.push('/settings'),
          ),
          if (kIsWeb)
            IconButton(
              tooltip: 'Sair',
              icon: const Icon(Icons.logout_rounded),
              onPressed: () async {
                PersonalVaultSession.instance.lock();
                await ref.read(authRepositoryProvider).signOut();
              },
            ),
          const SizedBox(width: 4),
        ],
      ),
      body: tabContent,
      floatingActionButton: _buildFab(context, selectedIndex),
      bottomNavigationBar: DecoratedBox(
        decoration: BoxDecoration(
          border: Border(
            top: BorderSide(color: theme.colorScheme.outlineVariant),
          ),
        ),
        child: NavigationBar(
          selectedIndex: selectedIndex,
          onDestinationSelected: (index) =>
              ref.read(homeTabIndexProvider.notifier).select(index),
          destinations: const [
            NavigationDestination(
              icon: Icon(Icons.insights_outlined),
              selectedIcon: Icon(Icons.insights_rounded),
              label: 'Resumo',
            ),
            NavigationDestination(
              icon: Icon(Icons.account_balance_wallet_outlined),
              selectedIcon: Icon(Icons.account_balance_wallet_rounded),
              label: 'Pessoal',
            ),
            NavigationDestination(
              icon: Icon(Icons.groups_outlined),
              selectedIcon: Icon(Icons.groups_rounded),
              label: 'Grupos',
            ),
          ],
        ),
      ),
    );
  }
}
