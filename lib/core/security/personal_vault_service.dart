import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cryptography/cryptography.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:http/http.dart' as http;

import 'web_drive_token_cache.dart';

class VaultException implements Exception {
  const VaultException(this.message);
  final String message;

  @override
  String toString() => message;
}

/// Metadados públicos do Cofre salvos em `users/<uid>.vault`.
/// Nunca contêm a DEK em claro — apenas `keyCheck`, metadados e (opcionalmente)
/// a DEK embrulhada com a senha do usuário (`wrappedDek`).
class VaultMetadata {
  const VaultMetadata({
    required this.enabled,
    this.keyCheck,
    this.wrappedDek,
    this.hasDriveBackup = false,
    this.migratedAt,
    this.version = 1,
  });

  final bool enabled;
  final Map<String, dynamic>? keyCheck;
  final Map<String, dynamic>? wrappedDek;
  final bool hasDriveBackup;
  final DateTime? migratedAt;
  final int version;

  bool get hasPassword => wrappedDek != null;

  factory VaultMetadata.fromMap(Map<String, dynamic>? map) {
    if (map == null) return const VaultMetadata(enabled: false);
    final migrated = map['migratedAt'];
    final rawKeyCheck = map['keyCheck'];
    final rawWrappedDek = map['wrappedDek'];
    return VaultMetadata(
      enabled: map['enabled'] == true,
      keyCheck: rawKeyCheck is Map
          ? Map<String, dynamic>.from(rawKeyCheck)
          : null,
      wrappedDek: rawWrappedDek is Map
          ? Map<String, dynamic>.from(rawWrappedDek)
          : null,
      hasDriveBackup: map['hasDriveBackup'] == true,
      migratedAt: migrated is Timestamp ? migrated.toDate() : null,
      version: (map['version'] as num?)?.toInt() ?? 1,
    );
  }

  Map<String, dynamic> toMap() => {
    'enabled': enabled,
    'version': version,
    if (keyCheck != null) 'keyCheck': keyCheck,
    if (wrappedDek != null) 'wrappedDek': wrappedDek,
    'hasDriveBackup': hasDriveBackup,
    if (migratedAt != null) 'migratedAt': Timestamp.fromDate(migratedAt!),
  };
}

/// Motor criptográfico Zero-Knowledge do ContaCerta (AES-256-GCM + PBKDF2-HMAC-SHA256).
/// 100% compatível com Android, iOS, Desktop e Flutter Web.
class PersonalVaultCrypto {
  PersonalVaultCrypto._();

  static final AesGcm _aesGcm = AesGcm.with256bits();
  static final Random _secureRandom = Random.secure();

  static const int _dekLength = 32; // 256 bits
  static const int _nonceLength = 12; // 96 bits (padrão GCM)
  static const int _macLength = 16; // 128 bits
  static const int _saltLength = 16; // 128 bits
  static const int _pbkdf2Iterations = 120000;
  static const String _keyCheckPlaintext = 'CONTACERTA_VAULT_V1_OK';

  /// Cabeçalho mágico para identificar recibos binários cifrados no OCI.
  static final Uint8List _bytesMagic = Uint8List.fromList(
    utf8.encode('CCENC1'),
  );

  /// Gera uma nova chave de dados (DEK) aleatória de 256 bits.
  static Uint8List generateDek() {
    return Uint8List.fromList(
      List<int>.generate(_dekLength, (_) => _secureRandom.nextInt(256)),
    );
  }

  static Uint8List _randomBytes(int length) {
    return Uint8List.fromList(
      List<int>.generate(length, (_) => _secureRandom.nextInt(256)),
    );
  }

  /// Formata a DEK (32 bytes) em um código de recuperação legível (blocos de 4 hex).
  static String formatRecoveryCode(Uint8List dek) {
    final hex = dek
        .map((b) => b.toRadixString(16).padLeft(2, '0').toUpperCase())
        .join();
    final parts = <String>[];
    for (var i = 0; i < hex.length; i += 4) {
      parts.add(hex.substring(i, i + 4));
    }
    return parts.join('-');
  }

