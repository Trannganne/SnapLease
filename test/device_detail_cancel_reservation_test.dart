import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:rentcam/core/formatters/app_money_formatter.dart';
import 'package:rentcam/core/formatters/rental_time_formatter.dart';
import 'package:rentcam/core/widgets/primary_button.dart';
import 'package:rentcam/data/mock/mock_device_detail_repository.dart';
import 'package:rentcam/domain/entities/device_detail.dart';
import 'package:rentcam/features/device_detail/data/device_detail_repository.dart';
import 'package:rentcam/features/device_detail/presentation/widgets/device_detail_widgets.dart';
import 'package:rentcam/features/rental/bloc/rental_bloc.dart';
import 'package:rentcam/features/rental_confirmation/presentation/rental_confirmation_page.dart';
import 'rental_confirmation_checkout_test.dart' as fixture show item, snapshot;
import 'helpers/rental_identity_fixture.dart';

Map<String, dynamic> _quote(int days) => {
  'catalogOnly': true,
  'soNgayTinhPhi': days,
  'giaThueNgay': 500000,
  'phanTramGiamGia': 0,
  'tongTienThue': 500000 * days,
  'tongTienCoc': 5000000,
};

class _QuoteRequest {
  final DateTime pickup, dropoff;
  final result = Completer<Map<String, dynamic>>();
  _QuoteRequest(this.pickup, this.dropoff);
}

// This repository has no HTTP calls; all hold/quote responses are offline fixtures.
class _Repository extends DeviceDetailRepository {
  final Map<String, dynamic> hold;
  final cancelled = Completer<void>();
  final quotes = <_QuoteRequest>[];
  int creates = 0, cancellations = 0, statusReads = 0;
  Completer<Map<String, dynamic>>? pendingStatus;
  _Repository(this.hold);
  @override
  Future<Map<String, dynamic>> createReservation({
    required String maCuaHang,
    required String maDongMay,
    required int soLuong,
    required DateTime ngayBatDau,
    required DateTime ngayKetThuc,
    required String idempotencyKey,
  }) async {
    creates++;
    return {'maGiuCho': hold['maGiuCho']};
  }

  @override
  Future<Map<String, dynamic>> getReservationStatus(String id) async {
    statusReads++;
    return pendingStatus == null ? hold : await pendingStatus!.future;
  }

  @override
  Future<void> cancelReservation(String id) {
    cancellations++;
    return cancelled.future;
  }

  @override
  Future<int> checkAvailability(
    String branchId,
    String modelId,
    DateTime pickup,
    DateTime dropoff,
  ) async => 2;
  @override
  Future<Map<String, dynamic>> getPriceQuote(
    String branchId,
    String modelId,
    int quantity,
    DateTime pickup,
    DateTime dropoff,
  ) {
    final request = _QuoteRequest(pickup, dropoff);
    quotes.add(request);
    return request.result.future;
  }
}

class _Rental extends RentalBloc {
  _Rental(_Repository repository)
    : super(
        repository: repository,
        identityRepository: ApprovedRentalIdentityRepository(),
      );
  void seed(RentalState state) => emit(state);
}

Future<void> _pumpUntil(
  WidgetTester tester,
  bool Function() ready, {
  String Function()? reason,
}) async {
  for (var frame = 0; frame < 30 && !ready(); frame++) {
    await tester.pump(const Duration(milliseconds: 50));
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 5)),
    );
  }
  expect(ready(), isTrue, reason: reason?.call());
}

