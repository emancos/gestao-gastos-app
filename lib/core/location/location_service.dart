import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

import '../../features/expenses/domain/expense_location.dart';
import 'geo_api_config.dart';

enum LocationErrorCode {
  serviceDisabled,
  permissionDenied,
  permissionDeniedForever,
  positionUnavailable,
  offline,
  searchFailed,
}

class LocationException implements Exception {
  const LocationException({required this.code, required this.message});

  final LocationErrorCode code;
  final String message;

  @override
  String toString() => message;
}

/// Serviço de geolocalização (GPS via Geolocator) e pesquisa/geocodificação
/// usando a ContaCerta Geo API (Overture Maps + OSM Photon) com fallback
/// automático para o OpenStreetMap Nominatim público e estratégia offline-first.
class LocationService {
  LocationService({
    http.Client? httpClient,
    Connectivity? connectivity,
    this._loadGeoApiConfig,
  }) : _httpClient = httpClient ?? http.Client(),
       _connectivity = connectivity ?? Connectivity();

  static const String _nominatimHost = 'nominatim.openstreetmap.org';
  static Map<String, String> get _nominatimHeaders => {
    if (!kIsWeb) 'User-Agent': 'GestaoContasApp/1.0 (flutter-expense-tracker)',
    'Accept': 'application/json',
    'Accept-Language': 'pt-BR,pt;q=0.9',
  };

  final http.Client _httpClient;
  final Connectivity _connectivity;
  final Future<GeoApiConfig?> Function()? _loadGeoApiConfig;

  /// Verifica se o aparelho possui alguma interface de rede ativa.
  Future<bool> hasNetworkConnection() async {
    if (kIsWeb) return true;
    try {
      final results = await _connectivity.checkConnectivity();
      return results.any((r) => r != ConnectivityResult.none);
    } catch (_) {
      return true;
    }
  }

  /// Obtém silenciosamente a última coordenada conhecida do dispositivo
  /// (sem abrir diálogo de permissão) para priorizar lojas próximas na busca.
  Future<({double latitude, double longitude})?>
  tryGetLastKnownCoordinates() async {
    if (kIsWeb) return null;
    try {
      final permission = await Geolocator.checkPermission();
      if (permission != LocationPermission.always &&
          permission != LocationPermission.whileInUse) {
        return null;
      }
      final pos = await Geolocator.getLastKnownPosition();
      if (pos == null) return null;
      return (latitude: pos.latitude, longitude: pos.longitude);
    } catch (_) {
      return null;
    }
  }

