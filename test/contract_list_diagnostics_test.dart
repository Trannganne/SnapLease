import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show debugPrint, DebugPrintCallback;
import 'package:flutter_test/flutter_test.dart';
import 'package:rentcam/features/contract/data/contract_list_repository.dart';
import 'package:rentcam/features/contract/data/repositories/contract_repository.dart';

// All requests stop here; these tests never contact a backend or provider.
class _ContractAdapter implements HttpClientAdapter {
  final List<ResponseBody> replies;
  final DioExceptionType? failure;
  final requests = <RequestOptions>[];

  _ContractAdapter(this.replies, {this.failure});

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    if (failure != null) {
      throw DioException(
        requestOptions: options,
        type: failure!,
        message: 'sensitive transport detail',
      );
    }
    if (replies.isEmpty) throw StateError('Unexpected extra request');
    return replies.removeAt(0);
  }

  @override
  void close({bool force = false}) {}
}

ResponseBody _json(Object body, int status) => ResponseBody.fromString(
  jsonEncode(body),
  status,
  headers: {
    Headers.contentTypeHeader: [Headers.jsonContentType],
  },
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late DebugPrintCallback previousPrint;
  late List<String> logs;

  setUp(() {
    logs = [];
    previousPrint = debugPrint;
    debugPrint = (String? message, {int? wrapWidth}) {
      if (message != null) logs.add(message);
    };
  });

  tearDown(() {
    debugPrint = previousPrint;
  });

  Dio client(_ContractAdapter adapter) {
    final dio = Dio(
      BaseOptions(
        baseUrl: 'https://example.invalid',
        headers: {'Authorization': 'Bearer diagnostic-fixture-token'},
      ),
    )..httpClientAdapter = adapter;
    addTearDown(dio.close);
    return dio;
  }

  for (final status in [401, 403, 500]) {
    test('list HTTP $status retains failure and logs only metadata', () async {
      final adapter = _ContractAdapter([
        _json({'loi': 'sensitive response detail'}, status),
      ]);
      final dio = client(adapter);

      await expectLater(
        ContractListRepository(dio: dio).getContracts(),
        throwsA(isA<Exception>()),
      );

      expect(logs, [
        '[contracts] endpoint=GET /api/hop-dong/cua-toi '
            'status=$status exception=DioException.badResponse',
      ]);
      expect(adapter.requests.single.method, 'GET');
      expect(adapter.requests.single.path, '/api/hop-dong/cua-toi');
      expect(
        adapter.requests.single.headers['Authorization'],
        'Bearer diagnostic-fixture-token',
      );
    });
  }

  test('detail failure is distinguished from a successful list', () async {
    final adapter = _ContractAdapter([
      _json([
        {'maHopDong': 'HD_PRIVATE_FIXTURE', 'trangThai': 'DANG_THUE'},
      ], 200),
      ResponseBody.fromString('sensitive server response', 503),
    ]);
    final dio = client(adapter);

    await expectLater(
      ContractListRepository(dio: dio).getContracts(),
      throwsA(
        isA<DioException>().having(
          (error) => error.response?.statusCode,
          'retained status for customer error classification',
          503,
        ),
      ),
    );

    expect(logs, [
      '[contracts] endpoint=GET /api/hop-dong/cua-toi '
          'status=200 exception=none',
      '[contracts] endpoint=GET /api/hop-dong/{id} '
          'status=503 exception=DioException.badResponse',
    ]);
    expect(adapter.requests.length, 2);
    expect(
      adapter.requests.every((request) => request.method == 'GET'),
      isTrue,
    );
  });

  test('timeout has no invented HTTP status or sensitive error text', () async {
    final dio = client(
      _ContractAdapter([], failure: DioExceptionType.receiveTimeout),
    );

    await expectLater(
      ContractRepository(dio: dio).getContractById('HD_PRIVATE_FIXTURE'),
      throwsA(isA<Exception>()),
    );

    expect(logs, [
      '[contracts] endpoint=GET /api/hop-dong/{id} '
          'status=none exception=DioException.receiveTimeout',
    ]);
  });

  test('malformed list logs the actual status and mapping error type', () async {
    final dio = client(
      _ContractAdapter([
        _json({'privateCustomer': 'sensitive response detail'}, 200),
      ]),
    );

    await expectLater(
      ContractListRepository(dio: dio).getContracts(),
      throwsA(isA<Exception>()),
    );

    expect(logs, hasLength(1));
    expect(
      logs.single,
      startsWith(
        '[contracts] endpoint=GET /api/hop-dong/cua-toi status=200 exception=',
      ),
    );
    expect(logs.single, endsWith('TypeError'));
  });

  test(
    'malformed detail retains its mapping error without logging data',
    () async {
      final dio = client(
        _ContractAdapter([
          _json(['sensitive response detail'], 200),
        ]),
      );

      await expectLater(
        ContractRepository(dio: dio).getContractById('HD_PRIVATE_FIXTURE'),
        throwsA(isA<TypeError>()),
      );

      expect(logs, hasLength(1));
      expect(
        logs.single,
        startsWith(
          '[contracts] endpoint=GET /api/hop-dong/{id} status=200 exception=',
        ),
      );
      expect(logs.single, endsWith('TypeError'));
    },
  );

  test('successful contract list preserves its response mapping', () async {
    final dio = client(
      _ContractAdapter([
        _json([
          {
            'maHopDong': 'HD_PRIVATE_FIXTURE',
            'trangThai': 'CHO_KY',
            'thietBi': {'tenDongMay': 'Fixture camera'},
            'tongTien': 250000,
          },
        ], 200),
      ]),
    );

    final result = await ContractListRepository(dio: dio).getContracts();

    expect(result.single.id, 'HD_PRIVATE_FIXTURE');
    expect(result.single.deviceName, 'Fixture camera');
    expect(result.single.totalAmount, 250000);
    expect(logs, [
      '[contracts] endpoint=GET /api/hop-dong/cua-toi '
          'status=200 exception=none',
    ]);
  });
}