Widget _detail(_Rental bloc, DeviceDetail device) =>
    BlocBuilder<RentalBloc, RentalState>(
      builder:
          (context, state) => Scaffold(
            body: SingleChildScrollView(
              child: Column(
                children: [
                  const Text('Đánh giá'),
                  PriceSummaryCard(detail: device),
                ],
              ),
            ),
            bottomNavigationBar: DeviceDetailBottomBar(
              pricePerDay: device.pricePerDay,
              rentalState: state,
              onContinue: () => bloc.add(const CreateReservation()),
            ),
          ),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late DeviceDetail device;
  late DateTime pickup, dropoff;
  late _Repository repository;
  late _Rental bloc;
  RentalState ready({Map<String, dynamic>? quote, bool held = false}) =>
      RentalState(
        selectedDevice: device,
        branchId: 'CH001',
        pickupDate: pickup,
        returnDate: dropoff,
        availableQuantity: 2,
        priceQuote: quote ?? _quote(2),
        maGiuCho: held ? 'GC-OFFLINE' : null,
      );
  setUpAll(() async {
    await initializeDateFormatting('vi_VN');
    device = await MockDeviceDetailRepository().getDeviceDetail('DONG001');
  });
  setUp(() async {
    SharedPreferences.setMockInitialValues({'access_token': 'offline-session'});
    await SharedPreferences.getInstance();
    pickup = RentalTimeFormatter.vietnamNow().add(const Duration(days: 3));
    dropoff = pickup.add(const Duration(days: 2));
    repository = _Repository(
      fixture.snapshot(
        [fixture.item()],
        pickup: RentalTimeFormatter.wallClock(pickup),
        dropoff: RentalTimeFormatter.wallClock(dropoff),
      ),
    );
    bloc = _Rental(repository);
  });
  tearDown(() => bloc.close());

  testWidgets(
    'nested hold quote renders both device price widgets without null formatting or overflow',
    (tester) async {
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      bloc.seed(
        ready(
          quote: {
            'baoGia': [_quote(2)],
            'soNgayTinhPhi': 2,
          },
          held: true,
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: BlocProvider<RentalBloc>.value(
            value: bloc,
            child: _detail(bloc, device),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byType(ErrorWidget), findsNothing);
      expect(
        find.text(const AppMoneyFormatter().format(1000000)),
        findsWidgets,
      );
      expect(
        find.text(const AppMoneyFormatter().format(5000000)),
        findsOneWidget,
      );
      expect(
        find.text(const AppMoneyFormatter().format(6000000)),
        findsOneWidget,
      );
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'create hold then cancel returns to details, clears old quote and accepts a fresh rental period',
    (tester) async {
      tester.view.physicalSize = const Size(430, 960);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      bloc.seed(ready());
      expect(bloc.state.isValidToRent, isTrue);
      final router = GoRouter(
        initialLocation: '/device/DONG001',
        routes: [
          GoRoute(
            path: '/device/:id',
            builder:
                (context, _) => BlocListener<RentalBloc, RentalState>(
                  listenWhen:
                      (before, after) =>
                          before.maGiuCho == null && after.maGiuCho != null,
                  listener: (context, _) => context.push('/confirm'),
                  child: _detail(bloc, device),
                ),
          ),
          GoRoute(
            path: '/confirm',
            builder: (_, _) => const RentalConfirmationView(),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        MaterialApp.router(
          routerConfig: router,
          builder:
              (_, child) =>
                  BlocProvider<RentalBloc>.value(value: bloc, child: child!),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Tiếp tục thuê'));
      await _pumpUntil(
        tester,
        () =>
            bloc.state.maGiuCho != null || bloc.state.reservationError != null,
        reason:
            () =>
                'creates=${repository.creates}, creating=${bloc.state.isCreatingReservation}, valid=${bloc.state.isValidToRent}, error=${bloc.state.reservationError}',
      );
      expect(bloc.state.reservationError, isNull);
      expect(bloc.state.maGiuCho, isNotNull);
      await tester.pumpAndSettle();
      expect(repository.creates, 1);
      expect(find.byType(RentalConfirmationView), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.tap(find.byIcon(Icons.arrow_back).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Hủy giữ chỗ'));
      await _pumpUntil(tester, () => repository.cancellations == 1);
      expect(bloc.state.maGiuCho, isNotNull);
      repository.cancelled.complete();
      await _pumpUntil(
        tester,
        () => bloc.state.maGiuCho == null && repository.quotes.length == 1,
      );
      await _pumpUntil(
        tester,
        () => find.byType(RentalConfirmationView).evaluate().isEmpty,
      );
      expect(find.byType(RentalConfirmationView), findsNothing);
      expect(find.text('Đánh giá'), findsOneWidget);
      expect(bloc.state.selectedDevice?.id, device.id);
      expect(bloc.state.branchId, 'CH001');
      expect(bloc.state.priceQuote, isNull);
      expect(bloc.state.availableQuantity, isNull);
      expect(bloc.state.checkError, isNull);
      expect(bloc.state.isChecking, isTrue);
      expect(bloc.state.isValidToRent, isFalse);
      expect(
        tester.widget<PrimaryButton>(find.byType(PrimaryButton)).onPressed,
        isNull,
      );
      final newPickup = pickup.add(const Duration(days: 5));
      final newDropoff = newPickup.add(const Duration(days: 1));
      bloc.add(
        UpdateRentalPeriod(pickupDate: newPickup, returnDate: newDropoff),
      );
      await _pumpUntil(tester, () => repository.quotes.length == 2);
      repository.quotes.last.result.complete(_quote(1));
      await _pumpUntil(tester, () => !bloc.state.isChecking);
      repository.quotes.first.result.complete(_quote(2));
      await tester.pumpAndSettle();
      expect(bloc.state.pickupDate, newPickup);
      expect(bloc.state.returnDate, newDropoff);
      expect(bloc.state.rentalAfterDiscount, 500000);
      expect(bloc.state.isValidToRent, isTrue);
      expect(
        tester.widget<PrimaryButton>(find.byType(PrimaryButton)).onPressed,
        isNotNull,
      );
      expect(
        (await SharedPreferences.getInstance()).getString('persistedMaGiuCho'),
        isNull,
      );
      expect(find.byType(ErrorWidget), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  test(
    'a late active-hold response cannot restore a successfully cancelled hold',
    () async {
      bloc.seed(
        ready(
          quote: {
            'baoGia': [_quote(2)],
            'soNgayTinhPhi': 2,
          },
          held: true,
        ),
      );
      repository.pendingStatus = Completer<Map<String, dynamic>>();
      bloc.add(const FetchActiveReservation());
      await bloc.stream.firstWhere((state) => state.isSyncingReservation);
      final cancelling = bloc.stream.firstWhere((state) => state.isChecking);
      bloc.add(const CancelReservation());
      await cancelling;
      final released = bloc.stream.firstWhere(
        (state) => state.maGiuCho == null,
      );
      repository.cancelled.complete();
      await released;
      repository.pendingStatus!.complete(repository.hold);
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(bloc.state.maGiuCho, isNull);
      expect(bloc.state.cartItems, isEmpty);
      expect(bloc.state.priceQuote, isNull);
      expect(repository.statusReads, 1);
      expect(repository.quotes, hasLength(1));
      final refreshed = bloc.stream.firstWhere((state) => !state.isChecking);
      repository.quotes.single.result.complete(_quote(2));
      await refreshed;
      expect(bloc.state.isValidToRent, isTrue);
      expect(bloc.state.maGiuCho, isNull);
    },
  );

  testWidgets(
    'unavailable quote shows a placeholder and blocks continue without zero amounts',
    (tester) async {
      bloc.seed(ready().copyWith(clearAvailability: true));
      await tester.pumpWidget(
        MaterialApp(
          home: BlocProvider<RentalBloc>.value(
            value: bloc,
            child: _detail(bloc, device),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Chưa có báo giá'), findsWidgets);
      expect(
        tester.widget<PrimaryButton>(find.byType(PrimaryButton)).onPressed,
        isNull,
      );
      expect(find.text(const AppMoneyFormatter().format(0)), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  test(
    'cancelling a mixed cart never reprices all items as the first device',
    () async {
      bloc.seed(
        ready(held: true).copyWith(
          cartItems: [fixture.item(), fixture.item(id: 'DONG002')],
          quantity: 2,
        ),
      );
      final released = bloc.stream.firstWhere(
        (state) => state.maGiuCho == null,
      );
      bloc.add(const CancelReservation());
      repository.cancelled.complete();
      await released;
      expect(bloc.state.priceQuote, isNull);
      expect(bloc.state.availableQuantity, isNull);
      expect(bloc.state.isValidToRent, isFalse);
      expect(repository.quotes, isEmpty);
    },
  );

  for (final field in ['tongTienThue', 'tongTienCoc']) {
    testWidgets(
      'missing $field is an invalid quote, never zero and never enables rental',
      (tester) async {
        bloc.seed(ready(quote: {..._quote(2), field: null}));
        await tester.pumpWidget(
          MaterialApp(
            home: BlocProvider<RentalBloc>.value(
              value: bloc,
              child: _detail(bloc, device),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(bloc.state.isValidToRent, isFalse);
        expect(
          tester.widget<PrimaryButton>(find.byType(PrimaryButton)).onPressed,
          isNull,
        );
        expect(find.text(const AppMoneyFormatter().format(0)), findsNothing);
        expect(find.byType(ErrorWidget), findsNothing);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }
}
