import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:http/http.dart' as http;

import '../security/web_drive_token_cache.dart';

import '../security/vault_firestore_codec.dart';

class DriveBackupException implements Exception {
  const DriveBackupException(this.message);
  final String message;

  @override
  String toString() => message;
}

class DriveBackupMetadata {
  const DriveBackupMetadata({
    required this.fileId,
    required this.fileName,
    required this.modifiedTime,
    required this.sizeBytes,
    this.googleEmail,
    this.expensesCount,
    this.fixedExpensesCount,
    this.paymentMethodsCount,
  });

  final String fileId;
  final String fileName;
  final DateTime modifiedTime;
  final int sizeBytes;
  final String? googleEmail;
  final int? expensesCount;
  final int? fixedExpensesCount;
  final int? paymentMethodsCount;
}

class DriveRestoreResult {
  const DriveRestoreResult({
    required this.expensesCount,
    required this.fixedExpensesCount,
    required this.extraIncomesCount,
    required this.paymentMethodsCount,
    required this.monthlyClosuresCount,
    required this.backupDate,
  });

  final int expensesCount;
  final int fixedExpensesCount;
  final int extraIncomesCount;
  final int paymentMethodsCount;
  final int monthlyClosuresCount;
  final DateTime backupDate;
}

enum BackupRestoreMode { merge, replace }

/// Serviço de backup e restauração de despesas pessoais usando a pasta privada
/// `appDataFolder` do Google Drive do próprio usuário (mesmo padrão do WhatsApp).
class GoogleDriveBackupService {
  GoogleDriveBackupService({
    FirebaseFirestore? firestore,
    FirebaseAuth? auth,
    http.Client? httpClient,
  }) : _firestore = firestore ?? FirebaseFirestore.instance,
       _auth = auth ?? FirebaseAuth.instance,
       _http = httpClient ?? http.Client();

  static const String driveAppDataScope =
      'https://www.googleapis.com/auth/drive.appdata';
  static const String backupFileName = 'contacerta_personal_backup.json';
  static const int schemaVersion = 1;

  final FirebaseFirestore _firestore;
  final FirebaseAuth _auth;
  final http.Client _http;

  static const List<String> _subcollections = [
    'expenses',
    'fixed_expenses',
    'extra_incomes',
    'payment_methods',
    'monthly_closures',
  ];

  /// Converte valores Firestore (especialmente [Timestamp]) em JSON puro.
  static dynamic encodeFirestoreValue(dynamic value) {
    if (value is Timestamp) {
      return {'__ts': value.millisecondsSinceEpoch};
    }
    if (value is DateTime) {
      return {'__ts': value.millisecondsSinceEpoch};
    }
    if (value is Map) {
      return {
        for (final entry in value.entries)
          entry.key.toString(): encodeFirestoreValue(entry.value),
      };
    }
    if (value is List) {
      return value.map(encodeFirestoreValue).toList(growable: false);
    }
    return value;
  }

  /// Reconstrói [Timestamp] a partir do JSON salvo no backup.
  static dynamic decodeFirestoreValue(dynamic value) {
    if (value is Map) {
      if (value.length == 1 && value.containsKey('__ts')) {
        final ms = (value['__ts'] as num?)?.toInt();
        if (ms != null) {
          return Timestamp.fromMillisecondsSinceEpoch(ms);
        }
      }
      return <String, dynamic>{
        for (final entry in value.entries)
          entry.key.toString(): decodeFirestoreValue(entry.value),
      };
    }
    if (value is List) {
      return value.map(decodeFirestoreValue).toList(growable: false);
    }
    return value;
  }

