import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/auth/presentation/home_screen.dart';
import '../../features/auth/presentation/login_screen.dart';
import '../../features/auth/presentation/register_screen.dart';
import '../../features/dashboard/presentation/monthly_conference_screen.dart';
import '../../features/expenses/domain/expense.dart';
import '../../features/expenses/presentation/expense_detail_screen.dart';
import '../../features/expenses/presentation/expense_form_screen.dart';
import '../../features/expenses/presentation/receipt_viewer_screen.dart';
import '../../features/finance/presentation/extra_incomes_screen.dart';
import '../../features/finance/presentation/fixed_expenses_screen.dart';
import '../../features/legal/presentation/legal_document_screen.dart';
import '../../features/settings/presentation/about_screen.dart';
import '../../features/settings/presentation/expense_categories_screen.dart';
import '../../features/settings/presentation/google_drive_backup_screen.dart';
import '../../features/settings/presentation/settings_screen.dart';
import '../ui/web_desktop_shell.dart';
import '../../features/groups/presentation/group_detail_screen.dart';
import '../../features/payment_methods/presentation/group_payment_methods_screen.dart';
import '../../features/payment_methods/presentation/payment_methods_screen.dart';
import '../../features/security/presentation/vault_gate.dart';

final _rootNavigatorKey = GlobalKey<NavigatorState>();
final _shellNavigatorKey = GlobalKey<NavigatorState>();

final appRouterProvider = Provider<GoRouter>((ref) {
  final auth = FirebaseAuth.instance;
  final refreshListenable = _GoRouterRefreshStream(auth.authStateChanges());

  final router = GoRouter(
    navigatorKey: _rootNavigatorKey,
    initialLocation: '/home',
    refreshListenable: refreshListenable,
    redirect: (context, state) {
      final isLoggedIn = auth.currentUser != null;
      final isAuthRoute =
          state.matchedLocation == '/login' ||
          state.matchedLocation == '/register';
      final isPublicRoute =
          state.matchedLocation == '/privacy' ||
          state.matchedLocation == '/terms';

      if (isPublicRoute) {
        return null;
      }
      if (!isLoggedIn && !isAuthRoute) {
        return '/login';
      }
      if (isLoggedIn && isAuthRoute) {
        return '/home';
      }
      return null;
    },
    routes: [
      GoRoute(
        path: '/login',
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) => const LoginScreen(),
      ),
      GoRoute(
        path: '/register',
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) => const RegisterScreen(),
      ),
      GoRoute(
        path: '/privacy',
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) => const PrivacyPolicyScreen(),
      ),
      GoRoute(
        path: '/terms',
        parentNavigatorKey: _rootNavigatorKey,
        builder: (context, state) => const TermsOfServiceScreen(),
      ),
      ShellRoute(
        navigatorKey: _shellNavigatorKey,
        builder: (context, state, child) => VaultGate(
          child: WebDesktopShell(location: state.uri.path, child: child),
        ),
        routes: [
          GoRoute(
            path: '/home',
            parentNavigatorKey: _shellNavigatorKey,
            builder: (context, state) => const HomeScreen(),
          ),
          GoRoute(
            path: '/monthly-conference',
            parentNavigatorKey: _shellNavigatorKey,
            builder: (context, state) => MonthlyConferenceScreen(
              initialMonth: state.extra as DateTime?,
            ),
          ),
          GoRoute(
            path: '/vault-settings',
            parentNavigatorKey: _shellNavigatorKey,
            builder: (context, state) => const VaultSettingsScreen(),
          ),
          GoRoute(
            path: '/payment-methods',
            parentNavigatorKey: _shellNavigatorKey,
            builder: (context, state) => const PaymentMethodsScreen(),
          ),
          GoRoute(
            path: '/fixed-expenses',
            parentNavigatorKey: _shellNavigatorKey,
            builder: (context, state) => const FixedExpensesScreen(),
          ),
          GoRoute(
            path: '/settings',
            parentNavigatorKey: _shellNavigatorKey,
            builder: (context, state) => const SettingsScreen(),
          ),
          GoRoute(
            path: '/google-drive-backup',
            parentNavigatorKey: _shellNavigatorKey,
            builder: (context, state) => const GoogleDriveBackupScreen(),
          ),
          GoRoute(
            path: '/expense-categories',
            parentNavigatorKey: _shellNavigatorKey,
            builder: (context, state) => const ExpenseCategoriesScreen(),
          ),
          GoRoute(
            path: '/about',
            parentNavigatorKey: _shellNavigatorKey,
            builder: (context, state) => const AboutScreen(),
          ),
          GoRoute(
            path: '/extra-incomes',
            parentNavigatorKey: _shellNavigatorKey,
            builder: (context, state) {
              // `extra` opcional: DateTime do mês que deve abrir selecionado.
              final initialMonth = state.extra as DateTime?;
              return ExtraIncomesScreen(initialMonth: initialMonth);
            },
          ),
          GoRoute(
            path: '/groups/:groupId',
            parentNavigatorKey: _shellNavigatorKey,
            builder: (context, state) =>
                GroupDetailScreen(groupId: state.pathParameters['groupId']!),
          ),
          GoRoute(
            path: '/groups/:groupId/payment-methods',
            parentNavigatorKey: _shellNavigatorKey,
            builder: (context, state) => GroupPaymentMethodsScreen(
              groupId: state.pathParameters['groupId']!,
            ),
          ),
          GoRoute(
            path: '/expense-detail',
            parentNavigatorKey: _shellNavigatorKey,
            builder: (context, state) {
              final args = state.extra as ExpenseDetailArgs;
              return ExpenseDetailScreen(args: args);
            },
          ),
          GoRoute(
            path: '/expense-form',
            parentNavigatorKey: _shellNavigatorKey,
            builder: (context, state) {
              final args = state.extra as ExpenseFormArgs?;
              return ExpenseFormScreen(
                group: args?.group,
                existing: args?.existing,
              );
            },
          ),
          GoRoute(
            path: '/receipt-viewer',
            parentNavigatorKey: _shellNavigatorKey,
            builder: (context, state) {
              final expense = state.extra as Expense;
              return ReceiptViewerScreen(expense: expense);
            },
          ),
        ],
      ),
    ],
  );

  ref.onDispose(() {
    refreshListenable.dispose();
    router.dispose();
  });

  return router;
});

class _GoRouterRefreshStream extends ChangeNotifier {
  _GoRouterRefreshStream(Stream<dynamic> stream) {
    _subscription = stream.asBroadcastStream().listen((_) => notifyListeners());
  }

  late final StreamSubscription<dynamic> _subscription;

  @override
  void dispose() {
    _subscription.cancel();
    super.dispose();
  }
}
