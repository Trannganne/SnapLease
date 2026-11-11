import 'dart:async';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:rentcam/core/network/api_client.dart';
import 'package:rentcam/core/storage/token_storage.dart';
import 'package:rentcam/core/theme/app_theme.dart';
import 'package:rentcam/features/contract/data/contract_detail_data.dart';
import 'package:rentcam/features/contract/data/repositories/contract_repository.dart';
import 'package:rentcam/features/contract/presentation/bloc/contract_detail_cubit.dart';
import 'package:rentcam/features/contract/presentation/contract_page.dart';
import 'contract_handover_test.dart' show fixture;
import 'helpers/catalog_image_stub.dart';

Map<String, dynamic> handoverContract({
  String status = 'DANG_THUE',
  bool? confirmed = false,
}) {
  final data = fixture(status: status);
  data['maKhachThue'] = 'KH_TEST';
  if (confirmed != null) data['daXacNhanBanGiao'] = confirmed;
  data['chiTiet'] = [
    for (final device in data['chiTiet'] as List)
      <String, dynamic>{
        ...Map<String, dynamic>.from(device as Map),
        'ngayGiaoThucTe': '2026-10-10T09:15:00',
        'tinhTrangLucGiao': 'Tốt',
        'anhBienBan': [],
      },
  ];
  return data;
}

// Every request is intercepted locally; these tests never contact the trial API.
class HandoverApi {
  Map<String, dynamic> data;
  final requests = <RequestOptions>[];
  final postStarted = Completer<void>();
  String role = 'KHACH_HANG';
  String customerId = 'KH_TEST';
  int? refusal;
  bool timeout = false;
  bool commitBeforeTimeout = false;
  bool offlineReads = false;
  bool failRefresh = false;
  bool malformedAck = false;
  bool commitOnSuccess = true;
  Completer<void>? postGate;
  late final Dio dio;
  late final ContractRepository repository;

