import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:rentcam/app/app.dart';
import 'package:rentcam/app/router/app_router.dart';
import 'package:rentcam/core/network/api_client.dart';
import 'package:rentcam/core/storage/token_storage.dart';
import 'package:rentcam/core/widgets/primary_button.dart';
import 'package:rentcam/features/auth/data/auth_repository.dart';
import 'package:rentcam/features/auth/login/bloc/login_bloc.dart';
import 'package:rentcam/features/auth/login/bloc/login_event.dart';
import 'package:rentcam/features/auth/login/bloc/login_state.dart';
import 'package:rentcam/features/auth/login/presentation/login_page.dart';
import 'package:rentcam/features/main/presentation/main_layout.dart';

// All HTTP and native encryption are mocked; no API or device is contacted.
class _Http implements HttpClientAdapter {
  final FutureOr<ResponseBody> Function(RequestOptions) reply;
  _Http(this.reply);

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async => reply(options);

  @override
  void close({bool force = false}) {}
}

ResponseBody _json(Object data, [int status = 200]) => ResponseBody.fromString(
  jsonEncode(data),
  status,
  headers: {
    Headers.contentTypeHeader: [Headers.jsonContentType],
  },
);

const _reply = {'accessToken': 'unit-session', 'maTaiKhoan': 'UNIT_ACCOUNT'};
const _rememberKey = 'remember_login';
const _sessionKey = 'encrypted_session_v1';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const crypto = MethodChannel('vn.rentcam.rentcam/crypto');
  late HttpClientAdapter original;
  late Map<String, String> encrypted;
  late List<MethodCall> cryptoCalls;
  late List<RequestOptions> requests;
  var cryptoFailure = false;
  var meStatus = 200;
  var loginStatus = 200;
  Object loginReply = _reply;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    TokenStorage.beforeSessionChange = null;
    TokenStorage.sessionCleanups.clear();
    original = ApiClient.instance.httpClientAdapter;
    encrypted = {};
    cryptoCalls = [];
    requests = [];
    cryptoFailure = false;
    meStatus = 200;
    loginStatus = 200;
    loginReply = _reply;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(crypto, (call) async {
          cryptoCalls.add(call);
          if (cryptoFailure) throw PlatformException(code: 'KEY_UNAVAILABLE');
          final data = (call.arguments as Map)['data'] as String;
          if (call.method == 'encryptSession') {
            final handle = 'sealed-session-${encrypted.length + 1}';
            encrypted[handle] = data;
            return handle;
          }
          if (call.method == 'decryptSession') {
            if (!encrypted.containsKey(data)) {
              throw PlatformException(code: 'INVALID_CIPHERTEXT');
            }
            return encrypted[data];
          }
          throw StateError('Unexpected mocked crypto operation');
        });
    ApiClient.instance.httpClientAdapter = _Http((request) {
      requests.add(request);
      if (request.path == '/api/auth/login') {
        return _json(loginReply, loginStatus);
      }
      if (request.path == '/api/auth/me') {
        return _json({
          'maTaiKhoan': 'UNIT_ACCOUNT',
          'tenDangNhap': 'unit.customer',
          'vaiTro': 'ADMIN',
        }, meStatus);
      }
      if (request.path == '/api/dong-may' || request.path == '/api/thong-bao') {
        return _json({'duLieu': [], 'tongSo': 0});
      }
      return _json([]);
    });
  });

  tearDown(() {
    ApiClient.instance.httpClientAdapter = original;
    TokenStorage.beforeSessionChange = null;
    TokenStorage.sessionCleanups.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(crypto, null);
  });

  Future<LoginState> login({required bool rememberMe}) async {
    final bloc = LoginBloc(authRepository: AuthRepository());
    try {
      final completed = bloc.stream.firstWhere(
        (state) =>
            state.status == LoginStatus.success ||
            state.status == LoginStatus.failure,
      );
      bloc.add(
        LoginSubmitted(
          emailOrPhone: 'unit.customer',
          password: 'unit-password',
          rememberMe: rememberMe,
        ),
      );
      return await completed;
    } finally {
      await bloc.close();
    }
  }

  Future<void> openApp(WidgetTester tester) async {
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    AppRouter.router.go(AppRouter.home);
    await tester.pumpWidget(const RentCamApp());
    await tester.pumpAndSettle();
  }

  test(
    'remembered login persists only encrypted credentials and restores account',
    () async {
      expect((await login(rememberMe: true)).status, LoginStatus.success);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool(_rememberKey), isTrue);
      expect(prefs.getString(_sessionKey), startsWith('sealed-session-'));
      expect(prefs.containsKey('access_token'), isFalse);
      expect(prefs.containsKey('session_account_id'), isFalse);
      expect(prefs.getKeys(), {_rememberKey, _sessionKey});
      final payload = jsonDecode(encrypted.values.single) as Map;
      expect(payload, {'token': 'unit-session', 'accountId': 'UNIT_ACCOUNT'});
      expect(payload.containsKey('password'), isFalse);
      await TokenStorage.restoreSession();
      expect(await TokenStorage.getToken(), 'unit-session');
      expect(await TokenStorage.getAccountId(), 'UNIT_ACCOUNT');
    },
  );

  test(
    'unchecked login replaces an old remembered session and stays usable until restart',
    () async {
      await TokenStorage.saveToken('unit-old', rememberMe: true);
      expect((await login(rememberMe: false)).status, LoginStatus.success);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool(_rememberKey), isFalse);
      expect(prefs.containsKey(_sessionKey), isFalse);
      expect(prefs.containsKey('access_token'), isFalse);
      expect(await TokenStorage.getToken(), 'unit-session');
      expect(await TokenStorage.getAccountId(), 'UNIT_ACCOUNT');
      await AuthRepository().getMe(
        sessionToken: (await TokenStorage.getToken())!,
      );
      expect(requests.last.headers['Authorization'], 'Bearer unit-session');
      await TokenStorage.restoreSession();
      expect(await TokenStorage.getToken(), isNull);
      expect(await TokenStorage.getAccountId(), isNull);
    },
  );

  for (final rememberMe in [true, false]) {
    testWidgets('checkbox $rememberMe is saved only after a successful login', (
      tester,
    ) async {
      final gate = Completer<ResponseBody>();
      ApiClient.instance.httpClientAdapter = _Http((_) => gate.future);
      final router = GoRouter(
        initialLocation: '/login',
        routes: [
          GoRoute(
            path: '/login',
            builder:
                (_, _) => BlocProvider(
                  create: (_) => LoginBloc(authRepository: AuthRepository()),
                  child: const LoginView(),
                ),
          ),
          GoRoute(
            path: '/',
            builder: (_, _) => const Scaffold(body: Text('UNIT_HOME')),
          ),
        ],
      );
      addTearDown(router.dispose);
      await tester.pumpWidget(MaterialApp.router(routerConfig: router));
      await tester.pumpAndSettle();
      if (rememberMe) await tester.tap(find.byType(Checkbox));
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.containsKey(_rememberKey), isFalse);
      await tester.enterText(find.byType(TextField).at(0), 'unit.customer');
      await tester.enterText(find.byType(TextField).at(1), 'unit-password');
      await tester.ensureVisible(find.byType(PrimaryButton));
      await tester.tap(find.byType(PrimaryButton));
      await tester.pump();
      expect(prefs.containsKey(_rememberKey), isFalse);
      expect(prefs.containsKey(_sessionKey), isFalse);
      gate.complete(_json(_reply));
      await tester.pumpAndSettle();
      expect(find.text('UNIT_HOME'), findsOneWidget);
      expect(prefs.getBool(_rememberKey), rememberMe);
      expect(prefs.containsKey(_sessionKey), rememberMe);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets(
      'restart with remember=$rememberMe follows the existing router',
      (tester) async {
        await tester.runAsync(() async {
          await login(rememberMe: rememberMe);
          await TokenStorage.restoreSession();
        });
        await openApp(tester);
        expect(
          find.byType(MainLayout),
          rememberMe ? findsOneWidget : findsNothing,
        );
        expect(
          find.byType(LoginPage),
          rememberMe ? findsNothing : findsOneWidget,
        );
        expect(
          requests.where((r) => r.path == '/api/auth/me').length,
          rememberMe ? 1 : 0,
        );
        await tester.pumpWidget(const SizedBox());
      },
    );
  }

  test(
    'rejected login does not change a previously saved choice or session',
    () async {
      await TokenStorage.saveToken('unit-existing', rememberMe: true);
      final prefs = await SharedPreferences.getInstance();
      final stored = prefs.getString(_sessionKey);
      loginStatus = 401;
      loginReply = {};
      expect((await login(rememberMe: false)).status, LoginStatus.failure);
      expect(prefs.getBool(_rememberKey), isTrue);
      expect(prefs.getString(_sessionKey), stored);
      expect(await TokenStorage.getToken(), 'unit-existing');
      expect(requests.single.headers.containsKey('Authorization'), isFalse);
      expect(
        cryptoCalls.where((c) => c.method == 'encryptSession'),
        hasLength(1),
      );
    },
  );

  test(
    'missing or empty access token cannot save a choice or report success',
    () async {
      for (final token in [null, '', '   ']) {
        loginReply = {'accessToken': token};
        expect((await login(rememberMe: true)).status, LoginStatus.failure);
      }
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getKeys(), isEmpty);
      expect(await TokenStorage.getToken(), isNull);
      expect(cryptoCalls, isEmpty);
    },
  );

  testWidgets(
    'logout clears both current and remembered session and redirects to login',
    (tester) async {
      await tester.runAsync(() => login(rememberMe: true));
      await openApp(tester);
      expect(find.byType(MainLayout), findsOneWidget);
      await tester.runAsync(TokenStorage.deleteToken);
      await tester.pumpAndSettle();
      expect(find.byType(LoginPage), findsOneWidget);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.containsKey(_sessionKey), isFalse);
      expect(prefs.containsKey(_rememberKey), isFalse);
      expect(await TokenStorage.getToken(), isNull);
      await tester.runAsync(TokenStorage.restoreSession);
      expect(await TokenStorage.getToken(), isNull);
      await tester.pumpWidget(const SizedBox());
    },
  );

  testWidgets(
    'restored expired token uses existing 401 cleanup without refresh',
    (tester) async {
      await tester.runAsync(() async {
        await login(rememberMe: true);
        await TokenStorage.restoreSession();
      });
      meStatus = 401;
      await openApp(tester);
      expect(find.byType(LoginPage), findsOneWidget);
      expect(await TokenStorage.getToken(), isNull);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.containsKey(_sessionKey), isFalse);
      expect(prefs.containsKey(_rememberKey), isFalse);
      expect(requests.where((r) => r.path.contains('refresh')), isEmpty);
      expect(requests.where((r) => r.path == '/api/auth/login'), hasLength(1));
      await tester.pumpWidget(const SizedBox());
    },
  );

  test(
    'legacy plaintext session without saved consent is removed at startup',
    () async {
      SharedPreferences.setMockInitialValues({
        'access_token': 'unit-legacy',
        'session_account_id': 'UNIT_LEGACY_ACCOUNT',
      });
      await TokenStorage.restoreSession();
      expect(await TokenStorage.getToken(), isNull);
      expect(await TokenStorage.getAccountId(), isNull);
      expect((await SharedPreferences.getInstance()).getKeys(), isEmpty);
      expect(cryptoCalls, isEmpty);
    },
  );

  test(
    'unavailable Keystore never falls back to plaintext persistence',
    () async {
      cryptoFailure = true;
      expect((await login(rememberMe: true)).status, LoginStatus.failure);
      expect(await TokenStorage.getToken(), isNull);
      expect((await SharedPreferences.getInstance()).getKeys(), isEmpty);
      // An unchecked login still works without persistent encryption.
      expect((await login(rememberMe: false)).status, LoginStatus.success);
      expect(await TokenStorage.getToken(), 'unit-session');
    },
  );

  test(
    'unreadable remembered data is cleared instead of restoring legacy credentials',
    () async {
      SharedPreferences.setMockInitialValues({
        _rememberKey: true,
        _sessionKey: 'corrupted-ciphertext',
        'access_token': 'unit-legacy',
      });
      await TokenStorage.restoreSession();
      expect(await TokenStorage.getToken(), isNull);
      expect((await SharedPreferences.getInstance()).getKeys(), isEmpty);
    },
  );

  test(
    'remembered account binding persists only to the encrypted record',
    () async {
      await TokenStorage.saveToken('unit-session', rememberMe: true);
      expect(
        await TokenStorage.bindAccount(
          'unit-session',
          'UNIT_ACCOUNT',
          TokenStorage.generation,
        ),
        isTrue,
      );
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.containsKey('session_account_id'), isFalse);
      await TokenStorage.restoreSession();
      expect(await TokenStorage.getAccountId(), 'UNIT_ACCOUNT');
    },
  );
}
