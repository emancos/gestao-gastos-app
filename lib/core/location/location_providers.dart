import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../features/expenses/presentation/expense_providers.dart';
import '../../features/settings/presentation/local_settings_providers.dart';
import 'geo_api_config.dart';
import 'location_address_sync_service.dart';
import 'location_service.dart';

final geoApiConfigLoaderProvider = Provider<GeoApiConfigLoader>((ref) {
  return GeoApiConfigLoader();
});

final locationServiceProvider = Provider<LocationService>((ref) {
  final configLoader = ref.watch(geoApiConfigLoaderProvider);
  final service = LocationService(loadGeoApiConfig: configLoader.load);
  ref.onDispose(service.dispose);
  return service;
});

final locationAddressSyncServiceProvider = Provider<LocationAddressSyncService>(
  (ref) {
    final service = LocationAddressSyncService(
      locationService: ref.watch(locationServiceProvider),
      expenseRepository: ref.watch(expenseRepositoryProvider),
      prefs: ref.watch(sharedPreferencesProvider),
    )..startListening();
    ref.onDispose(service.dispose);
    return service;
  },
);
