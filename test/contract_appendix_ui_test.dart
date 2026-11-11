import 'dart:convert';
import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:rentcam/core/formatters/app_money_formatter.dart';
import 'package:rentcam/core/network/api_client.dart';
import 'package:rentcam/core/storage/token_storage.dart';
import 'package:rentcam/core/theme/app_theme.dart';
import 'package:rentcam/features/contract/data/contract_detail_data.dart';
import 'package:rentcam/features/contract/data/repositories/contract_repository.dart';
import 'package:rentcam/features/contract/domain/models/extension_models.dart';
import 'package:rentcam/features/contract/presentation/contract_page.dart';
import 'package:rentcam/features/contract/presentation/renewal/contract_renewal_page.dart';
import 'package:rentcam/features/contract/presentation/widgets/contract_extension_card.dart';
import 'package:rentcam/features/contract/presentation/widgets/contract_section_card.dart';
import 'package:rentcam/features/contract/services/contract_pdf_service.dart';
import 'contract_handover_test.dart' show fixture;
import 'helpers/catalog_image_stub.dart';

const _policy = 'POLICY_MUST_STAY_OUT_OF_DIALOG: tiền cọc, hủy trước bàn giao, không nhận sau giờ hẹn, trả trễ.';
final _pdf = Uint8List.fromList(utf8.encode('%PDF-1.4\nSTORED_APPENDIX_BYTES'));

Map<String, dynamic> _appendix(String status, {String id = 'PL1'}) => {
  'maPhuLuc': id,
  'maHopDong': 'HDTEST',
  'trangThai': status,
  'ngayLap': id == 'PL1' ? '2026-11-06T01:00:00Z' : '2026-11-07T01:00:00Z',
  'hieuLucTu': '2026-11-10T09:15:00',
  'thoiHanTraMoi': '2026-11-12T10:15:00',
  'chiPhiPhatSinh': 99999999,
  'hanKyUtc': '2026-11-06T05:00:00Z',
  'lyDoGiaHan': 'Cần thêm thời gian chụp ảnh',
  'ghiChu': 'Cửa hàng đã kiểm tra lịch thiết bị',
  'maBamTepPdf': 'STORED_PDF_HASH',
  'noiDungJson': jsonEncode({
    'MaPhuLuc': id,
    'MaHopDong': 'HDTEST',
    'HieuLucTu': '2026-11-10T09:15:00',
    'ThoiHanTraMoi': '2026-11-12T10:15:00',
    'ChiPhiPhatSinh': 123456.75,
    'soNgay': 3,
    'thanhToan': 'Quyết toán khi trả máy',
    'dieuKhoan': [_policy],
  }),
};

Map<String, dynamic> _response(List<Map<String, dynamic>> rows, {String status = 'DANG_THUE'}) => {
  ...fixture(status: status),
  'thoiGianTraDuKien': '2026-11-10T09:15:00',
  'thoiGianServer': '2026-11-06T02:00:00Z',
  'coTheYeuCauGiaHan': status == 'DANG_THUE',
  'phuLuc': rows,
};

class _Repository extends ContractRepository {
  final Map<String, dynamic> row;
  final pdfIds = <String>[];
  _Repository(this.row);
  @override
  Future<Map<String, dynamic>> getContractById(String id) async => row;
  @override
  Future<Uint8List> loadAppendixPdf(String id) async {
    pdfIds.add(id);
    return _pdf;
  }
  @override
  Future<List<int>> getHandoverImage(String url) async => throw StateError('Offline');
}