  /// Faz parse do código de recuperação (aceita com ou sem hífens/espaços).
  static Uint8List parseRecoveryCode(String input) {
    final clean = input.replaceAll(RegExp(r'[^0-9a-fA-F]'), '');
    if (clean.length != _dekLength * 2) {
      throw const VaultException(
        'Código de recuperação inválido. Deve conter 64 caracteres hexadecimais.',
      );
    }
    final bytes = Uint8List(_dekLength);
    for (var i = 0; i < _dekLength; i++) {
      bytes[i] = int.parse(clean.substring(i * 2, i * 2 + 2), radix: 16);
    }
    return bytes;
  }

  /// Codifica valores Firestore (`Timestamp`, `DateTime`) para JSON puro.
  static dynamic _encodeValue(dynamic value) {
    if (value is Timestamp) {
      return {'__ts': value.millisecondsSinceEpoch};
    }
    if (value is DateTime) {
      return {'__ts': value.millisecondsSinceEpoch};
    }
    if (value is Map) {
      return {
        for (final entry in value.entries)
          entry.key.toString(): _encodeValue(entry.value),
      };
    }
    if (value is List) {
      return value.map(_encodeValue).toList(growable: false);
    }
    return value;
  }

  /// Reconstrói `Timestamp` a partir do JSON descriptografado.
  static dynamic _decodeValue(dynamic value) {
    if (value is Map) {
      if (value.length == 1 && value.containsKey('__ts')) {
        final ms = (value['__ts'] as num?)?.toInt();
        if (ms != null) {
          return Timestamp.fromMillisecondsSinceEpoch(ms);
        }
      }
      return <String, dynamic>{
        for (final entry in value.entries)
          entry.key.toString(): _decodeValue(entry.value),
      };
    }
    if (value is List) {
      return value.map(_decodeValue).toList(growable: false);
    }
    return value;
  }

  /// Cifra um mapa JSON (ex.: campos sensíveis de uma despesa) com AES-256-GCM.
  static Future<Map<String, dynamic>> encryptJsonMap(
    Map<String, dynamic> plain,
    Uint8List dek,
  ) async {
    final jsonBytes = utf8.encode(jsonEncode(_encodeValue(plain)));
    final nonce = _randomBytes(_nonceLength);
    final secretBox = await _aesGcm.encrypt(
      jsonBytes,
      secretKey: SecretKey(dek),
      nonce: nonce,
    );
    return {
      'n': base64Encode(secretBox.nonce),
      'c': base64Encode(secretBox.cipherText),
      'm': base64Encode(secretBox.mac.bytes),
    };
  }

  /// Descriptografa um envelope `{n, c, m}` de volta para o mapa Firestore original.
  static Future<Map<String, dynamic>> decryptJsonMap(
    Map<String, dynamic> enc,
    Uint8List dek,
  ) async {
    try {
      final nonce = base64Decode(enc['n'] as String);
      final cipherText = base64Decode(enc['c'] as String);
      final mac = Mac(base64Decode(enc['m'] as String));
      final clearBytes = await _aesGcm.decrypt(
        SecretBox(cipherText, nonce: nonce, mac: mac),
        secretKey: SecretKey(dek),
      );
      final decoded = jsonDecode(utf8.decode(clearBytes));
      return (_decodeValue(decoded) as Map).cast<String, dynamic>();
    } on SecretBoxAuthenticationError {
      throw const VaultException(
        'Chave de criptografia inválida para descriptografar este registro.',
      );
    } catch (e) {
      if (e is VaultException) rethrow;
      throw VaultException('Falha ao descriptografar dados: $e');
    }
  }

  /// Cria um envelope de verificação (`keyCheck`) para validar a DEK ao desbloquear.
  static Future<Map<String, dynamic>> createKeyCheck(Uint8List dek) {
    return encryptJsonMap({'check': _keyCheckPlaintext}, dek);
  }

