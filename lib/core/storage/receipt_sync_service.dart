import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:path_provider/path_provider.dart';

import '../../features/expenses/data/expense_repository.dart';
import 'oci_gateway_service.dart';

class PendingReceiptUpload {
  const PendingReceiptUpload({
    required this.expenseId,
    required this.ownerId,
    required this.storageKey,
    required this.localPath,
    required this.mimeType,
    this.groupId,
  });

  final String expenseId;
  final String ownerId;
  final String? groupId;
  final String storageKey;
  final String localPath;
  final String mimeType;

  factory PendingReceiptUpload.fromJson(Map<String, dynamic> json) {
    return PendingReceiptUpload(
      expenseId: json['expenseId'] as String,
      ownerId: json['ownerId'] as String,
      groupId: json['groupId'] as String?,
      storageKey: json['storageKey'] as String,
      localPath: json['localPath'] as String,
      mimeType: json['mimeType'] as String,
    );
  }

  Map<String, dynamic> toJson() => {
    'expenseId': expenseId,
    'ownerId': ownerId,
    'groupId': groupId,
    'storageKey': storageKey,
    'localPath': localPath,
    'mimeType': mimeType,
  };
}

class ReceiptSyncService {
  ReceiptSyncService({
    required OciGatewayService gatewayService,
    required this._expenseRepository,
    FirebaseAuth? auth,
    Connectivity? connectivity,
    bool Function()? uploadOnWifiOnly,
  }) : _gateway = gatewayService,
       _auth = auth ?? FirebaseAuth.instance,
       _connectivity = connectivity ?? Connectivity(),
       _uploadOnWifiOnly = uploadOnWifiOnly ?? (() => false);

  final OciGatewayService _gateway;
  final ExpenseRepository _expenseRepository;
  final FirebaseAuth _auth;
  final Connectivity _connectivity;

  /// Consulta a preferência "enviar anexos só no Wi-Fi" a cada sincronização.
  final bool Function() _uploadOnWifiOnly;

  final _pendingCountController = StreamController<int>.broadcast();
  StreamSubscription<List<ConnectivityResult>>? _connectivitySub;
  StreamSubscription<User?>? _authSub;

  bool _isSyncing = false;
  bool _initialized = false;

  Stream<int> get pendingCountStream => _pendingCountController.stream;

  void startListening() {
    if (kIsWeb || _initialized) return;
    _initialized = true;

    _connectivitySub = _connectivity.onConnectivityChanged.listen((results) {
      final hasNetwork = results.any(
        (result) => result != ConnectivityResult.none,
      );
      if (hasNetwork) {
        unawaited(syncPending());
      }
    });

    _authSub = _auth.authStateChanges().listen((user) {
      if (user != null) {
        unawaited(syncPending());
      }
    });

    unawaited(_emitPendingCount());
    unawaited(syncPending());
  }

  Future<File> _queueFile() async {
    final dir = await getApplicationDocumentsDirectory();
    return File('${dir.path}/receipt_sync_queue.json');
  }

