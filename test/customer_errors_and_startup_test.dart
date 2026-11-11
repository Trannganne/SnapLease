import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:rentcam/app/app.dart';
import 'package:rentcam/app/router/app_router.dart';
import 'package:rentcam/core/network/api_client.dart';
import 'package:rentcam/core/network/customer_error_message.dart';
import 'package:rentcam/core/storage/token_storage.dart';
import 'package:rentcam/features/auth/login/presentation/login_page.dart';
import 'package:rentcam/features/contract/data/contract_detail_data.dart';
import 'package:rentcam/features/explore/bloc/explore_bloc.dart';
import 'package:rentcam/features/explore/bloc/explore_state.dart';
import 'package:rentcam/features/explore/presentation/explore_page.dart';
import 'package:rentcam/features/main/presentation/main_layout.dart';
import 'package:rentcam/features/payment/presentation/payment_page.dart';
import 'contract_handover_test.dart' show fixture;

const _server = 'Hệ thống đang gặp sự cố. Vui lòng thử lại sau ít phút.';
const _unavailable = 'Không thể kết nối đến hệ thống. Vui lòng thử lại sau.';

DioException failure({
  int? status,
  DioExceptionType type = DioExceptionType.badResponse,
  Object? cause,
  Object? body,
}) {
  final request = RequestOptions(
    path: '/private',
    baseUrl: 'http://127.0.0.1:5003',
  );
  return DioException(
    requestOptions: request,
    type: type,
    error: cause,
    response:
        status == null
            ? null
            : Response(requestOptions: request, statusCode: status, data: body),
  );
}