Future<void> _pump(WidgetTester tester) async {
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

void main() {
  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await TokenStorage.saveToken('synthetic-appendix-ui', accountId: 'OFFLINE');
  });

  test('consent reads frozen PDF agreement instead of mutable DTO fee', () {
    final agreement = AppendixAgreement.fromJson(_appendix('CHO_KY'));
    expect(agreement.previousReturn, DateTime(2026, 11, 10, 9, 15));
    expect(agreement.newReturn, DateTime(2026, 11, 12, 10, 15));
    expect(agreement.days, 3);
    expect(agreement.fee, 123456.75);
    expect(agreement.payment, 'Quyết toán khi trả máy');
  });

  test('consent rejects a different appendix or missing agreed amount', () {
    final wrongId = _appendix('CHO_KY')..['maPhuLuc'] = 'OTHER';
    expect(() => AppendixAgreement.fromJson(wrongId), throwsFormatException);
    final row = _appendix('CHO_KY');
    final snapshot = jsonDecode(row['noiDungJson'] as String) as Map;
    snapshot.remove('ChiPhiPhatSinh');
    row['noiDungJson'] = jsonEncode(snapshot);
    expect(() => AppendixAgreement.fromJson(row), throwsFormatException);
  });

  test('effective card keeps original reason and separate staff notes', () {
    final summary = ExtensionSummary.fromJson(_appendix('DA_HIEU_LUC'));
    expect(summary.reason, 'Cần thêm thời gian chụp ảnh');
    expect(summary.notes, 'Cửa hàng đã kiểm tra lịch thiết bị');
  });

  for (final compact in [false, true]) {
    testWidgets('consent is concise and closing never requests OTP; compact=$compact', (tester) async {
      tester.view.physicalSize = Size(compact ? 320 : 390, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final repo = _Repository(_response([_appendix('CHO_KY')]));
      final calls = <String>[];
      final interceptor = InterceptorsWrapper(onRequest: (request, handler) {
        calls.add(request.path);
        handler.reject(DioException(requestOptions: request));
      });
      ApiClient.instance.interceptors.add(interceptor);
      addTearDown(() => ApiClient.instance.interceptors.remove(interceptor));
      final router = _signingRouter(repo);
      addTearDown(router.dispose);
      await tester.pumpWidget(MaterialApp.router(
        routerConfig: router,
      ));
      await _openConsent(tester);
      final dialog = find.byType(AlertDialog);
      expect(find.descendant(of: dialog, matching: find.text('Xác nhận ký phụ lục gia hạn')), findsOneWidget);
      for (final text in [
        'Hạn trả hiện tại', 'Hạn trả mới', '3 ngày',
        '10/11/2026 09:15', '12/11/2026 10:15',
        'Quyết toán khi trả máy', const AppMoneyFormatter().format(123456.75),
        'Phụ lục gia hạn là một phần không tách rời của hợp đồng thuê. Phụ lục có hiệu lực sau khi khách hàng xác nhận OTP thành công.',
      ]) {
        expect(find.descendant(of: dialog, matching: find.text(text)), findsOneWidget);
      }
      expect(find.descendant(of: dialog, matching: find.textContaining('POLICY_MUST_STAY_OUT')), findsNothing);
      expect(find.descendant(of: dialog, matching: find.text(const AppMoneyFormatter().format(99999999))), findsNothing);
      expect(calls, isEmpty);
      await tester.tap(find.descendant(of: dialog, matching: find.text('Đóng')));
      await _pump(tester);
      expect(find.byType(AlertDialog), findsNothing);
      expect(calls, isEmpty);
      expect(repo.pdfIds, ['PL1']);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('accepting the reviewed appendix keeps the existing OTP flow', (tester) async {
    final row = _appendix('CHO_KY');
    final repo = _Repository(_response([row]));
    final calls = <String>[];
    final interceptor = InterceptorsWrapper(onRequest: (request, handler) {
      calls.add('${request.method} ${request.path}');
      final data = request.method == 'GET' ? row : {
        'maBamNoiDung': 'UNCHANGED_CONTENT_HASH',
        'maXacNhan': 'OFFLINE-CONFIRMATION',
        'hetHanLuc': '2099-11-06T03:00:00Z',
      };
      handler.resolve(Response(requestOptions: request, statusCode: 200, data: data));
    });
    ApiClient.instance.interceptors.add(interceptor);
    addTearDown(() => ApiClient.instance.interceptors.remove(interceptor));
    final router = _signingRouter(repo);
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await _openConsent(tester);
    expect(calls, isEmpty);
    await tester.tap(find.text('Đồng ý và nhận OTP'));
    await _pump(tester);
    await _pump(tester);
    expect(calls, ['GET /api/gia-han/PL1', 'POST /api/gia-han/PL1/yeu-cau-ky']);
    expect(find.text('Xác nhận mã OTP'), findsOneWidget);
    expect(row['maBamTepPdf'], 'STORED_PDF_HASH');
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  for (final selectedEffective in [true, false]) {
    testWidgets('blocked page highlights effective appendix and opens its PDF; selected=$selectedEffective', (tester) async {
      final repo = _Repository(_response([
        _appendix('DA_HIEU_LUC'),
        if (!selectedEffective) _appendix('TU_CHOI', id: 'PL2'),
      ], status: 'HOAN_THANH'));
      String? viewed;
      final router = GoRouter(routes: [
        GoRoute(path: '/', builder: (_, _) => ContractRenewalPage(
          contract: ContractDetailData.fromJson(repo.row, 'HDTEST').contract,
          repository: repo,
        )),
        GoRoute(path: '/contract/appendix/:id/pdf', builder: (_, state) {
          viewed = state.pathParameters['id'];
          expect((state.extra! as ContractModel).contractId, 'HDTEST');
          return const Scaffold(body: Text('Existing PDF route'));
        }),
      ]);
      addTearDown(router.dispose);
      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      await _pump(tester);
      final notice = find.byKey(const ValueKey('renewal-notice'));
      expect(find.descendant(of: notice, matching: find.text('Không thể tiếp tục gia hạn')), findsOneWidget);
      expect(find.descendant(of: notice, matching: find.textContaining('Trạng thái hợp đồng hiện tại không cho phép gia hạn.')), findsOneWidget);
      final card = find.widgetWithText(ContractExtensionCard, 'Gia hạn đã có hiệu lực');
      expect(tester.getTopLeft(card).dy, greaterThan(tester.getTopLeft(notice).dy));
      if (!selectedEffective) {
        expect(tester.getTopLeft(card).dy, lessThan(tester.getTopLeft(find.widgetWithText(ContractExtensionCard, 'Gia hạn bị từ chối')).dy));
      }
      final pdfAction = find.byKey(const ValueKey('appendix-pdf-PL1'));
      await tester.ensureVisible(pdfAction);
      await tester.tap(pdfAction);
      await _pump(tester);
      expect(viewed, 'PL1');
      expect(find.text('Existing PDF route'), findsOneWidget);
      expect(repo.pdfIds, isEmpty);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('contract detail effective card opens the existing PDF route', (tester) async {
    final repo = _Repository(_response([_appendix('DA_HIEU_LUC')]));
    String? viewed;
    final router = GoRouter(routes: [
      GoRoute(path: '/', builder: (_, _) => ContractPage(
        contractId: 'HDTEST', repository: repo, imageRepository: NoModelImages(),
      )),
      GoRoute(path: '/contract/appendix/:id/pdf', builder: (_, state) {
        viewed = state.pathParameters['id'];
        return const Scaffold(body: Text('Existing PDF route'));
      }),
    ]);
    addTearDown(router.dispose);
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await _pump(tester);
    final action = find.byKey(const ValueKey('appendix-pdf-PL1'));
    await tester.ensureVisible(action);
    await tester.tap(action);
    await _pump(tester);
    expect(viewed, 'PL1');
    expect(repo.pdfIds, isEmpty);
    expect(tester.takeException(), isNull);
    await tester.pumpWidget(const SizedBox());
  });

  for (final dark in [false, true]) {
    testWidgets('effective card at 320px and large text has no overflow; dark=$dark', (tester) async {
      tester.view.physicalSize = const Size(320, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(MaterialApp(
        theme: dark ? AppTheme.darkTheme : AppTheme.lightTheme,
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(2)),
          child: child!,
        ),
        home: Scaffold(body: SingleChildScrollView(child: Padding(
          padding: const EdgeInsets.all(16),
          child: ContractExtensionCard(
            extension: ExtensionSummary.fromJson(_appendix('DA_HIEU_LUC')),
            effectiveReturn: DateTime(2026, 11, 12, 10, 15),
            onViewPdf: () {},
          ),
        ))),
      ));
      expect(find.text('Có hiệu lực'), findsOneWidget);
      expect(find.text('Lý do'), findsOneWidget);
      expect(find.text('Ghi chú'), findsOneWidget);
      expect(find.byType(ContractSectionCard), findsOneWidget);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    });
  }

  test('reopening an effective PDF fetches stored bytes with GET only', () async {
    final calls = <String>[];
    final dio = Dio()..interceptors.add(InterceptorsWrapper(onRequest: (request, handler) {
      calls.add('${request.method} ${request.path}');
      handler.resolve(Response(requestOptions: request, statusCode: 200,
        data: request.path.endsWith('/tep-pdf') ? _pdf : _appendix('DA_HIEU_LUC')));
    }));
    final result = await ContractRepository(dio: dio).loadAppendixPdf('PL1');
    expect(result, _pdf);
    expect(calls, ['GET /api/gia-han/PL1', 'GET /api/gia-han/PL1/tep-pdf']);
  });

  test('effective appendix without stored PDF fails without regeneration/upload', () async {
    final calls = <String>[];
    final dio = Dio()..interceptors.add(InterceptorsWrapper(onRequest: (request, handler) {
      calls.add('${request.method} ${request.path}');
      handler.resolve(Response(requestOptions: request, statusCode: 200,
        data: _appendix('DA_HIEU_LUC')..['maBamTepPdf'] = null));
    }));
    await expectLater(ContractRepository(dio: dio).loadAppendixPdf('PL1'),
      throwsA(isA<StateError>().having((error) => error.message, 'message', contains('Chưa có bản PDF đã lưu'))));
    expect(calls, ['GET /api/gia-han/PL1']);
  });
}

GoRouter _signingRouter(_Repository repo) => GoRouter(routes: [
  GoRoute(path: '/', builder: (_, _) => ContractRenewalPage(
    contract: ContractDetailData.fromJson(repo.row, 'HDTEST').contract,
    repository: repo,
  )),
  GoRoute(path: '/contract/appendix/:id/pdf', builder: (context, state) {
    expect(state.pathParameters['id'], 'PL1');
    return Scaffold(body: TextButton(
      onPressed: () => context.pop(), child: const Text('Quay lại từ PDF'),
    ));
  }),
]);

Future<void> _openConsent(WidgetTester tester) async {
  await _pump(tester);
  final sign = find.text('Xem và ký phụ lục');
  await tester.ensureVisible(sign);
  await tester.tap(sign);
  await _pump(tester);
  await tester.tap(find.text('Quay lại từ PDF'));
  await _pump(tester);
  await _pump(tester);
}
