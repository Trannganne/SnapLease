import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mapbox_maps_flutter/mapbox_maps_flutter.dart' as mb;
// The existing SDK's platform contract lets these tests intercept annotation
// calls without native rendering, network requests or another installed package.
// ignore: depend_on_referenced_packages
import 'package:mapbox_maps_flutter_platform_interface/mapbox_maps_flutter_platform_interface_internal.dart'
    as mp;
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
  final FutureOr<ResponseBody> Function(RequestOptions options) handler;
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
      diagnostics: (_) {},
    );

class _FakeGeocoder implements BranchGeocoder {
  _FakeGeocoder(this.handler);
  final Future<GeocodeResult> Function(String address) handler;
  final calls = <String>[];
  @override
  Future<GeocodeResult> geocode(String address, {String? branchId}) {
    calls.add(address);
    return handler(address);
  }
}

// Historical API addresses are regression inputs. Every response and coordinate
// below is a synthetic fixture, NOT the Mapbox response from the approved probe.
const _observedAddresses = {
  'TR33_S01':
      '135 Nam Kỳ Khởi Nghĩa, Phường Bến Thành, TP. Hồ Chí Minh, Việt Nam',
  'TR33_S02':
      '720A Điện Biên Phủ, Phường Thạnh Mỹ Tây, TP. Hồ Chí Minh, Việt Nam',
  'TR33_S03': '65 Lê Lợi, Phường Sài Gòn, TP. Hồ Chí Minh, Việt Nam',
};

Map<String, dynamic> _street({
  String name = 'Nam Kỳ Khởi Nghĩa',
  String? city = 'Hồ Chí Minh',
  String? district,
  String? ward,
  double lon = 106.5,
  double lat = 10.5,
}) => {
  'type': 'Feature',
  'geometry': {
    'type': 'Point',
    'coordinates': [lon, lat],
  },
  'properties': {
    'feature_type': 'street',
    'name': name,
    'context': {
      if (city != null) 'region': {'name': city},
      if (district != null) 'district': {'name': district},
      if (ward != null) 'locality': {'name': ward},
    },
  },
};

FakeBranches _threeBranches() {
  final repo = FakeBranches();
  repo.rows
    ..clear()
    ..addAll(
      _observedAddresses.entries.map(
        (entry) => Branch.fromJson({
          'maCuaHang': entry.key,
          'tenCuaHang': 'Branch ${entry.key}',
          'diaChi': entry.value,
          'viDo': null,
          'kinhDo': null,
        }),
      ),
    );
  return repo;
}

