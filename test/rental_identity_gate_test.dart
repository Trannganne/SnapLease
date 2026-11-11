import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:rentcam/core/storage/token_storage.dart';
import 'package:rentcam/core/widgets/reservation_timer.dart';
import 'package:rentcam/data/mock/mock_device_detail_repository.dart';
import 'package:rentcam/domain/entities/device_detail.dart';
import 'package:rentcam/features/cart/bloc/cart_bloc.dart';
import 'package:rentcam/features/cart/bloc/cart_event.dart';
import 'package:rentcam/features/cart/bloc/cart_state.dart';
import 'package:rentcam/features/cart/data/repositories/mock_cart_repository.dart';
import 'package:rentcam/features/cart/domain/models/cart_item_model.dart';
import 'package:rentcam/features/cart/presentation/cart_page.dart';
import 'package:rentcam/features/device_detail/data/device_detail_repository.dart';
import 'package:rentcam/features/device_detail/bloc/device_detail_bloc.dart';
import 'package:rentcam/features/device_detail/bloc/device_detail_state.dart';
import 'package:rentcam/features/device_detail/presentation/device_detail_page.dart';
import 'package:rentcam/features/identity_verification/bloc/identity_verification_bloc.dart';
import 'package:rentcam/features/identity_verification/bloc/identity_verification_event.dart';
import 'package:rentcam/features/identity_verification/presentation/identity_verification_page.dart';
import 'package:rentcam/features/identity_verification/data/identity_verification_repository.dart';
import 'package:rentcam/features/identity_verification/presentation/rental_identity_notice.dart';
import 'package:rentcam/features/rental/bloc/rental_bloc.dart';
import 'helpers/rental_identity_fixture.dart';
import 'rental_confirmation_checkout_test.dart' as fixture show item, snapshot;
import 'account_identity_test.dart' as identity_fixture show Scanner;