  Future<({String accessToken, String? email})> _authorizeDrive({
    bool silent = false,
  }) async {
    final currentUser = _auth.currentUser;
    final cached = WebDriveTokenCache.instance.getValidToken(
      uid: currentUser?.uid,
    );
    if (cached != null) {
      return (
        accessToken: cached,
        email: WebDriveTokenCache.instance.cachedEmail ?? currentUser?.email,
      );
    }

    if (kIsWeb) {
      if (silent) {
        throw const DriveBackupException(
          'Backup silencioso em segundo plano não disponível no navegador.',
        );
      }
      try {
        final provider = GoogleAuthProvider()..addScope(driveAppDataScope);
        if (currentUser?.email != null && currentUser!.email!.isNotEmpty) {
          provider.setCustomParameters({'login_hint': currentUser.email!});
        }
        final UserCredential result;
        if (currentUser != null &&
            currentUser.providerData.any((p) => p.providerId == 'google.com')) {
          result = await currentUser.reauthenticateWithPopup(provider);
        } else {
          result = await _auth.signInWithPopup(provider);
        }
        final oauth = result.credential;
        final token = oauth is OAuthCredential ? oauth.accessToken : null;
        if (token == null || token.isEmpty) {
          throw const DriveBackupException(
            'Não foi possível obter permissão de acesso ao Google Drive no navegador.',
          );
        }
        WebDriveTokenCache.instance.save(
          token: token,
          uid: result.user?.uid ?? currentUser?.uid,
          email: result.user?.email ?? currentUser?.email,
        );
        return (accessToken: token, email: result.user?.email);
      } on FirebaseAuthException catch (e) {
        if (e.code == 'popup-closed-by-user' ||
            e.code == 'cancelled-popup-request') {
          throw const DriveBackupException(
            'Autorização cancelada pelo usuário.',
          );
        }
        throw DriveBackupException(
          'Erro ao autorizar Google Drive no navegador (${e.code}).',
        );
      }
    }

    try {
      GoogleSignInAccount? account =
          WebDriveTokenCache.instance.getAccount(uid: currentUser?.uid) ??
          await GoogleSignIn.instance.attemptLightweightAuthentication();
      if (account == null) {
        if (silent) {
          throw const DriveBackupException(
            'Sessão do Google Drive precisa ser reautorizada.',
          );
        }
        account = await GoogleSignIn.instance.authenticate();
      }

      var authz = await account.authorizationClient.authorizationForScopes([
        driveAppDataScope,
      ]);
      if (authz == null) {
        if (silent) {
          throw const DriveBackupException(
            'Permissão do Google Drive precisa ser reautorizada.',
          );
        }
        authz = await account.authorizationClient.authorizeScopes([
          driveAppDataScope,
        ]);
      }

      if (authz.accessToken.isEmpty) {
        throw const DriveBackupException(
          'Não foi possível obter permissão de acesso ao Google Drive.',
        );
      }

      WebDriveTokenCache.instance.save(
        token: authz.accessToken,
        uid: currentUser?.uid,
        email: account.email,
        account: account,
      );

      return (accessToken: authz.accessToken, email: account.email);
    } on GoogleSignInException catch (e) {
      if (e.code == GoogleSignInExceptionCode.canceled) {
        throw const DriveBackupException('Autorização cancelada pelo usuário.');
      }
      throw DriveBackupException(
        'Erro ao conectar ao Google Drive (${e.code.name}): '
        '${e.description ?? 'verifique sua conexão e tente novamente.'}',
      );
    }
  }

