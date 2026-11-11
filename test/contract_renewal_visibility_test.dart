import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:rentcam/features/contract/data/contract_detail_data.dart';
import 'package:rentcam/features/contract/data/contract_list_repository.dart';
import 'package:rentcam/features/contract/data/repositories/contract_repository.dart';
import 'package:rentcam/features/contract/domain/models/contract_return_deadline.dart';
import 'package:rentcam/features/contract/domain/models/contract_summary_model.dart';
import 'package:rentcam/features/contract/presentation/contract_page.dart';
import 'package:rentcam/features/contract/presentation/list/bloc/contract_list_bloc.dart';
import 'package:rentcam/features/contract/presentation/list/bloc/contract_list_event.dart';
import 'package:rentcam/features/contract/presentation/list/contract_list_page.dart';
import 'package:rentcam/features/contract/presentation/renewal/contract_renewal_page.dart';
import 'package:rentcam/features/contract/services/contract_pdf_service.dart';

import 'contract_handover_test.dart' show fixture;
import 'helpers/catalog_image_stub.dart';

Map<String, dynamic> _response() => {
  ...fixture(status: 'DANG_THUE'),
  'thoiGianServer': '2026-11-06T02:00:00Z',
  'thoiGianTraDuKien': '2026-11-10T09:00:00',
  'coTheYeuCauGiaHan': true,
  'daDongYDieuKhoan': true,
  'phienBanDieuKhoan': '2026-11-02',
  'phuLuc': <Map<String, dynamic>>[],
  // Older detail responses can omit handover timestamps/images even though
  // the backend explicitly permits entering the renewal preview.
  'chiTiet': [
    {'maChiTietHopDong': 'CT1', 'maThietBi': 'TB1', 'maDongMay': 'DM1'},
  ],
};

ContractModel _model(Map<String, dynamic> row) =>
    ContractDetailData.fromJson(row, 'HDTEST').contract;

bool _canRenew(ContractModel model) =>
    model.returnDeadline.canRequestExtensionAt(model.receivedAtUtc!);

class _Repository extends ContractRepository {
  final Map<String, dynamic> row;
  _Repository(this.row);
  @override
  Future<Map<String, dynamic>> getContractById(String id) async => row;
}

class _ListRepository extends ContractListRepository {
  final ContractModel model;
  _ListRepository(this.model);
  @override
  Future<List<ContractSummaryModel>> getContracts() async => [
    ContractSummaryModel(
      id: model.contractId,
      status: ContractStatus.active,
      originalStatus: model.status,
      imagePath: '',
      deviceName: model.deviceName,
      packageInfo: '',
      pickupDate: model.pickupDate,
      returnDate: model.effectiveReturnDate,
      branchName: model.branchName,
      totalAmount: model.totalAmount,
      returnDeadline: model.returnDeadline,
    ),
  ];
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('backend-permitted renewal does not require return reminder evidence', () {
    final model = _model(_response());
    expect(model.returnDeadline.needsReturn, isFalse);
    expect(
      model.returnDeadline.warningAt(model.receivedAtUtc!),
      ReturnDeadlineWarning.none,
    );
    expect(_canRenew(model), isTrue);
  });

  for (final version in ['2026-11-02', '2026-10-20', '1.0']) {
    test('omitted permission uses accepted backend-compatible terms $version', () {
      final row = _response()..remove('coTheYeuCauGiaHan');
      row['phienBanDieuKhoan'] = version;
      expect(_canRenew(_model(row)), isTrue);
    });
  }

  test('explicit backend denial is preserved even with compatible terms', () {
    final row = _response()..['coTheYeuCauGiaHan'] = false;
    expect(_canRenew(_model(row)), isFalse);
  });

  for (final terms in [null, 'unknown']) {
    test('omitted permission never invents acceptance for terms $terms', () {
      final row = _response()..remove('coTheYeuCauGiaHan');
      row['phienBanDieuKhoan'] = terms;
      expect(_canRenew(_model(row)), isFalse);
    });
  }

  test('unaccepted compatible terms cannot authorize a legacy response', () {
    final row = _response()..remove('coTheYeuCauGiaHan');
    row['daDongYDieuKhoan'] = false;
    expect(_canRenew(_model(row)), isFalse);
  });

  for (final status in ['CHO_XAC_NHAN', 'CHO_KY']) {
    test('$status keeps new renewal blocked without changing the due date', () {
      final row = _response()
        ..['phuLuc'] = [
          {'trangThai': status, 'thoiHanTraMoi': '2026-11-12T09:00:00'},
        ];
      final model = _model(row);
      expect(model.effectiveReturnDate, DateTime(2026, 11, 10, 9));
      expect(_canRenew(model), isFalse);
    });
  }

  test('actual return blocks renewal even if a stale permission is true', () {
    final row = _response();
    (row['chiTiet'] as List).single['ngayNhanThucTe'] = '2026-11-06T08:00:00';
    expect(_canRenew(_model(row)), isFalse);
  });

  for (final server in ['2026-11-09T02:00:00.000001Z', '2026-11-10T02:00:01Z']) {
    test('cutoff still blocks renewal at server time $server', () {
      final row = _response()..['thoiGianServer'] = server;
      expect(_canRenew(_model(row)), isFalse);
    });
  }

  for (final allowed in [true, null]) {
    testWidgets('detail opens existing renewal screen with permission $allowed', (
      tester,
    ) async {
      final row = _response();
      if (allowed == null) row.remove('coTheYeuCauGiaHan');
      final repository = _Repository(row);
      final router = GoRouter(
        initialLocation: '/contract/HDTEST',
        routes: [
          GoRoute(
            path: '/contract/renewal',
            builder: (_, state) => ContractRenewalPage(
              contract: state.extra! as ContractModel,
              repository: repository,
            ),
          ),
          GoRoute(
            path: '/contract/:id',
            builder: (_, _) => ContractPage(
              contractId: 'HDTEST',
              repository: repository,
              imageRepository: NoModelImages(),
            ),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      await tester.pumpAndSettle();
      expect(find.text('Gia hạn thuê'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('contract-primary-action')));
      await tester.pumpAndSettle();
      expect(find.byType(ContractRenewalPage), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('list keeps renewal visible without optional handover evidence', (
    tester,
  ) async {
    final bloc = ContractListBloc(repository: _ListRepository(_model(_response())))
      ..add(LoadContracts());
    await tester.pumpWidget(
      MaterialApp(
        home: BlocProvider.value(value: bloc, child: const ContractListView()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Gia hạn'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    await tester.runAsync(bloc.close);
  });

  testWidgets('backend refusal reason is visible in contract details', (tester) async {
    const reason = 'Cần cửa hàng kiểm tra điều khoản/bằng chứng đã ký trước khi báo giá gia hạn.';
    final row = _response()
      ..['coTheYeuCauGiaHan'] = false
      ..['lyDoKhongTheGiaHan'] = reason;
    await tester.pumpWidget(
      MaterialApp(
        home: ContractPage(
          contractId: 'HDTEST',
          repository: _Repository(row),
          imageRepository: NoModelImages(),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Gia hạn thuê'), findsNothing);
    expect(find.text(reason), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
}
