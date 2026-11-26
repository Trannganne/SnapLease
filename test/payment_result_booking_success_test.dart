import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:rentcam/app/router/app_router.dart';
import 'package:rentcam/core/theme/app_theme.dart';
import 'package:rentcam/features/contract/data/contract_detail_data.dart';
import 'package:rentcam/features/contract/data/repositories/contract_repository.dart';
import 'package:rentcam/features/contract/services/contract_pdf_service.dart';
import 'package:rentcam/features/payment/data/payment_repository.dart';
import 'package:rentcam/features/payment/domain/models/payment_model.dart';
import 'package:rentcam/features/payment/presentation/payment_result_page.dart';
import 'package:rentcam/features/payment/presentation/payment_success_page.dart';

import 'contract_navigation_back_test.dart' show MockBuildContext, makeState;
import 'helpers/catalog_image_stub.dart';

// Every response, image, and payment operation is mocked. No live payment runs.
PaymentModel _payment({
  String id = 'UNIT_PAYMENT',
  String contractId = 'UNIT_CONTRACT',
  String status = 'THANH_CONG',
  String kind = 'TIEN_COC',
  String? provider = 'VNPAY',
  String method = 'VI_DIEN_TU',
}) => PaymentModel(
  maThanhToan: id,
  maHopDong: contractId,
  soTien: 1000000,
  loaiThanhToan: kind,
  phuongThuc: method,
  nhaCungCap: provider,
  trangThai: status,
);

Map<String, dynamic> _contractData({String id = 'UNIT_CONTRACT'}) => {
  'maHopDong': id,
  'ngayTaoHopDong': '2026-11-21T10:00:00',
  'thoiGianBanGiao': '2026-12-01T09:00:00',
  'thoiGianTraDuKien': '2026-12-03T09:00:00',
  'trangThai': 'DA_KY',
  'tongTien': 200000,
  'tongTienCoc': 1000000,
  'chiNhanh': {'tenCuaHang': 'Unit branch'},
  'datTheoDongMay': [
    {
      'maDongMay': 'UNIT_MODEL',
      'tenDongMay': 'Unit camera',
      'soLuong': 1,
      'donGiaTieuChuan': 100000,
      'thanhTien': 200000,
    },
  ],
  'chiTiet': [],
  'thanhToan': [],
  'phuLuc': [],
};

class _Payments extends PaymentRepository {
  PaymentModel current = _payment();
  PaymentModel? reconciled;
  Future<PaymentModel> Function(String)? onGet;
  final reads = <String>[];
  final reconciles = <String>[];
  int creates = 0;
  int links = 0;

  @override
  Future<PaymentModel> getPaymentById(String id) {
    reads.add(id);
    return onGet?.call(id) ?? Future.value(current);
  }

  @override
  Future<PaymentModel> reconcileVnpayPayment(String id) async {
    reconciles.add(id);
    return reconciled ?? current;
  }

  @override
  Future<PaymentModel> createDepositPayment(String id, String method) async {
    creates++;
    throw StateError('A result link must never create a payment');
  }

  @override
  Future<PaymentModel> createVnpayPaymentUrl(String id) async {
    links++;
    throw StateError('A result link must never open VNPAY');
  }
}

class _Contracts extends ContractRepository {
  final reads = <String>[];
  Future<Map<String, dynamic>> Function(String)? onGet;

  @override
  Future<Map<String, dynamic>> getContractById(String id) {
    reads.add(id);
    return onGet?.call(id) ?? Future.value(_contractData(id: id));
  }
}

Widget _app(
  _Payments payments,
  _Contracts contracts, {
  String paymentId = 'UNIT_PAYMENT',
  ContractModel? snapshot,
  ThemeData? theme,
}) => MaterialApp(
  theme: theme ?? AppTheme.lightTheme,
  home: PaymentResultPage(
    paymentId: paymentId,
    repository: payments,
    contractRepository: contracts,
    initialContract: snapshot,
    imageRepository: NoModelImages(),
  ),
);