  Future<DriveBackupMetadata?> _findBackupFile(
    String accessToken, {
    String? googleEmail,
  }) async {
    final uri = Uri.https('www.googleapis.com', '/drive/v3/files', {
      'spaces': 'appDataFolder',
      'q': "name='$backupFileName' and trashed=false",
      'fields': 'files(id,name,modifiedTime,size)',
      'orderBy': 'modifiedTime desc',
      'pageSize': '1',
    });

    final response = await _http.get(
      uri,
      headers: {'Authorization': 'Bearer $accessToken'},
    );

    if (response.statusCode == 403) {
      String? reason;
      String? apiMessage;
      try {
        final err = jsonDecode(response.body) as Map<String, dynamic>;
        final errorObj = err['error'] as Map<String, dynamic>?;
        apiMessage = errorObj?['message'] as String?;
        final errors = errorObj?['errors'] as List<dynamic>?;
        if (errors != null && errors.isNotEmpty) {
          reason = (errors.first as Map<String, dynamic>)['reason'] as String?;
        }
      } catch (_) {}

      if (reason == 'insufficientPermissions' ||
          (apiMessage?.toLowerCase().contains('insufficient') ?? false)) {
        throw const DriveBackupException(
          'Permissão do Google Drive não concedida (403). '
          'Marque a caixa de permissão do Google Drive na tela do Google e tente novamente.',
        );
      }

      throw DriveBackupException(
        'Acesso negado ao Google Drive (403). Verifique se a Google Drive API '
        'está ativada no Google Cloud Console do projeto.'
        '${apiMessage != null && apiMessage.isNotEmpty ? '\nDetalhe: $apiMessage' : ''}',
      );
    }
    if (response.statusCode != 200) {
      throw DriveBackupException(
        'Erro ao consultar backup no Google Drive (HTTP ${response.statusCode}).',
      );
    }

    final body = jsonDecode(response.body) as Map<String, dynamic>;
    final files = (body['files'] as List<dynamic>?) ?? const [];
    if (files.isEmpty) return null;

    final file = files.first as Map<String, dynamic>;
    return DriveBackupMetadata(
      fileId: file['id'] as String,
      fileName: (file['name'] as String?) ?? backupFileName,
      modifiedTime:
          DateTime.tryParse((file['modifiedTime'] as String?) ?? '')
              ?.toLocal() ??
          DateTime.now(),
      sizeBytes: int.tryParse('${file['size'] ?? 0}') ?? 0,
      googleEmail: googleEmail,
    );
  }

  /// Verifica se existe um backup salvo no Google Drive do usuário.
  Future<DriveBackupMetadata?> checkLatestBackup() async {
    final auth = await _authorizeDrive();
    return _findBackupFile(auth.accessToken, googleEmail: auth.email);
  }

