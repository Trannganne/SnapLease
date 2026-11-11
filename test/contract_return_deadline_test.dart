import 'helpers/catalog_image_stub.dart';
import 'dart:async';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:rentcam/core/storage/token_storage.dart';
import 'package:rentcam/core/theme/app_theme.dart';
import 'package:rentcam/features/contract/data/contract_detail_data.dart';
import 'package:rentcam/features/contract/data/contract_list_repository.dart';
import 'package:rentcam/features/contract/data/repositories/contract_repository.dart';
import 'package:rentcam/features/contract/domain/models/contract_return_deadline.dart';
import 'package:rentcam/features/contract/domain/models/contract_summary_model.dart';
import 'package:rentcam/features/contract/presentation/bloc/contract_detail_cubit.dart';
import 'package:rentcam/features/contract/presentation/bloc/contract_return_deadline_cubit.dart';
import 'package:rentcam/features/contract/presentation/contract_page.dart';
import 'package:rentcam/features/contract/presentation/list/bloc/contract_list_bloc.dart';
import 'package:rentcam/features/contract/presentation/list/bloc/contract_list_event.dart';
import 'package:rentcam/features/contract/presentation/list/contract_list_page.dart';
import 'package:rentcam/features/contract/presentation/widgets/contract_return_warning.dart';
import 'package:rentcam/features/contract/services/contract_pdf_service.dart';
import 'package:rentcam/features/notification/domain/models/notification_item_model.dart';
import 'package:rentcam/features/notification/presentation/models/notification_detail_view_data.dart';

import 'contract_handover_test.dart' show fixture;

Map<String, dynamic> _response({
  String status = 'DANG_THUE',
  String due = '2026-11-01T18:30:00',
  String server = '2026-11-02T02:00:00Z',
  bool returned = false,
}) => {
  ...fixture(status: status),
  'thoiGianBanGiao': '2026-10-30T09:00:00',
  'thoiGianTraDuKien': due,
  'thoiHanTraHieuLuc': due,
  'thoiGianServer': server,
  'coTheYeuCauGiaHan': false,
  'phuLuc': <Map<String, dynamic>>[],
  'chiNhanh': {'tenCuaHang': 'Chi nhánh kiểm thử'},
  'chiTiet': [
    {
      'maChiTietHopDong': 'CT1',
      'maThietBi': 'TB1',
      'maDongMay': 'DM1',
      'ngayGiaoThucTe': '2026-10-30T09:05:00',
      'ngayNhanThucTe': returned ? '2026-11-01T18:00:00' : null,
    },
  ],
};

ContractModel _model(Map<String, dynamic> row) =>
    ContractDetailData.fromJson(row, 'HDTEST').contract;

ReturnDeadlineWarning _warning(ContractModel model) =>
    model.returnDeadline.warningAt(model.receivedAtUtc!);

Map<String, dynamic> _extension(String status) => {
  'maPhuLuc': 'PLTEST',
  'maHopDong': 'HDTEST',
  'trangThai': status,
  'ngayLap': '2026-10-31T01:00:00Z',
  'thoiHanTraMoi': '2026-11-04T18:30:00',
};

class _Repository extends ContractRepository {
  Map<String, dynamic> row;
  Completer<Map<String, dynamic>>? pending;
  _Repository(this.row);
  @override
  Future<Map<String, dynamic>> getContractById(String id) async =>
      pending == null ? row : pending!.future;
  @override
  Future<List<int>> getHandoverImage(String url) async =>
      throw StateError('Synthetic image unavailable');
}

class _ListRepository extends ContractListRepository {
  List<ContractSummaryModel> rows = [];
  Completer<List<ContractSummaryModel>>? pending;
  @override
  Future<List<ContractSummaryModel>> getContracts() async =>
      pending == null ? rows : pending!.future;
}

ContractSummaryModel _summary(ContractModel model) => ContractSummaryModel(
  id: model.contractId,
  status: ContractStatus.active,
  originalStatus: model.status,
  imagePath: '',
  deviceName: 'Canon EOS R6 Mark II',
  packageInfo: 'Thuê thiết bị',
  pickupDate: model.pickupDate,
  returnDate: model.effectiveReturnDate,
  branchName: model.branchName,
  totalAmount: model.rentalTotal,
  returnDeadline: model.returnDeadline,
);