// In-memory HTTP transport: no real backend, provider, or business writes.
class _Api implements HttpClientAdapter {
  int? authFailure;
  bool offline = false;
  final calls = <RequestOptions>[];
  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? stream,
    Future<void>? cancel,
  ) async {
    calls.add(options);
    if (offline) {
      throw DioException(
        requestOptions: options,
        type: DioExceptionType.connectionError,
        error: const SocketException(
          'Connection refused',
          osError: OSError('refused', 10061),
        ),
      );
    }
    final status = options.path == '/api/auth/me' ? authFailure ?? 200 : 200;
    final Object data =
        status != 200
            ? {'loi': 'SQL failure at http://127.0.0.1:5003'}
            : switch (options.path) {
              '/api/auth/me' => {
                'maTaiKhoan': 'OFFLINE_ACCOUNT',
                'tenDangNhap': 'khaine',
                'vaiTro': 'KHACH_HANG',
                'maKhachThue': 'OFFLINE_CUSTOMER',
              },
              '/api/khach-thue/cua-toi' => {
                'hoTen': 'Khách kiểm thử',
                'daXacNhanThongTin': false,
              },
              '/api/dong-may' => {'tongSo': 0, 'duLieu': []},
              '/api/thong-bao' => {'duLieu': [], 'tongSo': 0},
              _ => [],
            };
    return ResponseBody.fromString(
      jsonEncode(data),
      status,
      headers: {
        Headers.contentTypeHeader: ['application/json'],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late HttpClientAdapter original;
  late _Api api;
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    original = ApiClient.instance.httpClientAdapter;
    api = _Api();
    ApiClient.instance.httpClientAdapter = api;
  });
  tearDown(() => ApiClient.instance.httpClientAdapter = original);

  test(
    'transport, timeout, server and expired-session failures are distinct',
    () {
      expect(
        customerErrorMessage(failure(type: DioExceptionType.connectionError)),
        _unavailable,
      );
      expect(
        customerErrorMessage(
          failure(
            type: DioExceptionType.connectionError,
            cause: const SocketException(
              'Network unreachable',
              osError: OSError('unreachable', 101),
            ),
          ),
        ),
        'Không có kết nối Internet. Vui lòng kiểm tra mạng và thử lại.',
      );
      for (final type in [
        DioExceptionType.connectionTimeout,
        DioExceptionType.receiveTimeout,
        DioExceptionType.sendTimeout,
      ]) {
        expect(
          customerErrorMessage(failure(type: type)),
          'Kết nối mất quá nhiều thời gian. Vui lòng thử lại.',
        );
      }
      for (final status in [500, 502, 503]) {
        expect(
          customerErrorMessage(
            failure(
              status: status,
              body: {'loi': 'SQL table Accounts exception'},
            ),
          ),
          _server,
        );
      }
      expect(
        customerErrorMessage(failure(status: 401)),
        'Phiên đăng nhập đã hết hạn. Vui lòng đăng nhập lại.',
      );
    },
  );

  test(
    'useful business errors survive; internal details and wrapped exceptions do not',
    () {
      for (final message in [
        'OTP không hợp lệ.',
        'Thiết bị đã hết lịch.',
        'Thanh toán chưa thành công.',
      ]) {
        expect(
          customerErrorMessage(failure(status: 409, body: {'loi': message})),
          message,
        );
        expect(customerErrorMessage(Exception(message)), message);
      }
      for (final message in [
        'SQL table KhachThue',
        'Exception: DioException: http://127.0.0.1:5003',
        'Lỗi tại System.Data.SqlClient\n#0 backend.dart:12',
        'Lỗi database RentalCamera',
        'Bảng table Accounts không hợp lệ',
      ]) {
        final safe = customerErrorMessage(message);
        expect(safe, 'Chưa thể tải dữ liệu. Vui lòng thử lại.');
      }
    },
  );

  Future<void> openApp(WidgetTester tester, {String location = '/'}) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    AppRouter.router.go(location);
    await tester.pumpWidget(const RentCamApp());
    await tester.pumpAndSettle();
  }

  testWidgets(
    'startup without session goes to login and legacy test route is bypassed',
    (tester) async {
      await openApp(tester, location: '/test-api');
      expect(find.byType(LoginPage), findsOneWidget);
      expect(find.text('Test Connection'), findsNothing);
      expect(api.calls.where((r) => r.path == '/api/health'), isEmpty);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'startup with valid session opens home using existing account validation',
    (tester) async {
      SharedPreferences.setMockInitialValues({'access_token': 'offline-valid'});
      await openApp(tester);
      expect(find.byType(MainLayout), findsOneWidget);
      expect(find.byType(BottomNavigationBar), findsOneWidget);
      expect(api.calls.where((r) => r.path == '/api/auth/me'), hasLength(1));
      expect(api.calls.where((r) => r.path == '/api/health'), isEmpty);
      expect(await TokenStorage.getToken(), 'offline-valid');
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'confirmed 401 returns to login; an unreachable backend preserves session and supports retry',
    (tester) async {
      SharedPreferences.setMockInitialValues({
        'access_token': 'offline-expired',
      });
      api.authFailure = 401;
      await openApp(tester);
      expect(find.byType(LoginPage), findsOneWidget);
      expect(await TokenStorage.getToken(), isNull);
      await tester.pumpWidget(const SizedBox());

      SharedPreferences.setMockInitialValues({
        'access_token': 'offline-retained',
      });
      api.authFailure = null;
      api.offline = true;
      AppRouter.router.go('/?tab=1');
      await tester.pumpWidget(const RentCamApp());
      await tester.pumpAndSettle();
      expect(find.byType(MainLayout), findsOneWidget);
      expect(find.text(_unavailable), findsOneWidget);
      expect(find.text('Thử lại'), findsOneWidget);
      expect(await TokenStorage.getToken(), 'offline-retained');
      api.offline = false;
      await tester.tap(find.text('Thử lại'));
      await tester.pumpAndSettle();
      final context = tester.element(find.byType(ExplorePage));
      expect(context.read<ExploreBloc>().state.status, ExploreStatus.success);
      expect(find.text(_unavailable), findsNothing);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'payment initial failure displays safe text and retry performs GET only',
    (tester) async {
      SharedPreferences.setMockInitialValues({'access_token': 'offline-valid'});
      api.offline = true;
      final contract =
          ContractDetailData.fromJson(
            fixture(status: 'CHO_BAN_GIAO'),
            'HDTEST',
          ).contract;
      await tester.pumpWidget(
        MaterialApp(home: PaymentPage(contract: contract)),
      );
      await tester.pumpAndSettle();
      expect(find.text('Thử lại'), findsOneWidget);
      api.offline = false;
      await tester.tap(find.text('Thử lại'));
      await tester.pumpAndSettle();
      expect(find.text('Thử lại'), findsNothing);
      expect(api.calls.every((r) => r.method == 'GET'), isTrue);
      expect(tester.takeException(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );
}
