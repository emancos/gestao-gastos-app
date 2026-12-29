import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:gestao_contas_app/core/location/geo_api_config.dart';
import 'package:gestao_contas_app/core/location/location_service.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

void main() {
  group('LocationService - normalização e viés de pesquisa', () {
    test('normalizeSearchQueryForExternalApi formata CEP de 8 dígitos com hífen', () {
      expect(
        LocationService.normalizeSearchQueryForExternalApi(
          '  Santa Rita   59300000  ',
        ),
        'Santa Rita 59300-000',
      );
      expect(
        LocationService.normalizeSearchQueryForExternalApi('Santa Rita, Caicó'),
        'Santa Rita, Caicó',
      );
      expect(
        LocationService.normalizeSearchQueryForExternalApi('59300-000'),
        '59300-000',
      );
    });

    test('searchPlaces envia lat/lon de viés para a Geo API própria', () async {
      Uri? capturedUri;
      final mockClient = MockClient((request) async {
        capturedUri = request.url;
        return http.Response(
          jsonEncode([
            {
              'lat': '-6.4589',
              'lon': '-37.0978',
              'name': 'Farmácia Santa Rita',
              'display_name': 'Farmácia Santa Rita, Caicó, RN, 59300-000',
              'address': {
                'road': 'Av. Coronel Martinho',
                'city': 'Caicó',
                'state': 'RN',
                'postcode': '59300-000',
              },
            },
          ]),
          200,
          headers: {'content-type': 'application/json'},
        );
      });

      final service = LocationService(
        httpClient: mockClient,
        loadGeoApiConfig: () async => const GeoApiConfig(
          baseUrl: 'https://geo.exemplo.tec.br',
          apiKey: 'secret',
        ),
      );

      final results = await service.searchPlaces(
        'Santa Rita Caicó',
        biasLatitude: -6.4589,
        biasLongitude: -37.0978,
      );

      expect(results, hasLength(1));
      expect(results.first.name, 'Farmácia Santa Rita');
      expect(capturedUri?.path, '/search');
      expect(capturedUri?.queryParameters['q'], 'Santa Rita Caicó');
      expect(capturedUri?.queryParameters['lat'], '-6.4589');
      expect(capturedUri?.queryParameters['lon'], '-37.0978');
    });
  });
}