Future<void> _flush() async {
  for (var i = 0; i < 8; i++) {
    await Future<void>.delayed(Duration.zero);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    TokenStorage.sessionCleanups.clear();
    TokenStorage.beforeSessionChange = null;
    await TokenStorage.saveToken('synthetic-A', accountId: 'ACCOUNT-A');
  });
  tearDown(() {
    TokenStorage.sessionCleanups.clear();
    TokenStorage.beforeSessionChange = null;
  });

  group('Return deadline policy', () {
    for (final item in [
      ('2026-10-31T11:29:59Z', ReturnDeadlineWarning.none),
      ('2026-10-31T11:30:00Z', ReturnDeadlineWarning.dueSoon),
      ('2026-11-01T10:30:00Z', ReturnDeadlineWarning.dueSoon),
      ('2026-11-01T11:30:00Z', ReturnDeadlineWarning.dueSoon),
      ('2026-11-01T11:30:00.000001Z', ReturnDeadlineWarning.overdue),
      ('2026-11-02T02:00:00Z', ReturnDeadlineWarning.overdue),
    ]) {
      test('server time ${item.$1} gives ${item.$2}', () {
        final model = _model(_response(server: item.$1));
        expect(_warning(model), item.$2);
        expect(model.status, 'DANG_THUE');
        expect(model.lateReturn, isNull);
      });
    }

    test('effective backend deadline overrides the original schedule', () {
      final row = _response()..['thoiHanTraHieuLuc'] = '2026-11-04T18:30:00';
      final model = _model(row);
      expect(model.returnDate, DateTime(2026, 11, 1, 18, 30));
      expect(model.effectiveReturnDate, DateTime(2026, 11, 4, 18, 30));
      expect(_warning(model), ReturnDeadlineWarning.none);
      expect(model.copyWith().effectiveReturnDate, model.effectiveReturnDate);
    });

    for (final status in ['DA_HIEU_LUC', 'DA_XAC_NHAN']) {
      test(
        '$status supplement extends the deadline when legacy response omits effective field',
        () {
          final row = _response()..remove('thoiHanTraHieuLuc');
          row['phuLuc'] = [_extension(status)];
          final model = _model(row);
          expect(model.effectiveReturnDate, DateTime(2026, 11, 4, 18, 30));
          expect(_warning(model), ReturnDeadlineWarning.none);
        },
      );
    }

    for (final status in [
      'CHO_XAC_NHAN',
      'CHO_KY',
      'TU_CHOI',
      'HET_HAN_KY',
      'DA_HUY',
    ]) {
      test('$status never postpones the deadline', () {
        final row = _response()..['phuLuc'] = [_extension(status)];
        final model = _model(row);
        expect(model.effectiveReturnDate, DateTime(2026, 11, 1, 18, 30));
        expect(_warning(model), ReturnDeadlineWarning.overdue);
      });
    }

    for (final status in [
      'CHO_HOAN_TRA',
      'HOAN_THANH',
      'DA_HUY',
      'CHO_BAN_GIAO',
      'CHO_KY',
      'DA_KY',
      'UNKNOWN',
    ]) {
      test('$status suppresses overdue reminders even if old dates remain', () {
        expect(
          _warning(_model(_response(status: status))),
          ReturnDeadlineWarning.none,
        );
      });
    }

    test(
      'all devices received suppresses warnings even with stale DANG_THUE',
      () {
        final model = _model(_response(returned: true));
        expect(_warning(model), ReturnDeadlineWarning.none);
        expect(
          model.returnDeadline.canRequestExtensionAt(model.receivedAtUtc!),
          isFalse,
        );
      },
    );

    test(
      'a partial return still warns for the outstanding handed-over device',
      () {
        final row = _response(returned: true);
        (row['chiTiet'] as List).add({
          'maChiTietHopDong': 'CT2',
          'maThietBi': 'TB2',
          'maDongMay': 'DM1',
          'ngayGiaoThucTe': '2026-10-30T09:05:00',
          'ngayNhanThucTe': null,
        });
        expect(_warning(_model(row)), ReturnDeadlineWarning.overdue);
      },
    );

    test(
      'missing handover evidence never invents a customer return obligation',
      () {
        final row = _response();
        (row['chiTiet'] as List).single['ngayGiaoThucTe'] = null;
        expect(_warning(_model(row)), ReturnDeadlineWarning.none);
        row['chiTiet'] = [];
        expect(_warning(_model(row)), ReturnDeadlineWarning.none);
      },
    );

    test(
      'offset and UTC deadlines are compared as instants, wall time as Vietnam',
      () {
        for (final due in [
          '2026-11-01T18:30:00',
          '2026-11-01T18:30:00+07:00',
          '2026-11-01T11:30:00Z',
          '2026-11-01T06:30:00-05:00',
        ]) {
          final model = _model(
            _response(due: due, server: '2026-11-01T11:30:00Z'),
          );
          expect(
            model.returnDeadline.dueUtc,
            DateTime.utc(2026, 11, 1, 11, 30),
          );
          expect(model.returnDeadline.vietnamDue.hour, 18);
          expect(_warning(model), ReturnDeadlineWarning.dueSoon);
        }
      },
    );

    test(
      'server UTC without Z stays UTC and does not depend on device timezone',
      () {
        final model = _model(_response(server: '2026-11-01T11:30:00'));
        expect(model.serverTimeUtc, DateTime.utc(2026, 11, 1, 11, 30));
        expect(_warning(model), ReturnDeadlineWarning.dueSoon);
      },
    );

    test(
      'server clock advances from receipt and is not replaced by a skewed device clock',
      () {
        final received = DateTime.utc(2040, 1, 1);
        final deadline = ContractReturnDeadline(
          contractId: 'HDTEST',
          status: 'DANG_THUE',
          due: DateTime(2026, 11, 1, 18, 30),
          receivedAtUtc: received,
          serverTimeUtc: DateTime.utc(2026, 11, 1, 11, 29),
          hasOutstandingDevices: true,
        );
        expect(deadline.warningAt(received), ReturnDeadlineWarning.dueSoon);
        expect(
          deadline.warningAt(received.add(const Duration(minutes: 2))),
          ReturnDeadlineWarning.overdue,
        );
      },
    );

    test(
      'missing server time uses the device instant without changing rental wall time',
      () {
        final row = _response()..remove('thoiGianServer');
        final deadline = _model(row).returnDeadline;
        expect(
          deadline.warningAt(DateTime.utc(2026, 11, 1, 11, 30)),
          ReturnDeadlineWarning.dueSoon,
        );
        expect(
          deadline.warningAt(DateTime.utc(2026, 11, 1, 11, 31)),
          ReturnDeadlineWarning.overdue,
        );
      },
    );

    test(
      'extension button respects backend permission, cutoff and pending request',
      () {
        final row = _response(server: '2026-10-31T11:30:00Z');
        var model = _model(row);
        expect(
          model.returnDeadline.canRequestExtensionAt(model.receivedAtUtc!),
          isFalse,
        );
        row['coTheYeuCauGiaHan'] = true;
        model = _model(row);
        expect(
          model.returnDeadline.canRequestExtensionAt(model.receivedAtUtc!),
          isTrue,
        );
        expect(
          model.returnDeadline.canRequestExtensionAt(
            model.receivedAtUtc!.add(const Duration(microseconds: 1)),
          ),
          isFalse,
        );
        row['phuLuc'] = [_extension('CHO_XAC_NHAN')];
        model = _model(row);
        expect(
          model.returnDeadline.canRequestExtensionAt(model.receivedAtUtc!),
          isFalse,
        );
      },
    );
  });

  testWidgets(
    'open screen transitions at 24 hours and just after the exact deadline',
    (tester) async {
      var clock = DateTime.utc(2026, 10, 31, 10, 30);
      final deadline = ContractReturnDeadline(
        contractId: 'HDTEST',
        status: 'DANG_THUE',
        due: DateTime(2026, 11, 1, 18, 30),
        receivedAtUtc: clock,
        serverTimeUtc: clock,
        hasOutstandingDevices: true,
      );
      final cubit = ContractReturnDeadlineCubit(deadline, clock: () => clock);
      expect(cubit.state, ReturnDeadlineWarning.none);
      clock = clock.add(const Duration(hours: 1));
      await tester.pump(const Duration(hours: 1));
      expect(cubit.state, ReturnDeadlineWarning.dueSoon);
      clock = clock.add(const Duration(hours: 24));
      await tester.pump(const Duration(hours: 24));
      expect(cubit.state, ReturnDeadlineWarning.dueSoon);
      clock = clock.add(const Duration(microseconds: 1));
      await tester.pump(const Duration(microseconds: 1));
      expect(cubit.state, ReturnDeadlineWarning.overdue);
      await cubit.close();
    },
  );

  test(
    'list uses fresh detail status, deadline and return evidence; only GET requests',
    () async {
      final row = _response();
      final paths = <String>[];
      final dio =
          Dio()
            ..interceptors.add(
              InterceptorsWrapper(
                onRequest: (request, handler) {
                  paths.add(request.path);
                  expect(request.method, 'GET');
                  handler.resolve(
                    Response(
                      requestOptions: request,
                      statusCode: 200,
                      data:
                          request.path.endsWith('/cua-toi')
                              ? [row]
                              : {...row, 'trangThai': 'CHO_HOAN_TRA'},
                    ),
                  );
                },
              ),
            );
      addTearDown(dio.close);
      final rows = await ContractListRepository(dio: dio).getContracts();
      expect(rows.single.originalStatus, 'CHO_HOAN_TRA');
      expect(
        rows.single.returnDeadline!.warningAt(DateTime.now()),
        ReturnDeadlineWarning.none,
      );
      expect(paths, ['/api/hop-dong/cua-toi', '/api/hop-dong/HDTEST']);
    },
  );

  test(
    'detail refresh removes warning after extension activation, receipt and completion',
    () async {
      final repo = _Repository(_response());
      final cubit = ContractDetailCubit(contractId: 'HDTEST', repository: repo);
      addTearDown(cubit.close);
      await cubit.load();
      expect(
        _warning(cubit.state.data!.contract),
        ReturnDeadlineWarning.overdue,
      );
      repo.row = _response()..['thoiHanTraHieuLuc'] = '2026-11-04T18:30:00';
      await cubit.load(force: true);
      expect(_warning(cubit.state.data!.contract), ReturnDeadlineWarning.none);
      repo.row = _response(status: 'CHO_HOAN_TRA', returned: true);
      await cubit.load(force: true);
      expect(_warning(cubit.state.data!.contract), ReturnDeadlineWarning.none);
      repo.row = _response(status: 'HOAN_THANH', returned: true);
      await cubit.load(force: true);
      expect(_warning(cubit.state.data!.contract), ReturnDeadlineWarning.none);
    },
  );

  test(
    'session switch clears old warnings before cleanup finishes; late details stay discarded',
    () async {
      final repo = _Repository(_response());
      final cubit = ContractDetailCubit(contractId: 'HDTEST', repository: repo);
      addTearDown(cubit.close);
      await cubit.load();
      repo.pending = Completer<Map<String, dynamic>>();
      final loading = cubit.load(force: true);
      final cleanup = Completer<void>();
      TokenStorage.beforeSessionChange = () => cleanup.future;
      final change = TokenStorage.saveToken(
        'synthetic-B',
        accountId: 'ACCOUNT-B',
      );
      expect(cubit.state.data, isNull);
      cleanup.complete();
      await change;
      repo.pending!.complete(_response());
      await loading;
      expect(cubit.state.data, isNull);
    },
  );

  test(
    'session switch clears list warnings and ignores the old in-flight account response',
    () async {
      final repo = _ListRepository()..rows = [_summary(_model(_response()))];
      final bloc = ContractListBloc(repository: repo)..add(LoadContracts());
      addTearDown(bloc.close);
      await _flush();
      expect(bloc.state.allContracts.length, 1);
      repo.pending = Completer<List<ContractSummaryModel>>();
      bloc.add(LoadContracts());
      await _flush();
      final old = repo.pending!;
      final cleanup = Completer<void>();
      TokenStorage.beforeSessionChange = () => cleanup.future;
      final change = TokenStorage.saveToken(
        'synthetic-B',
        accountId: 'ACCOUNT-B',
      );
      await _flush();
      expect(bloc.state.allContracts, isEmpty);
      repo.pending = null;
      repo.rows = [];
      cleanup.complete();
      await change;
      await _flush();
      old.complete([_summary(_model(_response()))]);
      await _flush();
      expect(bloc.state.allContracts, isEmpty);
    },
  );

  testWidgets(
    'warning is readable at narrow width with large text and no duplicate after rebuild',
    (tester) async {
      tester.view.physicalSize = const Size(320, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final model = _model(_response());
      Widget page() => MaterialApp(
        theme: AppTheme.darkTheme,
        builder:
            (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: const TextScaler.linear(1.8)),
              child: child!,
            ),
        home: Scaffold(
          body: SingleChildScrollView(
            child: ContractReturnWarning(
              deadline: model.returnDeadline,
              branchName: model.branchName,
            ),
          ),
        ),
      );
      await tester.pumpWidget(page());
      expect(find.text('Quá hạn trả thiết bị'), findsOneWidget);
      expect(find.textContaining('18:30 01/11/2026'), findsOneWidget);
      await tester.pumpWidget(page());
      expect(
        find.byKey(const ValueKey('return-warning-HDTEST')),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'contract card keeps business badge and shows overdue guidance without renewal',
    (tester) async {
      final repo = _ListRepository()..rows = [_summary(_model(_response()))];
      final bloc = ContractListBloc(repository: repo)..add(LoadContracts());
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: BlocProvider.value(
            value: bloc,
            child: const ContractListView(),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 150));
      expect(find.text('Đang thuê'), findsWidgets);
      expect(find.text('Quá hạn trả thiết bị'), findsOneWidget);
      expect(find.text('Gia hạn'), findsNothing);
      await tester.pumpWidget(const SizedBox());
      await tester.runAsync(bloc.close);
    },
  );

  testWidgets(
    'contract detail shows return guidance and never displays unconfirmed fee as a debt',
    (tester) async {
      final row =
          _response()
            ..['tienTraTre'] = {
              'apDungChinhSachMoi': true,
              'laDuKien': true,
              'tongTien': 987654321,
            };
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: ContractPage(
            imageRepository: NoModelImages(),
            contractId: 'HDTEST',
            repository: _Repository(row),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 150));
      expect(find.text('Quá hạn trả thiết bị'), findsOneWidget);
      expect(
        find.textContaining('để nhân viên xác nhận nhận trả.'),
        findsOneWidget,
      );
      expect(find.textContaining('987654321'), findsNothing);
      expect(find.text('Gia hạn thuê'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'only finalized backend TRA_TRE charges are displayed as confirmed fees',
    (tester) async {
      final row = _response(status: 'CHO_HOAN_TRA', returned: true)
        ..['quyetToan'] = {
          'schemaVersion': 3,
          'maHopDong': 'HDTEST',
          'trangThaiHopDong': 'CHO_HOAN_TRA',
          'trangThaiQuyetToan': 'DA_CHOT',
          'maQuyetToan': 'QTTEST',
          'phienBan': 1,
          'maBamQuyetToan': 'a' * 64,
          'nghiaVu': [
            {'id': 'LINE', 'loai': 'TRA_TRE', 'soTien': 123456.78},
          ],
        };
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: ContractPage(
            imageRepository: NoModelImages(),
            contractId: 'HDTEST',
            repository: _Repository(row),
          ),
        ),
      );
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 150));
      expect(find.text('Phí trả trễ đã chốt'), findsOneWidget);
      expect(find.textContaining('123.456,78'), findsOneWidget);
      expect(find.text('Quá hạn trả thiết bị'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets('notice without contract data never invents a return time', (
    tester,
  ) async {
    late NotificationDetailViewData view;
    final item = NotificationItemModel(
      id: 'NOTICE',
      rawType: 'HOP_DONG',
      title: 'Sắp đến hạn trả',
      content: 'Xem hợp đồng.',
      sentAt: DateTime.utc(2026, 11, 2),
      isRead: true,
      eventCode: 'RETURN_DUE_24H',
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) {
            view = NotificationDetailViewData.from(
              context: context,
              item: item,
            );
            return const SizedBox();
          },
        ),
      ),
    );
    expect(view.warningTime, isNull);
    expect(view.isOverdue, isFalse);
    await tester.pumpWidget(const SizedBox());
  });

  for (final status in ['DANG_THUE', 'CHO_HOAN_TRA', 'HOAN_THANH']) {
    testWidgets(
      'existing RETURN_OVERDUE notice resolves from current $status data',
      (tester) async {
        late NotificationDetailViewData view;
        final model = _model(_response(status: status));
        final item = NotificationItemModel(
          id: 'NOTICE',
          rawType: 'HOP_DONG',
          title: 'Đã quá hạn trả',
          content: 'Xem hợp đồng.',
          sentAt: DateTime.utc(2026, 11, 2),
          isRead: true,
          eventCode: 'RETURN_OVERDUE',
          targetType: NotificationTargetType.contract,
          targetId: 'HDTEST',
        );
        await tester.pumpWidget(
          MaterialApp(
            home: Builder(
              builder: (context) {
                view = NotificationDetailViewData.from(
                  context: context,
                  item: item,
                  contract: model,
                );
                return const SizedBox();
              },
            ),
          ),
        );
        expect(view.isOverdue, status == 'DANG_THUE');
        expect(view.warningTime == null, status != 'DANG_THUE');
        await tester.pumpWidget(const SizedBox());
      },
    );
  }
}
