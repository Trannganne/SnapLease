import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:table_calendar/table_calendar.dart';
import 'package:rentcam/core/network/api_client.dart';
import 'package:rentcam/core/widgets/app_availability_calendar.dart';
import 'package:rentcam/core/widgets/primary_button.dart';
import 'package:rentcam/features/branches/domain/branch_working_hours.dart';
import 'package:rentcam/features/branches/data/branch_working_hours_repository.dart';
import 'package:rentcam/features/device_detail/data/device_detail_repository.dart';
import 'package:rentcam/features/cart/data/repositories/dio_cart_repository.dart';
import 'package:rentcam/features/cart/domain/models/cart_item_model.dart';
import 'package:rentcam/data/mock/mock_device_detail_repository.dart';
import 'package:rentcam/features/rental/bloc/rental_bloc.dart';
import 'helpers/branch_working_hours_fixture.dart';
import 'helpers/rental_identity_fixture.dart';

class _Http implements HttpClientAdapter {
  final FutureOr<ResponseBody> Function(RequestOptions) respond;
  final calls = <RequestOptions>[];
  _Http(this.respond);
  late final dio = Dio(BaseOptions(baseUrl: 'http://offline.invalid'))
    ..httpClientAdapter = this;
  @override
  Future<ResponseBody> fetch(
    RequestOptions request,
    Stream<Uint8List>? body,
    Future<void>? cancelFuture,
  ) async {
    calls.add(request);
    return respond(request);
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

Future<Map<String, dynamic>> _reserve(
  DeviceDetailRepository repository,
  DateTime date, {
  String branch = 'A',
  DateTime? pickup,
}) => repository.createReservation(
  maCuaHang: branch,
  maDongMay: 'MODEL',
  soLuong: 1,
  ngayBatDau: pickup ?? date.subtract(const Duration(days: 1)),
  ngayKetThuc: date,
  idempotencyKey: 'offline-attempt',
);

CartItemModel _item(String branch, DateTime date) => CartItemModel(
  id: 'LINE',
  version: 'offline-version',
  branchId: branch,
  branchName: 'Offline branch',
  modelId: 'MODEL',
  modelName: 'Offline camera',
  imageUrl: '',
  dailyPrice: 100,
  startDate: date.subtract(const Duration(days: 1)),
  endDate: date,
  rentalDays: 1,
);

class _Rental extends RentalBloc {
  _Rental(DeviceDetailRepository repository)
    : super(
        repository: repository,
        identityRepository: ApprovedRentalIdentityRepository(),
      );
  void seed(RentalState value) => emit(value);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => initializeDateFormatting('vi_VN'));
  setUp(() async {
    SharedPreferences.setMockInitialValues({
      'access_token': 'offline-working-hours',
    });
    await SharedPreferences.getInstance();
  });

  BranchWorkingHours hours(
    String branch, {
    String opening = '09:15:00',
    String closing = '18:45:00',
  }) => BranchWorkingHours.fromJson(
    branch,
    workingHoursFixture(branch, opening: opening, closing: closing),
  );

  test(
    'API hours allow opening and interior times; reject before opening, closing and after closing',
    () {
      final schedule = hours('A');
      expect(schedule.allowsReturn(DateTime(2026, 11, 9, 9, 14)), isFalse);
      expect(schedule.allowsReturn(DateTime(2026, 11, 9, 9, 15)), isTrue);
      expect(schedule.allowsReturn(DateTime(2026, 11, 9, 12)), isTrue);
      expect(schedule.allowsReturn(DateTime(2026, 11, 9, 18, 44)), isTrue);
      expect(schedule.allowsReturn(DateTime(2026, 11, 9, 18, 45)), isFalse);
      expect(schedule.allowsReturn(DateTime(2026, 11, 9, 23)), isFalse);
      expect(
        schedule.returnMinutesOn(DateTime(2026, 11, 9)).first,
        9 * 60 + 15,
      );
      expect(
        schedule.returnMinutesOn(DateTime(2026, 11, 9)).last,
        18 * 60 + 44,
      );
      expect(schedule.labelOn(DateTime(2026, 11, 9)), '09:15–18:45');
      for (final sample in [
        (9, 14, false),
        (9, 15, true),
        (12, 0, true),
        (18, 44, true),
        (18, 45, false),
        (23, 0, false),
      ]) {
        expect(
          schedule.allowsPickup(DateTime(2026, 11, 9, sample.$1, sample.$2)),
          sample.$3,
        );
      }
    },
  );

  test(
    'weekday and changed branch use their own schedules, with no fallback schedule',
    () {
      final json = workingHoursFixture(
        'A',
        opening: '09:15:00',
        closing: '18:45:00',
      );
      (json['tuan'] as List)[1]['gioDongCua'] =
          '12:00:00'; // Sunday = 0, Monday = 1.
      final first = BranchWorkingHours.fromJson('A', json);
      expect(first.allowsReturn(DateTime(2026, 11, 9, 13)), isFalse);
      expect(first.allowsReturn(DateTime(2026, 11, 10, 13)), isTrue);
      expect(first.allowsPickup(DateTime(2026, 11, 9, 13)), isFalse);
      expect(first.allowsPickup(DateTime(2026, 11, 10, 13)), isTrue);
      expect(
        hours(
          'B',
          opening: '13:30:00',
        ).allowsReturn(DateTime(2026, 11, 10, 12)),
        isFalse,
      );
      expect(
        () => BranchWorkingHours.fromJson('B', json),
        throwsFormatException,
      );
      expect(() => BranchWorkingHours.fromJson('A', {}), throwsFormatException);
      expect(
        () => BranchWorkingHours.fromJson('A', {
          ...json,
          'ngoaiLe': [{}],
        }),
        throwsFormatException,
      );
    },
  );

  for (final time in [
    const TimeOfDay(hour: 9, minute: 14),
    const TimeOfDay(hour: 23, minute: 0),
  ]) {
    test(
      'direct reservation blocks invalid ${time.hour}:${time.minute} before any POST',
      () async {
        final http = _Http(
          (request) => _json(
            workingHoursFixture('A', opening: '09:15:00', closing: '18:45:00'),
          ),
        );
        await expectLater(
          _reserve(
            DeviceDetailRepository(dio: http.dio),
            DateTime(2026, 11, 10, time.hour, time.minute),
          ),
          throwsA(
            isA<BranchWorkingHoursFailure>().having(
              (error) => error.message,
              'message',
              returnOutsideWorkingHoursMessage,
            ),
          ),
        );
        expect(http.calls.map((request) => request.method), ['GET']);
        expect(http.calls.single.path, '/api/cua-hang/A/lich-lam-viec');
        expect(
          (await SharedPreferences.getInstance()).getKeys().where(
            (key) => key.startsWith('direct_hold_'),
          ),
          isEmpty,
        );
      },
    );
  }

  test(
    'valid return preserves request dates, money flow and hold idempotency DTO',
    () async {
      final http = _Http(
        (request) =>
            request.method == 'GET'
                ? _json(
                  workingHoursFixture(
                    'A',
                    opening: '09:15:00',
                    closing: '18:45:00',
                  ),
                )
                : _json({
                  'maGiuCho': 'GC-OFFLINE',
                  'trangThai': 'DANG_GIU',
                }, 201),
      );
      await _reserve(
        DeviceDetailRepository(dio: http.dio),
        DateTime(2026, 11, 10, 12, 17),
      );
      expect(http.calls.map((request) => request.method), ['GET', 'POST']);
      final request = http.calls.last;
      expect(request.path, '/api/giu-cho/thue-ngay');
      expect(request.headers['Idempotency-Key'], 'offline-attempt');
      expect(request.data['ngayBatDau'], '2026-11-09T12:17:00');
      expect(request.data['ngayKetThuc'], '2026-11-10T12:17:00');
      expect(request.data['soLuong'], 1);
    },
  );

  for (final sample in [(9, 14), (18, 45), (23, 0)]) {
    test(
      'pickup ${sample.$1}:${sample.$2} blocks hold creation while return is valid',
      () async {
        final http = _Http(
          (_) => _json(
            workingHoursFixture('A', opening: '09:15:00', closing: '18:45:00'),
          ),
        );
        await expectLater(
          _reserve(
            DeviceDetailRepository(dio: http.dio),
            DateTime(2026, 11, 11, 12, 17),
            pickup: DateTime(2026, 11, 10, sample.$1, sample.$2),
          ),
          throwsA(
            isA<BranchWorkingHoursFailure>().having(
              (e) => e.message,
              'message',
              pickupOutsideWorkingHoursMessage,
            ),
          ),
        );
        expect(http.calls.map((request) => request.method), ['GET']);
        expect(http.calls.single.path, '/api/cua-hang/A/lich-lam-viec');
      },
    );
  }

  test(
    'a day without a valid working interval fails closed without assuming opening hours',
    () async {
      final pickup = DateTime(2026, 11, 10, 12);
      final json = workingHoursFixture('A');
      final closedDay = (json['tuan'] as List)[pickup.weekday % 7] as Map;
      closedDay['gioMoCua'] = '00:00:00';
      closedDay['gioDongCua'] = '00:00:00';
      final http = _Http((_) => _json(json));
      await expectLater(
        _reserve(
          DeviceDetailRepository(dio: http.dio),
          DateTime(2026, 11, 11, 12),
          pickup: pickup,
        ),
        throwsA(isA<BranchWorkingHoursFailure>()),
      );
      expect(http.calls.map((request) => request.method), ['GET']);
    },
  );

  test(
    'checkout and hold/cart time edits block pickup without adding duplicate schedule reads',
    () async {
      final http = _Http(
        (_) => _json(
          workingHoursFixture('B', opening: '13:30:00', closing: '18:45:00'),
        ),
      );
      final repository = DioCartRepository(dio: http.dio);
      final item = _item(
        'B',
        DateTime(2026, 11, 11, 14),
      ).copyWith(startDate: DateTime(2026, 11, 10, 12));
      final invalidPickup = isA<BranchWorkingHoursFailure>().having(
        (e) => e.message,
        'message',
        pickupOutsideWorkingHoursMessage,
      );
      await expectLater(repository.checkout([item]), throwsA(invalidPickup));
      await expectLater(
        repository.updateHeldCart(
          'UNIT_HOLD',
          [item],
          branchId: 'B',
          pickup: item.startDate,
          dropoff: item.endDate,
        ),
        throwsA(invalidPickup),
      );
      await expectLater(
        repository.updateItem(item, start: item.startDate),
        throwsA(invalidPickup),
      );
      expect(http.calls, hasLength(3));
      expect(http.calls.every((request) => request.method == 'GET'), isTrue);
      expect(http.calls.map((request) => request.path).toSet(), {
        '/api/cua-hang/B/lich-lam-viec',
      });
      expect(item.startDate, DateTime(2026, 11, 10, 12));
      expect(item.endDate, DateTime(2026, 11, 11, 14));
      expect(item.dailyPrice, 100);
    },
  );

  test(
    'Continue validates pickup and preserves an existing hold and price quote on rejection',
    () async {
      final http = _Http(
        (_) => _json(
          workingHoursFixture(
            'CH001',
            opening: '13:30:00',
            closing: '18:45:00',
          ),
        ),
      );
      final bloc = _Rental(DeviceDetailRepository(dio: http.dio));
      addTearDown(bloc.close);
      final device = await MockDeviceDetailRepository().getDeviceDetail(
        'DONG001',
      );
      final now = DateTime.now();
      bloc.seed(
        RentalState(
          selectedDevice: device,
          branchId: 'CH001',
          pickupDate: DateTime(now.year, now.month + 1, 9, 12),
          returnDate: DateTime(now.year, now.month + 1, 10, 14),
          availableQuantity: 1,
          maGiuCho: 'GC-OFFLINE',
          priceQuote: const {
            'soNgayTinhPhi': 2,
            'tongTienThue': 100,
            'tongTienCoc': 200,
          },
        ),
      );
      final before = bloc.state;
      expect(before.isValidToRent, isTrue);
      expect(await bloc.validateHeldReturnTime(), isFalse);
      expect(bloc.state.reservationError, pickupOutsideWorkingHoursMessage);
      expect(bloc.state.pickupDate, before.pickupDate);
      expect(bloc.state.returnDate, before.returnDate);
      expect(bloc.state.priceQuote, same(before.priceQuote));
      expect(bloc.state.maGiuCho, before.maGiuCho);
      expect(http.calls.map((request) => request.method), ['GET']);
    },
  );

  test(
    'valid pickup and return preserve checkout and held-edit payloads with one hours read each',
    () async {
      final http = _Http(
        (request) =>
            request.method == 'GET'
                ? _json(
                  workingHoursFixture(
                    'A',
                    opening: '09:15:00',
                    closing: '18:45:00',
                  ),
                )
                : _json({'maGiuCho': 'UNIT_HOLD', 'trangThai': 'DANG_GIU'}),
      );
      final repository = DioCartRepository(dio: http.dio);
      final item = _item(
        'A',
        DateTime(2026, 11, 11, 14, 23),
      ).copyWith(startDate: DateTime(2026, 11, 10, 12, 17));
      await repository.checkout([item]);
      await repository.updateHeldCart(
        'UNIT_HOLD',
        [item],
        branchId: 'A',
        pickup: item.startDate,
        dropoff: item.endDate,
      );
      expect(http.calls.map((request) => request.method), [
        'GET',
        'POST',
        'GET',
        'PUT',
      ]);
      expect(http.calls[1].data, {
        'items': [
          {'id': 'LINE', 'phienBan': 'offline-version'},
        ],
      });
      expect(http.calls.last.data, {
        'maCuaHang': 'A',
        'ngayBatDau': '2026-11-10T12:17:00',
        'ngayKetThuc': '2026-11-11T14:23:00',
        'items': [
          {'id': 'LINE', 'phienBan': 'offline-version'},
        ],
      });
      expect(item.dailyPrice, 100);
      expect(item.rentalDays, 1);
    },
  );

  test(
    'missing working hours blocks a new reservation instead of inventing hours',
    () async {
      final http = _Http((_) => _json({}, 404));
      await expectLater(
        _reserve(
          DeviceDetailRepository(dio: http.dio),
          DateTime(2026, 11, 10, 12),
        ),
        throwsA(isA<BranchWorkingHoursFailure>()),
      );
      expect(http.calls, hasLength(1));
      expect(http.calls.single.method, 'GET');
    },
  );

  test(
    'cart checkout and held edits revalidate the selected branch before writing',
    () async {
      final http = _Http(
        (request) => _json(
          workingHoursFixture('B', opening: '13:30:00', closing: '18:45:00'),
        ),
      );
      final repository = DioCartRepository(dio: http.dio);
      final date = DateTime(2026, 11, 10, 12);
      final item = _item('B', date);
      await expectLater(
        repository.checkout([item]),
        throwsA(isA<BranchWorkingHoursFailure>()),
      );
      await expectLater(
        repository.updateHeldCart(
          'GC',
          [item],
          branchId: 'B',
          pickup: item.startDate,
          dropoff: date,
        ),
        throwsA(isA<BranchWorkingHoursFailure>()),
      );
      expect(http.calls.every((request) => request.method == 'GET'), isTrue);
      expect(http.calls.map((request) => request.path).toSet(), {
        '/api/cua-hang/B/lich-lam-viec',
      });
    },
  );

  test(
    'Continue rechecks an existing hold and retains its selection on an invalid return time',
    () async {
      final http = _Http(
        (request) => _json(
          workingHoursFixture(
            'CH001',
            opening: '13:30:00',
            closing: '18:45:00',
          ),
        ),
      );
      final bloc = _Rental(DeviceDetailRepository(dio: http.dio));
      addTearDown(bloc.close);
      final device = await MockDeviceDetailRepository().getDeviceDetail(
        'DONG001',
      );
      final now = DateTime.now();
      final date = DateTime(now.year, now.month + 1, 10, 12);
      bloc.seed(
        RentalState(
          selectedDevice: device,
          branchId: 'CH001',
          pickupDate: date.subtract(const Duration(days: 1)),
          returnDate: date,
          availableQuantity: 1,
          maGiuCho: 'GC-OFFLINE',
          priceQuote: const {
            'soNgayTinhPhi': 1,
            'tongTienThue': 100,
            'tongTienCoc': 200,
          },
        ),
      );
      final before = bloc.state;
      expect(before.isValidToRent, isTrue);
      final checking = bloc.validateHeldReturnTime();
      expect(await bloc.validateHeldReturnTime(), isFalse);
      expect(await checking, isFalse);
      expect(bloc.state.reservationError, returnOutsideWorkingHoursMessage);
      expect(bloc.state.isChecking, isFalse);
      expect(bloc.state.maGiuCho, before.maGiuCho);
      expect(bloc.state.returnDate, before.returnDate);
      expect(bloc.state.priceQuote, before.priceQuote);
      expect(http.calls, hasLength(1));
      expect(http.calls.single.method, 'GET');
    },
  );

  Future<void> mountCalendar(
    WidgetTester tester,
    String branch,
    DateTime pickup,
    DateTime dropoff,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AppAvailabilityCalendar(
            key: const ValueKey('hours-calendar'),
            branchId: branch,
            deviceId: 'MODEL',
            quantity: 1,
            currentPickup: pickup,
            currentReturn: dropoff,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets(
    'pickup picker reports invalid hours immediately and keeps the selected return unchanged',
    (tester) async {
      tester.view.physicalSize = const Size(480, 1100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final now = DateTime.now();
      final pickup = DateTime(now.year, now.month + 1, 5, 9, 14);
      final dropoff = DateTime(now.year, now.month + 1, 6, 12, 17);
      final original = ApiClient.instance.httpClientAdapter;
      final http = _Http((request) {
        if (request.path.endsWith('/lich-lam-viec')) {
          return _json(
            workingHoursFixture('A', opening: '09:15:00', closing: '18:45:00'),
          );
        }
        return _json({
          'ngayList': [
            for (var day = 1; day <= 28; day++)
              {
                'ngay':
                    DateTime(pickup.year, pickup.month, day).toIso8601String(),
                'trangThai': 'KHONG_DAU',
              },
          ],
        });
      });
      ApiClient.instance.httpClientAdapter = http;
      addTearDown(() => ApiClient.instance.httpClientAdapter = original);
      await mountCalendar(tester, 'A', pickup, dropoff);
      expect(
        find.byKey(const ValueKey('rental-pickup-hours-error')),
        findsOneWidget,
      );
      expect(find.text(pickupOutsideWorkingHoursMessage), findsOneWidget);
      expect(find.text('09:14'), findsOneWidget);
      expect(
        tester.widget<PrimaryButton>(find.byType(PrimaryButton)).onPressed,
        isNull,
      );
      final picker = find.byKey(const ValueKey('rental-pickup-time'));
      await tester.ensureVisible(picker);
      await tester.tap(picker);
      await tester.pumpAndSettle();
      final inputs = find.descendant(
        of: find.byType(TimePickerDialog),
        matching: find.byType(TextField),
      );
      await tester.enterText(inputs.at(0), '09');
      await tester.enterText(inputs.at(1), '15');
      await tester.tap(find.widgetWithText(TextButton, 'Xác nhận'));
      await tester.pumpAndSettle();
      expect(find.text(pickupOutsideWorkingHoursMessage), findsNothing);
      expect(find.text('09:15'), findsOneWidget);
      expect(find.text('12:17'), findsOneWidget);
      expect(
        tester.widget<PrimaryButton>(find.byType(PrimaryButton)).onPressed,
        isNotNull,
      );
      expect(
        http.calls.where((request) => request.path.endsWith('/lich-lam-viec')),
        hasLength(1),
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'return picker only offers actual opening hours and partial closing-hour minutes',
    (tester) async {
      tester.view.physicalSize = const Size(480, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final now = DateTime.now();
      final pickup = DateTime(now.year, now.month + 1, 5, 10);
      final dropoff = DateTime(now.year, now.month + 1, 6, 12);
      final original = ApiClient.instance.httpClientAdapter;
      final http = _Http((request) {
        if (request.path.endsWith('/lich-lam-viec')) {
          return _json(
            workingHoursFixture('A', opening: '09:15:00', closing: '18:45:00'),
          );
        }
        return _json({
          'ngayList': [
            for (var day = 1; day <= 28; day++)
              {
                'ngay':
                    DateTime(pickup.year, pickup.month, day).toIso8601String(),
                'trangThai': 'XANH',
              },
          ],
        });
      });
      ApiClient.instance.httpClientAdapter = http;
      addTearDown(() => ApiClient.instance.httpClientAdapter = original);
      await mountCalendar(tester, 'A', pickup, dropoff);
      expect(find.text('Giờ hoạt động ngày trả: 09:15–18:45'), findsOneWidget);
      await tester.ensureVisible(
        find.byKey(const ValueKey('rental-return-time')),
      );
      await tester.tap(find.byKey(const ValueKey('rental-return-time')));
      await tester.pumpAndSettle();
      final hour = tester.widget<DropdownButton<int>>(
        find.descendant(
          of: find.byKey(const ValueKey('return-hour')),
          matching: find.byType(DropdownButton<int>),
        ),
      );
      expect(hour.items!.map((item) => item.value), [
        for (var h = 9; h <= 18; h++) h,
      ]);
      hour.onChanged!(18);
      await tester.pump();
      final minutes = tester.widget<DropdownButton<int>>(
        find.descendant(
          of: find.byKey(const ValueKey('return-minute-18')),
          matching: find.byType(DropdownButton<int>),
        ),
      );
      expect(minutes.items!.map((item) => item.value! % 60), [
        for (var minute = 0; minute < 45; minute++) minute,
      ]);
      await tester.tap(find.widgetWithText(TextButton, 'Hủy').last);
      await tester.pumpAndSettle();
      expect(find.text('12:00'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'changing branch or return day invalidates the old time without silently changing it',
    (tester) async {
      tester.view.physicalSize = const Size(480, 1100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final now = DateTime.now();
      final pickup = DateTime(now.year, now.month + 1, 5, 10);
      final dropoff = DateTime(now.year, now.month + 1, 6, 12);
      final original = ApiClient.instance.httpClientAdapter;
      final http = _Http((request) {
        if (request.path.endsWith('/lich-lam-viec')) {
          final branch = request.path.split('/')[3];
          final json = workingHoursFixture(
            branch,
            opening: branch == 'A' ? '09:15:00' : '13:30:00',
            closing: '18:45:00',
          );
          (json['tuan'] as List)[dropoff.add(const Duration(days: 1)).weekday %
                  7]['gioDongCua'] =
              '14:00:00';
          if (branch == 'A') {
            (json['tuan'] as List)[pickup.add(const Duration(days: 1)).weekday %
                    7]['gioMoCua'] =
                '11:30:00';
          }
          return _json(json);
        }
        return _json({
          'ngayList': [
            for (var day = 1; day <= 28; day++)
              {
                'ngay':
                    DateTime(pickup.year, pickup.month, day).toIso8601String(),
                'trangThai': 'XANH',
              },
          ],
        });
      });
      ApiClient.instance.httpClientAdapter = http;
      addTearDown(() => ApiClient.instance.httpClientAdapter = original);
      await mountCalendar(tester, 'A', pickup, dropoff);
      expect(
        tester.widget<PrimaryButton>(find.byType(PrimaryButton)).onPressed,
        isNotNull,
      );
      final firstCalendar = tester.widget<TableCalendar>(
        find.byWidgetPredicate((widget) => widget is TableCalendar),
      );
      firstCalendar.onRangeSelected!(
        pickup.add(const Duration(days: 1)),
        dropoff.add(const Duration(days: 1)),
        pickup,
      );
      await tester.pumpAndSettle();
      expect(find.text(pickupOutsideWorkingHoursMessage), findsOneWidget);
      expect(find.text('10:00'), findsOneWidget);
      expect(
        tester.widget<PrimaryButton>(find.byType(PrimaryButton)).onPressed,
        isNull,
      );
      tester
          .widget<TableCalendar>(
            find.byWidgetPredicate((widget) => widget is TableCalendar),
          )
          .onRangeSelected!(pickup, dropoff, pickup);
      await tester.pumpAndSettle();
      expect(find.text(pickupOutsideWorkingHoursMessage), findsNothing);
      expect(
        http.calls.where((request) => request.path.endsWith('/lich-lam-viec')),
        hasLength(1),
      );
      await mountCalendar(tester, 'B', pickup, dropoff);
      expect(find.text('Giờ hoạt động ngày trả: 13:30–18:45'), findsOneWidget);
      expect(find.text(returnOutsideWorkingHoursMessage), findsOneWidget);
      expect(find.text(pickupOutsideWorkingHoursMessage), findsOneWidget);
      expect(find.text('10:00'), findsOneWidget);
      expect(
        http.calls.where((request) => request.path.endsWith('/lich-lam-viec')),
        hasLength(2),
      );
      expect(find.text('12:00'), findsOneWidget);
      expect(
        tester.widget<PrimaryButton>(find.byType(PrimaryButton)).onPressed,
        isNull,
      );
      final calendar = tester.widget<TableCalendar>(
        find.byWidgetPredicate((widget) => widget is TableCalendar),
      );
      calendar.onRangeSelected!(
        pickup,
        dropoff.add(const Duration(days: 1)),
        pickup,
      );
      await tester.pumpAndSettle();
      expect(find.text('Giờ hoạt động ngày trả: 13:30–14:00'), findsOneWidget);
      expect(find.text('12:00'), findsOneWidget);
      expect(
        tester.widget<PrimaryButton>(find.byType(PrimaryButton)).onPressed,
        isNull,
      );
      await tester.pumpWidget(const SizedBox());
    },
  );

  test(
    'repository maps the exact schedule endpoint and rejects a different branch response',
    () async {
      final http = _Http((_) => _json(workingHoursFixture('OTHER')));
      await expectLater(
        BranchWorkingHoursRepository(dio: http.dio).getWorkingHours('A'),
        throwsA(isA<BranchWorkingHoursFailure>()),
      );
      expect(http.calls.single.path, '/api/cua-hang/A/lich-lam-viec');
    },
  );
}
