import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:table_calendar/table_calendar.dart';
import 'package:rentcam/core/network/api_client.dart';
import 'package:rentcam/core/widgets/app_availability_calendar.dart';
import 'package:rentcam/core/widgets/primary_button.dart';

import 'helpers/branch_working_hours_fixture.dart';

// Synthetic API fixtures only; these are not IDs or bookings from the shared DB.
const _model = 'TEST-CANON-R6-II';
const _vvn = 'TEST-VO-VAN-NGAN';
const _nh = 'TEST-NGUYEN-HUE';

TableCalendar _calendar(WidgetTester tester) => tester.widget<TableCalendar>(
  find.byWidgetPredicate((widget) => widget is TableCalendar),
);

Color? _markerColor(WidgetTester tester, DateTime date) {
  final marker = _calendar(tester).calendarBuilders.markerBuilder!(
    tester.element(find.byType(AppAvailabilityCalendar)),
    date,
    const [],
  );
  if (marker is! Positioned) return null;
  return ((marker.child as Container).decoration as BoxDecoration).color;
}

void main() {
  final now = DateTime.now();
  final day = DateTime(now.year, now.month + 1, 5, 10);
  late InterceptorsWrapper offline;
  late List<RequestOptions> requests;
  late List<(RequestOptions, RequestInterceptorHandler)> pending;
  late List<Map<String, dynamic>> Function(RequestOptions) days;
  var delay = false;
  var fail = false;

  Map<String, dynamic> entry(
    DateTime date,
    String status, {
    int available = 2,
  }) => {
    'ngay': date.toIso8601String().substring(0, 10),
    'soLuongKhaDungMin': available,
    'trangThai': status,
  };

  void resolve(
    (RequestOptions, RequestInterceptorHandler) request,
    List<Map<String, dynamic>> entries,
  ) {
    request.$2.resolve(
      Response(
        requestOptions: request.$1,
        statusCode: 200,
        data: {
          ...request.$1.queryParameters,
          'bufferPhut': 1440,
          'ngayList': entries,
        },
      ),
    );
  }

  Future<void> mount(
    WidgetTester tester, {
    String? branch = _vvn,
    String model = _model,
    int quantity = 1,
    String? hold,
    bool settle = true,
  }) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AppAvailabilityCalendar(
            key: const ValueKey('markers'),
            branchId: branch,
            deviceId: model,
            quantity: quantity,
            reservationId: hold,
            currentPickup: day,
            currentReturn: day.add(const Duration(days: 1)),
          ),
        ),
      ),
    );
    if (settle) {
      await tester.pumpAndSettle();
    } else {
      // Dio schedules each interceptor through a separate event-queue turn.
      for (var i = 0; i < 10; i++) {
        await tester.pump(const Duration(milliseconds: 1));
      }
    }
  }

  setUpAll(() => initializeDateFormatting('vi_VN'));
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    requests = [];
    pending = [];
    delay = false;
    fail = false;
    days = (request) {
      final year = request.queryParameters['nam'] as int;
      final month = request.queryParameters['thang'] as int;
      return [
        for (var d = 1; d <= DateTime(year, month + 1, 0).day; d++)
          entry(DateTime(year, month, d), 'KHONG_DAU'),
      ];
    };
    offline = InterceptorsWrapper(
      onRequest: (request, handler) {
        expectSync(request.method, 'GET');
        if (request.path.endsWith('/lich-lam-viec')) {
          final branch = request.path.split('/')[3];
          handler.resolve(
            Response(
              requestOptions: request,
              statusCode: 200,
              data: workingHoursFixture(branch),
            ),
          );
          return;
        }
        expectSync(request.path, '/api/lich-trong/thang');
        requests.add(request);
        if (delay) {
          pending.add((request, handler));
        } else if (fail) {
          handler.reject(DioException(requestOptions: request));
        } else {
          resolve((request, handler), days(request));
        }
      },
    );
    ApiClient.instance.interceptors.add(offline);
  });
  tearDown(() => ApiClient.instance.interceptors.remove(offline));

  for (final branch in [_vvn, _nh]) {
    testWidgets('no bookings at $branch: stock alone creates no markers', (
      tester,
    ) async {
      await mount(tester, branch: branch);
      expect(requests.single.queryParameters, {
        'maCuaHang': branch,
        'maDongMay': _model,
        'soLuong': 1,
        'thang': day.month,
        'nam': day.year,
      });
      expect(_markerColor(tester, day), isNull);
      expect(_markerColor(tester, day.add(const Duration(days: 1))), isNull);
      expect(
        tester.widget<PrimaryButton>(find.byType(PrimaryButton)).onPressed,
        isNotNull,
      );
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('only backend VANG/DO produce yellow/red markers', (
    tester,
  ) async {
    days =
        (_) => [
          entry(day, 'VANG'),
          entry(day.add(const Duration(days: 1)), 'DO', available: 0),
          entry(day.add(const Duration(days: 2)), 'KHONG_DAU'),
        ];
    await mount(tester);
    expect(_markerColor(tester, day), Colors.amber);
    expect(_markerColor(tester, day.add(const Duration(days: 1))), Colors.red);
    expect(_markerColor(tester, day.add(const Duration(days: 2))), isNull);
    expect(_markerColor(tester, day.add(const Duration(days: 3))), isNull);
    expect(tester.takeException(), isNull);
  });

  for (final change in ['branch', 'model', 'quantity', 'hold']) {
    testWidgets('changing $change clears markers before an empty response', (
      tester,
    ) async {
      days = (_) => [entry(day, 'VANG')];
      await mount(tester);
      expect(_markerColor(tester, day), Colors.amber);
      delay = true;
      await mount(
        tester,
        branch: change == 'branch' ? _nh : _vvn,
        model: change == 'model' ? 'TEST-OTHER-MODEL' : _model,
        quantity: change == 'quantity' ? 2 : 1,
        hold: change == 'hold' ? 'TEST-HOLD' : null,
        settle: false,
      );
      expect(_markerColor(tester, day), isNull);
      expect(pending, hasLength(1));
      resolve(pending.single, []);
      await tester.pumpAndSettle();
      expect(_markerColor(tester, day), isNull);
      expect(
        tester.widget<PrimaryButton>(find.byType(PrimaryButton)).onPressed,
        isNull,
      );
      expect(requests, hasLength(2));
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('a failed request after model change cannot show old markers', (
    tester,
  ) async {
    days = (_) => [entry(day, 'VANG')];
    await mount(tester);
    fail = true;
    await mount(tester, model: 'TEST-OTHER-MODEL');
    expect(find.text('Không thể tải lịch. Vui lòng thử lại.'), findsOneWidget);
    expect(_markerColor(tester, day), isNull);
    expect(
      tester.widget<PrimaryButton>(find.byType(PrimaryButton)).onPressed,
      isNull,
    );
    expect(tester.takeException(), isNull);
  });

  testWidgets('late responses from an earlier A-B-A branch visit are ignored', (
    tester,
  ) async {
    delay = true;
    await mount(tester, settle: false);
    await mount(tester, branch: _nh, settle: false);
    await mount(tester, settle: false);
    expect(pending, hasLength(3));
    resolve(pending[2], []);
    await tester.pump();
    resolve(pending[1], [entry(day, 'DO', available: 0)]);
    resolve(pending[0], [entry(day, 'VANG')]);
    await tester.pumpAndSettle();
    expect(_markerColor(tester, day), isNull);
    expect(tester.takeException(), isNull);
  });

  testWidgets('switching month keeps day markers in their requested month', (
    tester,
  ) async {
    days = (_) => [entry(day, 'VANG')];
    await mount(tester);
    final nextMonth = DateTime(day.year, day.month + 1, 5);
    days = (_) => [];
    _calendar(tester).onPageChanged!(nextMonth);
    await tester.pumpAndSettle();
    expect(requests.last.queryParameters['thang'], nextMonth.month);
    expect(requests.last.queryParameters['nam'], nextMonth.year);
    expect(_markerColor(tester, nextMonth), isNull);
    _calendar(tester).onPageChanged!(day);
    await tester.pumpAndSettle();
    expect(_markerColor(tester, day), Colors.amber);
    expect(requests, hasLength(2));
    expect(tester.takeException(), isNull);
  });
}
