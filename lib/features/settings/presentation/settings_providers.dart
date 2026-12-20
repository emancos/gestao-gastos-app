import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../auth/presentation/auth_providers.dart';
import '../../expenses/domain/custom_expense_category.dart';
import '../data/settings_repository.dart';
import '../domain/app_settings.dart';

final settingsRepositoryProvider = Provider<SettingsRepository>((ref) {
  return SettingsRepository();
});

/// Observa as configurações sincronizadas do usuário logado.
final appSettingsStreamProvider = StreamProvider<AppSettings>((ref) {
  final user = ref.watch(authStateProvider).value;
  if (user == null) return Stream.value(const AppSettings());

  return ref.watch(settingsRepositoryProvider).watchSettings(user.uid);
});

/// Configurações atuais, sempre disponíveis (padrão enquanto carrega ou em erro).
/// Use este provider na UI e nos cálculos; ele nunca bloqueia a tela.
final appSettingsProvider = Provider<AppSettings>((ref) {
  return ref.watch(appSettingsStreamProvider).value ?? const AppSettings();
});

/// Lista completa de categorias de despesa (padrão + personalizadas do usuário).
final expenseCategoryOptionsProvider = Provider<List<ExpenseCategoryOption>>((
  ref,
) {
  final custom = ref.watch(
    appSettingsProvider.select((s) => s.customCategories),
  );
  return ExpenseCategoryOption.buildAll(custom);
});

/// Controlador para alterar as configurações.
///
/// Uso: `ref.read(appSettingsControllerProvider.notifier)
///         .update((s) => s.copyWith(commitmentAlertPercent: 90));`
class AppSettingsController extends Notifier<void> {
  @override
  void build() {}

  void update(AppSettings Function(AppSettings current) change) {
    final user = ref.read(authStateProvider).value;
    if (user == null) return;

    final current = ref.read(appSettingsProvider);
    ref
        .read(settingsRepositoryProvider)
        .saveSettings(userId: user.uid, settings: change(current));
  }

  void addCustomCategory(CustomExpenseCategory category) {
    update(
      (s) => s.copyWith(
        customCategories: [...s.customCategories, category],
      ),
    );
  }

  void updateCustomCategory(CustomExpenseCategory category) {
    update(
      (s) => s.copyWith(
        customCategories: [
          for (final item in s.customCategories)
            if (item.id == category.id) category else item,
        ],
      ),
    );
  }

  void removeCustomCategory(String categoryId) {
    update((s) {
      final updatedList = s.customCategories
          .where((c) => c.id != categoryId)
          .toList();
      final shouldClearDefault = s.defaultCustomCategoryId == categoryId;
      return s.copyWith(
        customCategories: updatedList,
        clearDefaultCustomCategory: shouldClearDefault,
      );
    });
  }
}

final appSettingsControllerProvider =
    NotifierProvider<AppSettingsController, void>(AppSettingsController.new);