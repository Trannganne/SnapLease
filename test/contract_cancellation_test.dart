import 'dart:async';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:rentcam/core/formatters/app_money_formatter.dart';
import 'package:rentcam/core/storage/token_storage.dart';
import 'package:rentcam/core/theme/app_theme.dart';
import 'package:rentcam/core/widgets/primary_button.dart';
import 'package:rentcam/features/contract/data/contract_detail_data.dart';
import 'package:rentcam/features/contract/data/repositories/contract_repository.dart';
import 'package:rentcam/features/contract/domain/models/rental_terms.dart';
import 'package:rentcam/features/contract/presentation/bloc/contract_detail_cubit.dart';
import 'package:rentcam/features/contract/presentation/contract_page.dart';
import 'package:rentcam/features/contract/presentation/widgets/contract_cancellation_card.dart';
import 'package:rentcam/features/contract/presentation/widgets/contract_cancellation_sheet.dart';
import 'contract_handover_test.dart' show fixture;
import 'helpers/catalog_image_stub.dart';

Map<String, dynamic> cancellationContract([String status = 'DA_KY']) => {
  ...fixture(status: status),
  'chiTiet': <Map<String, dynamic>>[],
  'thanhToan': <Map<String, dynamic>>[],
  'phuLuc': <Map<String, dynamic>>[],
  'ngayKy': status == 'CHO_KY' ? null : '2026-11-03T10:00:00',
  'daDongYDieuKhoan': status != 'CHO_KY',
  'phienBanDieuKhoan': '2026-11-02',
  'doiSoatHuy': null,
  'hoanTienHuy': <Map<String, dynamic>>[],
};

Map<String, dynamic> deposit(String method, String status) => {
  'maThanhToan': 'TT_UNIT',
  'maHopDong': 'HDTEST',
  'loaiThanhToan': 'TIEN_COC',
  'phuongThuc': method,
  'trangThai': status,
  'soTien': 3000000,
};

Map<String, dynamic> reconciliation() => {
  'maHopDong': 'HDTEST',
  'huyLucUtc': '2026-11-06T02:30:00Z',
  'lyDoHuy': 'Không còn nhu cầu nữa',
  'tyLeKhauTruHuy': .3,
  'tienCocDaThuKhiHuy': 3000000,
  'tienThueDaThuKhiHuy': 1000000,
  'tienThuThuaDaThuKhiHuy': 500000,
  'tienKhauTruHuy': 900000,
  'tienCocPhaiHoanKhiHuy': 2100000,
  'tienThuePhaiHoanKhiHuy': 1000000,
  'tienThuThuaPhaiHoanKhiHuy': 500000,
};

// Every route below is local; no trial API, provider or database is contacted.
class CancellationApi {
  Map<String, dynamic> data;
  final requests = <RequestOptions>[];
  int? refusal;
  bool offlinePost = false;
  bool commitBeforeTimeout = false;
  bool offlineReads = false;
  bool offlineCancellationRead = false;
  Completer<void>? postGate;
  late final Dio dio;
  late final ContractRepository repository;

  CancellationApi(this.data) {
    dio =
        Dio()
          ..interceptors.add(
            InterceptorsWrapper(
              onRequest: (request, handler) async {
                requests.add(request);
                if (request.method == 'GET') {
                  if (offlineReads ||
                      (offlineCancellationRead &&
                          request.path.endsWith('/huy-truoc-ban-giao'))) {
                    handler.reject(
                      DioException(
                        requestOptions: request,
                        type: DioExceptionType.connectionError,
                      ),
                    );
                    return;
                  }
                  handler.resolve(
                    Response(
                      requestOptions: request,
                      statusCode: 200,
                      data:
                          request.path.endsWith('/huy-truoc-ban-giao')
                              ? {
                                'doiSoatHuy': data['doiSoatHuy'],
                                'hoanTien': data['hoanTienHuy'],
                              }
                              : Map<String, dynamic>.from(data),
                    ),
                  );
                  return;
                }
                if (request.method != 'POST' ||
                    !(request.path.endsWith('/huy') ||
                        request.path.endsWith('/huy-truoc-ban-giao'))) {
                  throw StateError('Unexpected mutation in cancellation test');
                }
                await postGate?.future;
                if (refusal != null) {
                  handler.reject(
                    DioException(
                      requestOptions: request,
                      response: Response(
                        requestOptions: request,
                        statusCode: refusal,
                        data: {'code': 'CANCELLATION_NOT_ELIGIBLE'},
                      ),
                      type: DioExceptionType.badResponse,
                    ),
                  );
                  return;
                }
                if (!offlinePost || commitBeforeTimeout) {
                  data = {...data, 'trangThai': 'DA_HUY'};
                  if (request.path.endsWith('/huy-truoc-ban-giao')) {
                    data['doiSoatHuy'] = reconciliation();
                    data['hoanTienHuy'] = [
                      {
                        'maThanhToan': 'REFUND_UNIT',
                        'loaiThanhToan': 'HOAN_COC',
                        'soTien': 2100000,
                        'trangThai': 'CHO_THANH_TOAN',
                      },
                    ];
                  }
                }
                if (offlinePost) {
                  handler.reject(
                    DioException(
                      requestOptions: request,
                      type: DioExceptionType.receiveTimeout,
                    ),
                  );
                  return;
                }
                handler.resolve(
                  Response(
                    requestOptions: request,
                    statusCode: 200,
                    data: {
                      'maHopDong': 'HDTEST',
                      'trangThai': 'DA_HUY',
                      'doiSoatHuy': data['doiSoatHuy'],
                    },
                  ),
                );
              },
            ),
          );
    repository = ContractRepository(dio: dio);
  }