  /// Verifica se [dek] descriptografa corretamente [keyCheck].
  static Future<bool> verifyKeyCheck(
    Map<String, dynamic> keyCheck,
    Uint8List dek,
  ) async {
    try {
      final plain = await decryptJsonMap(keyCheck, dek);
      return plain['check'] == _keyCheckPlaintext;
    } catch (_) {
      return false;
    }
  }

  /// Embrulha a DEK usando uma senha escolhida pelo usuário (PBKDF2 + AES-256-GCM).
  static Future<Map<String, dynamic>> wrapDekWithPassword({
    required Uint8List dek,
    required String password,
  }) async {
    final trimmed = password.trim();
    if (trimmed.length < 6) {
      throw const VaultException(
        'A senha do cofre deve ter pelo menos 6 caracteres.',
      );
    }
    final salt = _randomBytes(_saltLength);
    final pbkdf2 = Pbkdf2(
      macAlgorithm: Hmac.sha256(),
      iterations: _pbkdf2Iterations,
      bits: 256,
    );
    final kek = await pbkdf2.deriveKeyFromPassword(
      password: trimmed,
      nonce: salt,
    );
    final nonce = _randomBytes(_nonceLength);
    final box = await _aesGcm.encrypt(dek, secretKey: kek, nonce: nonce);
    return {
      'v': 1,
      'iter': _pbkdf2Iterations,
      'salt': base64Encode(salt),
      'n': base64Encode(box.nonce),
      'c': base64Encode(box.cipherText),
      'm': base64Encode(box.mac.bytes),
    };
  }

  /// Desembrulha a DEK a partir da senha do usuário.
  static Future<Uint8List> unwrapDekWithPassword({
    required Map<String, dynamic> wrapped,
    required String password,
  }) async {
    try {
      final iter = (wrapped['iter'] as num?)?.toInt() ?? _pbkdf2Iterations;
      final salt = base64Decode(wrapped['salt'] as String);
      final nonce = base64Decode(wrapped['n'] as String);
      final cipherText = base64Decode(wrapped['c'] as String);
      final mac = Mac(base64Decode(wrapped['m'] as String));

      final pbkdf2 = Pbkdf2(
        macAlgorithm: Hmac.sha256(),
        iterations: iter,
        bits: 256,
      );
      final kek = await pbkdf2.deriveKeyFromPassword(
        password: password.trim(),
        nonce: salt,
      );
      final dekBytes = await _aesGcm.decrypt(
        SecretBox(cipherText, nonce: nonce, mac: mac),
        secretKey: kek,
      );
      return Uint8List.fromList(dekBytes);
    } on SecretBoxAuthenticationError {
      throw const VaultException('Senha do cofre incorreta.');
    } catch (e) {
      if (e is VaultException) rethrow;
      throw const VaultException('Senha do cofre incorreta.');
    }
  }

  /// Verifica se um buffer binário (ex.: recibo OCI) foi cifrado pelo Cofre.
  static bool isEncryptedBytes(Uint8List data) {
    if (data.length < _bytesMagic.length + _nonceLength + _macLength) {
      return false;
    }
    for (var i = 0; i < _bytesMagic.length; i++) {
      if (data[i] != _bytesMagic[i]) return false;
    }
    return true;
  }

  /// Cifra bytes de um recibo (imagem/PDF) antes do upload para o OCI.
  /// Formato: `CCENC1` (6B) + nonce (12B) + mac (16B) + ciphertext.
  static Future<Uint8List> encryptBytes(Uint8List plain, Uint8List dek) async {
    final nonce = _randomBytes(_nonceLength);
    final box = await _aesGcm.encrypt(
      plain,
      secretKey: SecretKey(dek),
      nonce: nonce,
    );
    final out = BytesBuilder(copy: false)
      ..add(_bytesMagic)
      ..add(box.nonce)
      ..add(box.mac.bytes)
      ..add(box.cipherText);
    return out.toBytes();
  }

