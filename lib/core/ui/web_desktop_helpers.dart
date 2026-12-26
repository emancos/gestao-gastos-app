import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../features/expenses/presentation/expense_form_screen.dart';

/// Largura mínima (px) para ativar o layout Web/Desktop estilo SaaS
/// (Sidebar fixa, Dashboard em Grid, Tabela + Master-Detail e Side Drawer).
const double kWebDesktopBreakpoint = 1024;

/// Retorna `true` quando a janela tem largura de desktop (`>= 1024px`).
bool isWebDesktopLayout(BuildContext context) {
  return MediaQuery.sizeOf(context).width >= kWebDesktopBreakpoint;
}

/// Abre [child] em um Drawer lateral direito sobreposto (estilo SaaS),
/// mantendo o contexto da tela principal visível ao fundo.
Future<T?> showRightSideDrawer<T>({
  required BuildContext context,
  required Widget child,
  double width = 540,
}) {
  final theme = Theme.of(context);
  return showGeneralDialog<T>(
    context: context,
    barrierDismissible: true,
    barrierLabel: 'Fechar painel',
    barrierColor: Colors.black.withValues(alpha: 0.45),
    transitionDuration: const Duration(milliseconds: 220),
    pageBuilder: (dialogContext, animation, secondaryAnimation) {
      final maxW = MediaQuery.sizeOf(dialogContext).width * 0.92;
      final effectiveWidth = width > maxW ? maxW : width;
      return Align(
        alignment: Alignment.centerRight,
        child: Material(
          elevation: 16,
          color: theme.colorScheme.surface,
          borderRadius: const BorderRadius.horizontal(
            left: Radius.circular(20),
          ),
          clipBehavior: Clip.antiAlias,
          child: SizedBox(
            width: effectiveWidth,
            height: double.infinity,
            child: child,
          ),
        ),
      );
    },
    transitionBuilder: (dialogContext, animation, secondaryAnimation, panel) {
      final curved = CurvedAnimation(
        parent: animation,
        curve: Curves.easeOutCubic,
        reverseCurve: Curves.easeInCubic,
      );
      return SlideTransition(
        position: Tween<Offset>(
          begin: const Offset(1, 0),
          end: Offset.zero,
        ).animate(curved),
        child: panel,
      );
    },
  );
}

/// Abre o formulário de despesa em Side Drawer no Desktop (`>= 1024px`)
/// ou navega em tela cheia via GoRouter no celular.
Future<void> openExpenseFormAdaptive(
  BuildContext context, {
  ExpenseFormArgs args = const ExpenseFormArgs(),
}) async {
  if (isWebDesktopLayout(context)) {
    await showRightSideDrawer<void>(
      context: context,
      width: 560,
      child: ExpenseFormScreen(group: args.group, existing: args.existing),
    );
    return;
  }
  await context.push('/expense-form', extra: args);
}

/// Abre um painel de detalhamento do Dashboard de forma adaptativa:
/// - Desktop (`>= 1024px`): Drawer lateral direito (`showRightSideDrawer`).
/// - Celular (`< 1024px`): Bottom Sheet modal (`showModalBottomSheet`).
Future<T?> showDashboardDetailPanel<T>({
  required BuildContext context,
  required WidgetBuilder builder,
  double desktopWidth = 480,
  bool showDragHandle = true,
}) {
  if (isWebDesktopLayout(context)) {
    return showRightSideDrawer<T>(
      context: context,
      width: desktopWidth,
      child: SafeArea(child: Builder(builder: builder)),
    );
  }
  return showModalBottomSheet<T>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    showDragHandle: showDragHandle,
    builder: builder,
  );
}