class _IdentityHttp implements HttpClientAdapter {
  Map<String, dynamic> profile = rentalProfileFixture();
  List<Map<String, dynamic>> documents = [rentalDocumentFixture()];
  final calls = <RequestOptions>[];
  Completer<void>? pending;
  bool fail = false;
  late final dio = Dio(BaseOptions(baseUrl: 'https://offline.invalid'))
    ..httpClientAdapter = this;
  late final repository = IdentityVerificationRepository(dio: dio);
  @override
  Future<ResponseBody> fetch(
    RequestOptions request,
    Stream<Uint8List>? body,
    Future<void>? cancel,
  ) async {
    calls.add(request);
    if (pending != null) await pending!.future;
    if (request.method != 'GET') throw StateError('Unexpected write');
    final data = switch (request.path) {
      '/api/khach-thue/cua-toi' => profile,
      '/api/giay-to/cua-toi' => documents,
      _ => throw StateError('Unexpected endpoint'),
    };
    return ResponseBody.fromString(
      jsonEncode(data),
      fail ? 503 : 200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

class _RentalRepository extends DeviceDetailRepository {
  final DeviceDetail device;
  final Map<String, dynamic> hold;
  int creates = 0, contracts = 0, reads = 0;
  _RentalRepository(this.device, this.hold);
  @override
  Future<DeviceDetail> getDeviceDetail(String id) async => device;
  @override
  Future<void> validateExpectedReturnTime(
    String branchId,
    DateTime date, {
    DateTime? pickupDate,
  }) async {}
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
    return hold;
  }

  @override
  Future<Map<String, dynamic>> getReservationStatus(String id) async {
    reads++;
    return hold;
  }

  @override
  Future<Map<String, dynamic>> createContract(String id) async {
    contracts++;
    throw StateError('No contract should be created in a blocked test');
  }
}

class _Rental extends RentalBloc {
  _Rental(_RentalRepository repository, IdentityVerificationRepository identity)
    : super(repository: repository, identityRepository: identity);
  void seed(RentalState value) => emit(value);
}

class _CartRepository extends MockCartRepository {
  final Map<String, dynamic> hold;
  int checkouts = 0;
  _CartRepository(this.hold);
  @override
  Future<Map<String, dynamic>> checkout(List<CartItemModel> items) async {
    checkouts++;
    return hold;
  }
}

class _Detail extends DeviceDetailBloc {
  _Detail(_RentalRepository repository) : super(repository: repository) {
    emit(
      DeviceDetailState(
        status: DeviceDetailStatus.loaded,
        detail: repository.device,
      ),
    );
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => initializeDateFormatting('vi_VN'));
  late _IdentityHttp http;
  late DeviceDetail device;
  late Map<String, dynamic> hold;
  late _RentalRepository repository;
  late _Rental rental;
  setUp(() async {
    SharedPreferences.setMockInitialValues({
      'access_token': 'offline-identity-session',
    });
    http = _IdentityHttp();
    device = (await MockDeviceDetailRepository().getDeviceDetail(
      'DONG001',
    )).copyWith(images: [], reviews: []);
    hold = fixture.snapshot([fixture.item()]);
    hold['hetHanLuc'] = '2026-11-01T02:07:00Z';
    repository = _RentalRepository(device, hold);
    rental = _Rental(repository, http.repository);
    rental.seed(
      RentalState(
        selectedDevice: device,
        branchId: 'CH001',
        pickupDate: DateTime(2026, 11, 23, 8),
        returnDate: DateTime(2026, 11, 25, 8),
        availableQuantity: 1,
        priceQuote: const {
          'catalogOnly': true,
          'soNgayTinhPhi': 2,
          'tongTienThue': 1000000,
          'tongTienCoc': 5000000,
        },
      ),
    );
  });
  tearDown(() async {
    await rental.close();
    http.dio.close(force: true);
  });

  for (final status in [
    'CHO_XAC_MINH',
    'TU_CHOI',
    'HOP_LE',
    'UNKNOWN',
    'MISSING',
  ]) {
    test(
      'latest $status controls eligibility; an older approved document cannot override it',
      () async {
        http.documents =
            status == 'MISSING'
                ? []
                : [
                  rentalDocumentFixture(status: status),
                  rentalDocumentFixture(),
                ];
        final check = await http.repository.checkRentalIdentity();
        expect(check.status, switch (status) {
          'CHO_XAC_MINH' => RentalIdentityStatus.pending,
          'TU_CHOI' => RentalIdentityStatus.rejected,
          'HOP_LE' => RentalIdentityStatus.eligible,
          _ => RentalIdentityStatus.incomplete,
        });
        if (status == 'TU_CHOI') expect(check.reason, 'Ảnh không rõ thông tin');
        expect(http.calls.map((r) => r.path), [
          '/api/khach-thue/cua-toi',
          '/api/giay-to/cua-toi',
        ]);
        expect(http.calls.every((r) => r.method == 'GET'), isTrue);
      },
    );
  }
  for (final field in [
    'hoTen',
    'cccd',
    'ngaySinh',
    'gioiTinh',
    'quocTich',
    'diaChiThuongTru',
    'ngayCap',
    'noiCap',
    'daXacNhanThongTin',
  ]) {
    test(
      'approved document with incomplete $field never starts a hold',
      () async {
        http.profile.remove(field);
        final done = rental.stream.firstWhere((s) => s.identityCheck != null);
        rental.add(const CreateReservation());
        expect(
          (await done).identityCheck!.status,
          RentalIdentityStatus.incomplete,
        );
        expect(repository.creates, 0);
        expect(rental.state.maGiuCho, isNull);
      },
    );
  }
  for (final field in ['soGiayTo', 'loaiGiayTo', 'matTruocUrl', 'matSauUrl']) {
    test('approved but missing/mismatched $field fails closed', () async {
      http.documents.first[field] = '';
      expect((await http.repository.checkRentalIdentity()).isEligible, isFalse);
    });
  }
  for (final status in ['CHO_XAC_MINH', 'TU_CHOI', 'MISSING']) {
    test('buy now and cart block $status without losing selection', () async {
      http.documents =
          status == 'MISSING' ? [] : [rentalDocumentFixture(status: status)];
      final before = rental.state;
      final done = rental.stream.firstWhere((s) => s.identityCheck != null);
      rental.add(const CreateReservation());
      await done;
      expect(repository.creates, 0);
      expect(rental.state.branchId, before.branchId);
      expect(rental.state.pickupDate, before.pickupDate);
      expect(rental.state.priceQuote, before.priceQuote);
      expect(rental.state.initialTimeRemaining, isNull);
      final cartRepo = _CartRepository(hold);
      final cart = CartBloc(
        repository: cartRepo,
        identityRepository: http.repository,
        initialState: CartState(
          status: CartStatus.loaded,
          items: [fixture.item()],
        ),
      );
      addTearDown(cart.close);
      final blocked = cart.stream.firstWhere((s) => s.identityCheck != null);
      cart.add(const CartCheckoutRequested());
      await blocked;
      expect(cartRepo.checkouts, 0);
      expect(cart.state.items.single.isSelected, isTrue);
    });
  }
  test(
    'approval is reread before one hold; TTL uses the backend remaining seven minutes',
    () async {
      http.documents = [rentalDocumentFixture(status: 'CHO_XAC_MINH')];
      final blocked = rental.stream.firstWhere((s) => s.identityCheck != null);
      rental.add(const CreateReservation());
      await blocked;
      http.documents = [rentalDocumentFixture()];
      http.pending = Completer<void>();
      final created = rental.stream.firstWhere((s) => s.maGiuCho != null);
      rental
        ..add(const CreateReservation())
        ..add(const CreateReservation());
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(repository.creates, 0);
      http.pending!.complete();
      await created;
      expect(repository.creates, 1);
      expect(rental.state.initialTimeRemaining, const Duration(minutes: 7));
      expect(
        http.calls.where((r) => r.path == '/api/giay-to/cua-toi'),
        hasLength(2),
      );
      final valid = await rental.validateHeldReturnTime();
      expect(valid, isTrue);
      expect(repository.creates, 1);
      expect(rental.state.initialTimeRemaining, const Duration(minutes: 7));
      hold['trangThai'] = 'HET_HAN';
      expect(await rental.validateHeldReturnTime(), isFalse);
      expect(rental.state.isReservationExpired, isTrue);
      expect(repository.creates, 1);
    },
  );
  test(
    'cart approved customer creates one checkout after the identity reads',
    () async {
      final cartRepo = _CartRepository(hold);
      final cart = CartBloc(
        repository: cartRepo,
        identityRepository: http.repository,
        initialState: CartState(
          status: CartStatus.loaded,
          items: [fixture.item()],
        ),
      );
      addTearDown(cart.close);
      http.pending = Completer<void>();
      final done = cart.stream.firstWhere((s) => s.checkout != null);
      cart
        ..add(const CartCheckoutRequested())
        ..add(const CartCheckoutRequested());
      await Future<void>.delayed(const Duration(milliseconds: 20));
      expect(cartRepo.checkouts, 0);
      http.pending!.complete();
      await done;
      expect(cartRepo.checkouts, 1);
      expect(http.calls, hasLength(2));
    },
  );
  test(
    'pending identity blocks contract creation even for an existing hold',
    () async {
      rental.seed(
        rental.state.copyWith(
          maGiuCho: 'GC-OFFLINE',
          isConfirmed: true,
          reservedBranchId: rental.state.branchId,
          reservedPickupDate: rental.state.pickupDate,
          reservedReturnDate: rental.state.returnDate,
          reservedQuantity: 1,
          initialTimeRemaining: const Duration(minutes: 7),
        ),
      );
      http.documents = [rentalDocumentFixture(status: 'CHO_XAC_MINH')];
      final done = rental.stream.firstWhere((s) => s.identityCheck != null);
      rental
        ..add(const CreateContract())
        ..add(const CreateContract());
      await done;
      expect(repository.contracts, 0);
      expect(rental.state.maGiuCho, 'GC-OFFLINE');
    },
  );
  test('identity read errors do not create a hold', () async {
    http.fail = true;
    final done = rental.stream.firstWhere((s) => s.reservationError != null);
    rental.add(const CreateReservation());
    await done;
    expect(repository.creates, 0);
  });
  test(
    'late identity approval after account switch cannot create a hold',
    () async {
      http.pending = Completer<void>();
      rental.add(const CreateReservation());
      await Future<void>.delayed(const Duration(milliseconds: 20));
      await TokenStorage.saveToken('offline-other-session');
      http.pending!.complete();
      await Future<void>.delayed(const Duration(milliseconds: 30));
      expect(repository.creates, 0);
      expect(rental.state.selectedDevice, isNull);
    },
  );

  testWidgets(
    'cart pending dialog rereads on repeated Continue, closes in place, and can go home',
    (tester) async {
      http.documents = [rentalDocumentFixture(status: 'CHO_XAC_MINH')];
      final cartRepo = _CartRepository(hold);
      final cart = CartBloc(
        repository: cartRepo,
        identityRepository: http.repository,
        initialState: CartState(
          status: CartStatus.loaded,
          items: [fixture.item()],
        ),
      );
      addTearDown(cart.close);
      final router = GoRouter(
        initialLocation: '/cart',
        routes: [
          GoRoute(
            path: '/',
            builder: (_, _) => const Scaffold(body: Text('Home destination')),
          ),
          GoRoute(path: '/cart', builder: (_, _) => const CartPage()),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        MultiBlocProvider(
          providers: [
            BlocProvider.value(value: cart),
            BlocProvider<RentalBloc>.value(value: rental),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      for (var attempt = 0; attempt < 2; attempt++) {
        await tester.tap(find.text('Tiếp tục thuê (1)'));
        await tester.pumpAndSettle();
        expect(find.byType(AlertDialog), findsOneWidget);
        expect(find.text('Giấy tờ đang chờ xác minh'), findsOneWidget);
        expect(
          find.text(
            'Giấy tờ của Quý khách đã được tiếp nhận và đang chờ cửa hàng xác minh. Vui lòng quay lại tiếp tục đặt thuê sau khi hồ sơ được duyệt.',
          ),
          findsOneWidget,
        );
        expect(cartRepo.checkouts, 0);
        await tester.tap(find.text(attempt == 0 ? 'Đã hiểu' : 'Về trang chủ'));
        await tester.pumpAndSettle();
        if (attempt == 0) expect(find.text('Giỏ hàng (1)'), findsOneWidget);
      }
      expect(find.text('Home destination'), findsOneWidget);
      expect(
        http.calls.where((r) => r.path == '/api/giay-to/cua-toi'),
        hasLength(2),
      );
      expect(cart.state.items.single.isSelected, isTrue);
    },
  );
  testWidgets(
    'simultaneous pending notices show a single dialog and rejection displays its reason',
    (tester) async {
      late BuildContext screen;
      await tester.pumpWidget(
        BlocProvider<RentalBloc>.value(
          value: rental,
          child: MaterialApp(
            home: Builder(
              builder: (context) {
                screen = context;
                return const Scaffold();
              },
            ),
          ),
        ),
      );
      final first = showRentalIdentityNotice(
        screen,
        const RentalIdentityCheck(RentalIdentityStatus.pending),
      );
      final second = showRentalIdentityNotice(
        screen,
        const RentalIdentityCheck(RentalIdentityStatus.pending),
      );
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsOneWidget);
      await tester.tap(find.text('Đã hiểu'));
      await tester.pumpAndSettle();
      await Future.wait([first, second]);
      final rejected = showRentalIdentityNotice(
        screen,
        const RentalIdentityCheck(
          RentalIdentityStatus.rejected,
          reason: 'Ảnh không rõ thông tin',
        ),
      );
      await tester.pumpAndSettle();
      expect(
        find.textContaining('Lý do: Ảnh không rõ thông tin'),
        findsOneWidget,
      );
      await tester.tap(find.text('Đã hiểu'));
      await tester.pumpAndSettle();
      await rejected;
      expect(repository.creates, 0);
    },
  );

  testWidgets(
    'buy-now Continue rereads pending status and only navigates after backend approval',
    (tester) async {
      http.documents = [rentalDocumentFixture(status: 'CHO_XAC_MINH')];
      final cart = CartBloc(repository: _CartRepository(hold));
      final detail = _Detail(repository);
      addTearDown(cart.close);
      addTearDown(detail.close);
      final router = GoRouter(
        initialLocation: '/device',
        routes: [
          GoRoute(path: '/device', builder: (_, _) => const DeviceDetailView()),
          GoRoute(
            path: '/rental-confirmation',
            builder:
                (_, _) =>
                    const Scaffold(body: Text('Confirmation destination')),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        MultiBlocProvider(
          providers: [
            BlocProvider.value(value: cart),
            BlocProvider<DeviceDetailBloc>.value(value: detail),
            BlocProvider<RentalBloc>.value(value: rental),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      expect(rental.state.isValidToRent, isTrue);
      await tester.tap(find.text('Tiếp tục thuê'));
      for (
        var frame = 0;
        frame < 20 && rental.state.identityCheck == null;
        frame++
      ) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 5)),
        );
        await tester.pump(const Duration(milliseconds: 50));
      }
      await tester.pumpAndSettle();
      expect(
        rental.state.identityCheck?.status,
        RentalIdentityStatus.pending,
        reason: rental.state.reservationError,
      );
      expect(find.text('Giấy tờ đang chờ xác minh'), findsOneWidget);
      expect(repository.creates, 0);
      await tester.tap(find.text('Đã hiểu'));
      await tester.pumpAndSettle();
      http.documents = [rentalDocumentFixture()];
      await tester.tap(find.text('Tiếp tục thuê'));
      for (
        var frame = 0;
        frame < 20 && rental.state.maGiuCho == null;
        frame++
      ) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 5)),
        );
        await tester.pump(const Duration(milliseconds: 50));
      }
      await tester.pumpAndSettle();
      expect(find.text('Confirmation destination'), findsOneWidget);
      expect(repository.creates, 1);
      expect(rental.state.initialTimeRemaining, const Duration(minutes: 7));
      expect(
        http.calls.where((r) => r.path == '/api/giay-to/cua-toi'),
        hasLength(2),
      );
    },
  );

  testWidgets(
    'pending dialog keeps an existing countdown synchronized with backend readback',
    (tester) async {
      rental.seed(
        rental.state.copyWith(
          maGiuCho: 'GC-OFFLINE',
          initialTimeRemaining: const Duration(minutes: 7),
        ),
      );
      late BuildContext screen;
      await tester.pumpWidget(
        BlocProvider<RentalBloc>.value(
          value: rental,
          child: MaterialApp(
            home: Builder(
              builder: (context) {
                screen = context;
                return const Scaffold();
              },
            ),
          ),
        ),
      );
      final notice = showRentalIdentityNotice(
        screen,
        const RentalIdentityCheck(RentalIdentityStatus.pending),
      );
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<ReservationTimer>(find.byType(ReservationTimer))
            .initialTimeRemaining,
        const Duration(minutes: 7),
      );
      rental.seed(
        rental.state.copyWith(initialTimeRemaining: const Duration(minutes: 3)),
      );
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<ReservationTimer>(find.byType(ReservationTimer))
            .initialTimeRemaining,
        const Duration(minutes: 3),
      );
      rental.seed(rental.state.copyWith(isReservationExpired: true));
      await tester.pumpAndSettle();
      expect(find.byType(ReservationTimer), findsNothing);
      expect(
        find.text('Lượt giữ chỗ đã hết hạn hoặc kết thúc.'),
        findsOneWidget,
      );
      await tester.tap(find.text('Đã hiểu'));
      await tester.pumpAndSettle();
      await notice;
      expect(repository.creates, 0);
    },
  );

