import '../../payment_methods/domain/payment_method.dart';

/// Origem da localização registrada em uma despesa.
enum ExpenseLocationSource {
  currentGps,
  search,
  manual;

  String get label => switch (this) {
    ExpenseLocationSource.currentGps => 'Posição atual (GPS)',
    ExpenseLocationSource.search => 'Pesquisa OpenStreetMap',
    ExpenseLocationSource.manual => 'Local personalizado',
  };

  static ExpenseLocationSource fromString(String? value) {
    return ExpenseLocationSource.values.firstWhere(
      (e) => e.name == value,
      orElse: () => ExpenseLocationSource.search,
    );
  }
}

/// Localização associada a uma despesa (individual ou compartilhada em grupo).
class ExpenseLocation {
  const ExpenseLocation({
    required this.address,
    this.name,
    this.postalCode,
    this.latitude,
    this.longitude,
    this.source = ExpenseLocationSource.search,
    this.isAddressPending = false,
  });

  /// Nome amigável do estabelecimento/local (ex: "Supermercado Central").
  final String? name;

  /// Endereço completo ou coordenadas formatadas (quando capturado offline).
  final String address;

  /// CEP quando fornecido pelo OpenStreetMap.
  final String? postalCode;

  final double? latitude;
  final double? longitude;
  final ExpenseLocationSource source;

  /// `true` quando a posição foi capturada via GPS sem internet e o endereço
  /// legível ainda aguarda resolução via OpenStreetMap ao reconectar.
  final bool isAddressPending;

  bool get hasCoordinates => latitude != null && longitude != null;

  bool get hasName => name != null && name!.trim().isNotEmpty;

  /// Título principal para exibição em cards, listas e exportações.
  String get displayTitle => hasName ? name!.trim() : address;

  /// Texto compacto combinando nome e endereço quando ambos existem.
  String get displayLabel {
    if (!hasName) return address;
    final trimmedName = name!.trim();
    if (address.trim().isEmpty || address.trim() == trimmedName) {
      return trimmedName;
    }
    return '$trimmedName • $address';
  }

  /// Formata coordenadas legíveis para exibição/fallback offline.
  static String formatCoordinates(double latitude, double longitude) {
    return 'Coordenadas: ${latitude.toStringAsFixed(5)}, ${longitude.toStringAsFixed(5)}';
  }

  /// Regra de negócio: localização é obrigatória para pagamentos com cartão
  /// (crédito ou débito).
  static bool isRequiredForPaymentMethod(PaymentMethodType? type) {
    return type?.isCard == true;
  }

  ExpenseLocation copyWith({
    String? name,
    bool clearName = false,
    String? address,
    String? postalCode,
    bool clearPostalCode = false,
    double? latitude,
    double? longitude,
    ExpenseLocationSource? source,
    bool? isAddressPending,
  }) {
    return ExpenseLocation(
      name: clearName ? null : (name ?? this.name),
      address: address ?? this.address,
      postalCode: clearPostalCode ? null : (postalCode ?? this.postalCode),
      latitude: latitude ?? this.latitude,
      longitude: longitude ?? this.longitude,
      source: source ?? this.source,
      isAddressPending: isAddressPending ?? this.isAddressPending,
    );
  }

  static ExpenseLocation? fromMap(Map<String, dynamic>? map) {
    if (map == null) return null;

    final rawName = (map['name'] as String?)?.trim();
    final rawAddress = (map['address'] as String?)?.trim() ?? '';
    final rawPostalCode = (map['postalCode'] as String?)?.trim();
    final lat = (map['latitude'] as num?)?.toDouble();
    final lng = (map['longitude'] as num?)?.toDouble();

    if (rawAddress.isEmpty &&
        (rawName == null || rawName.isEmpty) &&
        (lat == null || lng == null)) {
      return null;
    }

    final effectiveAddress = rawAddress.isNotEmpty
        ? rawAddress
        : (lat != null && lng != null)
        ? formatCoordinates(lat, lng)
        : rawName!;

    return ExpenseLocation(
      name: (rawName != null && rawName.isNotEmpty) ? rawName : null,
      address: effectiveAddress,
      postalCode: (rawPostalCode != null && rawPostalCode.isNotEmpty)
          ? rawPostalCode
          : null,
      latitude: lat,
      longitude: lng,
      source: ExpenseLocationSource.fromString(map['source'] as String?),
      isAddressPending: (map['isAddressPending'] as bool?) ?? false,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'name': hasName ? name!.trim() : null,
      'address': address.trim(),
      'postalCode': (postalCode != null && postalCode!.trim().isNotEmpty)
          ? postalCode!.trim()
          : null,
      'latitude': latitude,
      'longitude': longitude,
      'source': source.name,
      'isAddressPending': isAddressPending,
    };
  }

  @override
  bool operator ==(Object other) {
    return identical(this, other) ||
        (other is ExpenseLocation &&
            other.name == name &&
            other.address == address &&
            other.postalCode == postalCode &&
            other.latitude == latitude &&
            other.longitude == longitude &&
            other.source == source &&
            other.isAddressPending == isAddressPending);
  }

  @override
  int get hashCode => Object.hash(
    name,
    address,
    postalCode,
    latitude,
    longitude,
    source,
    isAddressPending,
  );
}
