import 'dart:async';
import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:workmanager/workmanager.dart';

import '../../features/settings/presentation/local_settings_providers.dart';
import '../../firebase_options.dart';
import 'google_drive_backup_service.dart';

/// Frequência de backup automático no Google Drive (estilo WhatsApp).
enum AutoBackupFrequency {
  off,
  daily,
  weekly,
  monthly;

  String get label => switch (this) {
    AutoBackupFrequency.off => 'Desativado (somente manual)',
    AutoBackupFrequency.daily => 'Diariamente',
    AutoBackupFrequency.weekly => 'Semanalmente',
    AutoBackupFrequency.monthly => 'Mensalmente',
  };

  String get shortLabel => switch (this) {
    AutoBackupFrequency.off => 'Desativado',
    AutoBackupFrequency.daily => 'Diário',
    AutoBackupFrequency.weekly => 'Semanal',
    AutoBackupFrequency.monthly => 'Mensal',
  };

  Duration? get interval => switch (this) {
    AutoBackupFrequency.off => null,
    AutoBackupFrequency.daily => const Duration(hours: 24),
    AutoBackupFrequency.weekly => const Duration(days: 7),
    AutoBackupFrequency.monthly => const Duration(days: 30),
  };

  static AutoBackupFrequency fromName(String? value) {
    return AutoBackupFrequency.values.firstWhere(
      (f) => f.name == value,
      orElse: () => AutoBackupFrequency.off,
    );
  }
}

/// Estado persistido da configuração e última execução do backup automático.
class AutoBackupSettings {
  const AutoBackupSettings({
    this.frequency = AutoBackupFrequency.off,
    this.wifiOnly = true,
    this.lastBackupAt,
    this.lastStatus,
    this.lastError,
  });

  final AutoBackupFrequency frequency;
  final bool wifiOnly;
  final DateTime? lastBackupAt;

  /// Valores esperados: `success`, `needs_reauth`, `error`, ou `null`.
  final String? lastStatus;
  final String? lastError;

  bool get isEnabled => frequency != AutoBackupFrequency.off;

  DateTime? get nextScheduledAt {
    final interval = frequency.interval;
    if (interval == null) return null;
    if (lastBackupAt == null) return DateTime.now();
    return lastBackupAt!.add(interval);
  }

  /// Retorna `true` se o backup automático estiver ativo e o intervalo
  /// configurado já tiver sido atingido em relação a [now].
  bool isDue(DateTime now) {
    final interval = frequency.interval;
    if (interval == null) return false;
    if (lastBackupAt == null) return true;
    return !now.isBefore(lastBackupAt!.add(interval));
  }

  AutoBackupSettings copyWith({
    AutoBackupFrequency? frequency,
    bool? wifiOnly,
    DateTime? lastBackupAt,
    String? lastStatus,
    String? lastError,
    bool clearLastError = false,
  }) {
    return AutoBackupSettings(
      frequency: frequency ?? this.frequency,
      wifiOnly: wifiOnly ?? this.wifiOnly,
      lastBackupAt: lastBackupAt ?? this.lastBackupAt,
      lastStatus: lastStatus ?? this.lastStatus,
      lastError: clearLastError ? null : (lastError ?? this.lastError),
    );
  }
}

/// Nome único da tarefa periódica no Android WorkManager.
const String kAutoBackupUniqueTaskName = 'contacerta.auto_drive_backup';
const String kAutoBackupTaskName = 'contacertaAutoDriveBackupTask';

class _AutoBackupPrefsKeys {
  static const frequency = 'backup.auto.frequency';
  static const wifiOnly = 'backup.auto.wifi_only';
  static const lastBackupAtMs = 'backup.auto.last_backup_at_ms';
  static const lastStatus = 'backup.auto.last_status';
  static const lastError = 'backup.auto.last_error';
}

/// Lê as configurações do backup automático direto do [SharedPreferences].
AutoBackupSettings readAutoBackupSettings(SharedPreferences prefs) {
  final lastMs = prefs.getInt(_AutoBackupPrefsKeys.lastBackupAtMs);
  return AutoBackupSettings(
    frequency: AutoBackupFrequency.fromName(
      prefs.getString(_AutoBackupPrefsKeys.frequency),
    ),
    wifiOnly: prefs.getBool(_AutoBackupPrefsKeys.wifiOnly) ?? true,
    lastBackupAt: lastMs != null
        ? DateTime.fromMillisecondsSinceEpoch(lastMs)
        : null,
    lastStatus: prefs.getString(_AutoBackupPrefsKeys.lastStatus),
    lastError: prefs.getString(_AutoBackupPrefsKeys.lastError),
  );
}

