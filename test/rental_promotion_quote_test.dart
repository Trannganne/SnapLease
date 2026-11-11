import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:rentcam/domain/entities/device_detail.dart';
import 'package:rentcam/features/cart/data/repositories/dio_cart_repository.dart';
import 'package:rentcam/features/device_detail/data/device_detail_repository.dart';
import 'package:rentcam/features/rental/bloc/rental_bloc.dart';
import 'package:rentcam/features/rental/domain/rental_quote.dart';
import 'package:rentcam/features/rental_confirmation/presentation/rental_confirmation_page.dart';
import 'helpers/branch_working_hours_fixture.dart';
import 'helpers/rental_identity_fixture.dart';

const newcomer = 'KHACH_HANG_MOI_10';
const bulk = 'THUE_3_THIET_BI_10';

Map<String, dynamic> quote({
  String id = 'A',
  int quantity = 1,
  num original = 100,
  num catalog = 0,
  num unit = 90,
  num rental = 180,
  num depositUnit = 300,
  num deposit = 300,
  int days = 2,
  List<String>? codes = const [newcomer],
}) => {
  'maDongMay': id,
  'soLuong': quantity,
  'soNgayTinhPhi': days,
  'ngayBatDau': '2026-11-23T08:00:00',
  'ngayKetThuc': '2026-11-25T08:00:00',
  'giaThueNgay': original,
  'phanTramGiamGia': catalog,
  'donGiaSauGiam': unit,
  'tongTienThue': rental,
  'tienCocMotDonVi': depositUnit,
  'tongTienCoc': deposit,
  if (codes != null) 'phanTramKhuyenMai': codes.isEmpty ? 0 : 10,
  if (codes != null) 'maKhuyenMai': codes,
};

Map<String, dynamic> held(
  List<Map<String, dynamic>> quotes, {
  List<String>? codes = const [newcomer],
}) => {
  'maGiuCho': 'GC-OFFLINE',
  'maCuaHang': 'CH001',
  'trangThai': 'DANG_GIU',
  'hetHanLuc': '2026-11-05T02:20:00Z',
  'thoiGianServer': '2026-11-05T02:00:00Z',
  'daXacNhanThongTin': true,
  if (codes != null)
    'khuyenMai': {
      'percent': codes.isEmpty ? 0 : 10,
      'codes': codes,
      'isNewCustomer': codes.contains(newcomer),
      'hasThreeOrMoreDevices': codes.contains(bulk),
    },
  'baoGia': quotes,
  'cartItems': [
    for (var i = 0; i < quotes.length; i++)
      {
        'maChiTietGioHang': 'LINE-$i',
        'phienBan': 'version-$i',
        'maCuaHang': 'CH001',
        'tenCuaHang': 'Chi nhánh',
        'maDongMay': quotes[i]['maDongMay'],
        'tenDongMay': 'Máy ${quotes[i]['maDongMay']}',
        'soLuong': quotes[i]['soLuong'],
        'ngayBatDau': '2026-11-23T08:00:00',
        'ngayKetThuc': '2026-11-25T08:00:00',
        'baoGia': quotes[i],
        'khaDung': true,
        'soLuongConTrong': 10,
      },
  ],
};

RentalPricing pricing(
  List<Map<String, dynamic>> quotes, {
  List<String>? codes = const [newcomer],
}) => RentalPricing.fromJson(held(quotes, codes: codes), quantity: 1);

