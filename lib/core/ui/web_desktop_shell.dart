import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../features/auth/presentation/auth_providers.dart';
import '../../features/groups/presentation/groups_tab.dart';
import '../../features/settings/presentation/local_settings_providers.dart';
import '../config/app_info.dart';
import '../security/personal_vault_service.dart';
import '../storage/receipt_providers.dart';
import '../theme/app_theme.dart';
import 'web_desktop_helpers.dart';

/// Índice da aba ativa no `HomeScreen` (0 = Resumo, 1 = Pessoal, 2 = Grupos).
/// Compartilhado com a Sidebar persistente do [WebDesktopShell].
class HomeTabIndexNotifier extends Notifier<int> {
  @override
  int build() => 0;

  void select(int index) => state = index;
}

final homeTabIndexProvider = NotifierProvider<HomeTabIndexNotifier, int>(
  HomeTabIndexNotifier.new,
);

/// Shell persistente para telas largas (`>= 1024px`): mantém a Sidebar fixa à
/// esquerda e a Topbar no topo enquanto todas as rotas internas (`/home`,
/// `/groups/:id`, `/settings`, `/google-drive-backup`, etc.) renderizam apenas
/// na área de conteúdo à direita.
///
/// Em telas menores (`< 1024px`), retorna [child] diretamente sem alterar o
/// comportamento mobile.
class WebDesktopShell extends ConsumerWidget {
  const WebDesktopShell({
    super.key,
    required this.location,
    required this.child,
  });

  final String location;
  final Widget child;

  String _initialsOf(String name) {
    final parts = name
        .trim()
        .split(RegExp(r'\s+'))
        .where((p) => p.isNotEmpty)
        .toList();
    if (parts.isEmpty) return 'CC';
    if (parts.length == 1) {
      return parts.first
          .substring(0, parts.first.length >= 2 ? 2 : 1)
          .toUpperCase();
    }
    return '${parts.first[0]}${parts.last[0]}'.toUpperCase();
  }

