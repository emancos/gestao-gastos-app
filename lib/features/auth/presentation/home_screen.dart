import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/backup/auto_backup_scheduler.dart';
import '../../../core/config/app_info.dart';
import '../../../core/location/location_providers.dart';
import '../../../core/storage/receipt_providers.dart';
import '../../dashboard/presentation/dashboard_tab.dart';
import '../../expenses/presentation/expense_form_screen.dart';
import '../../expenses/presentation/personal_expenses_tab.dart';
import '../../groups/presentation/groups_tab.dart';
import '../../notifications/presentation/notification_providers.dart';
import '../../settings/presentation/local_settings_providers.dart';
import 'auth_providers.dart';

class HomeScreen extends ConsumerStatefulWidget {
  const HomeScreen({super.key});

  @override
  ConsumerState<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends ConsumerState<HomeScreen> {
  // 0 = Resumo, 1 = Pessoal, 2 = Grupos
  int _selectedIndex = 0;

  static const int _summaryTab = 0;
  static const int _personalTab = 1;
  static const int _groupsTab = 2;

  String _titleFor(int index, String displayName) => switch (index) {
    _summaryTab => 'Resumo Financeiro',
    _personalTab => 'Olá, $displayName',
    _ => 'Meus Grupos',
  };

  Widget? _buildFab() {
    return switch (_selectedIndex) {
      _personalTab => FloatingActionButton.extended(
        onPressed: () =>
            context.push('/expense-form', extra: const ExpenseFormArgs()),
        icon: const Icon(Icons.add),
        label: const Text('Nova despesa'),
      ),
      _groupsTab => FloatingActionButton.extended(
        onPressed: _openCreateGroupSheet,
        icon: const Icon(Icons.group_add_rounded),
        label: const Text('Novo grupo'),
      ),
      _ => null,
    };
  }

  void _openCreateGroupSheet() {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (_) => const CreateGroupSheet(),
    );
  }

  @override
  Widget build(BuildContext context) {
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
    final pendingSyncCount =
        ref.watch(pendingReceiptSyncCountProvider).value ?? 0;

    final theme = Theme.of(context);
    final screenWidth = MediaQuery.sizeOf(context).width;
    final useRail = screenWidth >= 900;
    final extendRail = screenWidth >= 1140;
    final appUser = ref.watch(currentAppUserProvider).value;
    final firebaseUser = ref.watch(authStateProvider).value;
    final displayName =
        appUser?.name ?? firebaseUser?.displayName ?? AppInfo.name;

    final tabContent = IndexedStack(
      key: ValueKey('tabs_hide_$hideValues'),
      index: _selectedIndex,
      children: const [DashboardTab(), PersonalExpensesTab(), GroupsTab()],
    );

    return Scaffold(
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            if (_selectedIndex == 0)
              Text(
                'Olá, ${displayName.split(' ').first}',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            Text(
              _selectedIndex == 0
                  ? AppInfo.name
                  : _titleFor(_selectedIndex, displayName),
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
          const SizedBox(width: 4),
        ],
      ),
      body: useRail
          ? Row(
              children: [
                NavigationRail(
                  selectedIndex: _selectedIndex,
                  extended: extendRail,
                  minExtendedWidth: 210,
                  labelType: extendRail
                      ? NavigationRailLabelType.none
                      : NavigationRailLabelType.all,
                  onDestinationSelected: (index) =>
                      setState(() => _selectedIndex = index),
                  destinations: const [
                    NavigationRailDestination(
                      icon: Icon(Icons.insights_outlined),
                      selectedIcon: Icon(Icons.insights_rounded),
                      label: Text('Resumo'),
                    ),
                    NavigationRailDestination(
                      icon: Icon(Icons.account_balance_wallet_outlined),
                      selectedIcon: Icon(Icons.account_balance_wallet_rounded),
                      label: Text('Pessoal'),
                    ),
                    NavigationRailDestination(
                      icon: Icon(Icons.groups_outlined),
                      selectedIcon: Icon(Icons.groups_rounded),
                      label: Text('Grupos'),
                    ),
                  ],
                ),
                VerticalDivider(
                  width: 1,
                  thickness: 1,
                  color: theme.colorScheme.outlineVariant,
                ),
                Expanded(child: tabContent),
              ],
            )
          : tabContent,
      floatingActionButton: _buildFab(),
      bottomNavigationBar: useRail
          ? null
          : DecoratedBox(
              decoration: BoxDecoration(
                border: Border(
                  top: BorderSide(color: theme.colorScheme.outlineVariant),
                ),
              ),
              child: NavigationBar(
                selectedIndex: _selectedIndex,
                onDestinationSelected: (index) =>
                    setState(() => _selectedIndex = index),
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