class _FakeCircleManager
    implements mp.CircleAnnotationManagerPlatformInterface {
  final active = <mb.CircleAnnotation>[];
  final taps =
      StreamController<mb.CircleAnnotationInteractionContext>.broadcast(
        sync: true,
      );
  int createCalls = 0;
  Completer<mb.CircleAnnotation>? pendingCreate;
  @override
  Stream<mb.CircleAnnotationInteractionContext> get tapInteractionStream =>
      taps.stream;
  @override
  Future<mb.CircleAnnotation> create(mb.CircleAnnotationOptions options) async {
    createCalls++;
    final pending = pendingCreate;
    if (pending != null) return pending.future;
    final annotation = mb.CircleAnnotation(
      id: 'circle-$createCalls',
      geometry: options.geometry,
    );
    active.add(annotation);
    return annotation;
  }

  @override
  Future<void> deleteAll() async => active.clear();
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeAnnotationFactory implements mp.AnnotationManagerPlatformInterface {
  final _FakeCircleManager circles;
  int calls = 0;
  _FakeAnnotationFactory(this.circles);
  @override
  Future<mp.CircleAnnotationManagerPlatformInterface>
  createCircleAnnotationManager({String? id, String? below}) async {
    calls++;
    return circles;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeStyle implements mp.StylePlatformInterface {
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeMap implements mp.MapboxMapPlatformInterface {
  @override
  final mp.StylePlatformInterface style = _FakeStyle();
  @override
  final _FakeAnnotationFactory annotations;
  final cameras = <mb.CameraOptions>[];
  _FakeMap(_FakeCircleManager circles)
    : annotations = _FakeAnnotationFactory(circles);
  @override
  Future<void> setCamera(mb.CameraOptions options) async =>
      cameras.add(options);
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _FakeMapOptions implements mp.MapboxOptionsPlatformInterface {
  @override
  void setAccessToken(String token) {}
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

final class _FakeMapPlatform extends mp.MapboxMapsFlutterPlatform {
  @override
  final mp.MapboxOptionsPlatformInterface mapboxOptions = _FakeMapOptions();
  mp.PlatformMapCreatedCallback? onCreated;
  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.memberName == #buildView) {
      onCreated =
          invocation.namedArguments[#onMapCreated]
              as mp.PlatformMapCreatedCallback?;
      return const SizedBox.expand();
    }
    return super.noSuchMethod(invocation);
  }
}

void main() {
  group('Vietnamese address and three-marker regressions (synthetic responses)', () {
    test(
      'runtime regression: request uses observed region/place/locality hierarchy for all branch IDs',
      () {
        for (final entry in _observedAddresses.entries) {
          final params =
              MapboxGeocodingService.parseStructuredQuery(entry.value)!;
          expect(params['region'], 'hồ chí minh', reason: entry.key);
          expect(
            params['locality'],
            MapboxGeocodingService.extractWard(
              entry.value,
            )!.replaceFirst('phường ', ''),
            reason: entry.key,
          );
          expect(params['place'], 'hồ chí minh');
        }
        final legacy =
            MapboxGeocodingService.parseStructuredQuery(
              '135 Nam Kỳ Khởi Nghĩa, Phường Bến Thành, Quận 1, TP.HCM',
            )!;
        expect(legacy['region'], 'hồ chí minh');
        expect(legacy['place'], 'hồ chí minh');
        expect(legacy['locality'], 'bến thành');
      },
    );

    test(
      'runtime regression: same region and road in Ho Tram is not a branch marker',
      () async {
        // Reduced structure reproduces the observed rejection metadata. Geometry
        // is synthetic; this is not a saved response or real branch coordinate.
        final metadata = <Map<String, Object?>>[];
        final adapter = _GeocodeAdapter(
          (_) => _json(
            _collection([
              _street(name: 'Điện Biên Phủ', ward: 'Phường Hồ Tràm'),
            ]),
          ),
        );
        final service = MapboxGeocodingService(
          token: 'pk.${'a' * 30}',
          dio: Dio()..httpClientAdapter = adapter,
          diagnostics: metadata.add,
        );
        final result = await service.geocode(
          _observedAddresses['TR33_S02']!,
          branchId: 'TR33_S02',
        );
        expect(result.coordinates, isNull);
        expect(result.status, GeocodeStatus.unreliable);
        expect(
          metadata
              .where((row) => row['event'] == 'candidate')
              .every((row) => row['reason'] == 'wardMismatch'),
          isTrue,
        );
        expect(adapter.calls, 2);
        expect(adapter.last!.queryParameters['region'], 'hồ chí minh');
        expect(adapter.last!.queryParameters['place'], 'hồ chí minh');
        expect(adapter.last!.queryParameters['locality'], 'thạnh mỹ tây');
        expect(adapter.last!.queryParameters['limit'], 10);
        expect(adapter.last!.queryParameters['types'], 'address,street');
        final output = jsonEncode(metadata);
        expect(output, isNot(contains(service.token)));
        expect(output, isNot(contains('access_token')));
        expect(output, isNot(contains('https://')));
        expect(output, isNot(contains('"coordinates"')));
      },
    );

    test(
      'runtime regression: current locality and historical neighborhood are separate levels',
      () {
        // Context names/levels were observed on Samsung. Point remains synthetic.
        final feature = _street(ward: 'Xuân Hòa');
        feature['properties']['context']['place'] = {
          'name': 'Thành phố Hồ Chí Minh',
        };
        feature['properties']['context']['neighborhood'] = {'name': 'Ward 6'};
        expect(
          MapboxGeocodingService.parseReliableStreet(
            _collection([feature]),
            '12 Nam Kỳ Khởi Nghĩa, Phường Xuân Hòa, TP.HCM',
          ),
          isNotNull,
        );
        expect(
          MapboxGeocodingService.parseReliableStreet(
            _collection([feature]),
            _observedAddresses['TR33_S01']!,
          ),
          isNull,
        );
      },
    );

    test(
      'runtime regression: Sai Gon locality must not disappear as a province alias',
      () {
        final wrongWard = _street(ward: 'Sài Gòn');
        wrongWard['properties']['context']['place'] = {
          'name': 'Thành phố Hồ Chí Minh',
        };
        expect(
          MapboxGeocodingService.parseReliableStreet(
            _collection([wrongWard]),
            _observedAddresses['TR33_S01']!,
          ),
          isNull,
        );
        final matching = _street(name: 'Lê Lợi', ward: 'Sài Gòn');
        matching['properties']['context']['place'] = {
          'name': 'Thành phố Hồ Chí Minh',
        };
        expect(
          MapboxGeocodingService.parseReliableStreet(
            _collection([matching]),
            _observedAddresses['TR33_S03']!,
          ),
          isNotNull,
        );
      },
    );

    test('province-level city is not a district, including abbreviations', () {
      for (final suffix in [
        'TP. Hồ Chí Minh',
        'Thành phố Hồ Chí Minh',
        'TP.HCM',
        'TPHCM',
        'tp hcm',
        'TP. Hà Nội',
        'TP. Đà Nẵng',
      ]) {
        final query = '135 Nam Kỳ Khởi Nghĩa, P. Bến Thành, $suffix, Việt Nam';
        expect(
          MapboxGeocodingService.extractDistrict(query),
          isNull,
          reason: suffix,
        );
        expect(MapboxGeocodingService.extractCityOrProvince(query), isNotNull);
      }
      expect(MapboxGeocodingService.extractDistrict('TP. Hồ Chí Minh'), isNull);
      for (final address in _observedAddresses.values) {
        expect(MapboxGeocodingService.extractDistrict(address), isNull);
        expect(MapboxGeocodingService.extractWard(address), isNotNull);
        expect(
          MapboxGeocodingService.extractCityOrProvince(address),
          'hồ chí minh',
        );
      }
    });

    test('district, ward and provincial city keep their own levels', () {
      const query =
          '12 Đường Mẫu, P. Vạn Thắng, TP. Nha Trang, Tỉnh Khánh Hòa, Việt Nam';
      expect(MapboxGeocodingService.extractDistrict(query), 'tp. nha trang');
      expect(MapboxGeocodingService.extractCityOrProvince(query), 'khánh hòa');
      expect(MapboxGeocodingService.extractWard(query), 'p. vạn thắng');
      expect(
        MapboxGeocodingService.extractDistrict(
          '12 Đường Mẫu, P. Bến Thành, Q.1, TP.HCM',
        ),
        'q.1',
      );
    });

    test(
      'all three historical addresses accept matching streets as approximate',
      () async {
        for (final entry in _observedAddresses.entries) {
          final address = entry.value;
          final adapter = _GeocodeAdapter(
            (_) => _json(
              _collection([
                _street(
                  name: MapboxGeocodingService.extractStreet(address)!,
                  ward: MapboxGeocodingService.extractWard(address),
                ),
              ]),
            ),
          );
          final result = await _service(adapter).geocode(address);
          expect(result.status, GeocodeStatus.found, reason: entry.key);
          expect(result.isApproximate, isTrue);
          expect(result.coordinates, isNotNull);
          expect(adapter.calls, 2);
        }
      },
    );

    test(
      'road and administrative matching tolerate accents, case and abbreviations',
      () {
        final feature = _street(
          name: ' DUONG  NAM KY KHOI NGHIA ',
          city: 'Ho Chi Minh City',
          district: 'Quận 1',
          ward: 'Phường Bến Thành',
        );
        expect(
          MapboxGeocodingService.parseReliableStreet(
            _collection([feature]),
            '135 Đường Nam Kỳ Khởi Nghĩa, P.Bến Thành, Q1, TP.HCM',
          ),
          isNotNull,
        );
      },
    );

    test(
      'street fallback rejects wrong, missing or contradictory evidence',
      () {
        const query = '135 Nam Kỳ Khởi Nghĩa, P. Bến Thành, Q.1, TP.HCM';
        final conflicting = _street();
        conflicting['properties']['full_address'] = 'Nam Kỳ Khởi Nghĩa, Hà Nội';
        for (final feature in [
          _street(city: 'Hà Nội'),
          _street(city: null),
          _street(name: 'Lê Lợi'),
          _street(name: ''),
          _street(name: 'Nam Kỳ'),
          _street(name: 'Nam Kỳ Khởi Nghĩa nối dài'),
          _street(district: 'Quận 3'),
          _street(ward: 'Phường Sài Gòn'),
          conflicting,
        ]) {
          expect(
            MapboxGeocodingService.parseReliableStreet(
              _collection([feature]),
              query,
            ),
            isNull,
          );
        }
        expect(
          MapboxGeocodingService.parseReliableStreet(
            _collection([_street()]),
            '135 Nam Kỳ Khởi Nghĩa, Phường Bến Thành',
          ),
          isNull,
        );
      },
    );

    test(
      'missing district or omitted provider ward is only a road approximation',
      () {
        expect(
          MapboxGeocodingService.parseReliableStreet(
            _collection([_street()]),
            _observedAddresses['TR33_S01']!,
          ),
          isNotNull,
        );
        final withoutRegion = _street(city: null);
        withoutRegion['properties']['context']['place'] = {
          'name': 'Hồ Chí Minh',
        };
        expect(
          MapboxGeocodingService.parseReliableStreet(
            _collection([withoutRegion]),
            _observedAddresses['TR33_S01']!,
          ),
          isNotNull,
        );
      },
    );

    test('ambiguous road segments and conflicting districts are rejected', () {
      for (final features in [
        [_street(), _street(lat: 11)],
        [_street(district: 'Quận 1'), _street(district: 'Quận 3', lat: 10.501)],
        [_street(ward: 'Phường Bến Thành'), _street(ward: 'Phường Sài Gòn')],
      ]) {
        expect(
          MapboxGeocodingService.parseReliableStreet(
            _collection(features),
            '135 Nam Kỳ Khởi Nghĩa, TP.HCM',
          ),
          isNull,
        );
      }
      expect(
        MapboxGeocodingService.parseReliableStreet(
          _collection([_street(), _street(lat: 10.501, lon: 106.501)]),
          _observedAddresses['TR33_S01']!,
        ),
        isNotNull,
      );
    });

    test('both parsers reject malformed and out-of-country coordinates', () {
      for (final pair in [
        [null, 10.5],
        [106.5, null],
        [double.nan, 10.5],
        [106.5, double.infinity],
        [181.0, 10.5],
        [106.5, 91.0],
        [2.35, 48.85],
        ['106.5', 10.5],
      ]) {
        final street = _street();
        street['geometry']['coordinates'] = pair;
        final exact = _feature();
        exact['geometry']['coordinates'] = pair;
        expect(
          MapboxGeocodingService.parseReliableStreet(
            _collection([street]),
            _observedAddresses['TR33_S01']!,
          ),
          isNull,
        );
        expect(
          MapboxGeocodingService.parseExactAddress(
            _collection([exact]),
            '12 Synthetic Street',
          ).coordinates,
          isNull,
        );
      }
    });

    test(
      'exact addresses may use nested number; street results never become exact',
      () {
        final feature = _feature(number: '720A');
        final props = feature['properties'] as Map<String, dynamic>;
        props.remove('address_number');
        props['name'] = '720A Điện Biên Phủ';
        props['context'] = {
          'address': {'address_number': '720A'},
          'street': {'name': 'Điện Biên Phủ'},
          'region': {'name': 'Hồ Chí Minh'},
          'locality': {'name': 'Phường Thạnh Mỹ Tây'},
        };
        final result = MapboxGeocodingService.parseExactAddress(
          _collection([feature]),
          _observedAddresses['TR33_S02']!,
        );
        expect(result.status, GeocodeStatus.found);
        expect(result.isApproximate, isFalse);
        expect(
          MapboxGeocodingService.parseExactAddress(
            _collection([_street()]),
            _observedAddresses['TR33_S01']!,
          ).coordinates,
          isNull,
        );
        props['context']['address']['address_number'] = '720';
        expect(
          MapboxGeocodingService.parseExactAddress(
            _collection([feature]),
            _observedAddresses['TR33_S02']!,
          ).coordinates,
          isNull,
        );
      },
    );

    test(
      'a branch failure preserves other markers and cannot supply failed coordinates',
      () async {
        final repo = _threeBranches();
        final geocoder = _FakeGeocoder((address) async {
          if (address == repo.rows[1].address) {
            return const GeocodeResult(
              GeocodeStatus.failed,
              GeoCoordinates(10.51, 106.51),
            );
          }
          return GeocodeResult(
            GeocodeStatus.found,
            address == repo.rows[0].address
                ? const GeoCoordinates(10.5, 106.5)
                : const GeoCoordinates(10.52, 106.52),
            true,
          );
        });
        final cubit = BranchCubit(
          repository: repo,
          locationService: FakeLocation(),
          geocoder: geocoder,
        );
        final done = cubit.stream.firstWhere(
          (s) => s.branches.isNotEmpty && !s.geocoding,
        );
        await cubit.load();
        final state = await done;
        expect(state.branches.where((b) => b.coordinates != null).length, 2);
        expect(state.branches[1].coordinates, isNull);
        expect(state.geocodingFailures, {'TR33_S02': GeocodeStatus.failed});
        cubit.select('TR33_S01');
        expect(cubit.state.geocodingError, contains('dịch vụ'));
        await cubit.close();
      },
    );

    testWidgets(
      'three geocoded branches create three annotations, keep IDs and do not duplicate',
      (tester) async {
        final native = _FakeMapPlatform(), circles = _FakeCircleManager();
        mp.MapboxMapsFlutterPlatform? previous;
        try {
          previous = mp.MapboxMapsFlutterPlatform.instance;
        } catch (_) {
          /* No plugin registered in unit tests. */
        }
        mp.MapboxMapsFlutterPlatform.instance = native;
        addTearDown(() async {
          await circles.taps.close();
          if (previous != null) {
            mp.MapboxMapsFlutterPlatform.instance = previous;
          }
        });
        final repo = _threeBranches(), ready = Completer<void>();
        final expected = <String, GeoCoordinates>{};
        for (var i = 0; i < repo.rows.length; i++) {
          expected[repo.rows[i].id] = GeoCoordinates(
            10.5 + i * .01,
            106.5 + i * .02,
          );
        }
        final adapter = _GeocodeAdapter((options) async {
          await ready.future;
          final branch = repo.rows.firstWhere(
            (b) =>
                options.queryParameters['q'] == b.address ||
                options.queryParameters['street'] ==
                    MapboxGeocodingService.extractStreet(b.address!),
          );
          final coords = expected[branch.id]!;
          return _json(
            _collection([
              _street(
                name: MapboxGeocodingService.extractStreet(branch.address!)!,
                ward: MapboxGeocodingService.extractWard(branch.address!),
                lat: coords.latitude,
                lon: coords.longitude,
              ),
            ]),
          );
        });
        var directionCalls = 0;
        final card = BranchMapCard(
          enabled: true,
          token: 'pk.synthetic-public-token-12345',
          repository: repo,
          geocoder: _service(adapter),
          locationService: FakeLocation(),
          directions: BranchDirections(
            launch: (_) async {
              directionCalls++;
              return true;
            },
          ),
        );
        await tester.pumpWidget(
          MaterialApp(home: Scaffold(body: SingleChildScrollView(child: card))),
        );
        await tester.pump();
        final map = _FakeMap(circles);
        native.onCreated!(map);
        final mapWidget = tester.widget<mb.MapWidget>(
          find.byType(mb.MapWidget),
        );
        final interval = mb.EventTimeInterval(
          begin: DateTime(2026),
          end: DateTime(2026),
        );
        mapWidget.onMapLoadedListener!(
          mb.MapLoadedEventData(timeInterval: interval),
        );
        await tester.pump();
        expect(
          circles.active,
          isEmpty,
        ); // Native map is ready before geocoding.
        ready.complete();
        await tester.pumpAndSettle();
        final cubit = BlocProvider.of<BranchCubit>(
          tester.element(find.byType(mb.MapWidget)),
        );
        expect(cubit.state.branches.map((b) => b.id), _observedAddresses.keys);
        expect(cubit.state.branches.every((b) => b.isApproximate), isTrue);
        expect(circles.active.length, 3);
        expect(
          circles.active
              .map(
                (a) => (a.geometry.coordinates.lng, a.geometry.coordinates.lat),
              )
              .toSet()
              .length,
          3,
        );
        for (var i = 0; i < circles.active.length; i++) {
          final expectedPosition = expected[repo.rows[i].id]!;
          expect(
            circles.active[i].geometry.coordinates.lng,
            expectedPosition.longitude,
          );
          expect(
            circles.active[i].geometry.coordinates.lat,
            expectedPosition.latitude,
          );
          final annotation = circles.active[i];
          circles.taps.add(
            mb.CircleAnnotationInteractionContext(
              annotation: annotation,
              gestureState: mb.GestureState.ended,
            ),
          );
          expect(cubit.state.selectedId, repo.rows[i].id);
          await tester.pumpAndSettle();
          expect(circles.active.length, 3);
        }
        expect(find.textContaining('Vị trí ước lượng'), findsWidgets);
        await tester.tap(find.text('Mở ứng dụng chỉ đường'));
        await tester.pump();
        expect(directionCalls, 0);
        expect(
          find.textContaining('chưa có số nhà để chỉ đường chính xác'),
          findsOneWidget,
        );
        mapWidget.onStyleLoadedListener!(
          mb.StyleLoadedEventData(timeInterval: interval),
        );
        await tester.pumpAndSettle();
        expect(circles.active.length, 3);
        expect(map.annotations.calls, 1);
        expect(
          adapter.calls,
          6,
        ); // Rebuilds, selections and style reload do not geocode again.
        expect(repo.calls, 1);

        circles.pendingCreate = Completer<mb.CircleAnnotation>();
        cubit.select('TR33_S01');
        await tester.pump();
        final createsBeforeDispose = circles.createCalls,
            camerasBeforeDispose = map.cameras.length;
        await tester.pumpWidget(const SizedBox());
        circles.pendingCreate!.complete(
          mb.CircleAnnotation(
            id: 'late',
            geometry: mb.Point(coordinates: mb.Position(106.5, 10.5)),
          ),
        );
        await tester.pump();
        expect(circles.createCalls, createsBeforeDispose);
        expect(map.cameras.length, camerasBeforeDispose);
        expect(tester.takeException(), isNull);
      },
    );
  });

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
