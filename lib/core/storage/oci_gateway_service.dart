import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart' show Uint8List, kIsWeb;
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import '../security/personal_vault_service.dart';

class OciGatewayException implements Exception {
  const OciGatewayException(this.message, {this.statusCode});

  final String message;
  final int? statusCode;

  /// Erros 4xx (exceto 401/408/429) não devem ser reenviados em loop.
  bool get isPermanentClientError =>
      statusCode != null &&
      statusCode! >= 400 &&
      statusCode! < 500 &&
      statusCode != 401 &&
      statusCode != 408 &&
      statusCode != 429;

  @override
  String toString() => message;
}

class OciGatewayService {
  OciGatewayService({
    FirebaseFirestore? firestore,
    FirebaseAuth? auth,
    http.Client? httpClient,
  }) : _firestore = firestore ?? FirebaseFirestore.instance,
       _auth = auth ?? FirebaseAuth.instance,
       _httpClient = httpClient ?? http.Client();

  final FirebaseFirestore _firestore;
  final FirebaseAuth _auth;
  final http.Client _httpClient;

  String? _cachedBaseUrl;

  Future<Directory> _cacheDir() async {
    final appDir = await getApplicationDocumentsDirectory();
    final dir = Directory('${appDir.path}/receipts_cache');
    if (!await dir.exists()) {
      await dir.create(recursive: true);
    }
    return dir;
  }

  /// Tamanho total (bytes) do cache de recibos baixados ou já enviados.
  Future<int> cacheSizeInBytes() async {
    if (kIsWeb) return 0;
    final dir = await _cacheDir();
    var total = 0;
    await for (final entity in dir.list()) {
      if (entity is File) total += await entity.length();
    }
    return total;
  }

  /// Apaga o cache de recibos e devolve quantos bytes foram liberados.
  /// É seguro: toda cópia aqui já existe no bucket e será baixada de novo
  /// quando o recibo for aberto. Uploads pendentes ficam em outra pasta.
  Future<int> clearCache() async {
    if (kIsWeb) return 0;
    final dir = await _cacheDir();
    var freed = 0;
    await for (final entity in dir.list()) {
      if (entity is! File) continue;
      final size = await entity.length();
      try {
        await entity.delete();
        freed += size;
      } catch (_) {
        // Arquivo em uso: ignora e segue com os demais.
      }
    }
    return freed;
  }

  Future<File> _cacheFileForKey(String storageKey) async {
    final dir = await _cacheDir();
    final safeName = storageKey.replaceAll('/', '_');
    return File('${dir.path}/$safeName');
  }

  Future<String> _getGatewayBaseUrl() async {
    if (_cachedBaseUrl != null && _cachedBaseUrl!.isNotEmpty) {
      return _cachedBaseUrl!;
    }

    final doc = await _firestore.collection('app_config').doc('storage').get();
    final url = (doc.data()?['gatewayBaseUrl'] as String?)?.trim() ?? '';

    if (url.isEmpty) {
      throw const OciGatewayException(
        'URL do gateway não configurada em Firestore (app_config/storage -> gatewayBaseUrl).',
        statusCode: 400,
      );
    }

    _cachedBaseUrl = url.endsWith('/') ? url.substring(0, url.length - 1) : url;
    return _cachedBaseUrl!;
  }

  Future<String> _getAuthToken({bool forceRefresh = false}) async {
    final user = _auth.currentUser;
    if (user == null) {
      throw const OciGatewayException(
        'Usuário não autenticado.',
        statusCode: 401,
      );
    }
    final token = await user.getIdToken(forceRefresh);
    if (token == null || token.isEmpty) {
      throw const OciGatewayException(
        'Não foi possível obter o token de sessão.',
        statusCode: 401,
      );
    }
    return token;
  }

