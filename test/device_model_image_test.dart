import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rentcam/core/network/api_config.dart';
import 'package:rentcam/core/widgets/app_image.dart';
import 'package:rentcam/features/catalog/data/catalog_repository.dart';
import 'package:rentcam/features/contract/data/contract_detail_data.dart';
import 'package:rentcam/features/contract/presentation/contract_page.dart';
import 'package:rentcam/features/contract/presentation/widgets/contract_rental_devices_section.dart';
import 'package:rentcam/features/device_detail/presentation/widgets/device_model_image.dart';
import 'package:rentcam/features/payment/presentation/widgets/payment_success_device_card.dart';
import 'contract_redesign_ui_test.dart' show data, OfflineRepository;

class _CatalogHttp implements HttpClientAdapter {
  final calls = <RequestOptions>[];
  final Map<String, Object> responses = {};
  final Map<String, Completer<void>> waits = {};
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    calls.add(options);
    if (options.method != 'GET') {
      throw StateError('Only offline GET is permitted');
    }
    final id = options.path.split('/').last;
    await waits[id]?.future;
    return ResponseBody.fromString(
      jsonEncode(responses[id] ?? {'maDongMay': id, 'anh': []}),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

class _ImageClient implements HttpClient {
  final Map<String, List<int>> files = {};
  final requests = <Uri>[];
  final headers = <String, Object>{};
  @override
  Future<HttpClientRequest> getUrl(Uri url) async {
    requests.add(url);
    return _ImageRequest(files[url.toString()], headers);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _ImageRequest implements HttpClientRequest {
  final List<int>? bytes;
  final Map<String, Object> recordedHeaders;
  _ImageRequest(this.bytes, this.recordedHeaders);
  @override
  HttpHeaders get headers => _Headers(recordedHeaders);
  @override
  Future<HttpClientResponse> close() async => _ImageResponse(bytes);
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Headers implements HttpHeaders {
  final Map<String, Object> values;
  _Headers(this.values);
  @override
  void add(String name, Object value, {bool preserveHeaderCase = false}) {
    values[name] = value;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _ImageResponse extends Stream<List<int>> implements HttpClientResponse {
  final List<int>? bytes;
  _ImageResponse(this.bytes);
  @override
  int get statusCode => bytes == null ? 404 : 200;
  @override
  int get contentLength => bytes?.length ?? 0;
  @override
  HttpClientResponseCompressionState get compressionState =>
      HttpClientResponseCompressionState.notCompressed;
  @override
  StreamSubscription<List<int>> listen(
    void Function(List<int>)? onData, {
    Function? onError,
    void Function()? onDone,
    bool? cancelOnError,
  }) => Stream<List<int>>.fromIterable([if (bytes != null) bytes!]).listen(
    onData,
    onError: onError,
    onDone: onDone,
    cancelOnError: cancelOnError,
  );
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

Map<String, Object> metadata(String id, String url) => {
  'maDongMay': id,
  'anh': [
    {'duongDanAnh': '/unused-first.png', 'laAnhDaiDien': false},
    {'duongDanAnh': url, 'laAnhDaiDien': true},
  ],
};

void main() {
  late _CatalogHttp api;
  late _ImageClient images;
  late Dio dio;
  late CatalogRepository catalog;
  setUp(() {
    api = _CatalogHttp();
    dio = Dio(BaseOptions(baseUrl: 'https://catalog.invalid'))
      ..httpClientAdapter = api;
    catalog = CatalogRepository(dio: dio);
    images = _ImageClient();
    PaintingBinding.instance.imageCache.clear();
    PaintingBinding.instance.imageCache.clearLiveImages();
  });
  tearDown(() {
    debugNetworkImageHttpClientProvider = null;
    PaintingBinding.instance.imageCache.clear();
    PaintingBinding.instance.imageCache.clearLiveImages();
    dio.close(force: true);
  });
  void photoTestWidgets(
    String description,
    Future<void> Function(WidgetTester) body,
  ) {
    testWidgets(description, (tester) async {
      debugNetworkImageHttpClientProvider = () => images;
      try {
        await body(tester);
      } finally {
        await tester.pumpWidget(const SizedBox());
        debugNetworkImageHttpClientProvider = null;
      }
    });
  }

  Future<void> addPng(WidgetTester tester, String url, {int width = 8}) async {
    final bytes = await tester.runAsync(() async {
      final recorder = ui.PictureRecorder();
      Canvas(recorder).drawRect(
        Rect.fromLTWH(0, 0, width.toDouble(), 8),
        Paint()..color = Colors.blue,
      );
      final picture = recorder.endRecording();
      final image = await picture.toImage(width, 8);
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      image.dispose();
      picture.dispose();
      return bytes!.buffer.asUint8List();
    });
    images.files[url] = bytes!;
  }

  Future<void> pump(WidgetTester tester, Widget child) async {
    await tester.pumpWidget(
      MaterialApp(home: Scaffold(body: SingleChildScrollView(child: child))),
    );
    await settle(tester);
  }

  test(
    'catalog image-only GET prefers primary and coalesces calls across repositories',
    () async {
      api.responses['A'] = metadata('A', '/a.png');
      final result = await Future.wait([
        catalog.getModelImage('A'),
        CatalogRepository(dio: dio).getModelImage('A'),
        catalog.getModelImage('A'),
      ]);
      expect(result, ['/a.png', '/a.png', '/a.png']);
      expect(api.calls, hasLength(1));
      expect(api.calls.single.path, '/api/dong-may/A');
      expect(await catalog.getModelImage('A'), '/a.png');
      expect(api.calls, hasLength(1));
    },
  );
  test(
    'missing image or a mismatched model never borrows another image',
    () async {
      api.responses['A'] = metadata('OTHER', '/wrong.png');
      expect(await catalog.getModelImage('A'), isNull);
      expect(await catalog.getModelImage('B'), isNull);
      expect(await catalog.getModelImage(''), isNull);
      expect(api.calls, hasLength(2));
    },
  );
  test(
    'catalog falls back to the first nonempty image when no primary exists',
    () async {
      api.responses['A'] = {
        'maDongMay': 'A',
        'anh': [
          {'duongDanAnh': ' ', 'laAnhDaiDien': true},
          {'duongDanAnh': '/first.png'},
          {'duongDanAnh': '/later.png'},
        ],
      };
      expect(await catalog.getModelImage('A'), '/first.png');
    },
  );
  photoTestWidgets(
    'valid supplied URL decodes a real image and skips metadata GET',
    (tester) async {
      const url = 'https://images.invalid/a.png';
      await addPng(tester, url);
      await pump(
        tester,
        DeviceModelImage(
          modelId: 'A',
          imageUrl: url,
          repository: catalog,
          width: 72,
          height: 80,
        ),
      );
      expect(api.calls, isEmpty);
      expect(images.requests.single.toString(), url);
      expect(tester.widget<RawImage>(find.byType(RawImage)).image!.width, 8);
      expect(
        find.byKey(const ValueKey('model-image-placeholder:A')),
        findsNothing,
      );
      expect(
        images.headers,
        isEmpty,
      ); // No bearer token is forwarded to an image host.
    },
  );
  photoTestWidgets(
    'relative URL from metadata resolves through existing AppImage',
    (tester) async {
      api.responses['A'] = metadata('A', '/images/a.png');
      await addPng(tester, '${ApiConfig.baseUrl}/images/a.png');
      await pump(
        tester,
        DeviceModelImage(
          modelId: 'A',
          repository: catalog,
          width: 48,
          height: 48,
        ),
      );
      expect(find.byType(AppImage), findsOneWidget);
      expect(
        images.requests.single.toString(),
        '${ApiConfig.baseUrl}/images/a.png',
      );
      expect(tester.widget<RawImage>(find.byType(RawImage)).image, isNotNull);
      expect(api.calls, hasLength(1));
    },
  );
  photoTestWidgets(
    'no image retains the placeholder without an image request',
    (tester) async {
      await pump(
        tester,
        DeviceModelImage(
          modelId: 'A',
          repository: catalog,
          width: 48,
          height: 48,
        ),
      );
      expect(
        find.byKey(const ValueKey('model-image-placeholder:A')),
        findsOneWidget,
      );
      expect(images.requests, isEmpty);
    },
  );
  photoTestWidgets(
    'failed image response remains a failure, never a fabricated success',
    (tester) async {
      api.responses['A'] = metadata('A', 'https://images.invalid/missing.png');
      await pump(
        tester,
        DeviceModelImage(
          modelId: 'A',
          repository: catalog,
          width: 48,
          height: 48,
        ),
      );
      expect(images.requests, hasLength(1));
      expect(
        find.byKey(const ValueKey('model-image-placeholder:A')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );
  photoTestWidgets(
    'loading and a reused model element never display stale photos',
    (tester) async {
      api.waits['B'] = Completer<void>();
      api.responses['B'] = metadata('B', '/b.png');
      await addPng(tester, 'https://images.invalid/a.png');
      await addPng(tester, '${ApiConfig.baseUrl}/b.png', width: 12);
      Widget view(String id, String? url) => MaterialApp(
        home: DeviceModelImage(
          key: const ValueKey('same-element'),
          modelId: id,
          imageUrl: url,
          repository: catalog,
          width: 48,
          height: 48,
        ),
      );
      await tester.pumpWidget(view('A', 'https://images.invalid/a.png'));
      await settle(tester);
      await tester.pumpWidget(view('B', null));
      await tester.pump(const Duration(milliseconds: 20));
      expect(
        find.byKey(const ValueKey('model-image-loading:B')),
        findsOneWidget,
      );
      expect(find.byType(RawImage), findsNothing);
      api.waits['B']!.complete();
      await settle(tester);
      expect(tester.widget<RawImage>(find.byType(RawImage)).image!.width, 12);
    },
  );
  for (final successScreen in [false, true]) {
    photoTestWidgets(
      '${successScreen ? 'success device card' : 'contract card'} maps multiple model photos correctly',
      (tester) async {
        api.responses['A'] = metadata('A', '/a.png');
        api.responses['B'] = metadata('B', '/b.png');
        await addPng(tester, '${ApiConfig.baseUrl}/a.png');
        await addPng(tester, '${ApiConfig.baseUrl}/b.png', width: 12);
        final model =
            ContractDetailData.fromJson(data(), 'HD-UI-OFFLINE').contract;
        await pump(
          tester,
          successScreen
              ? PaymentSuccessDeviceCard(
                contract: model,
                imageRepository: catalog,
              )
              : ContractRentalDevicesSection(
                contract: model,
                imageRepository: catalog,
              ),
        );
        for (final id in ['A', 'B']) {
          final photo = find.byWidgetPredicate(
            (w) => w is DeviceModelImage && w.modelId == id,
          );
          final raw = find.descendant(
            of: photo,
            matching: find.byType(RawImage),
          );
          expect(tester.widget<RawImage>(raw).image!.width, id == 'A' ? 8 : 12);
        }
        expect(api.calls, hasLength(2));
        expect(model.rentalTotal, 800000);
        expect(model.deposit, 4000000);
        expect(find.textContaining('Số lượng'), findsWidgets);
        expect(tester.takeException(), isNull);
      },
    );
    photoTestWidgets(
      '${successScreen ? 'success' : 'contract'} uses a provided per-model image without a GET',
      (tester) async {
        final response = data();
        for (final row in response['datTheoDongMay'] as List) {
          row['anhDaiDien'] = 'https://images.invalid/${row['maDongMay']}.png';
          await addPng(tester, row['anhDaiDien'] as String);
        }
        final model =
            ContractDetailData.fromJson(response, 'HD-UI-OFFLINE').contract;
        await pump(
          tester,
          successScreen
              ? PaymentSuccessDeviceCard(
                contract: model,
                imageRepository: catalog,
              )
              : ContractRentalDevicesSection(
                contract: model,
                imageRepository: catalog,
              ),
        );
        expect(api.calls, isEmpty);
        expect(find.byType(RawImage), findsNWidgets(2));
      },
    );
  }
  photoTestWidgets(
    'legacy success data resolves each assigned model when booked rows are absent',
    (tester) async {
      api.responses['A'] = metadata('A', '/a.png');
      api.responses['B'] = metadata('B', '/b.png');
      await addPng(tester, '${ApiConfig.baseUrl}/a.png');
      await addPng(tester, '${ApiConfig.baseUrl}/b.png');
      final response =
          data()
            ..['datTheoDongMay'] = <Map<String, dynamic>>[]
            ..['chiTiet'] = <Map<String, dynamic>>[
              {'maChiTietHopDong': 'CT1', 'maDongMay': 'A', 'maThietBi': 'A1'},
              {'maChiTietHopDong': 'CT2', 'maDongMay': 'A', 'maThietBi': 'A2'},
              {'maChiTietHopDong': 'CT3', 'maDongMay': 'B', 'maThietBi': 'B1'},
            ];
      final model =
          ContractDetailData.fromJson(response, 'HD-UI-OFFLINE').contract;
      await pump(
        tester,
        PaymentSuccessDeviceCard(contract: model, imageRepository: catalog),
      );
      expect(find.byType(DeviceModelImage), findsNWidgets(2));
      expect(find.byType(RawImage), findsNWidgets(2));
      expect(api.calls, hasLength(2));
      expect(model.rentalTotal, 800000);
      expect(model.quantity, 0);
    },
  );

  photoTestWidgets('missing model identifier never invents a model image', (
    tester,
  ) async {
    await pump(
      tester,
      DeviceModelImage(modelId: '', repository: catalog, width: 48, height: 48),
    );
    expect(
      find.byKey(const ValueKey('model-image-placeholder:')),
      findsOneWidget,
    );
    expect(api.calls, isEmpty);
    expect(images.requests, isEmpty);
  });

  photoTestWidgets(
    'reopening an existing contract needs no checkout state and reuses cached metadata',
    (tester) async {
      api.responses['A'] = metadata('A', '/a.png');
      api.responses['B'] = metadata('B', '/b.png');
      await addPng(tester, '${ApiConfig.baseUrl}/a.png');
      await addPng(tester, '${ApiConfig.baseUrl}/b.png');
      final contracts = OfflineRepository(data());
      Widget history() => MaterialApp(
        home: ContractPage(
          contractId: 'HD-UI-OFFLINE',
          repository: contracts,
          imageRepository: CatalogRepository(dio: dio),
        ),
      );
      await tester.pumpWidget(history());
      await settle(tester);
      expect(api.calls, hasLength(2));
      await tester.pumpWidget(const SizedBox());
      await tester.pump();
      await tester.pumpWidget(history());
      await settle(tester);
      expect(api.calls, hasLength(2));
      expect(find.byType(DeviceModelImage), findsNWidgets(2));
      expect(api.calls.every((r) => r.method == 'GET'), isTrue);
      expect(contracts.writes, 0);
      expect(tester.takeException(), isNull);
    },
  );
}

Future<void> settle(WidgetTester tester) async {
  // Run real image codecs and HTTP fake streams outside the fake clock.
  for (var i = 0; i < 5; i++) {
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 10)),
    );
    await tester.pump(const Duration(milliseconds: 20));
  }
}