  /// Descriptografa bytes de um recibo. Se não tiver o cabeçalho `CCENC1`,
  /// devolve [data] intacto (retrocompatível com recibos antigos em claro).
  static Future<Uint8List> decryptBytes(Uint8List data, Uint8List dek) async {
    if (!isEncryptedBytes(data)) return data;
    final offsetNonce = _bytesMagic.length;
    final offsetMac = offsetNonce + _nonceLength;
    final offsetCipher = offsetMac + _macLength;

    final nonce = data.sublist(offsetNonce, offsetMac);
    final mac = Mac(data.sublist(offsetMac, offsetCipher));
    final cipherText = data.sublist(offsetCipher);

    try {
      final clear = await _aesGcm.decrypt(
        SecretBox(cipherText, nonce: nonce, mac: mac),
        secretKey: SecretKey(dek),
      );
      return Uint8List.fromList(clear);
    } on SecretBoxAuthenticationError {
      throw const VaultException(
        'Não foi possível descriptografar este comprovante com a chave atual.',
      );
    }
  }
}

/// Mantém a DEK pessoal e as chaves de grupo desbloqueadas em memória
/// para o usuário autenticado atual.
class PersonalVaultSession {
  PersonalVaultSession._();

  static final PersonalVaultSession instance = PersonalVaultSession._();

  String? _uid;
  Uint8List? _dek;
  final Map<String, Uint8List> _groupKeys = <String, Uint8List>{};

  bool isUnlockedFor(String uid) => _uid == uid && _dek != null;

  Uint8List? dekFor(String uid) => _uid == uid ? _dek : null;

  Uint8List? get activeDek => _dek;

  String? get activeUid => _uid;

  Uint8List? groupKeyFor(String groupId) => _groupKeys[groupId];

  bool hasGroupKey(String groupId) => _groupKeys.containsKey(groupId);

  void setGroupKey(String groupId, Uint8List key) {
    _groupKeys[groupId] = Uint8List.fromList(key);
  }

  void removeGroupKey(String groupId) {
    final removed = _groupKeys.remove(groupId);
    if (removed != null) {
      for (var i = 0; i < removed.length; i++) {
        removed[i] = 0;
      }
    }
  }

  void unlock(String uid, Uint8List dek) {
    if (_uid != uid) {
      _clearGroupKeys();
    }
    _uid = uid;
    _dek = Uint8List.fromList(dek);
  }

  void _clearGroupKeys() {
    for (final key in _groupKeys.values) {
      for (var i = 0; i < key.length; i++) {
        key[i] = 0;
      }
    }
    _groupKeys.clear();
  }

  void lock() {
    if (_dek != null) {
      for (var i = 0; i < _dek!.length; i++) {
        _dek![i] = 0;
      }
    }
    _clearGroupKeys();
    _uid = null;
    _dek = null;
  }
}

/// Armazena a DEK localmente de forma segura (Keystore / Keychain / WebCrypto).
class VaultLocalKeyStore {
  VaultLocalKeyStore({FlutterSecureStorage? storage})
    : _storage = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _storage;

  String _keyFor(String uid) => 'contacerta.vault.dek.$uid';

  Future<void> saveDek(String uid, Uint8List dek) async {
    await _storage.write(key: _keyFor(uid), value: base64Encode(dek));
  }

  Future<Uint8List?> readDek(String uid) async {
    try {
      final raw = await _storage.read(key: _keyFor(uid));
      if (raw == null || raw.isEmpty) return null;
      final bytes = base64Decode(raw);
      return bytes.length == 32 ? Uint8List.fromList(bytes) : null;
    } catch (_) {
      return null;
    }
  }

  Future<void> deleteDek(String uid) async {
    try {
      await _storage.delete(key: _keyFor(uid));
    } catch (_) {}
  }
}

/// Salva e recupera a DEK do cofre na pasta privada `appDataFolder` do Google Drive
/// do próprio usuário (nunca trafega nem é armazenada no Firebase).
class VaultDriveKeyService {
  VaultDriveKeyService({FirebaseAuth? auth, http.Client? httpClient})
    : _auth = auth ?? FirebaseAuth.instance,
      _http = httpClient ?? http.Client();

  static const String _scope = 'https://www.googleapis.com/auth/drive.appdata';
  static const String _keyFileName = 'contacerta_vault_key.json';