  /// Coleta todas as despesas pessoais, fixos, entradas extras, cartões,
  /// fechamentos mensais e configurações do usuário e envia para `appDataFolder`.
  ///
  /// Quando [silent] é `true`, usa apenas credenciais já autorizadas sem abrir
  /// telas de login/consentimento (ideal para execução em segundo plano).
  Future<DriveBackupMetadata> createBackup({bool silent = false}) async {
    final user = _auth.currentUser;
    if (user == null) {
      throw const DriveBackupException('Faça login para realizar o backup.');
    }

    final auth = await _authorizeDrive(silent: silent);
    final userDocRef = _firestore.collection('users').doc(user.uid);
    final userSnap = await userDocRef.get();
    final userData = userSnap.data() ?? const <String, dynamic>{};

    final collectionsPayload = <String, List<Map<String, dynamic>>>{};
    for (final col in _subcollections) {
      final snap = await userDocRef.collection(col).get();
      final items = <Map<String, dynamic>>[];
      for (final doc in snap.docs) {
        final unpacked = await VaultFirestoreCodec.unpack(
          uid: user.uid,
          rawData: doc.data(),
        );
        items.add({'id': doc.id, 'data': encodeFirestoreValue(unpacked)});
      }
      collectionsPayload[col] = items;
    }

    final plainSalary = await VaultFirestoreCodec.unpackSalary(
      uid: user.uid,
      userData: userData,
    );

    final now = DateTime.now().toUtc();
    final payload = <String, dynamic>{
      'schemaVersion': schemaVersion,
      'appName': 'ContaCerta',
      'createdAt': now.toIso8601String(),
      'userId': user.uid,
      'userEmail': user.email,
      'monthlySalaryInCents': plainSalary,
      'settings': encodeFirestoreValue(userData['settings']),
      'collections': collectionsPayload,
    };

    final jsonBytes = utf8.encode(jsonEncode(payload));
    final existing = await _findBackupFile(
      auth.accessToken,
      googleEmail: auth.email,
    );

    final http.Response uploadResp;
    if (existing != null) {
      // Atualiza o arquivo existente (mesmo comportamento do WhatsApp)
      final uri = Uri.https(
        'www.googleapis.com',
        '/upload/drive/v3/files/${existing.fileId}',
        {'uploadType': 'media', 'fields': 'id,name,modifiedTime,size'},
      );
      uploadResp = await _http.patch(
        uri,
        headers: {
          'Authorization': 'Bearer ${auth.accessToken}',
          'Content-Type': 'application/json; charset=utf-8',
        },
        body: jsonBytes,
      );
    } else {
      // Cria novo arquivo na pasta oculta `appDataFolder`
      const boundary = 'contacerta_drive_backup_boundary';
      final metadataJson = jsonEncode({
        'name': backupFileName,
        'parents': ['appDataFolder'],
        'mimeType': 'application/json',
      });
      final multipartBody = <int>[
        ...utf8.encode('--$boundary\r\n'),
        ...utf8.encode('Content-Type: application/json; charset=UTF-8\r\n\r\n'),
        ...utf8.encode(metadataJson),
        ...utf8.encode('\r\n--$boundary\r\n'),
        ...utf8.encode('Content-Type: application/json; charset=UTF-8\r\n\r\n'),
        ...jsonBytes,
        ...utf8.encode('\r\n--$boundary--\r\n'),
      ];

      final uri = Uri.https('www.googleapis.com', '/upload/drive/v3/files', {
        'uploadType': 'multipart',
        'fields': 'id,name,modifiedTime,size',
      });
      uploadResp = await _http.post(
        uri,
        headers: {
          'Authorization': 'Bearer ${auth.accessToken}',
          'Content-Type': 'multipart/related; boundary=$boundary',
        },
        body: multipartBody,
      );
    }

    if (uploadResp.statusCode != 200 && uploadResp.statusCode != 201) {
      throw DriveBackupException(
        'Falha ao enviar backup para o Google Drive (HTTP ${uploadResp.statusCode}).',
      );
    }

    final file = jsonDecode(uploadResp.body) as Map<String, dynamic>;
    return DriveBackupMetadata(
      fileId: file['id'] as String,
      fileName: (file['name'] as String?) ?? backupFileName,
      modifiedTime:
          DateTime.tryParse((file['modifiedTime'] as String?) ?? '')
              ?.toLocal() ??
          DateTime.now(),
      sizeBytes: int.tryParse('${file['size'] ?? jsonBytes.length}') ??
          jsonBytes.length,
      googleEmail: auth.email,
      expensesCount: collectionsPayload['expenses']?.length ?? 0,
      fixedExpensesCount: collectionsPayload['fixed_expenses']?.length ?? 0,
      paymentMethodsCount: collectionsPayload['payment_methods']?.length ?? 0,
    );
  }