void _noNewPayment(_Payments payments) {
  expect(payments.creates, 0);
  expect(payments.links, 0);
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  for (final warm in [true, false]) {
    for (final dark in [false, true]) {
      testWidgets(
        'booking success warm=$warm dark=$dark reuses existing page',
        (tester) async {
          final payments = _Payments();
          final contracts = _Contracts();
          final snapshot =
              warm
                  ? ContractDetailData.fromJson(
                    _contractData(),
                    'UNIT_CONTRACT',
                  ).contract
                  : null;
          final theme = dark ? AppTheme.darkTheme : AppTheme.lightTheme;
          await tester.pumpWidget(
            _app(payments, contracts, snapshot: snapshot, theme: theme),
          );
          await tester.pumpAndSettle();

          final success = tester.widget<PaymentSuccessPage>(
            find.byType(PaymentSuccessPage),
          );
          expect(success.contract.contractId, 'UNIT_CONTRACT');
          if (warm) expect(success.contract, same(snapshot));
          expect(success.contract.bookedDevices.single.name, 'Unit camera');
          expect(find.text('Hoàn tất đặt thuê'), findsOneWidget);
          expect(find.text('01/12/2026'), findsOneWidget);
          expect(find.text('09:00'), findsOneWidget);
          expect(find.text('Unit branch'), findsOneWidget);
          expect(find.text('Kết quả thanh toán'), findsNothing);
          final context = tester.element(find.byType(PaymentSuccessPage));
          expect(Theme.of(context).brightness, theme.brightness);
          expect(
            tester.widget<Scaffold>(find.byType(Scaffold)).backgroundColor,
            theme.colorScheme.surface,
          );
          // The existing success page separately refreshes its contract badge.
          expect(contracts.reads, List.filled(warm ? 1 : 2, 'UNIT_CONTRACT'));
          expect(payments.reads, ['UNIT_PAYMENT']);
          _noNewPayment(payments);
          expect(tester.takeException(), isNull);
          await tester.pumpWidget(const SizedBox());
        },
      );
    }
  }

  testWidgets('a different open contract cannot supply booking information', (
    tester,
  ) async {
    final payments = _Payments();
    final contracts = _Contracts();
    final other =
        ContractDetailData.fromJson(
          _contractData(id: 'OTHER_CONTRACT'),
          'OTHER_CONTRACT',
        ).contract;
    await tester.pumpWidget(_app(payments, contracts, snapshot: other));
    await tester.pumpAndSettle();
    final success = tester.widget<PaymentSuccessPage>(
      find.byType(PaymentSuccessPage),
    );
    expect(success.contract.contractId, 'UNIT_CONTRACT');
    expect(success.contract, isNot(same(other)));
    expect(find.text('OTHER_CONTRACT'), findsNothing);
    expect(contracts.reads, ['UNIT_CONTRACT', 'UNIT_CONTRACT']);
    _noNewPayment(payments);
    expect(tester.takeException(), isNull);
  });

  testWidgets('pending payment uses existing reconciliation before success', (
    tester,
  ) async {
    final payments =
        _Payments()
          ..current = _payment(status: 'CHO_THANH_TOAN')
          ..reconciled = _payment();
    final contracts = _Contracts();
    await tester.pumpWidget(_app(payments, contracts));
    await tester.pumpAndSettle();
    expect(find.byType(PaymentSuccessPage), findsOneWidget);
    expect(payments.reconciles, ['UNIT_PAYMENT']);
    _noNewPayment(payments);
    expect(tester.takeException(), isNull);
  });

  for (final entry in [
    (name: 'pending', payment: _payment(status: 'CHO_THANH_TOAN')),
    (name: 'failed', payment: _payment(status: 'THAT_BAI')),
    (name: 'settlement', payment: _payment(kind: 'THU_QUYET_TOAN')),
    (name: 'renewal', payment: _payment(kind: 'PHI_GIA_HAN')),
    (name: 'rent', payment: _payment(kind: 'TIEN_THUE')),
    (name: 'refund', payment: _payment(kind: 'HOAN_COC')),
    (name: 'other provider', payment: _payment(provider: null)),
    (name: 'cash', payment: _payment(method: 'TIEN_MAT')),
    (name: 'missing contract ID', payment: _payment(contractId: '')),
    (name: 'different payment ID', payment: _payment(id: 'OTHER_PAYMENT')),
  ]) {
    testWidgets('${entry.name} retains the existing payment result view', (
      tester,
    ) async {
      final payments = _Payments()..current = entry.payment;
      final contracts = _Contracts();
      await tester.pumpWidget(_app(payments, contracts));
      await tester.pumpAndSettle();
      expect(find.byType(PaymentSuccessPage), findsNothing);
      expect(find.text('Kết quả thanh toán'), findsOneWidget);
      expect(contracts.reads, isEmpty);
      if (entry.name == 'pending') {
        expect(find.text('Đang chờ xác nhận từ VNPAY'), findsOneWidget);
      }
      if (entry.name == 'failed') {
        expect(find.text('Thanh toán không thành công'), findsOneWidget);
      }
      _noNewPayment(payments);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('missing payment ID never fetches or reports booking success', (
    tester,
  ) async {
    final payments = _Payments();
    final contracts = _Contracts();
    await tester.pumpWidget(_app(payments, contracts, paymentId: ''));
    await tester.pumpAndSettle();
    expect(
      find.text('Thiếu mã thanh toán trong liên kết chuyển tiếp.'),
      findsOneWidget,
    );
    expect(find.byType(PaymentSuccessPage), findsNothing);
    expect(payments.reads, isEmpty);
    expect(contracts.reads, isEmpty);
    _noNewPayment(payments);
  });

  for (final issue in [
    'unavailable',
    'wrong ID',
    'wrong deposit',
    'missing data',
  ]) {
    testWidgets('$issue contract keeps the verified payment result', (
      tester,
    ) async {
      final payments = _Payments();
      final contracts = _Contracts();
      contracts.onGet = (id) async {
        if (issue == 'unavailable') throw StateError('Synthetic offline');
        if (issue == 'missing data') return {'maHopDong': id};
        final json = _contractData(
          id: issue == 'wrong ID' ? 'OTHER_CONTRACT' : id,
        );
        if (issue == 'wrong deposit') json['tongTienCoc'] = 2000000;
        return json;
      };
      await tester.pumpWidget(_app(payments, contracts));
      await tester.pumpAndSettle();
      expect(find.byType(PaymentSuccessPage), findsNothing);
      expect(find.text('Thanh toán tiền cọc thành công!'), findsOneWidget);
      expect(contracts.reads, ['UNIT_CONTRACT']);
      _noNewPayment(payments);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets(
    'repeated result link does not stack or reload the success page',
    (tester) async {
      final payments = _Payments();
      final contracts = _Contracts();
      final router = GoRouter(
        initialLocation: '/payment-result?maThanhToan=UNIT_PAYMENT',
        routes: [
          GoRoute(
            path: '/payment-result',
            builder:
                (context, state) => PaymentResultPage(
                  paymentId:
                      state.uri.queryParameters['maThanhToan'] ??
                      state.uri.queryParameters['paymentId'] ??
                      '',
                  repository: payments,
                  contractRepository: contracts,
                  imageRepository: NoModelImages(),
                ),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      await tester.pumpAndSettle();
      final successElement = tester.element(find.byType(PaymentSuccessPage));
      router.go('/payment-result?maThanhToan=UNIT_PAYMENT');
      await tester.pumpAndSettle();
      router.go(
        '/payment-result?paymentId=UNIT_PAYMENT&maHopDong=OTHER_CONTRACT',
      );
      await tester.pumpAndSettle();
      expect(
        tester.element(find.byType(PaymentSuccessPage)),
        same(successElement),
      );
      expect(find.byType(PaymentSuccessPage), findsOneWidget);
      expect(router.canPop(), isFalse);
      expect(payments.reads, ['UNIT_PAYMENT']);
      expect(contracts.reads, ['UNIT_CONTRACT', 'UNIT_CONTRACT']);
      _noNewPayment(payments);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'a late old result cannot replace a newer payment or reconcile it',
    (tester) async {
      final old = Completer<PaymentModel>();
      final payments = _Payments();
      payments.onGet =
          (id) =>
              id == 'OLD_PAYMENT'
                  ? old.future
                  : Future.value(_payment(id: id, contractId: 'NEW_CONTRACT'));
      final contracts = _Contracts();
      await tester.pumpWidget(
        _app(payments, contracts, paymentId: 'OLD_PAYMENT'),
      );
      await tester.pump();
      await tester.pumpWidget(
        _app(payments, contracts, paymentId: 'NEW_PAYMENT'),
      );
      await tester.pumpAndSettle();
      old.complete(_payment(id: 'OLD_PAYMENT', status: 'CHO_THANH_TOAN'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<PaymentSuccessPage>(find.byType(PaymentSuccessPage))
            .contract
            .contractId,
        'NEW_CONTRACT',
      );
      expect(contracts.reads, ['NEW_CONTRACT', 'NEW_CONTRACT']);
      expect(payments.reconciles, isEmpty);
      _noNewPayment(payments);
      expect(tester.takeException(), isNull);
    },
  );

  for (final parameter in ['maThanhToan', 'paymentId']) {
    test('real result route preserves $parameter and an optional snapshot', () {
      final router = AppRouter.createRouter();
      addTearDown(router.dispose);
      final snapshot =
          ContractDetailData.fromJson(
            _contractData(),
            'UNIT_CONTRACT',
          ).contract;
      final route = router.configuration.routes
          .whereType<GoRoute>()
          .singleWhere((route) => route.path == '/payment-result');
      final result =
          route.builder!(
                MockBuildContext(),
                makeState(
                  router,
                  '/payment-result?$parameter=UNIT_PAYMENT',
                  extra: snapshot,
                ),
              )
              as PaymentResultPage;
      expect(result.paymentId, 'UNIT_PAYMENT');
      expect(result.initialContract, same(snapshot));
    });
  }
}