  Uri _buildFileUri(String baseUrl, String storageKey) {
    final encodedPath = storageKey
        .split('/')
        .map(Uri.encodeComponent)
        .join('/');
    return Uri.parse('$baseUrl/files/$encodedPath');
  }

  /// Salva cópia local no cache permanente para evitar GET desnecessário no futuro.
  Future<void> saveLocalCopyToCache({
    required String storageKey,
    required String localPath,
  }) async {
    if (kIsWeb) return;
    final source = File(localPath);
    if (!await source.exists()) return;

    final cacheFile = await _cacheFileForKey(storageKey);
    if (source.path != cacheFile.path) {
      await source.copy(cacheFile.path);
    }
  }

  Uint8List? _resolveDekForStorageKey(String storageKey) {
    if (storageKey.startsWith('users/')) {
      return PersonalVaultSession.instance.activeDek;
    }
    if (storageKey.startsWith('groups/')) {
      final parts = storageKey.split('/');
      if (parts.length >= 2 && parts[1].isNotEmpty) {
        return PersonalVaultSession.instance.groupKeyFor(parts[1]);
      }
    }
    return null;
  }

  /// Faz upload single-part (PUT) de bytes em memória para o Micro-Gateway -> OCI.
  /// Para anexos pessoais (`users/...`) ou de grupos criptografados (`groups/...`),
  /// cifra os bytes com AES-256-GCM antes do envio (Zero-Knowledge no bucket OCI).
  Future<void> uploadBytes({
    required String storageKey,
    required Uint8List bytes,
    required String mimeType,
  }) async {
    final baseUrl = await _getGatewayBaseUrl();
    final uri = _buildFileUri(baseUrl, storageKey);

    var payload = bytes;
    final dek = _resolveDekForStorageKey(storageKey);
    if (dek != null) {
      payload = await PersonalVaultCrypto.encryptBytes(bytes, dek);
    }

    Future<http.Response> send(String token) {
      return _httpClient
          .put(
            uri,
            headers: {
              'Authorization': 'Bearer $token',
              'Content-Type': mimeType,
            },
            body: payload,
          )
          .timeout(const Duration(seconds: 45));
    }

    var token = await _getAuthToken();
    var response = await send(token);

    if (response.statusCode == 401) {
      token = await _getAuthToken(forceRefresh: true);
      response = await send(token);
    }

    if (response.statusCode != 200 && response.statusCode != 201) {
      throw OciGatewayException(
        'Falha no upload (${response.statusCode}): ${response.body}',
        statusCode: response.statusCode,
      );
    }
  }

  /// Faz upload single-part (PUT) para o Micro-Gateway -> OCI.
  Future<void> uploadFile({
    required String storageKey,
    required File file,
    required String mimeType,
  }) async {
    final bytes = await file.readAsBytes();
    await uploadBytes(
      storageKey: storageKey,
      bytes: bytes,
      mimeType: mimeType,
    );
  }

  /// Baixa o conteúdo bruto (bytes) de um recibo do Micro-Gateway (GET).
  /// Ideal para Flutter Web (onde não há sistema de arquivos local).
  Future<Uint8List> downloadBytes(String storageKey) async {
    final baseUrl = await _getGatewayBaseUrl();
    final uri = _buildFileUri(baseUrl, storageKey);

    Future<http.Response> fetch(String token) {
      return _httpClient
          .get(uri, headers: {'Authorization': 'Bearer $token'})
          .timeout(const Duration(seconds: 45));
    }

    var token = await _getAuthToken();
    var response = await fetch(token);

    if (response.statusCode == 401) {
      token = await _getAuthToken(forceRefresh: true);
      response = await fetch(token);
    }

    if (response.statusCode == 404) {
      throw const OciGatewayException(
        'Nota fiscal não encontrada no servidor.',
        statusCode: 404,
      );
    }
    if (response.statusCode == 403) {
      throw const OciGatewayException(
        'Você não tem permissão para visualizar este anexo.',
        statusCode: 403,
      );
    }
    if (response.statusCode != 200) {
      throw OciGatewayException(
        'Erro ao baixar nota fiscal (${response.statusCode}).',
        statusCode: response.statusCode,
      );
    }

    var bytes = response.bodyBytes;
    final dek = _resolveDekForStorageKey(storageKey);
    if (dek != null && PersonalVaultCrypto.isEncryptedBytes(bytes)) {
      bytes = await PersonalVaultCrypto.decryptBytes(bytes, dek);
    }
    return bytes;
  }

