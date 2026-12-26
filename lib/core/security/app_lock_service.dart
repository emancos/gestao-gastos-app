import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:local_auth/local_auth.dart';

/// Encapsula a autenticação do aparelho (biometria ou PIN/padrão/senha de
/// tela de bloqueio) usada pelo bloqueio do app.
///
/// Nunca lança exceção: em plataformas sem suporte (ex: Web, Linux desktop) ou
/// em qualquer falha, devolve `false`.
class AppLockService {
  AppLockService({LocalAuthentication? auth})
    : _auth = auth ?? LocalAuthentication();

  final LocalAuthentication _auth;

  /// `true` se o aparelho tem biometria cadastrada ou bloqueio de tela.
  Future<bool> isSupported() async {
    if (kIsWeb) return false;
    try {
      return await _auth.isDeviceSupported();
    } catch (_) {
      return false;
    }
  }

  /// Abre o diálogo do sistema e devolve `true` se o usuário se autenticou.
  Future<bool> authenticate({required String reason}) async {
    if (kIsWeb) return false;
    try {
      return await _auth.authenticate(localizedReason: reason);
    } catch (_) {
      return false;
    }
  }
}
