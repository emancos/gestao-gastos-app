import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../../core/utils/currency_utils.dart';
import '../domain/local_settings.dart';

/// Instância de `SharedPreferences`, criada no `main()` e injetada via
/// `ProviderScope(overrides: ...)`.
final sharedPreferencesProvider = Provider<SharedPreferences>((ref) {
  throw UnimplementedError(
    'sharedPreferencesProvider precisa ser sobrescrito no main().',
  );
});

/// Gerencia as preferências locais do aparelho, gravando cada alteração
/// no `shared_preferences`.
class LocalSettingsController extends Notifier<LocalSettings> {
  static const _hideValuesKey = 'settings.hide_values';
  static const _appLockKey = 'settings.app_lock_enabled';
  static const _wifiOnlyKey = 'settings.upload_wifi_only';
  static const _receiptQualityKey = 'settings.receipt_quality';
  static const _dateFormatKey = 'settings.date_format';

  late SharedPreferences _prefs;

  @override
  LocalSettings build() {
    _prefs = ref.watch(sharedPreferencesProvider);

    final loaded = const LocalSettings().copyWith(
      hideValues: _prefs.getBool(_hideValuesKey),
      appLockEnabled: _prefs.getBool(_appLockKey),
      uploadOnWifiOnly: _prefs.getBool(_wifiOnlyKey),
      receiptQuality: _prefs.getInt(_receiptQualityKey),
      dateFormat: _prefs.containsKey(_dateFormatKey)
          ? DateFormatOption.fromName(_prefs.getString(_dateFormatKey))
          : null,
    );

    CurrencyUtils.hideValues = loaded.hideValues;
    return loaded;
  }

  void setHideValues(bool value) {
    CurrencyUtils.hideValues = value;
    state = state.copyWith(hideValues: value);
    _prefs.setBool(_hideValuesKey, value);
  }

  void toggleHideValues() => setHideValues(!state.hideValues);

  void setAppLockEnabled(bool value) {
    state = state.copyWith(appLockEnabled: value);
    _prefs.setBool(_appLockKey, value);
  }

  void setUploadOnWifiOnly(bool value) {
    state = state.copyWith(uploadOnWifiOnly: value);
    _prefs.setBool(_wifiOnlyKey, value);
  }

  void setReceiptQuality(int value) {
    state = state.copyWith(receiptQuality: value);
    _prefs.setInt(_receiptQualityKey, state.receiptQuality);
  }

  void setDateFormat(DateFormatOption value) {
    state = state.copyWith(dateFormat: value);
    _prefs.setString(_dateFormatKey, value.name);
  }
}

final localSettingsProvider =
    NotifierProvider<LocalSettingsController, LocalSettings>(
      LocalSettingsController.new,
    );

/// Atalho: apenas o estado "ocultar valores", para widgets que só dependem dele.
final hideValuesProvider = Provider<bool>((ref) {
  return ref.watch(localSettingsProvider.select((s) => s.hideValues));
});

/// Guarda localmente as chaves dos avisos de dívidas em grupo dispensados
/// temporariamente pelo usuário (enquanto faltam mais dias que a antecedência).
class DismissedGroupDebtAlertsNotifier extends Notifier<Set<String>> {
  static const _storageKey = 'settings.dismissed_group_debt_alerts';

  late SharedPreferences _prefs;

  @override
  Set<String> build() {
    _prefs = ref.watch(sharedPreferencesProvider);
    final saved = _prefs.getStringList(_storageKey) ?? const <String>[];
    return saved.toSet();
  }

  void dismissAll(Iterable<String> keys) {
    final next = {...state, ...keys};
    state = next;
    _prefs.setStringList(_storageKey, next.toList(growable: false));
  }

  void restoreAll(Iterable<String> keys) {
    final next = state.difference(keys.toSet());
    state = next;
    _prefs.setStringList(_storageKey, next.toList(growable: false));
  }
}

final dismissedGroupDebtAlertsProvider =
    NotifierProvider<DismissedGroupDebtAlertsNotifier, Set<String>>(
      DismissedGroupDebtAlertsNotifier.new,
    );

/// Guarda localmente os meses (`YYYY-MM`) cujo banner de mês 100% quitado
/// ("Exibindo próximo mês") foi fechado pelo usuário no seletor do Dashboard.
class DismissedSettledBannerNotifier extends Notifier<Set<String>> {
  static const _storageKey = 'settings.dismissed_settled_banners';

  late SharedPreferences _prefs;

  @override
  Set<String> build() {
    _prefs = ref.watch(sharedPreferencesProvider);
    final saved = _prefs.getStringList(_storageKey) ?? const <String>[];
    return saved.toSet();
  }

  void dismissMonth(String monthKey) {
    final next = {...state, monthKey};
    state = next;
    _prefs.setStringList(_storageKey, next.toList(growable: false));
  }
}

final dismissedSettledBannerMonthsProvider =
    NotifierProvider<DismissedSettledBannerNotifier, Set<String>>(
      DismissedSettledBannerNotifier.new,
    );