Future<void> writeAutoBackupSettings(
  SharedPreferences prefs,
  AutoBackupSettings settings,
) async {
  await prefs.setString(_AutoBackupPrefsKeys.frequency, settings.frequency.name);
  await prefs.setBool(_AutoBackupPrefsKeys.wifiOnly, settings.wifiOnly);
  if (settings.lastBackupAt != null) {
    await prefs.setInt(
      _AutoBackupPrefsKeys.lastBackupAtMs,
      settings.lastBackupAt!.millisecondsSinceEpoch,
    );
  }
  if (settings.lastStatus != null) {
    await prefs.setString(_AutoBackupPrefsKeys.lastStatus, settings.lastStatus!);
  }
  if (settings.lastError != null && settings.lastError!.isNotEmpty) {
    await prefs.setString(_AutoBackupPrefsKeys.lastError, settings.lastError!);
  } else {
    await prefs.remove(_AutoBackupPrefsKeys.lastError);
  }
}

/// Dispatcher executado pelo Android WorkManager em um isolate em segundo plano.
@pragma('vm:entry-point')
void autoBackupCallbackDispatcher() {
  Workmanager().executeTask((taskName, inputData) async {
    WidgetsFlutterBinding.ensureInitialized();
    try {
      if (Firebase.apps.isEmpty) {
        await Firebase.initializeApp(
          options: DefaultFirebaseOptions.currentPlatform,
        );
      }
      if (!kIsWeb) {
        await GoogleSignIn.instance.initialize();
      }

      final prefs = await SharedPreferences.getInstance();
      final result = await runAutoBackupIfDue(prefs: prefs);
      // Retorna true mesmo quando adiado (ex.: não venceu ainda ou precisa reautorizar)
      // para evitar loop agressivo de retries do WorkManager.
      return result != AutoBackupRunOutcome.transientFailure;
    } catch (_) {
      return false;
    }
  });
}

enum AutoBackupRunOutcome {
  skipped,
  succeeded,
  needsReauth,
  transientFailure,
}

bool _isUnmeteredNetwork(List<ConnectivityResult> results) {
  return results.contains(ConnectivityResult.wifi) ||
      results.contains(ConnectivityResult.ethernet);
}

/// Executa o backup silencioso no Google Drive caso esteja habilitado,
/// vencido, com usuário logado e rede compatível.
Future<AutoBackupRunOutcome> runAutoBackupIfDue({
  required SharedPreferences prefs,
  GoogleDriveBackupService? backupService,
  Connectivity? connectivity,
  FirebaseAuth? auth,
  DateTime? now,
}) async {
  if (kIsWeb) return AutoBackupRunOutcome.skipped;

  final currentNow = now ?? DateTime.now();
  final settings = readAutoBackupSettings(prefs);
  if (!settings.isDue(currentNow)) {
    return AutoBackupRunOutcome.skipped;
  }

  final firebaseAuth = auth ?? FirebaseAuth.instance;
  if (firebaseAuth.currentUser == null) {
    return AutoBackupRunOutcome.skipped;
  }

  final net = connectivity ?? Connectivity();
  final results = await net.checkConnectivity();
  final hasNetwork = results.any((r) => r != ConnectivityResult.none);
  if (!hasNetwork) {
    return AutoBackupRunOutcome.skipped;
  }
  if (settings.wifiOnly && !_isUnmeteredNetwork(results)) {
    return AutoBackupRunOutcome.skipped;
  }

  final service = backupService ?? GoogleDriveBackupService();
  try {
    final meta = await service.createBackup(silent: true);
    await writeAutoBackupSettings(
      prefs,
      settings.copyWith(
        lastBackupAt: meta.modifiedTime,
        lastStatus: 'success',
        clearLastError: true,
      ),
    );
    return AutoBackupRunOutcome.succeeded;
  } on DriveBackupException catch (e) {
    final msg = e.message;
    final needsReauth =
        msg.contains('reautorizada') ||
        msg.contains('Permissão do Google Drive');
    await writeAutoBackupSettings(
      prefs,
      settings.copyWith(
        lastStatus: needsReauth ? 'needs_reauth' : 'error',
        lastError: msg,
      ),
    );
    return needsReauth
        ? AutoBackupRunOutcome.needsReauth
        : AutoBackupRunOutcome.transientFailure;
  } catch (e) {
    await writeAutoBackupSettings(
      prefs,
      settings.copyWith(
        lastStatus: 'error',
        lastError: '$e',
      ),
    );
    return AutoBackupRunOutcome.transientFailure;
  }
}