  final FirebaseAuth _auth;
  final http.Client _http;

  Future<String> _authorizeDrive({bool silent = false}) async {
    final current = _auth.currentUser;
    final cached = WebDriveTokenCache.instance.getValidToken(uid: current?.uid);
    if (cached != null) {
      return cached;
    }

    if (kIsWeb) {
      if (silent) {
        throw const VaultException(
          'Toque em "Desbloquear com Google Drive" para autorizar no navegador.',
        );
      }
      try {
        final provider = GoogleAuthProvider()..addScope(_scope);
        if (current?.email != null && current!.email!.isNotEmpty) {
          provider.setCustomParameters({'login_hint': current.email!});
        }
        final UserCredential res;
        if (current != null &&
            current.providerData.any((p) => p.providerId == 'google.com')) {
          res = await current.reauthenticateWithPopup(provider);
        } else {
          res = await _auth.signInWithPopup(provider);
        }
        final cred = res.credential;
        final token = cred is OAuthCredential ? cred.accessToken : null;
        if (token == null || token.isEmpty) {
          throw const VaultException(
            'Não foi possível obter permissão do Google Drive no navegador.',
          );
        }
        WebDriveTokenCache.instance.save(
          token: token,
          uid: res.user?.uid ?? current?.uid,
          email: res.user?.email ?? current?.email,
        );
        return token;
      } on FirebaseAuthException catch (e) {
        if (e.code == 'popup-closed-by-user' ||
            e.code == 'cancelled-popup-request') {
          throw const VaultException('Autorização do Google Drive cancelada.');
        }
        throw VaultException('Erro ao conectar ao Google Drive (${e.code}).');
      }
    }

    try {
      var account =
          WebDriveTokenCache.instance.getAccount(uid: current?.uid) ??
          await GoogleSignIn.instance.attemptLightweightAuthentication();
      if (account == null) {
        if (silent) {
          throw const VaultException('Sessão Google precisa ser autenticada.');
        }
        account = await GoogleSignIn.instance.authenticate();
      }
      var authz = await account.authorizationClient.authorizationForScopes([
        _scope,
      ]);
      if (authz == null) {
        if (silent) {
          throw const VaultException(
            'Permissão do Google Drive precisa ser confirmada.',
          );
        }
        authz = await account.authorizationClient.authorizeScopes([_scope]);
      }
      if (authz.accessToken.isEmpty) {
        throw const VaultException(
          'Não foi possível obter token do Google Drive.',
        );
      }
      WebDriveTokenCache.instance.save(
        token: authz.accessToken,
        uid: current?.uid,
        email: account.email,
        account: account,
      );
      return authz.accessToken;
    } on GoogleSignInException catch (e) {
      if (e.code == GoogleSignInExceptionCode.canceled) {
        throw const VaultException('Autorização do Google Drive cancelada.');
      }
      throw VaultException('Erro no Google Drive (${e.code.name}).');
    }
  }

  Future<String?> _findKeyFileId(String accessToken) async {
    final uri = Uri.https('www.googleapis.com', '/drive/v3/files', {
      'spaces': 'appDataFolder',
      'q': "name='$_keyFileName' and trashed=false",
      'fields': 'files(id)',
      'orderBy': 'modifiedTime desc',
      'pageSize': '1',
    });
    final resp = await _http.get(
      uri,
      headers: {'Authorization': 'Bearer $accessToken'},
    );
    if (resp.statusCode != 200) {
      throw VaultException(
        'Erro ao acessar chave no Google Drive (HTTP ${resp.statusCode}).',
      );
    }
    final data = jsonDecode(resp.body) as Map<String, dynamic>;
    final files = (data['files'] as List?) ?? const [];
    if (files.isEmpty) return null;
    return (files.first as Map<String, dynamic>)['id'] as String?;
  }

