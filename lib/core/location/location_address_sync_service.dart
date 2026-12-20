import 'dart:async';
import 'dart:convert';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../../features/expenses/data/expense_repository.dart';
import '../../features/expenses/domain/expense_location.dart';
import 'location_service.dart';

/// Item enfileirado localmente para resolver o endereço legível via
/// OpenStreetMap assim que o aparelho voltar a ter conexão com a internet.
class PendingLocationResolution {
  const PendingLocationResolution({
    required this.expenseId,
    required this.ownerId,
    required this.latitude,
    required this.longitude,
    this.groupId,
    this.customName,
  });

  final String expenseId;
  final String ownerId;
  final String? groupId;
  final double latitude;
  final double longitude;
  final String? customName;

  factory PendingLocationResolution.fromJson(Map<String, dynamic> json) {
    return PendingLocationResolution(
      expenseId: json['expenseId'] as String,
      ownerId: json['ownerId'] as String,
      groupId: json['groupId'] as String?,
      latitude: (json['latitude'] as num).toDouble(),
      longitude: (json['longitude'] as num).toDouble(),
      customName: json['customName'] as String?,
    );
  }

  Map<String, dynamic> toJson() => {
    'expenseId': expenseId,
    'ownerId': ownerId,
    'groupId': groupId,
    'latitude': latitude,
    'longitude': longitude,
    'customName': customName,
  };
}

/// Sincroniza em segundo plano despesas salvas offline (apenas com GPS) para
/// preencher o endereço legível via OpenStreetMap quando a internet retornar.
class LocationAddressSyncService {
  LocationAddressSyncService({
    required this._locationService,
    required this._expenseRepository,
    required this._prefs,
    Connectivity? connectivity,
  }) : _connectivity = connectivity ?? Connectivity();

  static const String _storageKey = 'pending_location_resolutions_v1';

  final LocationService _locationService;
  final ExpenseRepository _expenseRepository;
  final SharedPreferences _prefs;
  final Connectivity _connectivity;

  StreamSubscription<List<ConnectivityResult>>? _connectivitySub;
  bool _initialized = false;
  bool _isSyncing = false;

  void startListening() {
    if (_initialized) return;
    _initialized = true;

    _connectivitySub = _connectivity.onConnectivityChanged.listen((results) {
      final online = results.any((r) => r != ConnectivityResult.none);
      if (online) {
        unawaited(syncPending());
      }
    });

    unawaited(syncPending());
  }

  List<PendingLocationResolution> _loadQueue() {
    final raw = _prefs.getString(_storageKey);
    if (raw == null || raw.isEmpty) return [];
    try {
      final decoded = jsonDecode(raw);
      if (decoded is! List) return [];
      return decoded
          .whereType<Map>()
          .map(
            (e) => PendingLocationResolution.fromJson(
              Map<String, dynamic>.from(e),
            ),
          )
          .toList();
    } catch (_) {
      return [];
    }
  }

  Future<void> _saveQueue(List<PendingLocationResolution> queue) async {
    await _prefs.setString(
      _storageKey,
      jsonEncode(queue.map((e) => e.toJson()).toList()),
    );
  }

  Future<void> enqueue(PendingLocationResolution item) async {
    final queue = _loadQueue()
      ..removeWhere((e) => e.expenseId == item.expenseId)
      ..add(item);
    await _saveQueue(queue);
    unawaited(syncPending());
  }

  Future<void> syncPending() async {
    if (_isSyncing) return;

    final queue = _loadQueue();
    if (queue.isEmpty) return;

    final online = await _locationService.hasNetworkConnection();
    if (!online) return;

    _isSyncing = true;
    try {
      final remaining = <PendingLocationResolution>[];

      for (var i = 0; i < queue.length; i++) {
        final item = queue[i];

        // Respeita limite de 1 requisição/segundo do OpenStreetMap Nominatim.
        if (i > 0) {
          await Future<void>.delayed(const Duration(milliseconds: 1100));
        }

        final resolved = await _locationService.reverseGeocode(
          item.latitude,
          item.longitude,
        );

        if (resolved == null) {
          remaining.add(item);
          continue;
        }

        final updatedLocation = resolved.copyWith(
          name: (item.customName != null && item.customName!.trim().isNotEmpty)
              ? item.customName!.trim()
              : resolved.name,
          source: ExpenseLocationSource.currentGps,
          isAddressPending: false,
        );

        _expenseRepository.updateExpenseLocation(
          ownerId: item.ownerId,
          expenseId: item.expenseId,
          groupId: item.groupId,
          location: updatedLocation,
        );
      }

      await _saveQueue(remaining);
    } finally {
      _isSyncing = false;
    }
  }

  void dispose() {
    _connectivitySub?.cancel();
  }
}