/// Registra ou cancela o agendamento periódico no Android WorkManager.
class AutoBackupScheduler {
  static bool get supportsBackgroundService => !kIsWeb && Platform.isAndroid;

  static Future<void> initializeBackgroundWorker() async {
    if (!supportsBackgroundService) return;
    await Workmanager().initialize(autoBackupCallbackDispatcher);
  }

  static Future<void> syncSchedule(AutoBackupSettings settings) async {
    if (!supportsBackgroundService) return;

    if (!settings.isEnabled) {
      await Workmanager().cancelByUniqueName(kAutoBackupUniqueTaskName);
      return;
    }

    // No Android WorkManager o intervalo mínimo é 15 min; para Diário/Semanal/Mensal
    // agendamos uma checagem periódica (24h para diário, ou 24h com verificação de `isDue`
    // para semanal/mensal, garantindo resiliência a reinicializações do sistema).
    final workerFrequency = switch (settings.frequency) {
      AutoBackupFrequency.daily => const Duration(hours: 24),
      AutoBackupFrequency.weekly => const Duration(hours: 24),
      AutoBackupFrequency.monthly => const Duration(hours: 24),
      AutoBackupFrequency.off => const Duration(hours: 24),
    };

    await Workmanager().registerPeriodicTask(
      kAutoBackupUniqueTaskName,
      kAutoBackupTaskName,
      frequency: workerFrequency,
      existingWorkPolicy: ExistingPeriodicWorkPolicy.replace,
      constraints: Constraints(
        networkType: settings.wifiOnly
            ? NetworkType.unmetered
            : NetworkType.connected,
        requiresBatteryNotLow: true,
      ),
    );
  }
}

/// Controlador Riverpod das configurações do backup automático no Google Drive.
class AutoBackupSettingsController extends Notifier<AutoBackupSettings> {
  late SharedPreferences _prefs;

  @override
  AutoBackupSettings build() {
    _prefs = ref.watch(sharedPreferencesProvider);
    return readAutoBackupSettings(_prefs);
  }

  Future<void> setFrequency(AutoBackupFrequency frequency) async {
    final updated = state.copyWith(frequency: frequency, clearLastError: true);
    state = updated;
    await writeAutoBackupSettings(_prefs, updated);
    await AutoBackupScheduler.syncSchedule(updated);
  }

  Future<void> setWifiOnly(bool wifiOnly) async {
    final updated = state.copyWith(wifiOnly: wifiOnly);
    state = updated;
    await writeAutoBackupSettings(_prefs, updated);
    await AutoBackupScheduler.syncSchedule(updated);
  }

  Future<void> recordManualBackupSuccess(DateTime timestamp) async {
    final updated = state.copyWith(
      lastBackupAt: timestamp,
      lastStatus: 'success',
      clearLastError: true,
    );
    state = updated;
    await writeAutoBackupSettings(_prefs, updated);
  }

  void refreshFromDisk() {
    state = readAutoBackupSettings(_prefs);
  }
}

final autoBackupSettingsProvider =
    NotifierProvider<AutoBackupSettingsController, AutoBackupSettings>(
      AutoBackupSettingsController.new,
    );

/// Coordenador em foreground: garante que, se o backup agendado já venceu
/// (ex.: restrição de bateria do fabricante no Android), ele rode silenciosamente
/// assim que o usuário abrir o app com rede compatível.
class AutoBackupCoordinator {
  AutoBackupCoordinator(this._ref);

  final Ref _ref;
  bool _running = false;
  StreamSubscription<List<ConnectivityResult>>? _connectivitySub;

  void start() {
    if (kIsWeb) return;
    unawaited(checkAndRunIfDue());
    _connectivitySub = Connectivity().onConnectivityChanged.listen((results) {
      final hasNetwork = results.any((r) => r != ConnectivityResult.none);
      if (hasNetwork) {
        unawaited(checkAndRunIfDue());
      }
    });
  }

  Future<void> checkAndRunIfDue() async {
    if (_running || kIsWeb) return;
    _running = true;
    try {
      final prefs = _ref.read(sharedPreferencesProvider);
      final outcome = await runAutoBackupIfDue(prefs: prefs);
      if (outcome != AutoBackupRunOutcome.skipped) {
        _ref.read(autoBackupSettingsProvider.notifier).refreshFromDisk();
      }
    } finally {
      _running = false;
    }
  }

  void dispose() {
    _connectivitySub?.cancel();
  }
}

final autoBackupCoordinatorProvider = Provider<AutoBackupCoordinator>((ref) {
  final coordinator = AutoBackupCoordinator(ref)..start();
  ref.onDispose(coordinator.dispose);
  return coordinator;
});