  Future<({List<PendingReceiptUpload> uploads, List<String> deletes})>
  _readQueue() async {
    final file = await _queueFile();
    if (!await file.exists()) {
      return (uploads: <PendingReceiptUpload>[], deletes: <String>[]);
    }

    try {
      final decoded =
          jsonDecode(await file.readAsString()) as Map<String, dynamic>;
      final uploads = ((decoded['uploads'] as List<dynamic>?) ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(PendingReceiptUpload.fromJson)
          .toList();
      final deletes = ((decoded['deletes'] as List<dynamic>?) ?? const [])
          .map((e) => e.toString())
          .toList();
      return (uploads: uploads, deletes: deletes);
    } catch (_) {
      return (uploads: <PendingReceiptUpload>[], deletes: <String>[]);
    }
  }

  Future<void> _writeQueue({
    required List<PendingReceiptUpload> uploads,
    required List<String> deletes,
  }) async {
    final file = await _queueFile();
    await file.writeAsString(
      jsonEncode({
        'uploads': uploads.map((u) => u.toJson()).toList(),
        'deletes': deletes,
      }),
      flush: true,
    );
    _pendingCountController.add(uploads.length + deletes.length);
  }

  Future<void> _emitPendingCount() async {
    final queue = await _readQueue();
    _pendingCountController.add(queue.uploads.length + queue.deletes.length);
  }

  /// Adiciona um novo anexo à fila local e dispara a sincronização imediata.
  Future<void> enqueueUpload(PendingReceiptUpload item) async {
    if (kIsWeb) return;
    final queue = await _readQueue();
    final updatedUploads = [
      ...queue.uploads.where((u) => u.expenseId != item.expenseId),
      item,
    ];
    await _writeQueue(uploads: updatedUploads, deletes: queue.deletes);
    unawaited(syncPending());
  }

  /// Enfileira a exclusão no bucket OCI (remove eventual upload pendente da mesma chave).
  Future<void> enqueueDelete(String storageKey) async {
    if (storageKey.trim().isEmpty) return;
    if (kIsWeb) {
      try {
        await _gateway.deleteFile(storageKey);
      } catch (_) {
        // Ignora erro de rede pontual na Web; exclusão de arquivo é best-effort.
      }
      return;
    }

    final queue = await _readQueue();
    final wasStillPendingUpload = queue.uploads.any(
      (u) => u.storageKey == storageKey,
    );

    final updatedUploads = queue.uploads
        .where((u) => u.storageKey != storageKey)
        .toList();
    final updatedDeletes = [
      ...queue.deletes,
      if (!wasStillPendingUpload && !queue.deletes.contains(storageKey))
        storageKey,
    ];

    await _writeQueue(uploads: updatedUploads, deletes: updatedDeletes);
    unawaited(syncPending());
  }

  /// Wi-Fi e Ethernet contam como conexão sem custo de dados móveis.
  bool _isUnmetered(List<ConnectivityResult> results) {
    return results.contains(ConnectivityResult.wifi) ||
        results.contains(ConnectivityResult.ethernet);
  }

  /// Processa todos os uploads e exclusões pendentes quando houver rede e sessão ativa.
  ///
  /// Com a preferência "só no Wi-Fi" ligada, os uploads aguardam uma conexão
  /// Wi-Fi/Ethernet (as exclusões, que são leves, seguem normalmente).
  /// [forceMobileData] ignora essa preferência (sincronização manual).
  Future<void> syncPending({bool forceMobileData = false}) async {
    if (kIsWeb) return;
    if (_isSyncing) return;
    if (_auth.currentUser == null) return;

    final connectivity = await _connectivity.checkConnectivity();
    final hasNetwork = connectivity.any(
      (result) => result != ConnectivityResult.none,
    );
    if (!hasNetwork) return;

    final canUploadNow =
        forceMobileData || !_uploadOnWifiOnly() || _isUnmetered(connectivity);

    _isSyncing = true;
    try {
      final queue = await _readQueue();
      if (queue.uploads.isEmpty && queue.deletes.isEmpty) {
        _pendingCountController.add(0);
        return;
      }

      final remainingUploads = <PendingReceiptUpload>[];
      for (final item in queue.uploads) {
        if (!canUploadNow) {
          // Fica na fila até haver Wi-Fi (ou até o usuário forçar o envio).
          remainingUploads.add(item);
          continue;
        }

        final localFile = File(item.localPath);
        if (!await localFile.exists()) {
          _expenseRepository.updateReceiptStatus(
            ownerId: item.ownerId,
            groupId: item.groupId,
            expenseId: item.expenseId,
            status: 'error',
          );
          continue;
        }

        try {
          await _gateway.uploadFile(
            storageKey: item.storageKey,
            file: localFile,
            mimeType: item.mimeType,
          );

          await _gateway.saveLocalCopyToCache(
            storageKey: item.storageKey,
            localPath: item.localPath,
          );

          _expenseRepository.updateReceiptStatus(
            ownerId: item.ownerId,
            groupId: item.groupId,
            expenseId: item.expenseId,
            status: 'synced',
          );
        } on OciGatewayException catch (e) {
          if (e.isPermanentClientError) {
            _expenseRepository.updateReceiptStatus(
              ownerId: item.ownerId,
              groupId: item.groupId,
              expenseId: item.expenseId,
              status: 'error',
            );
          } else {
            remainingUploads.add(item);
          }
        } catch (_) {
          // Queda temporária de rede: mantém na fila para a próxima reconexão
          remainingUploads.add(item);
        }
      }

      final remainingDeletes = <String>[];
      for (final storageKey in queue.deletes) {
        try {
          await _gateway.deleteFile(storageKey);
        } on OciGatewayException catch (e) {
          if (!e.isPermanentClientError) {
            remainingDeletes.add(storageKey);
          }
        } catch (_) {
          remainingDeletes.add(storageKey);
        }
      }

      await _writeQueue(uploads: remainingUploads, deletes: remainingDeletes);
    } finally {
      _isSyncing = false;
    }
  }

  void dispose() {
    _connectivitySub?.cancel();
    _authSub?.cancel();
    _pendingCountController.close();
  }
}
