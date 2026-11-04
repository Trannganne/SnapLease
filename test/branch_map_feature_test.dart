import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rentcam/domain/entities/branch.dart';
import 'package:rentcam/domain/entities/geo_coordinates.dart';
import 'package:rentcam/features/branches/domain/branch_repository.dart';
import 'package:rentcam/features/branches/data/branch_directions.dart';
import 'package:rentcam/features/branches/data/branch_location_service.dart';
import 'package:rentcam/features/branches/data/mapbox_geocoding_service.dart';
import 'package:rentcam/features/branches/presentation/branch_cubit.dart';
import 'package:rentcam/features/branches/presentation/branch_map_card.dart';
import 'package:rentcam/features/chat/presentation/chat_availability_cubit.dart';
import 'chatbot_feature_test.dart' show FakeChat;

class FakeBranches implements BranchRepository {
  int calls = 0;
  Completer<List<Branch>>? pending;
  final List<Branch> rows = [
    const Branch(
      id: 'SYNTHETIC-FAR',
      name: 'Far',
      address: 'Synthetic address',
      coordinates: GeoCoordinates(12, 107),
    ),
    const Branch(
      id: 'SYNTHETIC-NO-COORDS',
      name: 'No coordinates',
      address: 'Synthetic address',
    ),
    const Branch(
      id: 'SYNTHETIC-NEAR',
      name: 'Near',
      address: 'Synthetic address',
      coordinates: GeoCoordinates(10, 106),
    ),
  ];
  @override
  Future<List<Branch>> getBranches() async {
    calls++;
    return pending == null ? rows : pending!.future;
  }
}

class FakeLocation implements BranchLocationService {
  int calls = 0;
  bool denied = false;
  Completer<GeoCoordinates>? pending;
  @override
  Future<GeoCoordinates> current() async {
    calls++;
    if (denied) throw const LocationFailure('Từ chối quyền vị trí');
    return pending == null
        ? const GeoCoordinates(10.01, 106.01)
        : pending!.future;
  }
}