  /// Baixa o backup salvo no Google Drive e restaura para a conta atual no Firestore.
  Future<DriveRestoreResult> restoreBackup({
    BackupRestoreMode mode = BackupRestoreMode.merge,
  }) async {
    final user = _auth.currentUser;
    if (user == null) {
      throw const DriveBackupException('Faça login para restaurar o backup.');
    }

    final auth = await _authorizeDrive();
    final meta = await _findBackupFile(
      auth.accessToken,
      googleEmail: auth.email,
    );
    if (meta == null) {
      throw const DriveBackupException(
        'Nenhum backup do ContaCerta foi encontrado neste Google Drive.',
      );
    }

    final downloadUri = Uri.https(
      'www.googleapis.com',
      '/drive/v3/files/${meta.fileId}',
      {'alt': 'media'},
    );
    final downloadResp = await _http.get(
      downloadUri,
      headers: {'Authorization': 'Bearer ${auth.accessToken}'},
    );

    if (downloadResp.statusCode != 200) {
      throw DriveBackupException(
        'Falha ao baixar o backup do Google Drive (HTTP ${downloadResp.statusCode}).',
      );
    }

    final decoded = jsonDecode(utf8.decode(downloadResp.bodyBytes));
    if (decoded is! Map<String, dynamic> ||
        decoded['collections'] is! Map<String, dynamic>) {
      throw const DriveBackupException(
        'Arquivo de backup inválido ou corrompido.',
      );
    }

    final userDocRef = _firestore.collection('users').doc(user.uid);
    final collections = decoded['collections'] as Map<String, dynamic>;

    // Se modo substituir, remove documentos atuais das subcoleções pessoais antes
    if (mode == BackupRestoreMode.replace) {
      for (final col in _subcollections) {
        final existingSnap = await userDocRef.collection(col).get();
        await _commitInChunks(
          existingSnap.docs.map((d) => d.reference).toList(),
          (batch, ref) => batch.delete(ref),
        );
      }
    }

    // Restaura salário e configurações do documento raiz do usuário
    final salaryRaw = decoded['monthlySalaryInCents'];
    final salaryInt = salaryRaw is num ? salaryRaw.toInt() : null;
    final salaryUpdate = await VaultFirestoreCodec.packSalary(
      uid: user.uid,
      salaryInCents: salaryInt,
    );
    final rootUpdate = <String, dynamic>{
      ...salaryUpdate,
      'updatedAt': FieldValue.serverTimestamp(),
    };
    if (decoded['settings'] != null) {
      rootUpdate['settings'] = decodeFirestoreValue(decoded['settings']);
    }
    await userDocRef.set(rootUpdate, SetOptions(merge: true));

    // Restaura cada subcoleção em lotes seguros (<= 400 operações por batch)
    final counts = <String, int>{};
    for (final col in _subcollections) {
      final rawItems = (collections[col] as List<dynamic>?) ?? const [];
      final entries = <({String id, Map<String, dynamic> data})>[];
      for (final item in rawItems) {
        if (item is! Map) continue;
        final id = item['id'] as String?;
        final rawData = item['data'];
        if (id == null || id.isEmpty || rawData is! Map) continue;
        final restoredData = Map<String, dynamic>.from(
          decodeFirestoreValue(rawData) as Map,
        );
        // Garante que ownerId/paidByUserId apontem para o uid atual em despesas pessoais
        if (col == 'expenses') {
          restoredData['ownerId'] = user.uid;
          restoredData['paidByUserId'] = user.uid;
        }
        final keepPlain = switch (col) {
          'expenses' => VaultFirestoreCodec.expensePlainKeys,
          'fixed_expenses' => VaultFirestoreCodec.fixedExpensePlainKeys,
          'extra_incomes' => VaultFirestoreCodec.extraIncomePlainKeys,
          'payment_methods' => VaultFirestoreCodec.paymentMethodPlainKeys,
          _ => null,
        };
        final toWrite = keepPlain != null
            ? await VaultFirestoreCodec.pack(
                uid: user.uid,
                fullData: restoredData,
                keepPlainKeys: keepPlain,
              )
            : restoredData;
        entries.add((id: id, data: toWrite));
      }

      await _commitInChunks(
        entries,
        (batch, entry) => batch.set(
          userDocRef.collection(col).doc(entry.id),
          entry.data,
        ),
      );
      counts[col] = entries.length;
    }

    final backupDate =
        DateTime.tryParse((decoded['createdAt'] as String?) ?? '')?.toLocal() ??
        meta.modifiedTime;

    return DriveRestoreResult(
      expensesCount: counts['expenses'] ?? 0,
      fixedExpensesCount: counts['fixed_expenses'] ?? 0,
      extraIncomesCount: counts['extra_incomes'] ?? 0,
      paymentMethodsCount: counts['payment_methods'] ?? 0,
      monthlyClosuresCount: counts['monthly_closures'] ?? 0,
      backupDate: backupDate,
    );
  }

  Future<void> _commitInChunks<T>(
    List<T> items,
    void Function(WriteBatch batch, T item) apply,
  ) async {
    const chunkSize = 400;
    for (var i = 0; i < items.length; i += chunkSize) {
      final end = (i + chunkSize < items.length) ? i + chunkSize : items.length;
      final batch = _firestore.batch();
      for (var j = i; j < end; j++) {
        apply(batch, items[j]);
      }
      await batch.commit();
    }
  }
}
