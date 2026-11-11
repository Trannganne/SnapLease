import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:table_calendar/table_calendar.dart';
import 'package:rentcam/core/network/api_client.dart';
import 'package:rentcam/core/widgets/app_availability_calendar.dart';
import 'package:rentcam/core/widgets/primary_button.dart';
import 'package:rentcam/features/branches/domain/branch_working_hours.dart';
import 'package:rentcam/features/cart/bloc/cart_bloc.dart';
import 'package:rentcam/features/cart/bloc/cart_state.dart';
import 'package:rentcam/features/cart/data/repositories/mock_cart_repository.dart';
import 'package:rentcam/features/cart/domain/models/cart_item_model.dart';
import 'package:rentcam/features/cart/presentation/cart_page.dart';

import 'helpers/branch_working_hours_fixture.dart';

class _CartRepository extends MockCartRepository {
  int updates = 0;

  _CartRepository() : super(networkDelay: Duration.zero);

  @override
  Future<CartItemModel> updateItem(
    CartItemModel item, {
    DateTime? start,
    DateTime? end,
    String? branchId,
  }) async {
    updates++;
    return item.copyWith(startDate: start, endDate: end, branchId: branchId);
  }
}

TableCalendar _calendar(WidgetTester tester) => tester.widget<TableCalendar>(
  find.byWidgetPredicate((widget) => widget is TableCalendar),
);

PrimaryButton _apply(WidgetTester tester) =>
    tester.widget<PrimaryButton>(find.widgetWithText(PrimaryButton, 'Áp dụng'));

void _expectFocusInBounds(TableCalendar calendar) {
  expect(calendar.focusedDay.isBefore(calendar.firstDay), isFalse);
  expect(calendar.focusedDay.isAfter(calendar.lastDay), isFalse);
}