  /// Salva a DEK do usuário [uid] no Google Drive privado (`appDataFolder`).
  Future<void> saveDekToDrive({
    required String uid,
    required Uint8List dek,
  }) async {
    final token = await _authorizeDrive();
    final existingId = await _findKeyFileId(token);

    // Mantém um mapa `keysByUid` caso o usuário tenha múltiplas contas no mesmo Drive
    Map<String, dynamic> payload = {'version': 1, 'keysByUid': <String, dynamic>{}};
    if (existingId != null) {
      try {
        final existing = await _downloadJson(token, existingId);
        if (existing['keysByUid'] is Map) {
          payload = existing;
        }
      } catch (_) {}
    }

    final keysMap = Map<String, dynamic>.from(
      (payload['keysByUid'] as Map?) ?? const {},
    );
    keysMap[uid] = {
      'dek': base64Encode(dek),
      'updatedAt': DateTime.now().toUtc().toIso8601String(),
    };
    payload['keysByUid'] = keysMap;

    final bytes = utf8.encode(jsonEncode(payload));

    if (existingId != null) {
      final uri = Uri.https(
        'www.googleapis.com',
        '/upload/drive/v3/files/$existingId',
        {'uploadType': 'media'},
      );
      final resp = await _http.patch(
        uri,
        headers: {
          'Authorization': 'Bearer $token',
          'Content-Type': 'application/json; charset=utf-8',
        },
        body: bytes,
      );
      if (resp.statusCode != 200) {
        throw VaultException(
          'Falha ao atualizar chave no Google Drive (HTTP ${resp.statusCode}).',
        );
      }
      return;
    }

    final boundary = 'contacerta_vault_${DateTime.now().millisecondsSinceEpoch}';
    final metadataJson = jsonEncode({
      'name': _keyFileName,
      'parents': ['appDataFolder'],
      'mimeType': 'application/json',
    });
    final multipartBody = <int>[
      ...utf8.encode(
        '--$boundary\r\n'
        'Content-Type: application/json; charset=UTF-8\r\n\r\n'
        '$metadataJson\r\n'
        '--$boundary\r\n'
        'Content-Type: application/json; charset=UTF-8\r\n\r\n',
      ),
      ...bytes,
      ...utf8.encode('\r\n--$boundary--'),
    ];

    final uri = Uri.https('www.googleapis.com', '/upload/drive/v3/files', {
      'uploadType': 'multipart',
    });
    final resp = await _http.post(
      uri,
      headers: {
        'Authorization': 'Bearer $token',
        'Content-Type': 'multipart/related; boundary=$boundary',
      },
      body: multipartBody,
    );
    if (resp.statusCode != 200 && resp.statusCode != 201) {
      throw VaultException(
        'Falha ao salvar chave no Google Drive (HTTP ${resp.statusCode}).',
      );
    }
  }

  /// Recupera a DEK do usuário [uid] salva no Google Drive privado (`appDataFolder`).
  Future<Uint8List?> fetchDekFromDrive({
    required String uid,
    bool silent = false,
  }) async {
    final token = await _authorizeDrive(silent: silent);
    final fileId = await _findKeyFileId(token);
    if (fileId == null) return null;

    final payload = await _downloadJson(token, fileId);
    final keysMap = payload['keysByUid'];
    if (keysMap is! Map) return null;
    final entry = keysMap[uid];
    if (entry is! Map) return null;
    final dekB64 = entry['dek'] as String?;
    if (dekB64 == null || dekB64.isEmpty) return null;
    final bytes = base64Decode(dekB64);
    return bytes.length == 32 ? Uint8List.fromList(bytes) : null;
  }

  Future<Map<String, dynamic>> _downloadJson(
    String token,
    String fileId,
  ) async {
    final uri = Uri.https('www.googleapis.com', '/drive/v3/files/$fileId', {
      'alt': 'media',
    });
    final resp = await _http.get(
      uri,
      headers: {'Authorization': 'Bearer $token'},
    );
    if (resp.statusCode != 200) {
      throw VaultException(
        'Falha ao baixar chave do Google Drive (HTTP ${resp.statusCode}).',
      );
    }
    return jsonDecode(utf8.decode(resp.bodyBytes)) as Map<String, dynamic>;
  }
}
