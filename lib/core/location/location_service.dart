import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:geolocator/geolocator.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';

import '../../features/expenses/domain/expense_location.dart';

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
/// usando exclusivamente OpenStreetMap Nominatim, com estratégia offline-first.
class LocationService {
  LocationService({
    http.Client? httpClient,
    Connectivity? connectivity,
  }) : _httpClient = httpClient ?? http.Client(),
       _connectivity = connectivity ?? Connectivity();

  static const String _nominatimHost = 'nominatim.openstreetmap.org';
  static const Map<String, String> _headers = {
    'User-Agent': 'GestaoContasApp/1.0 (flutter-expense-tracker)',
    'Accept': 'application/json',
    'Accept-Language': 'pt-BR,pt;q=0.9',
  };

  final http.Client _httpClient;
  final Connectivity _connectivity;

  /// Verifica se o aparelho possui alguma interface de rede ativa.
  Future<bool> hasNetworkConnection() async {
    try {
      final results = await _connectivity.checkConnectivity();
      return results.any((r) => r != ConnectivityResult.none);
    } catch (_) {
      return true;
    }
  }

  /// Captura a posição atual via GPS do dispositivo.
  ///
  /// Estratégia offline:
  /// - O GPS funciona sem internet (incluindo fallback para a última posição
  ///   conhecida caso o sinal de satélite demore em ambiente fechado).
  /// - Se o aparelho estiver sem internet ou o OpenStreetMap não responder,
  ///   retorna o `ExpenseLocation` com as coordenadas e `isAddressPending: true`
  ///   para resolução automática assim que a conexão voltar.
  Future<ExpenseLocation> getCurrentLocation({
    bool requestPermissionIfNeeded = true,
  }) async {
    final serviceEnabled = await Geolocator.isLocationServiceEnabled();
    if (!serviceEnabled) {
      throw const LocationException(
        code: LocationErrorCode.serviceDisabled,
        message: 'A localização (GPS) do aparelho está desativada.',
      );
    }

    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied && requestPermissionIfNeeded) {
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

    Position? position;
    try {
      position = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(
          accuracy: LocationAccuracy.high,
          timeLimit: Duration(seconds: 12),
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

  /// Pesquisa locais, endereços ou CEPs exclusivamente via OpenStreetMap Nominatim.
  Future<List<ExpenseLocation>> searchPlaces(String query) async {
    final trimmed = query.trim();
    if (trimmed.length < 3) return const [];

    final online = await hasNetworkConnection();
    if (!online) {
      throw const LocationException(
        code: LocationErrorCode.offline,
        message:
            'Sem conexão com a internet para pesquisar no OpenStreetMap. '
            'Você pode usar sua posição atual (GPS) mesmo offline.',
      );
    }

    final uri = Uri.https(_nominatimHost, '/search', {
      'q': trimmed,
      'format': 'jsonv2',
      'addressdetails': '1',
      'limit': '8',
      'countrycodes': 'br',
      'accept-language': 'pt-BR',
    });

    try {
      final response = await _httpClient
          .get(uri, headers: _headers)
          .timeout(const Duration(seconds: 8));

      if (response.statusCode != 200) {
        throw LocationException(
          code: LocationErrorCode.searchFailed,
          message:
              'Não foi possível consultar o OpenStreetMap (erro ${response.statusCode}).',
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
            'Sem conexão com a internet para pesquisar no OpenStreetMap. '
            'Use a posição atual (GPS) para registrar offline.',
      );
    } on TimeoutException {
      throw const LocationException(
        code: LocationErrorCode.offline,
        message:
            'A pesquisa no OpenStreetMap demorou demais. '
            'Verifique sua conexão ou use a posição atual (GPS).',
      );
    } on http.ClientException {
      throw const LocationException(
        code: LocationErrorCode.offline,
        message:
            'Não foi possível conectar ao OpenStreetMap. '
            'Você pode usar a posição atual (GPS) mesmo offline.',
      );
    } catch (_) {
      throw const LocationException(
        code: LocationErrorCode.searchFailed,
        message: 'Erro ao pesquisar endereços no OpenStreetMap.',
      );
    }
  }

  /// Converte coordenadas (latitude, longitude) em endereço legível via
  /// OpenStreetMap Nominatim `/reverse`. Retorna `null` se offline ou falhar.
  Future<ExpenseLocation?> reverseGeocode(
    double latitude,
    double longitude,
  ) async {
    final uri = Uri.https(_nominatimHost, '/reverse', {
      'lat': latitude.toString(),
      'lon': longitude.toString(),
      'format': 'jsonv2',
      'addressdetails': '1',
      'accept-language': 'pt-BR',
    });

    try {
      final response = await _httpClient
          .get(uri, headers: _headers)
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

  /// Faz o parse de um objeto JSON retornado pelo OpenStreetMap Nominatim
  /// (`/search` ou `/reverse`) em um [ExpenseLocation] amigável.
  static ExpenseLocation? parseNominatimPlace(
    Map<String, dynamic> json, {
    required ExpenseLocationSource source,
    double? fallbackLatitude,
    double? fallbackLongitude,
  }) {
    final lat =
        double.tryParse('${json['lat'] ?? ''}') ?? fallbackLatitude;
    final lng =
        double.tryParse('${json['lon'] ?? ''}') ?? fallbackLongitude;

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
