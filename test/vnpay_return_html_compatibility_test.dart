import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:rentcam/app/router/app_router.dart';
import 'package:rentcam/features/contract/data/contract_detail_data.dart';
import 'package:rentcam/features/contract/services/contract_pdf_service.dart';
import 'package:rentcam/features/payment/presentation/payment_page.dart';
import 'package:rentcam/features/payment/presentation/payment_result_page.dart';

import 'contract_handover_test.dart' show fixture;
import 'contract_navigation_back_test.dart' show makeState, MockBuildContext;
import 'payment_vnpay_safety_test.dart'
    show ControlledRepository, UnavailableContractRepository, payment;

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  // These represent the backend-managed HTML/deep-link return outcomes. The
  // browser response/code never replaces the canonical payment GET/QueryDR.
  for (final scenario in [
    ('00', 'THANH_CONG', false, 'Thanh toán tiền cọc thành công!'),
    ('00', 'CHO_THANH_TOAN', false, 'Đang chờ xác nhận từ VNPAY'),
    ('24', 'THAT_BAI', false, 'Thanh toán không thành công'),
    ('24', 'CHO_THANH_TOAN', true, 'Thanh toán không thành công'),
    ('24', 'THANH_CONG', false, 'Thanh toán tiền cọc thành công!'),
  ]) {
    testWidgets(
      'return code ${scenario.$1} uses backend ${scenario.$2}, failed attempt ${scenario.$3}',
      (tester) async {
        final router = AppRouter.createRouter();
        addTearDown(router.dispose);
        final state = makeState(
          router,
          'rentalcamera://payment-result?maThanhToan=SYN_PAY&maHopDong=SYN_CONTRACT&vnp_ResponseCode=${scenario.$1}&maPhanHoiVnpay=${scenario.$1}&trangThai=THANH_CONG&callbackHopLe=true',
        );
        final target = await router.configuration.topRedirect(
          MockBuildContext(),
          state,
        );
        expect(Uri.parse(target!).path, '/payment-result');
        final route = router.configuration.routes
            .whereType<GoRoute>()
            .singleWhere((route) => route.path == '/payment-result');
        final page =
            route.builder!(MockBuildContext(), makeState(router, target))
                as PaymentResultPage;
        expect(page.paymentId, 'SYN_PAY');
        final repository =
            ControlledRepository()
              ..current = payment(scenario.$2, attemptFailed: scenario.$3);
        await tester.pumpWidget(
          MaterialApp(
            home: PaymentResultPage(
              paymentId: page.paymentId,
              repository: repository,
              contractRepository: UnavailableContractRepository(),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text(scenario.$4), findsOneWidget);
        expect(repository.gets, 1);
        expect(repository.reconciles, scenario.$2 == 'CHO_THANH_TOAN' ? 1 : 0);
        expect(repository.creates, 0);
        expect(repository.links, 0);
        expect(repository.current.trangThai, scenario.$2);
        expect(tester.takeException(), isNull);
        await tester.pumpWidget(const SizedBox());
      },
    );
  }

  testWidgets(
    'manually reopening SnapLease after the browser HTML reloads canonical payment',
    (tester) async {
      final repository = ControlledRepository();
      var reads = 0;
      repository.read = () async {
        reads++;
        return [repository.current];
      };
      final contract =
          ContractDetailData.fromJson({
            ...fixture(),
            'maHopDong': 'SYN_CONTRACT',
          }, 'SYN_CONTRACT').contract;
      ContractModel? completed;
      final router = GoRouter(
        initialLocation: '/payment',
        routes: [
          GoRoute(
            path: '/payment',
            builder:
                (_, _) =>
                    PaymentPage(contract: contract, repository: repository),
          ),
          GoRoute(
            path: '/payment/success',
            builder: (_, state) {
              completed = state.extra as ContractModel;
              return const Scaffold(body: Text('UNIT_CANONICAL_SUCCESS'));
            },
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      await tester.pumpAndSettle();
      expect(completed, isNull);
      expect(reads, 1);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      repository.current = payment('THANH_CONG');
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pumpAndSettle();
      expect(reads, 2);
      expect(completed!.contractId, 'SYN_CONTRACT');
      expect(find.text('UNIT_CANONICAL_SUCCESS'), findsOneWidget);
      expect(repository.creates, 0);
      expect(repository.links, 0);
      expect(repository.reconciles, 0);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