  /// Captura a posição atual via GPS do dispositivo.
  ///
  /// Estratégia offline:
  /// - O GPS funciona sem internet (com fallback para última posição conhecida).
  /// - Se o aparelho estiver sem internet ou a geocodificação falhar, retorna
  ///   `ExpenseLocation` com coordenadas e `isAddressPending: true` para
  ///   resolução automática assim que a conexão voltar.
  Future<ExpenseLocation> getCurrentLocation({
    bool requestPermissionIfNeeded = true,
  }) async {
    Position? position;

    if (kIsWeb) {
      // No navegador, `navigator.geolocation.getCurrentPosition()` já respeita
      // a permissão habilitada e solicita ao usuário se ainda estiver em "prompt".
      // Evita `checkPermission()` (que retorna `unableToDetermine` em vários browsers)
      // e evita `getLastKnownPosition()` (não suportado na Web).
      try {
        position = await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.medium,
            timeLimit: Duration(seconds: 20),
          ),
        );
      } on PermissionDeniedException {
        throw const LocationException(
          code: LocationErrorCode.permissionDeniedForever,
          message:
              'Permissão de localização bloqueada no navegador. Libere o acesso à localização no ícone de cadeado da barra de endereços e tente novamente.',
        );
      } on LocationServiceDisabledException {
        throw const LocationException(
          code: LocationErrorCode.serviceDisabled,
          message:
              'Geolocalização indisponível no navegador. Verifique se o site está em HTTPS e se a localização do sistema está ativada.',
        );
      } on TimeoutException {
        throw const LocationException(
          code: LocationErrorCode.positionUnavailable,
          message:
              'Tempo esgotado ao obter localização no navegador. Tente novamente ou pesquise o endereço abaixo.',
        );
      } catch (_) {
        throw const LocationException(
          code: LocationErrorCode.positionUnavailable,
          message:
              'Não foi possível obter sua localização no navegador. Verifique se o site está em HTTPS e com permissão liberada.',
        );
      }
    } else {
      final serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!serviceEnabled) {
        throw const LocationException(
          code: LocationErrorCode.serviceDisabled,
          message: 'A localização (GPS) do aparelho está desativada.',
        );
      }

      var permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied &&
          requestPermissionIfNeeded) {
        permission = await Geolocator.requestPermission();
      }

      if (permission == LocationPermission.denied) {
        throw const LocationException(
          code: LocationErrorCode.permissionDenied,
          message: 'Permissão de localização negada.',
        );
      }

      if (permission == LocationPermission.deniedForever) {
        throw const LocationException(
          code: LocationErrorCode.permissionDeniedForever,
          message:
              'Permissão de localização bloqueada. Ative nas configurações do aparelho.',
        );
      }

      try {
        position = await Geolocator.getCurrentPosition(
          locationSettings: const LocationSettings(
            accuracy: LocationAccuracy.best,
            timeLimit: Duration(seconds: 15),
          ),
        );
      } on TimeoutException {
        position = await Geolocator.getLastKnownPosition();
      } catch (_) {
        position = await Geolocator.getLastKnownPosition();
      }

      if (position == null) {
        throw const LocationException(
          code: LocationErrorCode.positionUnavailable,
          message:
              'Não foi possível obter sua posição atual pelo GPS. Tente novamente em um local aberto.',
        );
      }
    }

    final lat = position.latitude;
    final lng = position.longitude;

    final online = await hasNetworkConnection();
    if (online) {
      final resolved = await reverseGeocode(lat, lng);
      if (resolved != null) {
        return resolved.copyWith(
          source: ExpenseLocationSource.currentGps,
          isAddressPending: false,
        );
      }
    }

    // Fallback offline: salva coordenadas válidas e marca endereço como pendente.
    return ExpenseLocation(
      address: ExpenseLocation.formatCoordinates(lat, lng),
      latitude: lat,
      longitude: lng,
      source: ExpenseLocationSource.currentGps,
      isAddressPending: true,
    );
  }

  /// Normaliza consultas para serviços externos (ex.: formata CEP de 8 dígitos
  /// `59300000` para `59300-000` e remove espaços redundantes).
  static String normalizeSearchQueryForExternalApi(String query) {
    final formattedCep = query.replaceAllMapped(
      RegExp(r'\b(\d{5})-?(\d{3})\b'),
      (m) => '${m.group(1)}-${m.group(2)}',
    );
    return formattedCep.replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  /// Pesquisa lojas, endereços ou CEPs usando a ContaCerta Geo API (Overture +
  /// Photon OSM) quando configurada, com fallback automático para Nominatim.
  Future<List<ExpenseLocation>> searchPlaces(
    String query, {
    double? biasLatitude,
    double? biasLongitude,
  }) async {
    final trimmed = query.trim();
    if (trimmed.length < 3) return const [];

    final online = await hasNetworkConnection();
    if (!online) {
      throw const LocationException(
        code: LocationErrorCode.offline,
        message:
            'Sem conexão com a internet para pesquisar locais. '
            'Você pode usar sua posição atual (GPS) mesmo offline.',
      );
    }

    // 1. Tenta a Geo API própria (Overture Places + OSM Photon)
    final geoConfig = await _tryLoadGeoConfig();
    if (geoConfig != null && geoConfig.isConfigured) {
      final customResults = await _searchViaGeoApi(
        config: geoConfig,
        query: trimmed,
        biasLatitude: biasLatitude,
        biasLongitude: biasLongitude,
      );
      if (customResults != null && customResults.isNotEmpty) {
        return customResults;
      }
    }

    // 2. Fallback automático: OpenStreetMap Nominatim público (quando a Geo API
    //    está fora do ar ou não encontrou o endereço pesquisado)
    return _searchViaNominatim(
      normalizeSearchQueryForExternalApi(trimmed),
      biasLatitude: biasLatitude,
      biasLongitude: biasLongitude,
    );
  }

  Future<GeoApiConfig?> _tryLoadGeoConfig() async {
    final loader = _loadGeoApiConfig;
    if (loader == null) return null;
    try {
      return await loader();
    } catch (_) {
      return null;
    }
  }

  Future<List<ExpenseLocation>?> _searchViaGeoApi({
    required GeoApiConfig config,
    required String query,
    double? biasLatitude,
    double? biasLongitude,
  }) async {
    final baseUri = Uri.tryParse('${config.normalizedBaseUrl}/search');
    if (baseUri == null) return null;

    final params = <String, String>{
      'q': query,
      'limit': '8',
      if (biasLatitude != null && biasLongitude != null) ...{
        'lat': biasLatitude.toString(),
        'lon': biasLongitude.toString(),
      },
    };
    final uri = baseUri.replace(queryParameters: params);
    final headers = <String, String>{
      'Accept': 'application/json',
      if (config.apiKey.isNotEmpty) 'X-Api-Key': config.apiKey,
    };

    try {
      final response = await _httpClient
          .get(uri, headers: headers)
          .timeout(const Duration(seconds: 7));

      if (response.statusCode != 200) return null;

      final decoded = jsonDecode(response.body);
      if (decoded is! List) return null;

      final results = <ExpenseLocation>[];
      for (final item in decoded) {
        if (item is Map) {
          final parsed = parseNominatimPlace(
            Map<String, dynamic>.from(item),
            source: ExpenseLocationSource.search,
          );
          if (parsed != null) results.add(parsed);
        }
      }
      return results;
    } catch (_) {
      // Falha na Geo API -> permite fallback automático para Nominatim.
      return null;
    }
  }

  Future<List<ExpenseLocation>> _searchViaNominatim(
    String trimmed, {
    double? biasLatitude,
    double? biasLongitude,
  }) async {
    final params = <String, String>{
      'q': trimmed,
      'format': 'jsonv2',
      'addressdetails': '1',
      'limit': '8',
      'countrycodes': 'br',
      'accept-language': 'pt-BR',
    };
    if (biasLatitude != null && biasLongitude != null) {
      // Viewbox de ~50 km ao redor do ponto de referência (sem bounded=1, para
      // priorizar locais próximos sem bloquear pesquisas explícitas em outras cidades)
      final left = (biasLongitude - 0.45).toStringAsFixed(5);
      final right = (biasLongitude + 0.45).toStringAsFixed(5);
      final top = (biasLatitude + 0.45).toStringAsFixed(5);
      final bottom = (biasLatitude - 0.45).toStringAsFixed(5);
      params['viewbox'] = '$left,$top,$right,$bottom';
    }
    final uri = Uri.https(_nominatimHost, '/search', params);

    try {
      final response = await _httpClient
          .get(uri, headers: _nominatimHeaders)
          .timeout(const Duration(seconds: 8));

      if (response.statusCode != 200) {
        throw LocationException(
          code: LocationErrorCode.searchFailed,
          message:
              'Não foi possível consultar o serviço de mapas (erro ${response.statusCode}).',
        );
      }

      final decoded = jsonDecode(response.body);
      if (decoded is! List) return const [];

      final results = <ExpenseLocation>[];
      for (final item in decoded) {
        if (item is Map) {
          final parsed = parseNominatimPlace(
            Map<String, dynamic>.from(item),
            source: ExpenseLocationSource.search,
          );
          if (parsed != null) results.add(parsed);
        }
      }
      return results;
    } on LocationException {
      rethrow;
    } on SocketException {
      throw const LocationException(
        code: LocationErrorCode.offline,
        message:
            'Sem conexão com a internet para pesquisar locais. '
            'Use a posição atual (GPS) para registrar offline.',
      );
    } on TimeoutException {
      throw const LocationException(
        code: LocationErrorCode.offline,
        message:
            'A pesquisa de locais demorou demais. '
            'Verifique sua conexão ou use a posição atual (GPS).',
      );
    } on http.ClientException {
      throw const LocationException(
        code: LocationErrorCode.offline,
        message:
            'Não foi possível conectar ao serviço de mapas. '
            'Você pode usar a posição atual (GPS) mesmo offline.',
      );
    } catch (_) {
      throw const LocationException(
        code: LocationErrorCode.searchFailed,
        message: 'Erro ao pesquisar endereços.',
      );
    }
  }

  /// Converte coordenadas (latitude, longitude) em endereço/loja legível.
  /// Tenta primeiro a ContaCerta Geo API (que identifica também o nome da loja
  /// em até 35m via Overture) e faz fallback automático para Nominatim público.
  Future<ExpenseLocation?> reverseGeocode(
    double latitude,
    double longitude,
  ) async {
    final geoConfig = await _tryLoadGeoConfig();
    if (geoConfig != null && geoConfig.isConfigured) {
      final fromGeoApi = await _reverseViaGeoApi(
        config: geoConfig,
        latitude: latitude,
        longitude: longitude,
      );
      if (fromGeoApi != null) return fromGeoApi;
    }

    final uri = Uri.https(_nominatimHost, '/reverse', {
      'lat': latitude.toString(),
      'lon': longitude.toString(),
      'format': 'jsonv2',
      'addressdetails': '1',
      'accept-language': 'pt-BR',
    });

    try {
      final response = await _httpClient
          .get(uri, headers: _nominatimHeaders)
          .timeout(const Duration(seconds: 6));

      if (response.statusCode != 200) return null;

      final decoded = jsonDecode(response.body);
      if (decoded is! Map) return null;

      return parseNominatimPlace(
        Map<String, dynamic>.from(decoded),
        source: ExpenseLocationSource.currentGps,
        fallbackLatitude: latitude,
        fallbackLongitude: longitude,
      );
    } catch (_) {
      return null;
    }
  }

  Future<ExpenseLocation?> _reverseViaGeoApi({
    required GeoApiConfig config,
    required double latitude,
    required double longitude,
  }) async {
    final baseUri = Uri.tryParse('${config.normalizedBaseUrl}/reverse');
    if (baseUri == null) return null;

    final uri = baseUri.replace(
      queryParameters: {
        'lat': latitude.toString(),
        'lon': longitude.toString(),
      },
    );
    final headers = <String, String>{
      'Accept': 'application/json',
      if (config.apiKey.isNotEmpty) 'X-Api-Key': config.apiKey,
    };

    try {
      final response = await _httpClient
          .get(uri, headers: headers)
          .timeout(const Duration(seconds: 6));

      if (response.statusCode != 200) return null;

      final decoded = jsonDecode(response.body);
      if (decoded is! Map) return null;

      return parseNominatimPlace(
        Map<String, dynamic>.from(decoded),
        source: ExpenseLocationSource.currentGps,
        fallbackLatitude: latitude,
        fallbackLongitude: longitude,
      );
    } catch (_) {
      return null;
    }
  }

  /// Faz o parse de um objeto JSON no formato Nominatim `jsonv2` (retornado
  /// tanto pela ContaCerta Geo API quanto pelo OpenStreetMap Nominatim).
  static ExpenseLocation? parseNominatimPlace(
    Map<String, dynamic> json, {
    required ExpenseLocationSource source,
    double? fallbackLatitude,
    double? fallbackLongitude,
  }) {
    final lat = double.tryParse('${json['lat'] ?? ''}') ?? fallbackLatitude;
    final lng = double.tryParse('${json['lon'] ?? ''}') ?? fallbackLongitude;

    final rawName = (json['name'] as String?)?.trim();
    final displayName = (json['display_name'] as String?)?.trim() ?? '';
    final addressMap = json['address'] is Map
        ? Map<String, dynamic>.from(json['address'] as Map)
        : const <String, dynamic>{};

    final postalCode = (addressMap['postcode'] as String?)?.trim();
    final formattedAddress = _formatAddressFromDetails(
      addressMap,
      fallbackDisplayName: displayName,
      latitude: lat,
      longitude: lng,
    );

    if (formattedAddress.isEmpty && (rawName == null || rawName.isEmpty)) {
      return null;
    }

    // Evita repetir o nome quando ele já é exatamente igual ao logradouro.
    final road = (addressMap['road'] as String?)?.trim();
    final effectiveName =
        (rawName != null &&
            rawName.isNotEmpty &&
            rawName != road &&
            rawName != formattedAddress)
        ? rawName
        : null;

    return ExpenseLocation(
      name: effectiveName,
      address: formattedAddress.isNotEmpty ? formattedAddress : rawName!,
      postalCode: (postalCode != null && postalCode.isNotEmpty)
          ? postalCode
          : null,
      latitude: lat,
      longitude: lng,
      source: source,
      isAddressPending: false,
    );
  }

  static String _formatAddressFromDetails(
    Map<String, dynamic> details, {
    required String fallbackDisplayName,
    double? latitude,
    double? longitude,
  }) {
    String? pick(List<String> keys) {
      for (final key in keys) {
        final v = (details[key] as String?)?.trim();
        if (v != null && v.isNotEmpty) return v;
      }
      return null;
    }

    final road = pick(['road', 'pedestrian', 'footway', 'path']);
    final houseNumber = pick(['house_number']);
    final suburb = pick([
      'suburb',
      'neighbourhood',
      'quarter',
      'city_district',
    ]);
    final city = pick(['city', 'town', 'village', 'municipality']);
    final state = pick(['state_code', 'state']);
    final postcode = pick(['postcode']);

    final parts = <String>[];
    if (road != null) {
      parts.add(houseNumber != null ? '$road, $houseNumber' : road);
    }
    if (suburb != null && !parts.contains(suburb)) {
      parts.add(suburb);
    }
    if (city != null) {
      parts.add(state != null ? '$city - $state' : city);
    } else if (state != null) {
      parts.add(state);
    }
    if (postcode != null && parts.isNotEmpty) {
      parts.add(postcode);
    }

    if (parts.isNotEmpty) return parts.join(', ');
    if (fallbackDisplayName.isNotEmpty) return fallbackDisplayName;
    if (latitude != null && longitude != null) {
      return ExpenseLocation.formatCoordinates(latitude, longitude);
    }
    return '';
  }

  /// Abre a localização no aplicativo de mapas padrão do dispositivo.
  Future<bool> openInMaps(ExpenseLocation location) async {
    final Uri uri;
    if (location.hasCoordinates) {
      final lat = location.latitude!;
      final lng = location.longitude!;
      uri = Uri.https('www.google.com', '/maps/search/', {
        'api': '1',
        'query': '$lat,$lng',
      });
    } else {
      uri = Uri.https('www.google.com', '/maps/search/', {
        'api': '1',
        'query': location.displayLabel,
      });
    }

    return launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  Future<void> openAppSettings() => Geolocator.openAppSettings();
  Future<void> openLocationSettings() => Geolocator.openLocationSettings();

  void dispose() {
    _httpClient.close();
  }
}