class _GeocodeAdapter implements HttpClientAdapter {
  _GeocodeAdapter(this.handler);
  final ResponseBody Function(RequestOptions options) handler;
  int calls = 0;
  RequestOptions? last;
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    calls++;
    last = options;
    return handler(options);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _json(Object body, [int status = 200]) => ResponseBody.fromString(
  jsonEncode(body),
  status,
  headers: {
    Headers.contentTypeHeader: [Headers.jsonContentType],
  },
);

Map<String, dynamic> _feature({
  double lon = 106.5,
  double lat = 10.5,
  String type = 'address',
  String confidence = 'exact',
  String number = '12',
}) => {
  'type': 'Feature',
  'geometry': {
    'type': 'Point',
    'coordinates': [lon, lat],
  },
  'properties': {
    'feature_type': type,
    'name': '$number Synthetic Street',
    'address_number': number,
    'match_code': {
      'confidence': confidence,
      'address_number': 'matched',
      'street': 'matched',
    },
  },
};

Map<String, dynamic> _collection(List<Map<String, dynamic>> features) => {
  'type': 'FeatureCollection',
  'features': features,
};

MapboxGeocodingService _service(_GeocodeAdapter adapter) =>
    MapboxGeocodingService(
      token: 'pk.${'a' * 30}',
      dio: Dio()..httpClientAdapter = adapter,
    );

class _FakeGeocoder implements BranchGeocoder {
  _FakeGeocoder(this.handler);
  final Future<GeocodeResult> Function(String address) handler;
  final calls = <String>[];
  @override
  Future<GeocodeResult> geocode(String address) {
    calls.add(address);
    return handler(address);
  }
}

void main() {
  test(
    'coordinate pairs must be numeric, finite and in range; zero is valid',
    () {
      for (final pair in [
        [null, 1],
        [1, null],
        ['10', 106],
        [91, 106],
        [10, -181],
        [double.nan, 106],
        [10, double.infinity],
      ]) {
        expect(GeoCoordinates.parse(pair[0], pair[1]), isNull);
      }
      expect(GeoCoordinates.parse(0, 0), isNotNull);
      expect(GeoCoordinates.parse(-90, 180), isNotNull);
      expect(
        Branch.fromJson({
          'maCuaHang': 'SYNTHETIC',
          'tenCuaHang': 'Test',
          'viDo': 1,
        }).coordinates,
        isNull,
      );
      expect(
        const GeoCoordinates(0, 0).distanceKmTo(const GeoCoordinates(0, 1)),
        closeTo(111.195, 0.01),
      );
    },
  );
  test(
    'load never requests location; nearest excludes branches without coordinates',
    () async {
      final repo = FakeBranches();
      final location = FakeLocation();
      final cubit = BranchCubit(repository: repo, locationService: location);
      await cubit.load();
      expect(location.calls, 0);
      expect(cubit.state.branches.length, 3);
      await cubit.locate(nearest: true);
      expect(location.calls, 1);
      expect(cubit.state.selectedId, 'SYNTHETIC-NEAR');
      expect(cubit.state.ordered.last.id, 'SYNTHETIC-NO-COORDS');
      await cubit.close();
    },
  );
  test(
    'permission denied preserves branch list/selection and closed cubit ignores location',
    () async {
      final location = FakeLocation()..denied = true;
      final cubit = BranchCubit(
        repository: FakeBranches(),
        locationService: location,
        selectedId: 'SYNTHETIC-FAR',
      );
      await cubit.load();
      await cubit.locate(nearest: true);
      expect(cubit.state.branches.length, 3);
      expect(cubit.state.selectedId, 'SYNTHETIC-FAR');
      expect(cubit.state.locationError, contains('Từ chối'));
      location.denied = false;
      location.pending = Completer<GeoCoordinates>();
      final pending = cubit.locate(nearest: true);
      await Future<void>.delayed(Duration.zero);
      await cubit.close();
      location.pending!.complete(const GeoCoordinates(10, 106));
      await pending;
    },
  );
  test(
    'late branch fetch ignored after dispose; forged selection ignored',
    () async {
      final repo = FakeBranches()..pending = Completer<List<Branch>>();
      final cubit = BranchCubit(
        repository: repo,
        locationService: FakeLocation(),
      );
      final load = cubit.load();
      cubit.select('forged');
      expect(cubit.state.selectedId, isNull);
      await cubit.close();
      repo.pending!.complete(repo.rows);
      await load;
    },
  );
  test(
    'directions passes public destination only and preserves coordinate order',
    () async {
      Uri? sent;
      final directions = BranchDirections(
        launch: (uri) async {
          sent = uri;
          return true;
        },
      );
      expect(await directions.open(const GeoCoordinates(10, 106)), isTrue);
      expect(sent!.queryParameters, {'api': '1', 'destination': '10.0,106.0'});
      expect(sent.toString(), isNot(contains('token')));
      expect(await directions.open(const GeoCoordinates(91, 106)), isFalse);
      expect(
        await BranchDirections(
          launch: (_) async => false,
        ).open(const GeoCoordinates(10, 106)),
        isFalse,
      );
    },
  );
  test('secret/missing map tokens rejected before native widget', () {
    expect(BranchMapCard.validToken('sk.synthetic-secret'), isFalse);
    expect(BranchMapCard.validToken(''), isFalse);
    expect(BranchMapCard.validToken('pk.synthetic-test-token-12345'), isTrue);
  });
  test(
    'availability requires selection, clears old result when branch changes',
    () async {
      final cubit = ChatAvailabilityCubit(
        branches: FakeBranches(),
        repository: FakeChat(),
        productId: 'SYNTHETIC-MODEL',
      );
      await cubit.load();
      await cubit.check(DateTime(2026, 11, 1), DateTime(2026, 11, 2));
      expect(cubit.state.count, isNull);
      cubit.select('SYNTHETIC-NEAR');
      await cubit.check(DateTime(2026, 11, 2), DateTime(2026, 11, 1));
      expect(cubit.state.count, isNull);
      await cubit.check(DateTime(2026, 11, 1), DateTime(2026, 11, 2));
      expect(cubit.state.count, 1);
      cubit.select('SYNTHETIC-FAR');
      expect(cubit.state.count, isNull);
      await cubit.close();
    },
  );
  testWidgets('disabled map never fetches or requests location', (
    tester,
  ) async {
    final repo = FakeBranches(), location = FakeLocation();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: BranchMapCard(
            enabled: false,
            repository: repo,
            locationService: location,
          ),
        ),
      ),
    );
    expect(repo.calls, 0);
    expect(location.calls, 0);
    expect(find.textContaining('chưa được bật'), findsOneWidget);
  });
  testWidgets(
    'missing token still shows all branches; location denied keeps list',
    (tester) async {
      final location = FakeLocation()..denied = true;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: BranchMapCard(
                enabled: true,
                token: '',
                repository: FakeBranches(),
                locationService: location,
              ),
            ),
          ),
        ),
      );
      await tester.pump(const Duration(milliseconds: 100));
      expect(location.calls, 0);
      expect(find.textContaining('cấu hình bản đồ'), findsOneWidget);
      await tester.tap(find.text('Vị trí của tôi'));
      await tester.pump();
      await tester.pump();
      expect(find.text('Từ chối quyền vị trí'), findsOneWidget);
      await tester.tap(find.text('Các chi nhánh'));
      await tester.pump(const Duration(milliseconds: 300));
      expect(find.text('No coordinates'), findsOneWidget);
      expect(find.text('Chưa có tọa độ'), findsOneWidget);
      expect(find.text('Near'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );

  group('Mapbox geocoding v6 for branch addresses', () {
    test(
      'maps GeoJSON [lon, lat] to latitude/longitude and uses v6 params',
      () async {
        final adapter = _GeocodeAdapter(
          (_) => _json(_collection([_feature(lon: 106.5, lat: 10.5)])),
        );
        final result = await _service(adapter).geocode('12 Synthetic Street');
        expect(result.status, GeocodeStatus.found);
        expect(result.coordinates!.latitude, 10.5);
        expect(result.coordinates!.longitude, 106.5);
        final uri = adapter.last!.uri;
        expect(uri.path, '/search/geocode/v6/forward');
        expect(uri.queryParameters['q'], '12 Synthetic Street');
        expect(uri.queryParameters['country'], 'vn');
        expect(uri.queryParameters['autocomplete'], 'false');
        expect(uri.queryParameters.containsKey('permanent'), isFalse);
      },
    );

    test(
      'no result, low confidence, non-address, wrong number and out-of-country are not markers',
      () async {
        final cases = <Map<String, dynamic>>[
          _collection([]),
          _collection([_feature(confidence: 'low')]),
          _collection([_feature(type: 'street')]),
          _collection([_feature(number: '99')]),
          _collection([_feature(lon: 2.35, lat: 48.85)]),
        ];
        final expected = [
          GeocodeStatus.notFound,
          GeocodeStatus.unreliable,
          GeocodeStatus.unreliable,
          GeocodeStatus.unreliable,
          GeocodeStatus.unreliable,
        ];
        for (var i = 0; i < cases.length; i++) {
          final adapter = _GeocodeAdapter((_) => _json(cases[i]));
          final result = await _service(adapter).geocode('12 Synthetic Street');
          expect(result.status, expected[i], reason: 'case $i');
          expect(result.coordinates, isNull, reason: 'case $i');
        }
      },
    );

    test(
      'skips an unreliable first feature and picks a reliable one',
      () async {
        final adapter = _GeocodeAdapter(
          (_) => _json(
            _collection([
              _feature(confidence: 'low', lat: 11, lon: 107),
              _feature(lat: 10.5, lon: 106.5),
            ]),
          ),
        );
        final result = await _service(adapter).geocode('12 Synthetic Street');
        expect(result.coordinates!.latitude, 10.5);
      },
    );

    test('network error and timeout are safe and not cached', () async {
      final adapter = _GeocodeAdapter(
        (o) =>
            throw DioException.connectionError(
              requestOptions: o,
              reason: 'offline',
            ),
      );
      final service = _service(adapter);
      expect(
        (await service.geocode('12 Synthetic Street')).status,
        GeocodeStatus.failed,
      );
      expect(
        (await service.geocode('12 Synthetic Street')).coordinates,
        isNull,
      );
      expect(adapter.calls, 2);
    });

    test(
      'rejected token maps to unauthorized and invalid token sends nothing',
      () async {
        final adapter = _GeocodeAdapter((_) => _json({'message': 'x'}, 401));
        expect(
          (await _service(adapter).geocode('12 Synthetic Street')).status,
          GeocodeStatus.unauthorized,
        );
        final idle = _GeocodeAdapter((_) => _json(_collection([])));
        final bad = MapboxGeocodingService(
          token: 'invalid',
          dio: Dio()..httpClientAdapter = idle,
        );
        expect(
          (await bad.geocode('12 Synthetic Street')).status,
          GeocodeStatus.unauthorized,
        );
        expect(idle.calls, 0);
      },
    );

    test(
      'session cache avoids repeated requests for the same address',
      () async {
        final adapter = _GeocodeAdapter(
          (_) => _json(_collection([_feature()])),
        );
        final service = _service(adapter);
        await Future.wait([
          service.geocode('12 Synthetic Street'),
          service.geocode('12  Synthetic Street'),
        ]);
        await service.geocode('12 Synthetic Street');
        expect(adapter.calls, 1);
      },
    );

    test('cubit geocodes only branches without backend coordinates', () async {
      final geocoder = _FakeGeocoder(
        (_) async => const GeocodeResult(
          GeocodeStatus.found,
          GeoCoordinates(10.5, 106.5),
        ),
      );
      final cubit = BranchCubit(
        repository: FakeBranches(),
        locationService: FakeLocation(),
        geocoder: geocoder,
      );
      final done = cubit.stream.firstWhere(
        (s) => s.branches.isNotEmpty && !s.geocoding,
      );
      await cubit.load();
      final state = await done;
      final byId = {for (final b in state.branches) b.id: b};
      expect(geocoder.calls, ['Synthetic address']);
      expect(byId['SYNTHETIC-NO-COORDS']!.coordinates!.latitude, 10.5);
      expect(byId['SYNTHETIC-FAR']!.coordinates!.latitude, 12);
      await cubit.close();
    });

    test(
      'cubit keeps the branch without marker when geocoding has no reliable result',
      () async {
        final geocoder = _FakeGeocoder(
          (_) async => const GeocodeResult(GeocodeStatus.unreliable),
        );
        final cubit = BranchCubit(
          repository: FakeBranches(),
          locationService: FakeLocation(),
          geocoder: geocoder,
        );
        final done = cubit.stream.firstWhere(
          (s) => s.branches.isNotEmpty && !s.geocoding,
        );
        await cubit.load();
        final state = await done;
        final branch = state.branches.firstWhere(
          (b) => b.id == 'SYNTHETIC-NO-COORDS',
        );
        expect(branch.coordinates, isNull);
        expect(branch.address, 'Synthetic address');
        await cubit.close();
      },
    );

    test('cubit never reuses another branch position for a marker', () async {
      final geocoder = _FakeGeocoder(
        (_) async =>
            const GeocodeResult(GeocodeStatus.found, GeoCoordinates(12, 107)),
      );
      final cubit = BranchCubit(
        repository: FakeBranches(),
        locationService: FakeLocation(),
        geocoder: geocoder,
      );
      final done = cubit.stream.firstWhere(
        (s) => s.branches.isNotEmpty && !s.geocoding,
      );
      await cubit.load();
      final state = await done;
      expect(
        state.branches
            .firstWhere((b) => b.id == 'SYNTHETIC-NO-COORDS')
            .coordinates,
        isNull,
      );
      await cubit.close();
    });

    test('cubit ignores geocoding results that arrive after close', () async {
      final pending = Completer<GeocodeResult>();
      final geocoder = _FakeGeocoder((_) => pending.future);
      final cubit = BranchCubit(
        repository: FakeBranches(),
        locationService: FakeLocation(),
        geocoder: geocoder,
      );
      await cubit.load();
      await Future<void>.delayed(Duration.zero);
      expect(geocoder.calls, hasLength(1));
      await cubit.close();
      pending.complete(
        const GeocodeResult(GeocodeStatus.found, GeoCoordinates(10.5, 106.5)),
      );
      await Future<void>.delayed(Duration.zero);
    });

    test('parseReliableStreet accepts street matching city and district', () {
      final feature = {
        'type': 'Feature',
        'geometry': {
          'type': 'Point',
          'coordinates': [106.69, 10.77],
        },
        'properties': {
          'feature_type': 'street',
          'name': 'Nam Kỳ Khởi Nghĩa',
          'full_address': 'Phường Bến Thành, Quận 1, Thành phố Hồ Chí Minh',
          'context': {
            'place': {'name': 'Thành phố Hồ Chí Minh'},
            'district': {'name': 'Quận 1'},
          },
        },
      };
      final coords = MapboxGeocodingService.parseReliableStreet({
        'features': [feature],
      }, '135 Nam Kỳ Khởi Nghĩa, Phường Bến Thành, Quận 1, TP. Hồ Chí Minh');
      expect(coords, isNotNull);
      expect(coords!.latitude, 10.77);
      expect(coords.longitude, 106.69);
    });

    test(
      'parseReliableStreet rejects street with different province or district',
      () {
        final vungTauFeature = {
          'type': 'Feature',
          'geometry': {
            'type': 'Point',
            'coordinates': [107.08, 10.35],
          },
          'properties': {
            'feature_type': 'street',
            'name': 'Nam Kỳ Khởi Nghĩa',
            'full_address': 'Thắng Tam, Thành phố Vũng Tàu, Bà Rịa - Vũng Tàu',
            'context': {
              'place': {'name': 'Thành phố Vũng Tàu'},
            },
          },
        };
        final coords = MapboxGeocodingService.parseReliableStreet({
          'features': [vungTauFeature],
        }, '135 Nam Kỳ Khởi Nghĩa, Phường Bến Thành, Quận 1, TP. Hồ Chí Minh');
        expect(coords, isNull);
      },
    );

    test(
      'locate nearest excludes approximate street markers and sets warning',
      () async {
        final geocoder = _FakeGeocoder(
          (_) async => const GeocodeResult(
            GeocodeStatus.found,
            GeoCoordinates(10.5, 106.5),
            true, // isApproximate
          ),
        );
        final cubit = BranchCubit(
          repository: FakeBranches(),
          locationService: FakeLocation(),
          geocoder: geocoder,
        );
        await cubit.load();
        await cubit.stream.firstWhere((s) => !s.geocoding);

        // Now locate nearest
        await cubit.locate(nearest: true);
        final state = cubit.state;
        // Should not pick SYNTHETIC-NO-COORDS based on approximate street
        // SYNTHETIC-NEAR and SYNTHETIC-FAR are exact backend coordinates, so SYNTHETIC-NEAR is picked
        expect(state.selectedId, 'SYNTHETIC-NEAR');

        await cubit.close();
      },
    );

    test('locate nearest warns when only approximate branches exist', () async {
      final repo = FakeBranches();
      // Only one branch without backend coords
      repo.rows.clear();
      repo.rows.add(
        const Branch(
          id: 'ONLY-APPROX',
          name: 'Approx Only',
          address: '135 Nam Kỳ Khởi Nghĩa, Quận 1, TP. Hồ Chí Minh',
        ),
      );
      final geocoder = _FakeGeocoder(
        (_) async => const GeocodeResult(
          GeocodeStatus.found,
          GeoCoordinates(10.5, 106.5),
          true, // isApproximate
        ),
      );
      final cubit = BranchCubit(
        repository: repo,
        locationService: FakeLocation(),
        geocoder: geocoder,
      );
      await cubit.load();
      await cubit.stream.firstWhere((s) => !s.geocoding);

      await cubit.locate(nearest: true);
      expect(cubit.state.locationError, contains('ước lượng theo tên đường'));
      await cubit.close();
    });
  });
}