  ({String title, String subtitle}) _headerMeta(String path, int tabIndex) {
    if (path.startsWith('/monthly-conference')) {
      return (
        title: 'Conferência Mensal',
        subtitle: 'Confira e marque a quitação de cartões individuais e grupos',
      );
    }
    if (path.startsWith('/groups')) {
      return (
        title: 'Meus Grupos',
        subtitle: 'Despesas compartilhadas e acertos entre membros',
      );
    }
    if (path.startsWith('/google-drive-backup')) {
      return (
        title: 'Backup no Google Drive',
        subtitle: 'Backup e restauração das despesas pessoais na pasta privada',
      );
    }
    if (path.startsWith('/vault-settings')) {
      return (
        title: 'Cofre',
        subtitle: 'Código de recuperação, chave no Google Drive e status do cofre',
      );
    }
    if (path.startsWith('/settings') ||
        path.startsWith('/payment-methods') ||
        path.startsWith('/fixed-expenses') ||
        path.startsWith('/extra-incomes') ||
        path.startsWith('/expense-categories') ||
        path.startsWith('/about')) {
      return (
        title: 'Configurações & Finanças',
        subtitle: 'Preferências financeiras, cartões, categorias e segurança',
      );
    }
    if (path.startsWith('/expense-detail')) {
      return (
        title: 'Detalhes da Despesa',
        subtitle: 'Informações completas, localização e comprovante',
      );
    }
    return switch (tabIndex) {
      0 => (
        title: 'Resumo Financeiro',
        subtitle: 'Visão consolidada do mês financeiro',
      ),
      1 => (
        title: 'Despesas Pessoais',
        subtitle: 'Tabela completa com filtros rápidos e detalhes laterais',
      ),
      _ => (
        title: 'Meus Grupos',
        subtitle: 'Despesas compartilhadas e acertos entre membros',
      ),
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

  void _goToHomeTab(BuildContext context, WidgetRef ref, int index) {
    ref.read(homeTabIndexProvider.notifier).select(index);
    if (location != '/home') {
      context.go('/home');
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!isWebDesktopLayout(context)) {
      return child;
    }

    final theme = Theme.of(context);
    final isDark = theme.brightness == Brightness.dark;
    final selectedTab = ref.watch(homeTabIndexProvider);
    final hideValues = ref.watch(hideValuesProvider);
    final pendingSyncCount =
        ref.watch(pendingReceiptSyncCountProvider).value ?? 0;

    final appUser = ref.watch(currentAppUserProvider).value;
    final firebaseUser = ref.watch(authStateProvider).value;
    final versionInfo = ref.watch(appVersionProvider).value;
    final displayName =
        appUser?.name ?? firebaseUser?.displayName ?? AppInfo.name;
    final userEmail = appUser?.email ?? firebaseUser?.email ?? '';
    final versionSuffix = versionInfo != null ? ' · v${versionInfo.version}' : '';

    final isHome = location == '/home';
    final isGroupsRoute = location.startsWith('/groups');
    final isBackupRoute = location.startsWith('/google-drive-backup');
    final isSettingsRoute =
        location.startsWith('/settings') ||
        location.startsWith('/vault-settings') ||
        location.startsWith('/payment-methods') ||
        location.startsWith('/fixed-expenses') ||
        location.startsWith('/extra-incomes') ||
        location.startsWith('/expense-categories') ||
        location.startsWith('/about');

    final meta = _headerMeta(location, selectedTab);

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
                                  '${kIsWeb ? 'Web' : 'Desktop'}$versionSuffix',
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
                    if ((isHome && selectedTab == 2) || isGroupsRoute) ...[
                      const SizedBox(height: 8),
                      OutlinedButton.icon(
                        onPressed: () => _openCreateGroupSheet(context),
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
                    _ShellNavItem(
                      icon: Icons.insights_outlined,
                      selectedIcon: Icons.insights_rounded,
                      label: 'Resumo Financeiro',
                      selected: isHome && selectedTab == 0,
                      onTap: () => _goToHomeTab(context, ref, 0),
                    ),
                    const SizedBox(height: 4),
                    _ShellNavItem(
                      icon: Icons.account_balance_wallet_outlined,
                      selectedIcon: Icons.account_balance_wallet_rounded,
                      label: 'Despesas Pessoais',
                      selected: isHome && selectedTab == 1,
                      onTap: () => _goToHomeTab(context, ref, 1),
                    ),
                    const SizedBox(height: 4),
                    _ShellNavItem(
                      icon: Icons.groups_outlined,
                      selectedIcon: Icons.groups_rounded,
                      label: 'Meus Grupos',
                      selected: (isHome && selectedTab == 2) || isGroupsRoute,
                      onTap: () => _goToHomeTab(context, ref, 2),
                    ),
                    const SizedBox(height: 4),
                    _ShellNavItem(
                      icon: Icons.fact_check_outlined,
                      selectedIcon: Icons.fact_check_rounded,
                      label: 'Conferência Mensal',
                      selected: location.startsWith('/monthly-conference'),
                      onTap: () => context.go('/monthly-conference'),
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
                    _ShellNavItem(
                      icon: Icons.settings_outlined,
                      selectedIcon: Icons.settings_rounded,
                      label: 'Configurações',
                      selected: isSettingsRoute,
                      onTap: () => context.go('/settings'),
                    ),
                    const SizedBox(height: 4),
                    _ShellNavItem(
                      icon: Icons.cloud_sync_outlined,
                      selectedIcon: Icons.cloud_sync_rounded,
                      label: 'Backup Google Drive',
                      selected: isBackupRoute,
                      onTap: () => context.go('/google-drive-backup'),
                    ),
                    if (kIsWeb) ...[
                      const SizedBox(height: 4),
                      _ShellNavItem(
                        icon: Icons.verified_user_outlined,
                        selectedIcon: Icons.verified_user_rounded,
                        label: 'Cofre',
                        selected: location.startsWith('/vault-settings'),
                        onTap: () => context.go('/vault-settings'),
                      ),
                    ],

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

          // ── Área Principal (Topbar + Conteúdo da rota ativa) ──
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
                              meta.title,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            Text(
                              meta.subtitle,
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
                      if (kIsWeb) ...[
                        const SizedBox(width: 8),
                        OutlinedButton.icon(
                          onPressed: () async {
                            PersonalVaultSession.instance.lock();
                            await ref.read(authRepositoryProvider).signOut();
                          },
                          icon: const Icon(Icons.logout_rounded, size: 17),
                          label: const Text(
                            'Sair',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                Expanded(child: child),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _ShellNavItem extends StatelessWidget {
  const _ShellNavItem({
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