/// Every request terminates here, including an unexpected request. No sockets.
class OfflineAdapter implements HttpClientAdapter {
  final Future<Object> Function(RequestOptions) reply;
  final List<RequestOptions> calls = [];
  OfflineAdapter(this.reply);
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    calls.add(options);
    return ResponseBody.fromString(
      jsonEncode(
        options.path.endsWith('/lich-lam-viec')
            ? workingHoursFixture(options.path.split('/')[3])
            : await reply(options),
      ),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

class DeviceRepository extends DeviceDetailRepository {
  DeviceRepository(Dio dio) : super(dio: dio);
  @override
  Future<DeviceDetail> getDeviceDetail(String id) async => DeviceDetail(
    id: id,
    name: 'Máy $id',
    category: 'Máy ảnh',
    rating: 0,
    reviewCount: 0,
    pricePerDay: '',
    pricePerDayInt: 100,
    availableQuantity: 10,
    images: [],
    badges: [],
    description: '',
    deviceValue: '',
    depositRate: '',
    estimatedDeposit: '',
    pickupDate: '',
    pickupTime: '',
    returnDate: '',
    returnTime: '',
    rentalDays: 2,
    subtotal: '',
    discountPercent: '',
    discountAmount: '',
    total: '',
    branches: [
      BranchAvailability(
        branchId: 'CH001',
        branchName: 'Chi nhánh',
        address: '',
        availableQuantity: 10,
      ),
    ],
    reviews: [],
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(() => initializeDateFormatting('vi_VN'));
  setUp(
    () => SharedPreferences.setMockInitialValues({
      'access_token': 'offline-session',
    }),
  );

  test('no promotion is represented by explicit zero and empty codes', () {
    final p = pricing([quote(codes: [], unit: 100, rental: 200)], codes: []);
    expect(p.validationError, isNull);
    expect(p.promotionPercent, 0);
    expect(p.promotionDiscount, 0);
    expect(p.showPromotion, isFalse);
    expect(p.total, 500);
  });

  for (final codes in [
    [newcomer],
    [bulk],
    [newcomer, bulk],
  ]) {
    test('backend codes $codes use one shared ten percent reduction', () {
      final p = pricing([
        quote(quantity: 3, rental: 540, deposit: 900, codes: codes),
      ], codes: codes);
      expect(p.validationError, isNull);
      expect(p.originalRental, 600);
      expect(p.promotionPercent, 10);
      expect(p.promotionDiscount, 60);
      expect(p.rental, 540);
      expect(p.deposit, 900);
      expect(p.total, 1440);
      expect(p.promotionCodes, codes);
      expect(p.showPromotion, isTrue);
    });
  }

  test('catalog reduction precedes the shared rental promotion', () {
    final p = pricing(
      [
        quote(
          original: 100,
          catalog: 25,
          unit: 67.5,
          quantity: 3,
          rental: 405,
          deposit: 900,
          codes: [bulk],
        ),
      ],
      codes: [bulk],
    );
    expect(p.validationError, isNull);
    expect(p.originalRental, 600);
    expect(p.catalogDiscount, 150);
    expect(p.promotionDiscount, 45);
    expect(p.rental, 405);
    expect(p.total, 1305);
    expect(
      p.originalRental - p.catalogDiscount! - p.promotionDiscount!,
      p.rental,
    );
  });

  test('mixed models and quantities are summed once', () {
    final p = pricing(
      [
        quote(quantity: 2, rental: 360, deposit: 600, codes: [bulk]),
        quote(
          id: 'B',
          original: 200,
          unit: 180,
          rental: 360,
          depositUnit: 600,
          deposit: 600,
          codes: [bulk],
        ),
      ],
      codes: [bulk],
    );
    expect(p.validationError, isNull);
    expect(p.originalRental, 800);
    expect(p.dailyTotal, 400);
    expect(p.promotionDiscount, 80);
    expect(p.rental, 720);
    expect(p.total, 1920);
  });

  test(
    'reported 2430000 phantom discount becomes the backend 135000 reduction',
    () {
      final p = pricing(
        [
          quote(
            original: 225000,
            unit: 202500,
            quantity: 3,
            rental: 1215000,
            depositUnit: 2250000,
            deposit: 6750000,
            codes: [bulk],
          ),
        ],
        codes: [bulk],
      );
      expect(p.validationError, isNull);
      expect(p.promotionDiscount, 135000);
      expect(p.rental, 1215000);
      expect(p.total, 7965000);
    },
  );

  test('midpoints round to even per unit at both discount stages', () {
    // C#: 1.05 * .9 = .945 -> .94; .94 * .9 = .846 -> .85.
    final p = pricing(
      [
        quote(
          original: 1.05,
          catalog: 10,
          unit: .85,
          quantity: 3,
          rental: 5.10,
          depositUnit: .05,
          deposit: .15,
        ),
      ],
      codes: [newcomer],
    );
    expect(p.validationError, isNull);
    expect(p.originalRental, 6.30);
    expect(p.catalogDiscount, .66);
    expect(p.promotionDiscount, .54);
    expect(p.total, 5.25);
    expect(
      RentalMoney.amount(RentalMoney.afterPercent(RentalMoney.cents(.15), 10)),
      .14,
    );
    expect(
      RentalMoney.amount(RentalMoney.afterPercent(RentalMoney.cents(.05), 10)),
      .04,
    );
  });

  test(
    'missing metadata never infers customer eligibility or quantity promotion',
    () {
      final p = pricing([
        quote(quantity: 3, rental: 540, deposit: 900, codes: null),
      ], codes: null);
      expect(p.validationError, isNull);
      expect(p.hasPromotionMetadata, isFalse);
      expect(p.promotionPercent, isNull);
      expect(p.promotionDiscount, isNull);
      expect(p.showPromotion, isFalse);
      expect(p.rental, 540);
    },
  );

  test(
    'top-level decision can supply missing line metadata without losing flags',
    () {
      final p = pricing([quote(codes: null)]);
      expect(p.promotion!.raw['isNewCustomer'], isTrue);
      expect(p.showPromotion, isTrue);
      expect(p.promotionDiscount, 20);
    },
  );

  test(
    'inconsistent quote is reported instead of repairing backend amounts',
    () {
      final p = pricing([quote(rental: 999)]);
      expect(p.validationError, isNotNull);
      expect(p.showPromotion, isFalse);
      expect(p.rental, 999);
    },
  );

  group('offline repositories and Bloc', () {
    late Dio dio;
    late OfflineAdapter adapter;
    late RentalBloc bloc;
    late DeviceRepository repository;
    late Map<String, dynamic> currentHold, contractResponse;
    var priceReadsFail = false;
    setUp(() {
      currentHold = held([quote()]);
      contractResponse = {
        'maHopDong': 'HD-OFFLINE',
        'tongTien': 180,
        'tongTienCoc': 300,
      };
      priceReadsFail = false;
      adapter = OfflineAdapter((request) async {
        if (request.path == '/api/giu-cho/GC-OFFLINE' ||
            request.path == '/api/gio-hang/checkout/offline-key') {
          return currentHold;
        }
        if (request.path.endsWith('/xac-nhan-thue')) return contractResponse;
        if (request.path == '/api/hop-dong/HD-OFFLINE') {
          if (priceReadsFail) throw StateError('Offline read failure');
          return {
            'maHopDong': 'HD-OFFLINE',
            'tongTien': 190,
            'tongTienCoc': 300,
          };
        }
        if (request.path == '/api/tam-tinh') {
          return quote(
            quantity: 3,
            unit: 100,
            rental: 600,
            deposit: 900,
            codes: [],
          );
        }
        if (request.path == '/api/gio-hang/checkout' &&
            request.method == 'POST') {
          return currentHold;
        }
        throw StateError(
          'Unexpected offline request ${request.method} ${request.path}',
        );
      });
      dio = Dio(BaseOptions(baseUrl: 'https://offline.invalid'))
        ..httpClientAdapter = adapter;
      repository = DeviceRepository(dio);
      bloc = RentalBloc(
        repository: repository,
        identityRepository: ApprovedRentalIdentityRepository(),
        cartRepository: DioCartRepository(dio: dio),
      );
    });
    tearDown(() async {
      await bloc.close();
      dio.close(force: true);
    });

    Future<void> adopt() async {
      final done = bloc.stream.firstWhere((s) => s.maGiuCho != null);
      bloc.add(
        AdoptCartCheckout(currentHold, [
          for (final row in currentHold['cartItems'] as List)
            DioCartRepository.fromJson(Map<String, dynamic>.from(row as Map)),
        ]),
      );
      await done.timeout(const Duration(seconds: 3));
    }

    Future<void> confirm() async {
      final ready = bloc.stream.firstWhere((s) => s.isConfirmed);
      bloc.add(const ToggleConfirmation(true));
      await ready;
    }

    test(
      'cart parsing preserves raw quote, metadata, and invalidates them when edited',
      () {
        final row = Map<String, dynamic>.from(
          (currentHold['cartItems'] as List).first as Map,
        );
        row['khuyenMai'] = currentHold['khuyenMai'];
        final item = DioCartRepository.fromJson(row);
        expect(item.priceQuote!['phanTramKhuyenMai'], 10);
        expect(item.priceQuote!['maKhuyenMai'], [newcomer]);
        expect(item.promotion!.raw['isNewCustomer'], isTrue);
        expect(item.copyWith(isSelected: true).priceQuote, item.priceQuote);
        expect(item.copyWith(quantity: 3).priceQuote, isNull);
        expect(
          item.copyWith(startDate: DateTime(2026, 11, 24)).serverRentalTotal,
          isNull,
        );
      },
    );

    test('tam-tinh stays catalog-only even for three devices', () async {
      final result = await repository.getPriceQuote(
        'CH001',
        'A',
        3,
        DateTime(2026, 11, 23),
        DateTime(2026, 11, 25),
      );
      final p = RentalPricing.fromJson(result, quantity: 3);
      expect(p.catalogOnly, isTrue);
      expect(p.showPromotion, isFalse);
      expect(p.rental, 600);
      expect(p.total, 1500);
      expect(adapter.calls.single.method, 'GET');
    });

    test(
      'partial checkout adopts selected hold instead of whole-cart promotion',
      () async {
        final cart = DioCartRepository(dio: dio);
        final oldRow = Map<String, dynamic>.from(
          (held(
                        [
                          quote(
                            quantity: 3,
                            rental: 540,
                            deposit: 900,
                            codes: [bulk],
                          ),
                        ],
                        codes: [bulk],
                      )['cartItems']
                      as List)
                  .first
              as Map,
        );
        final selected = DioCartRepository.fromJson(
          oldRow,
        ).copyWith(quantity: 1);
        currentHold = held([
          quote(codes: [], unit: 100, rental: 200),
        ], codes: []);
        final response = await cart.checkout([selected]);
        final done = bloc.stream.firstWhere((s) => s.maGiuCho != null);
        bloc.add(AdoptCartCheckout(response, [selected]));
        await done;
        expect(bloc.state.quantity, 1);
        expect(bloc.state.showPromotion, isFalse);
        expect(bloc.state.rentalAfterDiscount, 200);
        final post = adapter.calls.singleWhere((r) => r.method == 'POST');
        expect((post.data as Map)['items'], hasLength(1));
        expect((post.data as Map).keys, ['items']);
      },
    );

    for (final refresh in <RentalEvent>[
      const CheckReservationStatus(),
      const FetchActiveReservation(),
    ]) {
      test(
        '$refresh updates prices and clears confirmation after a change',
        () async {
          await adopt();
          await confirm();
          currentHold = held([quote(original: 200, unit: 180, rental: 360)]);
          final done = bloc.stream.firstWhere(
            (s) => s.priceQuote != null && s.rentalAfterDiscount == 360,
          );
          bloc.add(refresh);
          await done.timeout(const Duration(seconds: 3));
          expect(bloc.state.discountAmount, 40);
          expect(bloc.state.isConfirmed, isFalse);
          expect(bloc.state.cartEditError, contains('Báo giá đã thay đổi'));
          expect(adapter.calls.every((r) => r.method == 'GET'), isTrue);
        },
      );
    }

    test(
      'updated promotion metadata replaces the previous shared decision',
      () async {
        currentHold = held(
          [
            quote(
              quantity: 3,
              rental: 540,
              deposit: 900,
              codes: [newcomer, bulk],
            ),
          ],
          codes: [newcomer, bulk],
        );
        await adopt();
        currentHold = held(
          [
            quote(quantity: 3, rental: 540, deposit: 900, codes: [bulk]),
          ],
          codes: [bulk],
        );
        final done = bloc.stream.firstWhere(
          (s) => s.priceQuote != null && s.pricing.promotionCodes.length == 1,
        );
        bloc.add(const CheckReservationStatus());
        await done;
        expect(bloc.state.pricing.promotionCodes, [bulk]);
        expect(bloc.state.promotionLabel, 'Ưu đãi thuê từ 3 thiết bị (-10%):');
      },
    );

    test(
      'inconsistent backend quote blocks contract creation without changing amounts',
      () async {
        currentHold = held([quote(rental: 999)]);
        await adopt();
        expect(bloc.state.checkError, isNotNull);
        expect(bloc.state.isValidToRent, isFalse);
        expect(bloc.state.rentalAfterDiscount, 999);
        await confirm();
        bloc.add(const CreateContract());
        await Future<void>.delayed(Duration.zero);
        expect(adapter.calls.where((r) => r.method == 'POST'), isEmpty);
      },
    );

    test(
      'unchanged contract prices continue without an extra reduction',
      () async {
        await adopt();
        await confirm();
        final done = bloc.stream.firstWhere((s) => s.contractId != null);
        bloc.add(const CreateContract());
        await done;
        expect(bloc.state.contractPriceReview, isNull);
        expect(adapter.calls.where((r) => r.method == 'POST'), hasLength(1));
        expect(
          adapter.calls.singleWhere((r) => r.method == 'POST').data,
          isNull,
        );
      },
    );

    test(
      'a hold without a quote blocks continuation instead of keeping stale approval',
      () async {
        await adopt();
        await confirm();
        currentHold.remove('baoGia');
        final done = bloc.stream.firstWhere((s) => s.checkError != null);
        bloc.add(const FetchActiveReservation());
        await done;
        expect(bloc.state.isValidToRent, isFalse);
        expect(bloc.state.isConfirmed, isFalse);
        expect(adapter.calls.every((r) => r.method == 'GET'), isTrue);
      },
    );

    test(
      'changed held dates require confirmation even if money remains the same',
      () async {
        await adopt();
        await confirm();
        for (final row in currentHold['cartItems'] as List) {
          row['ngayBatDau'] = '2026-11-24T08:00:00';
          row['ngayKetThuc'] = '2026-11-26T08:00:00';
        }
        final done = bloc.stream.firstWhere(
          (s) => s.pickupDate == DateTime(2026, 11, 24, 8),
        );
        bloc.add(const CheckReservationStatus());
        await done;
        expect(bloc.state.rentalAfterDiscount, 180);
        expect(bloc.state.isConfirmed, isFalse);
      },
    );

    test(
      'changed contract prices block continuation until explicitly reviewed',
      () async {
        await adopt();
        await confirm();
        contractResponse = {
          'maHopDong': 'HD-OFFLINE',
          'tongTien': 190,
          'tongTienCoc': 310,
        };
        final done = bloc.stream.firstWhere(
          (s) => s.contractPriceReview != null,
        );
        bloc.add(const CreateContract());
        await done;
        expect(bloc.state.contractId, isNull);
        expect(bloc.state.contractPriceReview!.quotedRental, 180);
        expect(bloc.state.contractPriceReview!.rental, 190);
        expect(bloc.state.contractPriceReview!.deposit, 310);
        expect(bloc.state.rentalAfterDiscount, 180);
        expect(bloc.state.isValidToRent, isFalse);
        final ack = bloc.stream.firstWhere((s) => s.contractId != null);
        bloc.add(const AcknowledgeContractPrice());
        await ack;
        expect(bloc.state.contractId, 'HD-OFFLINE');
        expect(adapter.calls.where((r) => r.method == 'POST'), hasLength(1));
      },
    );

    test(
      'missing creation amounts are read back, never presumed equal',
      () async {
        await adopt();
        await confirm();
        contractResponse = {'maHopDong': 'HD-OFFLINE'};
        final done = bloc.stream.firstWhere(
          (s) => s.contractPriceReview != null,
        );
        bloc.add(const CreateContract());
        await done;
        expect(bloc.state.contractPriceReview!.rental, 190);
        expect(
          adapter.calls.any((r) => r.path == '/api/hop-dong/HD-OFFLINE'),
          isTrue,
        );
      },
    );

    test(
      'failed price read blocks continuation and retry only reads existing contract',
      () async {
        await adopt();
        await confirm();
        contractResponse = {'maHopDong': 'HD-OFFLINE'};
        priceReadsFail = true;
        final pending = bloc.stream.firstWhere(
          (s) => s.contractPriceReview != null,
        );
        bloc.add(const CreateContract());
        await pending;
        expect(bloc.state.contractPriceReview!.verified, isFalse);
        bloc.add(const AcknowledgeContractPrice());
        bloc.add(const CreateContract());
        priceReadsFail = false;
        final checked = bloc.stream.firstWhere(
          (s) => s.contractPriceReview?.verified == true,
        );
        bloc.add(const RetryContractPriceCheck());
        await checked;
        expect(bloc.state.contractId, isNull);
        expect(adapter.calls.where((r) => r.method == 'POST'), hasLength(1));
      },
    );

    testWidgets('price-change dialog precedes contract navigation', (
      tester,
    ) async {
      await tester.runAsync(adopt);
      final router = GoRouter(
        routes: [
          GoRoute(path: '/', builder: (_, _) => const RentalConfirmationView()),
          GoRoute(
            path: '/contract/:id',
            builder: (_, _) => const Scaffold(body: Text('CONTRACT-REVIEW')),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(
        BlocProvider.value(
          value: bloc,
          child: MaterialApp.router(routerConfig: router),
        ),
      );
      await tester.pumpAndSettle();
      contractResponse = {
        'maHopDong': 'HD-OFFLINE',
        'tongTien': 190,
        'tongTienCoc': 310,
      };
      await tester.runAsync(() async {
        await confirm();
        final done = bloc.stream.firstWhere(
          (s) => s.contractPriceReview != null,
        );
        bloc.add(const CreateContract());
        await done;
      });
      await tester.pumpAndSettle();
      expect(find.text('Giá hợp đồng đã thay đổi'), findsOneWidget);
      expect(find.textContaining('Tiền thuê: 180'), findsOneWidget);
      expect(find.text('CONTRACT-REVIEW'), findsNothing);
      final acknowledged = bloc.stream.firstWhere((s) => s.contractId != null);
      await tester.tap(find.text('Đã xem giá, mở hợp đồng'));
      await tester.runAsync(
        () => acknowledged.timeout(const Duration(seconds: 3)),
      );
      await tester.pumpAndSettle();
      expect(find.text('CONTRACT-REVIEW'), findsOneWidget);
      expect(adapter.calls.where((r) => r.method == 'POST'), hasLength(1));
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });

    for (final codes in <List<String>?>[
      [],
      [newcomer],
      [bulk],
      [newcomer, bulk],
      null,
    ]) {
      testWidgets(
        'confirmation renders backend promotion $codes without phantom rows',
        (tester) async {
          currentHold = held([
            quote(
              quantity: 3,
              rental: codes?.isEmpty == true ? 600 : 540,
              unit: codes?.isEmpty == true ? 100 : 90,
              deposit: 900,
              codes: codes,
            ),
          ], codes: codes);
          await tester.runAsync(adopt);
          tester.view.physicalSize = const Size(390, 1800);
          tester.view.devicePixelRatio = 1;
          addTearDown(() {
            tester.view.resetPhysicalSize();
            tester.view.resetDevicePixelRatio();
          });
          await tester.pumpWidget(
            BlocProvider.value(
              value: bloc,
              child: const MaterialApp(home: RentalConfirmationView()),
            ),
          );
          await tester.pumpAndSettle();
          await tester.scrollUntilVisible(find.text('Chi phí thuê'), 400);
          await tester.pumpAndSettle();
          expect(find.textContaining('Ưu đãi thành viên mới'), findsNothing);
          expect(find.textContaining('-0%'), findsNothing);
          if (codes == null) {
            expect(
              find.textContaining('Báo giá chưa có đủ thông tin'),
              findsOneWidget,
            );
          } else if (codes.isNotEmpty) {
            expect(find.text(bloc.state.promotionLabel), findsOneWidget);
            expect(find.textContaining('(-10%)'), findsOneWidget);
          } else {
            expect(find.textContaining('(-10%)'), findsNothing);
          }
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox());
        },
      );
    }
  });
}
