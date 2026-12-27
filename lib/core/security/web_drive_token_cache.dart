/// Cache em memória (somente sessão atual) do access token OAuth do Google Drive
/// obtido via popup na Web.
///
/// Evita reabrir o popup do Google a cada ação (desbloqueio do Cofre, verificar
/// backup, fazer backup, restaurar) durante o período de validade do token (~50 min).
class WebDriveTokenCache {
  WebDriveTokenCache._();

  static final WebDriveTokenCache instance = WebDriveTokenCache._();

  static const String driveAppDataScope =
      'https://www.googleapis.com/auth/drive.appdata';

  String? _token;
  String? _uid;
  String? _email;
  DateTime? _expiresAt;

  String? get cachedEmail => _email;

  String? getValidToken({String? uid}) {
    final token = _token;
    final expiresAt = _expiresAt;
    if (token == null || token.isEmpty || expiresAt == null) {
      return null;
    }
    if (DateTime.now().isAfter(expiresAt)) {
      clear();
      return null;
    }
    if (uid != null && _uid != null && _uid != uid) {
      clear();
      return null;
    }
    return token;
  }

  void save({
    required String token,
    required String? uid,
    String? email,
    Duration ttl = const Duration(minutes: 50),
  }) {
    if (token.isEmpty) return;
    _token = token;
    _uid = uid;
    _email = email;
    _expiresAt = DateTime.now().add(ttl);
  }

  void clear() {
    _token = null;
    _uid = null;
    _email = null;
    _expiresAt = null;
  }
}