  /// Retorna o arquivo do disco local, do cache permanente ou baixa 1x do Gateway (GET).
  Future<File> getReceiptFile({
    required String storageKey,
    String? existingLocalPath,
  }) async {
    // 1. Se o arquivo original ainda está neste aparelho, 0 GETs!
    if (existingLocalPath != null && existingLocalPath.isNotEmpty) {
      final local = File(existingLocalPath);
      if (await local.exists()) {
        return local;
      }
    }

    // 2. Se já baixamos antes neste aparelho, 0 GETs!
    final cacheFile = await _cacheFileForKey(storageKey);
    if (await cacheFile.exists() && await cacheFile.length() > 0) {
      return cacheFile;
    }

    // 3. Baixa 1 única vez pelo Micro-Gateway e salva no cache permanente
    final baseUrl = await _getGatewayBaseUrl();
    final uri = _buildFileUri(baseUrl, storageKey);

    Future<http.Response> fetch(String token) {
      return _httpClient
          .get(uri, headers: {'Authorization': 'Bearer $token'})
          .timeout(const Duration(seconds: 45));
    }

    var token = await _getAuthToken();
    var response = await fetch(token);

    if (response.statusCode == 401) {
      token = await _getAuthToken(forceRefresh: true);
      response = await fetch(token);
    }

    if (response.statusCode == 404) {
      throw const OciGatewayException(
        'Nota fiscal não encontrada no servidor.',
        statusCode: 404,
      );
    }
    if (response.statusCode == 403) {
      throw const OciGatewayException(
        'Você não tem permissão para visualizar este anexo.',
        statusCode: 403,
      );
    }
    if (response.statusCode != 200) {
      throw OciGatewayException(
        'Erro ao baixar nota fiscal (${response.statusCode}).',
        statusCode: response.statusCode,
      );
    }

    var bodyBytes = response.bodyBytes;
    final dek = _resolveDekForStorageKey(storageKey);
    if (dek != null && PersonalVaultCrypto.isEncryptedBytes(bodyBytes)) {
      bodyBytes = await PersonalVaultCrypto.decryptBytes(bodyBytes, dek);
    }
    await cacheFile.writeAsBytes(bodyBytes, flush: true);
    return cacheFile;
  }

  /// Exclui o objeto do bucket OCI via Micro-Gateway e limpa o cache local.
  Future<void> deleteFile(String storageKey) async {
    if (!kIsWeb) {
      final cacheFile = await _cacheFileForKey(storageKey);
      if (await cacheFile.exists()) {
        await cacheFile.delete();
      }
    }

    final baseUrl = await _getGatewayBaseUrl();
    final uri = _buildFileUri(baseUrl, storageKey);

    Future<http.Response> sendDelete(String token) {
      return _httpClient
          .delete(uri, headers: {'Authorization': 'Bearer $token'})
          .timeout(const Duration(seconds: 30));
    }

    var token = await _getAuthToken();
    var response = await sendDelete(token);

    if (response.statusCode == 401) {
      token = await _getAuthToken(forceRefresh: true);
      response = await sendDelete(token);
    }

    if (response.statusCode != 204 &&
        response.statusCode != 200 &&
        response.statusCode != 404) {
      throw OciGatewayException(
        'Erro ao remover anexo no servidor (${response.statusCode}).',
        statusCode: response.statusCode,
      );
    }
  }
}