void _phoneSize(WidgetTester tester) {
  tester.view.physicalSize = const Size(390, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

CartItemModel _item(DateTime pickup, DateTime dropoff) => CartItemModel(
  id: 'CART-REGRESSION',
  branchId: 'CALENDAR-REGRESSION',
  branchName: 'Chi nhánh kiểm thử',
  modelId: 'MODEL-REGRESSION',
  modelName: 'Camera kiểm thử',
  imageUrl: '',
  dailyPrice: 100000,
  depositPrice: 200000,
  quantity: 1,
  startDate: pickup,
  endDate: dropoff,
  rentalDays: 2,
);

Future<CartBloc> _openCartCalendar(
  WidgetTester tester,
  _CartRepository repository,
  CartItemModel item,
) async {
  _phoneSize(tester);
  final bloc = CartBloc(
    repository: repository,
    initialState: CartState(status: CartStatus.loaded, items: [item]),
  );
  addTearDown(bloc.close);
  await tester.pumpWidget(
    MaterialApp(home: BlocProvider.value(value: bloc, child: const CartPage())),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.text('Sửa'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Đổi thời gian'));
  await tester.pumpAndSettle();
  return bloc;
}

Future<void> _mountCalendar(
  WidgetTester tester, {
  required DateTime pickup,
  DateTime? dropoff,
  bool fixedPickup = false,
}) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Scaffold(
        body: AppAvailabilityCalendar(
          key: const ValueKey('calendar-regression'),
          branchId: 'CALENDAR-REGRESSION',
          deviceId: 'MODEL-REGRESSION',
          quantity: 1,
          currentPickup: pickup,
          currentReturn: dropoff,
          fixedPickup: fixedPickup,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  late InterceptorsWrapper offline;
  late List<RequestOptions> requests;
  final today = DateUtils.dateOnly(DateTime.now());
  final pickup = DateTime(today.year, today.month + 1, 5, 10);
  final dropoff = DateTime(today.year, today.month + 1, 7, 12);

  setUpAll(() => initializeDateFormatting('vi_VN'));
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    requests = [];
    offline = InterceptorsWrapper(
      onRequest: (request, handler) {
        requests.add(request);
        expectSync(request.method, 'GET');
        Object data;
        if (request.path.endsWith('/lich-lam-viec')) {
          data = workingHoursFixture(
            'CALENDAR-REGRESSION',
            opening: '09:15:00',
            closing: '18:45:00',
          );
        } else {
          expectSync(request.path, '/api/lich-trong/thang');
          final year = request.queryParameters['nam'] as int;
          final month = request.queryParameters['thang'] as int;
          data = {
            'ngayList': [
              for (var day = 1; day <= DateTime(year, month + 1, 0).day; day++)
                {
                  'ngay': DateTime(year, month, day).toIso8601String(),
                  'trangThai': 'XANH',
                },
            ],
          };
        }
        handler.resolve(
          Response(requestOptions: request, statusCode: 200, data: data),
        );
      },
    );
    ApiClient.instance.interceptors.add(offline);
  });
  tearDown(() => ApiClient.instance.interceptors.remove(offline));

  testWidgets(
    'cart opens expired dates without a crash or an automatic update',
    (tester) async {
      final repository = _CartRepository();
      final item = _item(
        today.subtract(const Duration(days: 50)),
        today.subtract(const Duration(days: 48)),
      );
      final bloc = await _openCartCalendar(tester, repository, item);
      final calendar = _calendar(tester);
      _expectFocusInBounds(calendar);
      expect(calendar.focusedDay, calendar.firstDay);
      expect(calendar.rangeStartDay, isNull);
      expect(calendar.rangeEndDay, isNull);
      expect(_apply(tester).onPressed, isNull);
      expect(repository.updates, 0);
      expect(bloc.state.items.single, same(item));
      final monthRequest = requests.singleWhere(
        (request) => request.path == '/api/lich-trong/thang',
      );
      expect(monthRequest.queryParameters['thang'], calendar.firstDay.month);
      expect(monthRequest.queryParameters['nam'], calendar.firstDay.year);
      expect(find.byType(ErrorWidget), findsNothing);
      expect(tester.takeException(), isNull);

      await tester.tap(find.byIcon(Icons.close));
      await tester.pumpAndSettle();
      expect(repository.updates, 0);
      expect(bloc.state.items.single, same(item));
    },
  );

  testWidgets('cart preserves a valid rental interval until the user applies', (
    tester,
  ) async {
    final repository = _CartRepository();
    final item = _item(pickup, dropoff);
    final bloc = await _openCartCalendar(tester, repository, item);
    final calendar = _calendar(tester);
    _expectFocusInBounds(calendar);
    expect(isSameDay(calendar.focusedDay, pickup), isTrue);
    expect(calendar.rangeStartDay, pickup);
    expect(calendar.rangeEndDay, dropoff);
    expect(_apply(tester).onPressed, isNotNull);
    expect(repository.updates, 0);
    final apply = find.widgetWithText(PrimaryButton, 'Áp dụng');
    await tester.ensureVisible(apply);
    await tester.tap(apply);
    await tester.pumpAndSettle();
    expect(repository.updates, 1);
    expect(bloc.state.items.single.startDate, pickup);
    expect(bloc.state.items.single.endDate, dropoff);
    expect(bloc.state.items.single.dailyPrice, item.dailyPrice);
    expect(bloc.state.items.single.depositPrice, item.depositPrice);
    expect(bloc.state.items.single.quantity, item.quantity);
    expect(tester.takeException(), isNull);
  });

  testWidgets('updated rental inputs resync selection, focus and clock times', (
    tester,
  ) async {
    _phoneSize(tester);
    await _mountCalendar(tester, pickup: pickup, dropoff: dropoff);
    final state = tester.state(find.byType(AppAvailabilityCalendar));
    await _mountCalendar(
      tester,
      pickup: today.subtract(const Duration(days: 10)),
      dropoff: today.subtract(const Duration(days: 8)),
    );
    expect(tester.state(find.byType(AppAvailabilityCalendar)), same(state));
    expect(_calendar(tester).focusedDay, _calendar(tester).firstDay);
    expect(_calendar(tester).rangeStartDay, isNull);
    expect(_calendar(tester).rangeEndDay, isNull);
    expect(_apply(tester).onPressed, isNull);

    final nextPickup = pickup.add(const Duration(days: 1, hours: 1));
    final nextReturn = dropoff.add(const Duration(days: 1, hours: 1));
    await _mountCalendar(tester, pickup: nextPickup, dropoff: nextReturn);
    expect(_calendar(tester).rangeStartDay, nextPickup);
    expect(_calendar(tester).rangeEndDay, nextReturn);
    expect(find.text('11:00'), findsOneWidget);
    expect(find.text('13:00'), findsOneWidget);
    expect(_apply(tester).onPressed, isNotNull);
    _expectFocusInBounds(_calendar(tester));
    expect(tester.takeException(), isNull);
  });

  testWidgets('moving the first-day boundary adjusts an existing calendar', (
    tester,
  ) async {
    _phoneSize(tester);
    await _mountCalendar(tester, pickup: pickup, fixedPickup: true);
    final state = tester.state(find.byType(AppAvailabilityCalendar));
    final newPickup = pickup.add(const Duration(days: 400));
    await _mountCalendar(tester, pickup: newPickup, fixedPickup: true);
    expect(tester.state(find.byType(AppAvailabilityCalendar)), same(state));
    final calendar = _calendar(tester);
    expect(calendar.focusedDay, calendar.firstDay);
    expect(isSameDay(calendar.firstDay, newPickup), isTrue);
    expect(calendar.rangeStartDay, newPickup);
    expect(calendar.rangeEndDay, isNull);
    _expectFocusInBounds(calendar);
    expect(requests, isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'a shorter last-day boundary clamps focus and clears stale dates',
    (tester) async {
      _phoneSize(tester);
      final distantPickup = today.add(const Duration(days: 300));
      await _mountCalendar(tester, pickup: distantPickup, fixedPickup: true);
      final oldFocus = _calendar(tester).focusedDay;
      await _mountCalendar(tester, pickup: distantPickup);
      final calendar = _calendar(tester);
      expect(oldFocus.isAfter(calendar.lastDay), isTrue);
      expect(calendar.focusedDay, calendar.lastDay);
      expect(calendar.rangeStartDay, isNull);
      expect(calendar.rangeEndDay, isNull);
      expect(_apply(tester).onPressed, isNull);
      _expectFocusInBounds(calendar);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'new dates must pass branch return-hour validation before cart update',
    (tester) async {
      final repository = _CartRepository();
      final oldPickup = today
          .subtract(const Duration(days: 5))
          .add(const Duration(hours: 10));
      final oldReturn = today
          .subtract(const Duration(days: 3))
          .add(const Duration(hours: 23));
      final item = _item(oldPickup, oldReturn);
      final bloc = await _openCartCalendar(tester, repository, item);
      expect(_calendar(tester).rangeStartDay, isNull);
      _calendar(tester).onPageChanged!(pickup);
      await tester.pumpAndSettle();
      _calendar(tester).onRangeSelected!(pickup, dropoff, pickup);
      await tester.pumpAndSettle();
      expect(find.text('23:00'), findsOneWidget);
      expect(find.text(returnOutsideWorkingHoursMessage), findsOneWidget);
      expect(_apply(tester).onPressed, isNull);
      expect(repository.updates, 0);
      expect(bloc.state.items.single, same(item));

      final returnTime = find.byKey(const ValueKey('rental-return-time'));
      await tester.ensureVisible(returnTime);
      await tester.tap(returnTime);
      await tester.pumpAndSettle();
      // The existing picker requires explicit confirmation of an allowed time.
      await tester.tap(find.widgetWithText(TextButton, 'Xác nhận'));
      await tester.pumpAndSettle();
      expect(find.text(returnOutsideWorkingHoursMessage), findsNothing);
      expect(_apply(tester).onPressed, isNotNull);
      expect(repository.updates, 0);
      final apply = find.widgetWithText(PrimaryButton, 'Áp dụng');
      await tester.ensureVisible(apply);
      await tester.tap(apply);
      await tester.pumpAndSettle();
      expect(repository.updates, 1);
      expect(
        bloc.state.items.single.startDate,
        DateTime(pickup.year, pickup.month, pickup.day, 10),
      );
      expect(
        bloc.state.items.single.endDate,
        DateTime(dropoff.year, dropoff.month, dropoff.day, 9, 15),
      );
      expect(tester.takeException(), isNull);
    },
  );
}