  testWidgets(
    'cart missing CCCD opens existing capture without TTL, then continues after fresh staff approval',
    (tester) async {
      http.documents = [];
      final cartRepo = _CartRepository(hold);
      final cart = CartBloc(
        repository: cartRepo,
        identityRepository: http.repository,
        initialState: CartState(
          status: CartStatus.loaded,
          items: [fixture.item()],
        ),
      );
      final identity = IdentityVerificationBloc(
        repository: http.repository,
        scanner: identity_fixture.Scanner(),
      );
      addTearDown(cart.close);
      addTearDown(identity.close);
      final router = GoRouter(
        initialLocation: '/cart',
        routes: [
          GoRoute(path: '/cart', builder: (_, _) => const CartPage()),
          GoRoute(
            path: '/identity-verification',
            builder: (_, _) {
              identity.add(const LoadSavedIdentity());
              return BlocProvider.value(
                value: identity,
                child: const IdentityVerificationView(beforeReservation: true),
              );
            },
          ),
          GoRoute(
            path: '/rental-confirmation',
            builder:
                (_, _) =>
                    const Scaffold(body: Text('Confirmation destination')),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        MultiBlocProvider(
          providers: [
            BlocProvider.value(value: cart),
            BlocProvider<RentalBloc>.value(value: rental),
          ],
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.tap(find.text('Tiếp tục thuê (1)'));
      await tester.pumpAndSettle();
      expect(find.byType(IdentityVerificationView), findsOneWidget);
      expect(cartRepo.checkouts, 0);
      expect(rental.state.maGiuCho, isNull);
      expect(rental.state.initialTimeRemaining, isNull);
      http.documents = [rentalDocumentFixture(status: 'CHO_XAC_MINH')];
      identity.add(const LoadSavedIdentity());
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Tiếp tục thuê'));
      await tester.tap(find.text('Tiếp tục thuê'));
      await tester.pumpAndSettle();
      expect(find.text('Giấy tờ đang chờ xác minh'), findsOneWidget);
      expect(cartRepo.checkouts, 0);
      await tester.tap(find.text('Đã hiểu'));
      await tester.pumpAndSettle();
      http.documents = [rentalDocumentFixture()];
      await tester.tap(find.text('Tiếp tục thuê'));
      await tester.pumpAndSettle();
      for (
        var frame = 0;
        frame < 20 && rental.state.maGiuCho == null;
        frame++
      ) {
        await tester.pump(const Duration(milliseconds: 50));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 5)),
        );
      }
      await tester.pumpAndSettle();
      expect(
        cartRepo.checkouts,
        1,
        reason:
            'Cart: ${cart.state.errorMessage}; route: ${router.routeInformationProvider.value.uri}',
      );
      expect(
        rental.state.maGiuCho,
        'GC-OFFLINE',
        reason:
            'route=${router.routeInformationProvider.value.uri}; checkout=${cart.state.checkout != null}; adopting=${rental.state.isCreatingReservation}; error=${rental.state.reservationError}',
      );
      expect(find.text('Confirmation destination'), findsOneWidget);
      expect(cartRepo.checkouts, 1);
      expect(rental.state.initialTimeRemaining, const Duration(minutes: 7));
      expect(rental.state.cartItems.single.id, fixture.item().id);
      expect(repository.contracts, 0);
    },
  );
}
