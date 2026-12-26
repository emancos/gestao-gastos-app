import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/backup/auto_backup_scheduler.dart';
import '../../../core/config/app_info.dart';
import '../../../core/location/location_providers.dart';
import '../../../core/storage/receipt_providers.dart';
import '../../../core/theme/app_theme.dart';
import '../../../core/ui/web_desktop_helpers.dart';
import '../../dashboard/presentation/dashboard_tab.dart';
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

  String _desktopTitleFor(int index) => switch (index) {
    _summaryTab => 'Resumo Financeiro',
    _personalTab => 'Despesas Pessoais',
    _ => 'Meus Grupos',
  };

  String _desktopSubtitleFor(int index) => switch (index) {
    _summaryTab => 'Visão consolidada do mês financeiro',
    _personalTab => 'Tabela completa com filtros rápidos e detalhes laterais',
    _ => 'Despesas compartilhadas e acertos entre membros',
  };

  Widget? _buildFab() {
    return switch (_selectedIndex) {
      _personalTab => FloatingActionButton.extended(
        onPressed: () => openExpenseFormAdaptive(context),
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

  String _initialsOf(String name) {
    final parts = name
        .trim()
        .split(RegExp(r'\s+'))
        .where((p) => p.isNotEmpty)
        .toList();
    if (parts.isEmpty) return 'CC';
    if (parts.length == 1) {
      return parts.first.substring(0, parts.first.length >= 2 ? 2 : 1).toUpperCase();
    }
    return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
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
    final isDesktop = isWebDesktopLayout(context);
    final appUser = ref.watch(currentAppUserProvider).value;
    final firebaseUser = ref.watch(authStateProvider).value;
    final displayName =
        appUser?.name ?? firebaseUser?.displayName ?? AppInfo.name;
    final userEmail = appUser?.email ?? firebaseUser?.email ?? '';

    final tabContent = IndexedStack(
      key: ValueKey('tabs_hide_$hideValues'),
      index: _selectedIndex,
      children: const [DashboardTab(), PersonalExpensesTab(), GroupsTab()],
    );

    if (isDesktop) {
      return _buildDesktopShell(
        context: context,
        theme: theme,
        displayName: displayName,
        userEmail: userEmail,
        hideValues: hideValues,
        pendingSyncCount: pendingSyncCount,
        tabContent: tabContent,
      );
    }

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
      body: tabContent,
      floatingActionButton: _buildFab(),
      bottomNavigationBar: DecoratedBox(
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

  Widget _buildDesktopShell({
    required BuildContext context,
    required ThemeData theme,
    required String displayName,
    required String userEmail,
    required bool hideValues,
    required int pendingSyncCount,
    required Widget tabContent,
  }) {
    final isDark = theme.brightness == Brightness.dark;

    return Scaffold(
      body: Row(
        children: [
          // ── Sidebar fixa (estilo aplicação Web / SaaS) ──
          Container(
            width: 256,
            decoration: BoxDecoration(
              color: theme.colorScheme.surface,
              border: Border(
                right: BorderSide(color: theme.colorScheme.outlineVariant),
              ),
            ),
            child: SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(14, 18, 14, 14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Branding
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 6),
                      child: Row(
                        children: [
                          Container(
                            width: 38,
                            height: 38,
                            decoration: BoxDecoration(
                              gradient: AppTheme.heroGradient(theme.brightness),
                              borderRadius: BorderRadius.circular(11),
                            ),
                            alignment: Alignment.center,
                            child: const Text(
                              'CC',
                              style: TextStyle(
                                color: Colors.white,
                                fontWeight: FontWeight.w800,
                                fontSize: 15,
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  AppInfo.name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.titleMedium?.copyWith(
                                    fontWeight: FontWeight.w800,
                                  ),
                                ),
                                Text(
                                  kIsWeb ? 'Web Dashboard' : 'Desktop',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    color: theme.colorScheme.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 16),

                    // Ação primária
                    FilledButton.icon(
                      onPressed: () => openExpenseFormAdaptive(context),
                      style: FilledButton.styleFrom(
                        padding: const EdgeInsets.symmetric(vertical: 13),
                      ),
                      icon: const Icon(Icons.add_rounded, size: 20),
                      label: const Text(
                        'Nova despesa',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    if (_selectedIndex == _groupsTab) ...[
                      const SizedBox(height: 8),
                      OutlinedButton.icon(
                        onPressed: _openCreateGroupSheet,
                        style: OutlinedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 11),
                        ),
                        icon: const Icon(Icons.group_add_rounded, size: 18),
                        label: const Text(
                          'Novo grupo',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                    const SizedBox(height: 18),

                    // Navegação Principal
                    Padding(
                      padding: const EdgeInsets.fromLTRB(10, 0, 10, 6),
                      child: Text(
                        'PRINCIPAL',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.7,
                        ),
                      ),
                    ),
                    _DesktopNavItem(
                      icon: Icons.insights_outlined,
                      selectedIcon: Icons.insights_rounded,
                      label: 'Resumo Financeiro',
                      selected: _selectedIndex == _summaryTab,
                      onTap: () => setState(() => _selectedIndex = _summaryTab),
                    ),
                    const SizedBox(height: 4),
                    _DesktopNavItem(
                      icon: Icons.account_balance_wallet_outlined,
                      selectedIcon: Icons.account_balance_wallet_rounded,
                      label: 'Despesas Pessoais',
                      selected: _selectedIndex == _personalTab,
                      onTap: () =>
                          setState(() => _selectedIndex = _personalTab),
                    ),
                    const SizedBox(height: 4),
                    _DesktopNavItem(
                      icon: Icons.groups_outlined,
                      selectedIcon: Icons.groups_rounded,
                      label: 'Meus Grupos',
                      selected: _selectedIndex == _groupsTab,
                      onTap: () => setState(() => _selectedIndex = _groupsTab),
                    ),
                    const SizedBox(height: 18),

                    // Sistema
                    Padding(
                      padding: const EdgeInsets.fromLTRB(10, 0, 10, 6),
                      child: Text(
                        'SISTEMA',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: theme.colorScheme.onSurfaceVariant,
                          fontWeight: FontWeight.w800,
                          letterSpacing: 0.7,
                        ),
                      ),
                    ),
                    _DesktopNavItem(
                      icon: Icons.settings_outlined,
                      selectedIcon: Icons.settings_rounded,
                      label: 'Configurações',
                      selected: false,
                      onTap: () => context.push('/settings'),
                    ),
                    const SizedBox(height: 4),
                    _DesktopNavItem(
                      icon: Icons.cloud_sync_outlined,
                      selectedIcon: Icons.cloud_sync_rounded,
                      label: 'Backup Google Drive',
                      selected: false,
                      onTap: () => context.push('/google-drive-backup'),
                    ),

                    const Spacer(),

                    // Rodapé com perfil do usuário
                    Divider(
                      height: 20,
                      color: theme.colorScheme.outlineVariant,
                    ),
                    Container(
                      padding: const EdgeInsets.all(10),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.surfaceContainerHighest
                            .withValues(alpha: 0.55),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        children: [
                          CircleAvatar(
                            radius: 17,
                            backgroundColor: theme.colorScheme.primary,
                            foregroundColor: theme.colorScheme.onPrimary,
                            child: Text(
                              _initialsOf(displayName),
                              style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  displayName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                                if (userEmail.isNotEmpty)
                                  Text(
                                    userEmail,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.labelSmall?.copyWith(
                                      color: theme.colorScheme.onSurfaceVariant,
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),

          // ── Área Principal (Topbar + Conteúdo) ──
          Expanded(
            child: Column(
              children: [
                Container(
                  height: 64,
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.surface,
                    border: Border(
                      bottom: BorderSide(
                        color: theme.colorScheme.outlineVariant,
                      ),
                    ),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _desktopTitleFor(_selectedIndex),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            Text(
                              _desktopSubtitleFor(_selectedIndex),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: theme.colorScheme.onSurfaceVariant,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 12),
                      if (pendingSyncCount > 0) ...[
                        IconButton(
                          tooltip:
                              '$pendingSyncCount anexo(s) aguardando sincronização',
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
                                content: Text(
                                  'Sincronizando notas fiscais pendentes...',
                                ),
                              ),
                            );
                          },
                        ),
                        const SizedBox(width: 6),
                      ],
                      OutlinedButton.icon(
                        onPressed: () => ref
                            .read(localSettingsProvider.notifier)
                            .toggleHideValues(),
                        icon: Icon(
                          hideValues
                              ? Icons.visibility_off_outlined
                              : Icons.visibility_outlined,
                          size: 17,
                        ),
                        label: Text(
                          hideValues ? 'Mostrar valores' : 'Ocultar valores',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton.icon(
                        onPressed: () => ref
                            .read(themeModeProvider.notifier)
                            .setThemeMode(
                              isDark ? ThemeMode.light : ThemeMode.dark,
                            ),
                        icon: Icon(
                          isDark
                              ? Icons.light_mode_outlined
                              : Icons.dark_mode_outlined,
                          size: 17,
                        ),
                        label: Text(
                          isDark ? 'Claro' : 'Escuro',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                ),
                Expanded(child: tabContent),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _DesktopNavItem extends StatelessWidget {
  const _DesktopNavItem({
    required this.icon,
    required this.selectedIcon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final IconData selectedIcon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final fg = selected
        ? theme.colorScheme.primary
        : theme.colorScheme.onSurfaceVariant;

    return Material(
      color: selected
          ? theme.colorScheme.primary.withValues(alpha: 0.12)
          : Colors.transparent,
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              Icon(selected ? selectedIcon : icon, size: 20, color: fg),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: fg,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
