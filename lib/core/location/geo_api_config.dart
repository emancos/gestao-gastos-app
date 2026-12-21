import 'package:cloud_firestore/cloud_firestore.dart';

/// Configuração dinâmica da ContaCerta Geo API (Overture Maps + OSM Photon),
/// lida do documento `app_config/geo` no Firestore.
class GeoApiConfig {
  const GeoApiConfig({
    required this.baseUrl,
    this.apiKey = '',
    this.enabled = true,
  });

  final String baseUrl;
  final String apiKey;
  final bool enabled;

  bool get isConfigured => enabled && baseUrl.trim().isNotEmpty;

  /// Normaliza removendo barra final para montar `/search` e `/reverse`.
  String get normalizedBaseUrl {
    final trimmed = baseUrl.trim();
    return trimmed.endsWith('/')
        ? trimmed.substring(0, trimmed.length - 1)
        : trimmed;
  }

  factory GeoApiConfig.fromMap(Map<String, dynamic>? data) {
    if (data == null) {
      return const GeoApiConfig(baseUrl: '', enabled: false);
    }
    return GeoApiConfig(
      baseUrl: (data['baseUrl'] as String?)?.trim() ?? '',
      apiKey: (data['apiKey'] as String?)?.trim() ?? '',
      enabled: (data['enabled'] as bool?) ?? true,
    );
  }
}

/// Carrega e mantém em cache em memória a configuração de `app_config/geo`.
class GeoApiConfigLoader {
  GeoApiConfigLoader({FirebaseFirestore? firestore})
    : _firestore = firestore ?? FirebaseFirestore.instance;

  final FirebaseFirestore _firestore;
  GeoApiConfig? _cached;

  Future<GeoApiConfig?> load() async {
    if (_cached != null) return _cached;
    try {
      final doc = await _firestore
          .collection('app_config')
          .doc('geo')
          .get()
          .timeout(const Duration(seconds: 4));
      if (!doc.exists) return null;
      _cached = GeoApiConfig.fromMap(doc.data());
      return _cached;
    } catch (_) {
      return null;
    }
  }

  void clearCache() {
    _cached = null;
  }
}
