import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../core/security/app_lock_service.dart';
import '../../settings/presentation/local_settings_providers.dart';

final appLockServiceProvider = Provider<AppLockService>((ref) {
  return AppLockService();
});

/// Se o aparelho oferece biometria ou bloqueio de tela para proteger o app.
final appLockSupportedProvider = FutureProvider<bool>((ref) {
  return ref.watch(appLockServiceProvider).isSupported();
});

/// Estado do bloqueio: `true` = app bloqueado (cobrindo o conteúdo).
///
/// - Na abertura do app, já começa bloqueado se a preferência estiver ligada.
/// - Ao voltar do segundo plano, bloqueia se ficou fora por [gracePeriod] ou mais.
class AppLockController extends Notifier<bool> {
  /// Tempo fora do app tolerado antes de pedir autenticação de novo.
  static const Duration gracePeriod = Duration(seconds: 30);

  DateTime? _backgroundedAt;
  bool _busy = false;

  @override
  bool build() => ref.read(localSettingsProvider).appLockEnabled;

  bool get _enabled => ref.read(localSettingsProvider).appLockEnabled;

  /// Chamado quando o app vai para segundo plano.
  void onBackgrounded() {
    // Durante o diálogo de biometria o app pode "pausar": ignora.
    if (_busy) return;
    _backgroundedAt ??= DateTime.now();
  }

  /// Chamado quando o app volta ao primeiro plano.
  void onResumed() {
    final since = _backgroundedAt;
    _backgroundedAt = null;
    if (_busy || since == null || !_enabled) return;

    if (DateTime.now().difference(since) >= gracePeriod) {
      state = true;
    }
  }

  /// Confirma a identidade sem alterar o estado de bloqueio
  /// (usado para ligar/desligar a preferência nas Configurações).
  Future<bool> verify(String reason) async {
    if (_busy) return false;
    _busy = true;
    try {
      return await ref
          .read(appLockServiceProvider)
          .authenticate(reason: reason);
    } finally {
      _busy = false;
      _backgroundedAt = null;
    }
  }

  /// Tenta desbloquear o app. Devolve `true` em caso de sucesso.
  Future<bool> unlock() async {
    final ok = await verify('Desbloqueie para acessar suas finanças');
    if (ok) state = false;
    return ok;
  }

  /// Remove o bloqueio sem autenticar (ex: usuário saiu da conta).
  void release() {
    state = false;
  }
}

final appLockControllerProvider = NotifierProvider<AppLockController, bool>(
  AppLockController.new,
);
