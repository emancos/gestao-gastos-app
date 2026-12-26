import 'dart:async';

import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../features/auth/presentation/home_screen.dart';
import '../../features/auth/presentation/login_screen.dart';
import '../../features/auth/presentation/register_screen.dart';
import '../../features/expenses/domain/expense.dart';
import '../../features/expenses/presentation/expense_detail_screen.dart';
import '../../features/expenses/presentation/expense_form_screen.dart';
import '../../features/expenses/presentation/receipt_viewer_screen.dart';
import '../../features/finance/presentation/extra_incomes_screen.dart';
import '../../features/finance/presentation/fixed_expenses_screen.dart';
import '../../features/settings/presentation/about_screen.dart';
import '../../features/settings/presentation/expense_categories_screen.dart';
import '../../features/settings/presentation/google_drive_backup_screen.dart';
import '../../features/settings/presentation/settings_screen.dart';
import '../ui/web_desktop_shell.dart';
import '../../features/groups/presentation/group_detail_screen.dart';
import '../../features/payment_methods/presentation/group_payment_methods_screen.dart';
import '../../features/payment_methods/presentation/payment_methods_screen.dart';
import '../../features/security/presentation/vault_gate.dart';

final appRouterProvider = Provider<GoRouter>((ref) {
  final auth = FirebaseAuth.instance;
  final refreshListenable = _GoRouterRefreshStream(auth.authStateChanges());

  final router = GoRouter(
    initialLocation: '/home',
    refreshListenable: refreshListenable,
    redirect: (context, state) {
      final isLoggedIn = auth.currentUser != null;
      final isAuthRoute =
          state.matchedLocation == '/login' ||
          state.matchedLocation == '/register';

      if (!isLoggedIn && !isAuthRoute) {
        return '/login';
      }
      if (isLoggedIn && isAuthRoute) {
        return '/home';
      }
      return null;
    },
    routes: [
      GoRoute(path: '/login', builder: (context, state) => const LoginScreen()),
      GoRoute(
        path: '/register',
        builder: (context, state) => const RegisterScreen(),
      ),
      ShellRoute(
        builder: (context, state, child) => VaultGate(
          child: WebDesktopShell(location: state.uri.path, child: child),
        ),
        routes: [
          GoRoute(
            path: '/home',
            builder: (context, state) => const HomeScreen(),
          ),
          GoRoute(
            path: '/vault-settings',
            builder: (context, state) => const VaultSettingsScreen(),
          ),
          GoRoute(
            path: '/payment-methods',
            builder: (context, state) => const PaymentMethodsScreen(),
          ),
          GoRoute(
            path: '/fixed-expenses',
            builder: (context, state) => const FixedExpensesScreen(),
          ),
          GoRoute(
            path: '/settings',
            builder: (context, state) => const SettingsScreen(),
          ),
          GoRoute(
            path: '/google-drive-backup',
            builder: (context, state) => const GoogleDriveBackupScreen(),
          ),
          GoRoute(
            path: '/expense-categories',
            builder: (context, state) => const ExpenseCategoriesScreen(),
          ),
          GoRoute(
            path: '/about',
            builder: (context, state) => const AboutScreen(),
          ),
          GoRoute(
            path: '/extra-incomes',
            builder: (context, state) {
              // `extra` opcional: DateTime do mês que deve abrir selecionado.
              final initialMonth = state.extra as DateTime?;
              return ExtraIncomesScreen(initialMonth: initialMonth);
            },
          ),
          GoRoute(
            path: '/groups/:groupId',
            builder: (context, state) =>
                GroupDetailScreen(groupId: state.pathParameters['groupId']!),
          ),
          GoRoute(
            path: '/groups/:groupId/payment-methods',
            builder: (context, state) => GroupPaymentMethodsScreen(
              groupId: state.pathParameters['groupId']!,
            ),
          ),
          GoRoute(
            path: '/expense-detail',
            builder: (context, state) {
              final args = state.extra as ExpenseDetailArgs;
              return ExpenseDetailScreen(args: args);
            },
          ),
          GoRoute(
            path: '/expense-form',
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