  HandoverApi(this.data) {
    dio =
        Dio()
          ..interceptors.add(
            InterceptorsWrapper(
              onRequest: (request, handler) async {
                requests.add(request);
                if (request.method == 'GET') {
                  if (offlineReads) {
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
                          request.path == '/api/auth/me'
                              ? {'vaiTro': role, 'maKhachThue': customerId}
                              : Map<String, dynamic>.from(data),
                    ),
                  );
                  return;
                }
                if (request.method != 'POST' ||
                    request.path != '/api/hop-dong/HDTEST/xac-nhan-ban-giao') {
                  throw StateError('Unexpected request in handover test');
                }
                if (!postStarted.isCompleted) postStarted.complete();
                await postGate?.future;
                if (failRefresh) offlineReads = true;
                if (refusal != null) {
                  handler.reject(
                    DioException(
                      requestOptions: request,
                      type: DioExceptionType.badResponse,
                      response: Response(
                        requestOptions: request,
                        statusCode: refusal,
                        data:
                            refusal == 409
                                ? {'loi': 'Biên bản bàn giao chưa đầy đủ.'}
                                : null,
                      ),
                    ),
                  );
                  return;
                }
                if (timeout) {
                  if (commitBeforeTimeout) data['daXacNhanBanGiao'] = true;
                  handler.reject(
                    DioException(
                      requestOptions: request,
                      type: DioExceptionType.receiveTimeout,
                    ),
                  );
                  return;
                }
                if (commitOnSuccess) data['daXacNhanBanGiao'] = true;
                handler.resolve(
                  Response(
                    requestOptions: request,
                    statusCode: 200,
                    data:
                        malformedAck
                            ? {'maHopDong': 'OTHER'}
                            : {
                              'maHopDong': 'HDTEST',
                              'trangThai': 'DANG_THUE',
                              'daXacNhanBanGiao': true,
                              'daCapNhat': true,
                            },
                  ),
                );
              },
            ),
          );
    repository = ContractRepository(dio: dio);
  }

  int get posts => requests.where((r) => r.method == 'POST').length;

  ContractDetailCubit cubit() =>
      ContractDetailCubit(contractId: 'HDTEST', repository: repository);
}

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({'access_token': 'test-session'});
  });

  test('maps true, false and absent states without inventing confirmation', () {
    for (final confirmed in [true, false, null]) {
      final model =
          ContractDetailData.fromJson(
            handoverContract(confirmed: confirmed),
            'HDTEST',
          ).contract;
      expect(model.daXacNhanBanGiao, confirmed);
      expect(
        model.copyWith(status: 'CHO_HOAN_TRA').daXacNhanBanGiao,
        confirmed,
      );
      expect(model.customerId, 'KH_TEST');
    }
  });

  test('only the owning Customer with complete handover can confirm', () async {
    for (final scenario in [
      'pending',
      'partial',
      'empty',
      'staff',
      'admin',
      'other',
      'missing',
    ]) {
      final api = HandoverApi(
        handoverContract(
          status: scenario == 'pending' ? 'CHO_BAN_GIAO' : 'DANG_THUE',
          confirmed: scenario == 'missing' ? null : false,
        ),
      );
      if (scenario == 'partial') {
        api.data['chiTiet'][0]['ngayGiaoThucTe'] = null;
      }
      if (scenario == 'empty') api.data['chiTiet'] = [];
      if (scenario == 'staff') api.role = 'NHAN_VIEN';
      if (scenario == 'admin') api.role = 'QUAN_TRI';
      if (scenario == 'other') api.customerId = 'OTHER';
      final cubit = api.cubit();
      await cubit.load();
      cubit.agreeToHandover(true);
      await cubit.confirmHandover();
      expect(api.posts, 0, reason: scenario);
      expect(cubit.state.handover.isOwner, isFalse, reason: scenario);
      await cubit.close();
      api.dio.close();
    }
  });

  test(
    'requires agreement, sends one bodyless POST, then reloads backend state',
    () async {
      final api = HandoverApi(handoverContract());
      final cubit = api.cubit();
      await cubit.load();
      expect(cubit.state.handover.agreed, isFalse);
      await cubit.confirmHandover();
      expect(api.posts, 0);
      api.postGate = Completer<void>();
      cubit.agreeToHandover(true);
      final submit = cubit.confirmHandover();
      await api.postStarted.future;
      expect(cubit.state.handover.submitting, isTrue);
      await cubit.confirmHandover();
      expect(api.posts, 1);
      final request = api.requests.firstWhere((r) => r.method == 'POST');
      expect(request.data, isNull);
      expect(request.extra[ApiClient.boundSession], isTrue);
      api.postGate!.complete();
      await submit;
      expect(api.requests[api.requests.indexOf(request) + 1].method, 'GET');
      expect(cubit.state.data!.contract.daXacNhanBanGiao, isTrue);
      expect(cubit.state.data!.contract.status, 'DANG_THUE');
      expect(cubit.state.handover.submitting, isFalse);
      cubit.agreeToHandover(true);
      await cubit.confirmHandover();
      expect(api.posts, 1);
      await cubit.close();
      final reopened = api.cubit();
      await reopened.load();
      expect(reopened.state.data!.contract.daXacNhanBanGiao, isTrue);
      expect(reopened.state.handover.agreed, isFalse);
      await reopened.close();
      api.dio.close();
    },
  );

  for (final status in [401, 403, 404, 405, 409, 500]) {
    test('HTTP $status never creates local confirmation', () async {
      final api = HandoverApi(handoverContract())..refusal = status;
      final cubit = api.cubit();
      await cubit.load();
      cubit.agreeToHandover(true);
      await cubit.confirmHandover();
      expect(cubit.state.data!.contract.daXacNhanBanGiao, isFalse);
      expect(cubit.state.handover.agreed, isFalse);
      expect(cubit.state.handover.error, isNotEmpty);
      expect(api.posts, 1);
      if (status == 409) {
        expect(cubit.state.handover.error, 'Biên bản bàn giao chưa đầy đủ.');
      }
      if (status == 404 || status == 405) {
        expect(
          cubit.state.handover.error,
          contains('chức năng xác nhận bàn giao'),
        );
      }
      await cubit.close();
      api.dio.close();
    });
  }

  test(
    'timeout followed by confirmed GET is resolved without a second POST',
    () async {
      final api =
          HandoverApi(handoverContract())
            ..timeout = true
            ..commitBeforeTimeout = true;
      final cubit = api.cubit();
      await cubit.load();
      cubit.agreeToHandover(true);
      await cubit.confirmHandover();
      expect(cubit.state.data!.contract.daXacNhanBanGiao, isTrue);
      expect(cubit.state.handover.uncertain, isFalse);
      expect(cubit.state.handover.error, isNull);
      expect(api.posts, 1);
      await cubit.close();
      api.dio.close();
    },
  );

  test(
    'offline outcome locks retry until GET succeeds; retry needs fresh agreement',
    () async {
      final api =
          HandoverApi(handoverContract())
            ..timeout = true
            ..failRefresh = true;
      final cubit = api.cubit();
      await cubit.load();
      cubit.agreeToHandover(true);
      await cubit.confirmHandover();
      expect(cubit.state.handover.uncertain, isTrue);
      expect(cubit.state.data!.contract.daXacNhanBanGiao, isFalse);
      cubit.agreeToHandover(true);
      await cubit.confirmHandover();
      expect(api.posts, 1);
      api.offlineReads = false;
      await cubit.load(force: true);
      expect(cubit.state.handover.uncertain, isFalse);
      expect(cubit.state.handover.agreed, isFalse);
      await cubit.confirmHandover();
      expect(api.posts, 1);
      api.timeout = false;
      api.failRefresh = false;
      cubit.agreeToHandover(true);
      await cubit.confirmHandover();
      expect(api.posts, 2);
      expect(cubit.state.data!.contract.daXacNhanBanGiao, isTrue);
      await cubit.close();
      api.dio.close();
    },
  );

  test(
    'malformed success and stale or failed reload never claim confirmation',
    () async {
      for (final scenario in ['malformed', 'stale', 'offline']) {
        final api =
            HandoverApi(handoverContract())
              ..malformedAck = scenario == 'malformed'
              ..commitOnSuccess = scenario == 'offline'
              ..failRefresh = scenario == 'offline';
        final cubit = api.cubit();
        await cubit.load();
        cubit.agreeToHandover(true);
        await cubit.confirmHandover();
        expect(
          cubit.state.data!.contract.daXacNhanBanGiao,
          isFalse,
          reason: scenario,
        );
        expect(cubit.state.handover.error, isNotEmpty, reason: scenario);
        expect(api.posts, 1);
        await cubit.close();
        api.dio.close();
      }
    },
  );

  test('session change or disposal ignores a late successful POST', () async {
    for (final dispose in [false, true]) {
      final api = HandoverApi(handoverContract())..postGate = Completer<void>();
      final cubit = api.cubit();
      await cubit.load();
      cubit.agreeToHandover(true);
      final submit = cubit.confirmHandover();
      await api.postStarted.future;
      if (dispose) {
        await cubit.close();
      } else {
        await TokenStorage.saveToken('next-session');
      }
      final reads = api.requests.where((r) => r.method == 'GET').length;
      api.postGate!.complete();
      await submit;
      expect(cubit.state.data?.contract.daXacNhanBanGiao, isNot(true));
      expect(api.requests.where((r) => r.method == 'GET').length, reads);
      if (!dispose) await cubit.close();
      api.dio.close();
    }
  });

  Future<void> openPage(WidgetTester tester, HandoverApi api) async {
    tester.view.physicalSize = const Size(390, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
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

  testWidgets(
    'page hides customer controls before complete staff handover and for non-owner',
    (tester) async {
      for (final scenario in ['pending', 'partial', 'staff', 'other']) {
        final api = HandoverApi(
          handoverContract(
            status: scenario == 'pending' ? 'CHO_BAN_GIAO' : 'DANG_THUE',
          ),
        );
        if (scenario == 'partial') {
          api.data['chiTiet'][0]['ngayGiaoThucTe'] = null;
        }
        if (scenario == 'staff') api.role = 'NHAN_VIEN';
        if (scenario == 'other') api.customerId = 'OTHER';
        await openPage(tester, api);
        expect(find.byKey(const ValueKey('handover-agreement')), findsNothing);
        expect(find.text('Xác nhận bàn giao'), findsNothing);
        await tester.pumpWidget(const SizedBox());
        api.dio.close();
      }
    },
  );

  testWidgets(
    'page shows devices before unchecked consent; success replaces controls and survives reopening',
    (tester) async {
      final api = HandoverApi(handoverContract());
      await openPage(tester, api);
      final agreement = find.byKey(const ValueKey('handover-agreement'));
      final button = find.descendant(
        of: find.byKey(const ValueKey('confirm-handover')),
        matching: find.byType(ElevatedButton),
      );
      expect(find.text('Serial: SERIAL1'), findsOneWidget);
      expect(find.text('Tình trạng giao: Tốt'), findsWidgets);
      expect(tester.widget<CheckboxListTile>(agreement).value, isFalse);
      expect(tester.widget<ElevatedButton>(button).onPressed, isNull);
      await tester.ensureVisible(agreement);
      expect(
        tester
            .getTopLeft(find.byKey(const ValueKey('contract-rental-devices')))
            .dy,
        lessThan(tester.getTopLeft(agreement).dy),
      );
      await tester.tap(agreement);
      await tester.pump();
      expect(tester.widget<ElevatedButton>(button).onPressed, isNotNull);
      await tester.ensureVisible(button);
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(find.text('Đã xác nhận nhận thiết bị'), findsOneWidget);
      expect(find.text('Xác nhận bàn giao'), findsNothing);
      expect(agreement, findsNothing);
      expect(api.posts, 1);
      await tester.pumpWidget(const SizedBox());
      await openPage(tester, api);
      expect(find.text('Đã xác nhận nhận thiết bị'), findsOneWidget);
      expect(find.text('Xác nhận bàn giao'), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
      api.dio.close();
    },
  );

  testWidgets('missing runtime data or endpoint displays no fake success', (
    tester,
  ) async {
    final missing = HandoverApi(handoverContract(confirmed: null));
    await openPage(tester, missing);
    expect(find.textContaining('Chưa có trạng thái xác nhận'), findsOneWidget);
    expect(find.text('Xác nhận bàn giao'), findsNothing);
    await tester.pumpWidget(const SizedBox());
    missing.dio.close();
    final api = HandoverApi(handoverContract())..refusal = 404;
    await openPage(tester, api);
    final agreement = find.byKey(const ValueKey('handover-agreement'));
    await tester.ensureVisible(agreement);
    await tester.tap(agreement);
    await tester.pump();
    final button = find.byKey(const ValueKey('confirm-handover'));
    await tester.ensureVisible(button);
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(
      find.textContaining('chức năng xác nhận bàn giao trên máy chủ'),
      findsOneWidget,
    );
    expect(find.text('Đã xác nhận nhận thiết bị'), findsNothing);
    expect(tester.widget<CheckboxListTile>(agreement).value, isFalse);
    await tester.pumpWidget(const SizedBox());
    api.dio.close();
  });
}