  List<RequestOptions> get posts =>
      requests.where((request) => request.method == 'POST').toList();
  ContractDetailCubit cubit() {
    final value = ContractDetailCubit(
      contractId: 'HDTEST',
      repository: repository,
    );
    addTearDown(value.close);
    return value;
  }
}

Finder sheetText(String text) => find.descendant(
  of: find.byType(ContractCancellationSheet),
  matching: find.text(text),
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    SharedPreferences.setMockInitialValues({
      'access_token': 'unit-session',
      'session_account_id': 'UNIT_ACCOUNT',
    });
    TokenStorage.beforeSessionChange = null;
  });

  test(
    'current terms match the approved backend version and two-hour grace clause',
    () {
      expect(RentalTerms.version, '2026-11-02');
      expect(
        RentalTerms.clauses[6],
        contains('trễ không quá 2 giờ được miễn phí'),
      );
      expect(
        RentalTerms.clauses[6],
        contains('đã ký phiên bản điều khoản hiện hành'),
      );
      final json =
          cancellationContract()..['phienBanDieuKhoan'] = 'other-version';
      final model = ContractDetailData.fromJson(json, 'HDTEST').contract;
      expect(model.termsVersion, 'other-version');
      expect(model.cancellationBlockedReason, isNotNull);
    },
  );

  for (final status in ['CHO_KY', 'DA_KY', 'CHO_BAN_GIAO']) {
    test(
      '$status uses its own cancellation endpoint and reloads confirmed state',
      () async {
        final api = CancellationApi(cancellationContract(status));
        final cubit = api.cubit();
        await cubit.load();
        expect(
          await cubit.requestCancellation('Không còn nhu cầu nữa'),
          isTrue,
        );
        expect(
          api.posts.single.path,
          status == 'CHO_KY'
              ? '/api/hop-dong/HDTEST/huy'
              : '/api/hop-dong/HDTEST/huy-truoc-ban-giao',
        );
        if (status != 'CHO_KY') {
          expect(api.posts.single.data['lyDo'], 'Không còn nhu cầu nữa');
          expect(api.posts.single.data['operationId'], isNotEmpty);
        }
        expect(cubit.state.data!.contract.status, 'DA_HUY');
        expect(cubit.state.cancellation.confirmed, isTrue);
        expect(
          cubit.state.data!.contract.cancellationReconciliation == null,
          status == 'CHO_KY',
        );
      },
    );
  }

  for (final status in ['CHO_THANH_TOAN', 'THANH_CONG']) {
    test(
      'cash deposit $status is blocked, including a stale page snapshot',
      () async {
        final api = CancellationApi(cancellationContract());
        final cubit = api.cubit();
        await cubit.load();
        api.data['thanhToan'] = [deposit('TIEN_MAT', status)];
        expect(
          await cubit.requestCancellation('Không còn nhu cầu nữa'),
          isFalse,
        );
        expect(api.posts, isEmpty);
        expect(
          cubit.state.cancellation.error,
          contains('thanh toán cọc tại cửa hàng'),
        );
      },
    );
    test('online deposit $status remains eligible', () async {
      final api = CancellationApi(
        cancellationContract()
          ..['thanhToan'] = [deposit('CHUYEN_KHOAN', status)],
      );
      final cubit = api.cubit();
      await cubit.load();
      expect(await cubit.requestCancellation('Thiết bị không phù hợp'), isTrue);
      expect(api.posts, hasLength(1));
    });
  }

  for (final status in ['DANG_THUE', 'CHO_HOAN_TRA', 'HOAN_THANH']) {
    test('$status cannot be cancelled', () async {
      final api = CancellationApi(cancellationContract(status));
      final cubit = api.cubit();
      await cubit.load();
      expect(await cubit.requestCancellation('Không còn nhu cầu nữa'), isFalse);
      expect(api.posts, isEmpty);
    });
  }

  test(
    'physical handover blocks cancellation even if status is still signed',
    () async {
      final api = CancellationApi(
        cancellationContract()..['chiTiet'] = fixture()['chiTiet'],
      );
      final cubit = api.cubit();
      expect(await cubit.requestCancellation('Không còn nhu cầu nữa'), isFalse);
      expect(api.posts, isEmpty);
    },
  );

  for (final status in [400, 403, 404, 409]) {
    test(
      'HTTP $status does not manufacture a cancelled contract or refund',
      () async {
        final api = CancellationApi(cancellationContract())..refusal = status;
        final cubit = api.cubit();
        await cubit.load();
        expect(
          await cubit.requestCancellation('Không còn nhu cầu nữa'),
          isFalse,
        );
        expect(cubit.state.data!.contract.status, 'DA_KY');
        expect(cubit.state.cancellation.confirmed, isFalse);
        expect(cubit.state.cancellation.uncertain, isFalse);
        expect(cubit.state.cancellation.error, isNotEmpty);
        expect(cubit.state.data!.contract.cancellationRefunds, isEmpty);
      },
    );
  }

  test('concurrent presses produce only one POST', () async {
    final gate = Completer<void>();
    final api = CancellationApi(cancellationContract())..postGate = gate;
    final cubit = api.cubit();
    await cubit.load();
    final first = cubit.requestCancellation('Không còn nhu cầu nữa');
    expect(await cubit.requestCancellation('Không còn nhu cầu nữa'), isFalse);
    gate.complete();
    expect(await first, isTrue);
    expect(api.posts, hasLength(1));
  });

  test(
    'uncertain submission persists its exact operation/reason across a reopened detail',
    () async {
      final api = CancellationApi(cancellationContract())..offlinePost = true;
      final first = api.cubit();
      await first.load();
      expect(
        await first.requestCancellation('Thiết bị không phù hợp'),
        isFalse,
      );
      expect(first.state.cancellation.uncertain, isTrue);
      expect(first.state.data!.contract.status, 'DA_KY');
      final id = api.posts.single.data['operationId'];
      await first.close();
      final reopened = api.cubit();
      expect(await reopened.prepareCancellation(), isTrue);
      expect(reopened.state.cancellation.reason, 'Thiết bị không phù hợp');
      api.offlinePost = false;
      expect(
        await reopened.requestCancellation('Thiết bị không phù hợp'),
        isTrue,
      );
      expect(api.posts, hasLength(2));
      expect(api.posts.last.data['operationId'], id);
      expect(api.posts.last.data['lyDo'], api.posts.first.data['lyDo']);
    },
  );

  test(
    'timeout after commit reconciles without another cancellation POST',
    () async {
      final api =
          CancellationApi(cancellationContract())
            ..offlinePost = true
            ..commitBeforeTimeout = true;
      final cubit = api.cubit();
      expect(await cubit.requestCancellation('Không còn nhu cầu nữa'), isTrue);
      expect(api.posts, hasLength(1));
      expect(cubit.state.data!.contract.status, 'DA_HUY');
      expect(
        cubit.state.data!.contract.cancellationRefunds.single['trangThai'],
        'CHO_THANH_TOAN',
      );
    },
  );

  test(
    'empty/overlong reasons never post and changed reasons cannot reuse an uncertain operation',
    () async {
      final api = CancellationApi(cancellationContract())..offlinePost = true;
      final cubit = api.cubit();
      expect(await cubit.requestCancellation(' '), isFalse);
      expect(
        await cubit.requestCancellation(List.filled(501, 'a').join()),
        isFalse,
      );
      expect(api.posts, isEmpty);
      expect(await cubit.requestCancellation('Không còn nhu cầu nữa'), isFalse);
      expect(
        await cubit.requestCancellation('Thiết bị không phù hợp'),
        isFalse,
      );
      expect(api.posts, hasLength(1));
    },
  );

  test(
    'backend amounts stay unchanged, missing values remain unknown, wrong contract is rejected',
    () {
      final json = cancellationContract('DA_HUY')
        ..['doiSoatHuy'] = {
          ...reconciliation(),
          'tienKhauTruHuy': 321.25,
          'tienCocPhaiHoanKhiHuy': null,
        };
      final value = ContractDetailData.fromJson(json, 'HDTEST').contract;
      expect(
        value.cancellationReconciliation!.amount('tienKhauTruHuy'),
        321.25,
      );
      expect(
        value.cancellationReconciliation!.amount('tienCocPhaiHoanKhiHuy'),
        isNull,
      );
      expect(
        value.cancellation!.effectiveAtUtc,
        DateTime.utc(2026, 11, 6, 2, 30),
      );
      json['doiSoatHuy']['maHopDong'] = 'OTHER';
      expect(
        ContractDetailData.fromJson(
          json,
          'HDTEST',
        ).contract.cancellationReconciliation,
        isNull,
      );
    },
  );

  test(
    'offline preflight never submits using the previously loaded payment state',
    () async {
      final api = CancellationApi(cancellationContract());
      final cubit = api.cubit();
      await cubit.load();
      api.offlineReads = true;
      expect(await cubit.requestCancellation('Không còn nhu cầu nữa'), isFalse);
      expect(api.posts, isEmpty);
      expect(cubit.state.data!.contract.status, 'DA_KY');
    },
  );

  for (final status in ['CHO_THANH_TOAN', 'THANH_CONG']) {
    test(
      'unsigned contract with an online payment $status cannot use pre-sign cancellation',
      () async {
        final api = CancellationApi(
          cancellationContract('CHO_KY')
            ..['thanhToan'] = [deposit('CHUYEN_KHOAN', status)],
        );
        final cubit = api.cubit();
        expect(
          await cubit.requestCancellation('Không còn nhu cầu nữa'),
          isFalse,
        );
        expect(api.posts, isEmpty);
      },
    );
  }

  for (final dark in [false, true]) {
    testWidgets(
      'cancellation sheet scrolls at 320px with keyboard and large text, dark=$dark',
      (tester) async {
        tester.view.physicalSize = const Size(320, 640);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        addTearDown(tester.view.resetViewInsets);
        final api = CancellationApi(cancellationContract());
        await tester.pumpWidget(
          MaterialApp(
            theme: dark ? AppTheme.darkTheme : AppTheme.lightTheme,
            builder:
                (context, child) => MediaQuery(
                  data: MediaQuery.of(
                    context,
                  ).copyWith(textScaler: const TextScaler.linear(1.6)),
                  child: child!,
                ),
            home: ContractPage(
              contractId: 'HDTEST',
              repository: api.repository,
              imageRepository: NoModelImages(),
            ),
          ),
        );
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const ValueKey('contract-cancel-action')));
        await tester.pumpAndSettle();
        final other = sheetText('Khác');
        await tester.ensureVisible(other);
        await tester.tap(other);
        await tester.pumpAndSettle();
        tester.view.viewInsets = const FakeViewPadding(bottom: 260);
        await tester.pumpAndSettle();
        final field = find.byKey(const ValueKey('cancellation-other-reason'));
        await tester.ensureVisible(field);
        await tester.enterText(field, List.filled(500, 'a').join());
        await tester.pumpAndSettle();
        expect(find.text('500/500'), findsOneWidget);
        await tester.ensureVisible(sheetText('Tiếp tục'));
        expect(tester.takeException(), isNull);
        tester.view.resetViewInsets();
        await tester.pumpAndSettle();
        await tester.tap(sheetText('Tiếp tục'));
        await tester.pumpAndSettle();
        await tester.ensureVisible(sheetText('Xác nhận hủy hợp đồng'));
        expect(tester.takeException(), isNull);
        await tester.tap(sheetText('Xác nhận hủy hợp đồng'));
        await tester.pumpAndSettle();
        expect(find.byType(ContractCancellationSheet), findsNothing);
        expect(api.posts.single.data['lyDo'].length, 500);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }

  test(
    'offline reconciliation preserves pending reason and shows a user-facing error',
    () async {
      final api = CancellationApi(cancellationContract())..offlinePost = true;
      final cubit = api.cubit();
      expect(await cubit.requestCancellation('Không còn nhu cầu nữa'), isFalse);
      api.offlineCancellationRead = true;
      expect(await cubit.prepareCancellation(), isFalse);
      expect(cubit.state.cancellation.uncertain, isTrue);
      expect(cubit.state.cancellation.reason, 'Không còn nhu cầu nữa');
      expect(cubit.state.cancellation.error, isNot(contains('DioException')));
      expect(api.posts, hasLength(1));
    },
  );

  Future<void> showContract(WidgetTester tester, CancellationApi api) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        home: ContractPage(
          contractId: 'HDTEST',
          repository: api.repository,
          imageRepository: NoModelImages(),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> goToConfirmation(WidgetTester tester) async {
    await tester.tap(find.byKey(const ValueKey('contract-cancel-action')));
    await tester.pumpAndSettle();
    await tester.tap(sheetText('Không còn nhu cầu nữa'));
    await tester.pump();
    await tester.tap(sheetText('Tiếp tục'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(sheetText('Xác nhận hủy hợp đồng'));
  }

  testWidgets(
    'radio sheet validates Other and closes only after confirmed cancellation',
    (tester) async {
      final api = CancellationApi(cancellationContract());
      await showContract(tester, api);
      await tester.tap(find.byKey(const ValueKey('contract-cancel-action')));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
      expect(
        tester
            .widget<PrimaryButton>(
              find.descendant(
                of: find.byType(ContractCancellationSheet),
                matching: find.byType(PrimaryButton),
              ),
            )
            .onPressed,
        isNull,
      );
      await tester.tap(sheetText('Khác'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const ValueKey('cancellation-other-reason')),
        '  ',
      );
      await tester.pump();
      expect(
        tester
            .widget<PrimaryButton>(
              find.descendant(
                of: find.byType(ContractCancellationSheet),
                matching: find.byType(PrimaryButton),
              ),
            )
            .onPressed,
        isNull,
      );
      await tester.enterText(
        find.byKey(const ValueKey('cancellation-other-reason')),
        'Lịch trình thay đổi',
      );
      await tester.pump();
      await tester.ensureVisible(sheetText('Tiếp tục'));
      await tester.tap(sheetText('Tiếp tục'));
      await tester.pumpAndSettle();
      expect(find.textContaining('0%'), findsOneWidget);
      expect(find.textContaining('chưa cung cấp số tiền'), findsOneWidget);
      await tester.ensureVisible(sheetText('Xác nhận hủy hợp đồng'));
      await tester.tap(sheetText('Xác nhận hủy hợp đồng'));
      await tester.pumpAndSettle();
      expect(find.byType(ContractCancellationSheet), findsNothing);
      expect(find.byType(ContractCancellationCard), findsOneWidget);
      expect(api.posts.single.data['lyDo'], 'Lịch trình thay đổi');
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('backend refusal keeps the sheet and reason with a clear error', (
    tester,
  ) async {
    final api = CancellationApi(cancellationContract())..refusal = 409;
    await showContract(tester, api);
    await goToConfirmation(tester);
    await tester.tap(sheetText('Xác nhận hủy hợp đồng'));
    await tester.pumpAndSettle();
    expect(find.byType(ContractCancellationSheet), findsOneWidget);
    expect(sheetText('Lý do hủy: Không còn nhu cầu nữa'), findsOneWidget);
    expect(find.textContaining('không còn đủ điều kiện hủy'), findsOneWidget);
    expect(api.data['trangThai'], 'DA_KY');
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets(
    'store cash deposit disables the action and shows the exact support message',
    (tester) async {
      final api = CancellationApi(
        cancellationContract()
          ..['thanhToan'] = [deposit('TIEN_MAT', 'CHO_THANH_TOAN')],
      );
      await showContract(tester, api);
      expect(
        tester
            .widget<TextButton>(
              find.byKey(const ValueKey('contract-cancel-action')),
            )
            .onPressed,
        isNull,
      );
      expect(
        find.textContaining(
          'Hợp đồng chọn thanh toán cọc tại cửa hàng không hỗ trợ tự hủy trên ứng dụng.',
        ),
        findsOneWidget,
      );
      expect(api.posts, isEmpty);
      await tester.pumpWidget(const SizedBox());
    },
  );

  for (final status in ['CHO_THANH_TOAN', 'DA_HOAN', 'THANH_CONG']) {
    testWidgets(
      'refund $status is shown separately from the backend payable amount',
      (tester) async {
        final api = CancellationApi(
          cancellationContract('DA_HUY')
            ..['doiSoatHuy'] = reconciliation()
            ..['hoanTienHuy'] = [
              {
                'maThanhToan': 'REFUND',
                'loaiThanhToan': 'HOAN_COC',
                'soTien': 2100000,
                'trangThai': status,
              },
            ],
        );
        await showContract(tester, api);
        final card = find.byType(ContractCancellationCard);
        await tester.ensureVisible(card);
        expect(
          find.descendant(
            of: card,
            matching: find.textContaining(
              const AppMoneyFormatter().format(2100000),
            ),
          ),
          findsNWidgets(2),
        );
        expect(
          find.descendant(
            of: card,
            matching: find.textContaining('Đã ghi nhận hoàn thực tế'),
          ),
          status == 'DA_HOAN' ? findsOneWidget : findsNothing,
        );
        expect(api.posts, isEmpty);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }
}
