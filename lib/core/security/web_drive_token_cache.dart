import 'package:google_sign_in/google_sign_in.dart';

/// Cache em memória (somente sessão atual) do access token OAuth do Google Drive
/// e da conta Google autenticada (Web e Mobile).
///
/// Evita reabrir o popup/seletor de contas do Google a cada ação (desbloqueio
/// do Cofre, verificar backup, fazer backup, restaurar) durante o período de
/// validade do token (~50 min).
class WebDriveTokenCache {
  WebDriveTokenCache._();

  static final WebDriveTokenCache instance = WebDriveTokenCache._();

  static const String driveAppDataScope =
      'https://www.googleapis.com/auth/drive.appdata';

  String? _token;
  String? _uid;
  String? _email;
  DateTime? _expiresAt;
  GoogleSignInAccount? _account;

  String? get cachedEmail => _email;

  String? getValidToken({String? uid}) {
    final token = _token;
    final expiresAt = _expiresAt;
    if (token == null || token.isEmpty || expiresAt == null) {
      return null;
    }
    if (DateTime.now().isAfter(expiresAt)) {
      _token = null;
      _expiresAt = null;
      return null;
    }
    if (uid != null && _uid != null && _uid != uid) {
      clear();
      return null;
    }
    return token;
  }

  GoogleSignInAccount? getAccount({String? uid}) {
    if (uid != null && _uid != null && _uid != uid) {
      clear();
      return null;
    }
    return _account;
  }

  void saveAccount(GoogleSignInAccount account, {String? uid}) {
    _account = account;
    _uid = uid ?? _uid;
    _email = account.email;
  }

  void save({
    required String token,
    required String? uid,
    String? email,
    GoogleSignInAccount? account,
    Duration ttl = const Duration(minutes: 50),
  }) {
    if (token.isEmpty) return;
    _token = token;
    _uid = uid;
    _email = email ?? account?.email ?? _email;
    if (account != null) {
      _account = account;
    }
    _expiresAt = DateTime.now().add(ttl);
  }

  void clear() {
    _token = null;
    _uid = null;
    _email = null;
    _expiresAt = null;
    _account = null;
  }
}
