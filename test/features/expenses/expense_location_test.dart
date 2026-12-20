import 'dart:convert';
import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:gestao_contas_app/core/location/location_service.dart';
import 'package:gestao_contas_app/features/expenses/domain/expense_location.dart';
import 'package:gestao_contas_app/features/payment_methods/domain/payment_method.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

class _FakeConnectivity implements Connectivity {
  _FakeConnectivity(this._results);

  final List<ConnectivityResult> _results;

  @override
  Future<List<ConnectivityResult>> checkConnectivity() async => _results;

  @override
  Stream<List<ConnectivityResult>> get onConnectivityChanged =>
      const Stream.empty();
}

void main() {
  group('ExpenseLocation', () {
    test('toMap e fromMap preservam todos os campos', () {
      const original = ExpenseLocation(
        name: 'Supermercado Central',
        address: 'Av. Paulista, 1000, Bela Vista, São Paulo - SP, 01310-100',
        postalCode: '01310-100',
        latitude: -23.561414,
        longitude: -46.6558819,
        source: ExpenseLocationSource.search,
        isAddressPending: false,
      );

      final restored = ExpenseLocation.fromMap(original.toMap());

      expect(restored, original);
      expect(restored!.hasCoordinates, isTrue);
      expect(restored.hasName, isTrue);
      expect(restored.displayTitle, 'Supermercado Central');
    });

    test('fromMap retorna null para mapa vazio ou nulo', () {
      expect(ExpenseLocation.fromMap(null), isNull);
      expect(ExpenseLocation.fromMap(const {}), isNull);
    });

    test('regra de obrigatoriedade vale apenas para pagamentos com cartão', () {
      expect(
        ExpenseLocation.isRequiredForPaymentMethod(
          PaymentMethodType.creditCard,
        ),
        isTrue,
      );
      expect(
        ExpenseLocation.isRequiredForPaymentMethod(PaymentMethodType.debitCard),
        isTrue,
      );
      expect(
        ExpenseLocation.isRequiredForPaymentMethod(PaymentMethodType.pix),
        isFalse,
      );
      expect(
        ExpenseLocation.isRequiredForPaymentMethod(PaymentMethodType.cash),
        isFalse,
      );
      expect(
        ExpenseLocation.isRequiredForPaymentMethod(
          PaymentMethodType.bankAccount,
        ),
        isFalse,
      );
      expect(ExpenseLocation.isRequiredForPaymentMethod(null), isFalse);
    });
  });

  group('LocationService (OpenStreetMap Nominatim)', () {
    test('searchPlaces faz parse correto da resposta do OpenStreetMap', () async {
      final mockClient = MockClient((request) async {
        expect(request.url.host, 'nominatim.openstreetmap.org');
        expect(request.url.path, '/search');
        expect(request.url.queryParameters['q'], '01310-100');

        return http.Response.bytes(
          utf8.encode(
            jsonEncode([
              {
                'lat': '-23.561414',
                'lon': '-46.6558819',
                'name': 'MASP',
                'display_name': 'MASP, Avenida Paulista, Bela Vista, São Paulo',
                'address': {
                  'road': 'Avenida Paulista',
                  'house_number': '1578',
                  'suburb': 'Bela Vista',
                  'city': 'São Paulo',
                  'state': 'São Paulo',
                  'postcode': '01310-200',
                },
              },
            ]),
          ),
          200,
          headers: {'content-type': 'application/json; charset=utf-8'},
        );
      });

      final service = LocationService(
        httpClient: mockClient,
        connectivity: _FakeConnectivity([ConnectivityResult.wifi]),
      );

      final places = await service.searchPlaces('01310-100');

      expect(places.length, 1);
      expect(places.first.name, 'MASP');
      expect(
        places.first.address,
        'Avenida Paulista, 1578, Bela Vista, São Paulo - São Paulo, 01310-200',
      );
      expect(places.first.postalCode, '01310-200');
      expect(places.first.latitude, closeTo(-23.561414, 0.00001));
      expect(places.first.longitude, closeTo(-46.6558819, 0.00001));
      expect(places.first.isAddressPending, isFalse);
    });

    test('searchPlaces lança erro offline quando sem internet', () async {
      final service = LocationService(
        httpClient: MockClient((_) async => http.Response('[]', 200)),
        connectivity: _FakeConnectivity([ConnectivityResult.none]),
      );

      await expectLater(
        () => service.searchPlaces('Avenida Paulista'),
        throwsA(
          isA<LocationException>().having(
            (e) => e.code,
            'code',
            LocationErrorCode.offline,
          ),
        ),
      );
    });

    test('reverseGeocode retorna null em erro de rede sem lançar exceção', () async {
      final service = LocationService(
        httpClient: MockClient((_) async {
          throw const SocketException('Sem rede');
        }),
        connectivity: _FakeConnectivity([ConnectivityResult.mobile]),
      );

      final result = await service.reverseGeocode(-23.5614, -46.6558);
      expect(result, isNull);
    });
  });
}
