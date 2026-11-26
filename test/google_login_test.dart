import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:rentcam/core/network/api_client.dart';
import 'package:rentcam/core/storage/token_storage.dart';
import 'package:rentcam/core/widgets/primary_button.dart';
import 'package:rentcam/core/widgets/snap_loading_view.dart';
import 'package:rentcam/features/auth/data/auth_repository.dart';
import 'package:rentcam/features/auth/data/google_auth_service.dart';
import 'package:rentcam/features/auth/login/bloc/login_bloc.dart';
import 'package:rentcam/features/auth/login/bloc/login_event.dart';
import 'package:rentcam/features/auth/login/bloc/login_state.dart';
import 'package:rentcam/features/auth/login/presentation/login_page.dart';
import 'package:rentcam/features/auth/shared/auth_validation.dart';
import 'package:shared_preferences/shared_preferences.dart';

// No real HTTP, Firebase, Google account, device or shared database is used.
const _firebaseToken = 'unit-firebase-id-token';
const _googleToken = 'unit-google-id-token';
const _backendToken = 'unit-snaplease-access-token';
const _success = {'accessToken': _backendToken, 'maTaiKhoan': 'UNIT_ACCOUNT'};

ResponseBody _json(Object body, [int status = 200]) => ResponseBody.fromString(
  jsonEncode(body),
  status,
  headers: {
    Headers.contentTypeHeader: [Headers.jsonContentType],
  },
);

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

class _Provider extends GoogleAuthService {
  int attempts = 0;
  Future<String?> Function() result = () async => _firebaseToken;
  @override
  Future<String?> acquireFirebaseIdToken() {
    attempts++;
    return result();
  }
}

class _GoogleAccount implements GoogleSignInAccount {
  @override
  GoogleSignInAuthentication get authentication =>
      const GoogleSignInAuthentication(idToken: _googleToken);
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Google implements GoogleSignIn {
  final List<String> calls;
  Object? failure;
  _Google(this.calls);
  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.memberName == #initialize) {
      calls.add('initialize');
      return Future<void>.value();
    }
    if (invocation.memberName == #signOut) {
      calls.add('google.signOut');
      return Future<void>.value();
    }
    if (invocation.memberName == #authenticate) {
      calls.add('choose');
      return failure == null
          ? Future<GoogleSignInAccount>.value(_GoogleAccount())
          : Future<GoogleSignInAccount>.error(failure!);
    }
    return super.noSuchMethod(invocation);
  }
}

class _User implements User {
  final List<String> calls;
  _User(this.calls);
  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.memberName == #getIdToken) {
      calls.add('firebaseToken');
      return Future<String?>.value(_firebaseToken);
    }
    return super.noSuchMethod(invocation);
  }
}

class _Credential implements UserCredential {
  final List<String> calls;
  _Credential(this.calls);
  @override
  User get user => _User(calls);
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class _Firebase implements FirebaseAuth {
  final List<String> calls;
  OAuthCredential? credential;
  Object? failure;
  _Firebase(this.calls);
  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.memberName == #signOut) {
      calls.add('firebase.signOut');
      return Future<void>.value();
    }
    if (invocation.memberName == #signInWithCredential) {
      calls.add('credential');
      credential = invocation.positionalArguments.single as OAuthCredential;
      return failure == null
          ? Future<UserCredential>.value(_Credential(calls))
          : Future<UserCredential>.error(failure!);
    }
    return super.noSuchMethod(invocation);
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late List<RequestOptions> requests;
  late _Provider provider;
  late Dio dio;
  late AuthRepository repository;
  late LoginBloc bloc;
  late FutureOr<ResponseBody> Function(RequestOptions) reply;
  final encrypted = <String>[];
  const crypto = MethodChannel('vn.rentcam.rentcam/crypto');

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    TokenStorage.beforeSessionChange = null;
    TokenStorage.sessionCleanups.clear();
    encrypted.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(crypto, (call) async {
          if (call.method == 'encryptSession') {
            encrypted.add((call.arguments as Map)['data'] as String);
            return 'unit-sealed-session';
          }
          return encrypted.single;
        });
    requests = [];
    provider = _Provider();
    dio = Dio(BaseOptions(baseUrl: 'https://unit.invalid'));
    reply = (_) => _json(_success);
    dio.httpClientAdapter = _Http((request) {
      requests.add(request);
      return reply(request);
    });
    repository = AuthRepository(dio: dio, googleAuth: provider);
    bloc = LoginBloc(authRepository: repository);
  });

  tearDown(() async {
    await bloc.close();
    dio.close();
    TokenStorage.beforeSessionChange = null;
    TokenStorage.sessionCleanups.clear();
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(crypto, null);
  });

  Future<LoginState> dispatch(
    LoginEvent event,
    bool Function(LoginState) predicate,
  ) async {
    final next = bloc.stream.firstWhere(predicate);
    bloc.add(event);
    return next.timeout(const Duration(seconds: 3));
  }

  Future<void> requirePhone() async {
    reply = (_) => _json({'code': 'PHONE_REQUIRED_FOR_GOOGLE_SIGNUP'}, 400);
    await dispatch(
      const GoogleLoginSubmitted(),
      (state) => state.requiresGooglePhone,
    );
    expect(await TokenStorage.getToken(), isNull);
    expect(requests.single.data, {
      'idToken': _firebaseToken,
      'soDienThoai': null,
    });
  }

  test(
    'Google credential becomes a Firebase token and both provider sessions are cleared',
    () async {
      final calls = <String>[];
      final firebase = _Firebase(calls);
      repository = AuthRepository(
        dio: dio,
        googleAuth: GoogleAuthService(auth: firebase, google: _Google(calls)),
      );
      final result = await repository.startGoogleLogin();
      expect(result, _success);
      expect(firebase.credential?.idToken, _googleToken);
      expect(firebase.credential?.accessToken, isNull);
      expect(requests.single.data, {
        'idToken': _firebaseToken,
        'soDienThoai': null,
      });
      expect(calls, [
        'initialize',
        'firebase.signOut',
        'google.signOut',
        'choose',
        'credential',
        'firebaseToken',
        'firebase.signOut',
        'google.signOut',
      ]);
    },
  );

  test(
    'native account cancellation clears Firebase/Google and skips the API',
    () async {
      final calls = <String>[];
      final google = _Google(calls)
        ..failure = const GoogleSignInException(
          code: GoogleSignInExceptionCode.canceled,
        );
      final service = GoogleAuthService(auth: _Firebase(calls), google: google);
      expect(await service.acquireFirebaseIdToken(), isNull);
      expect(calls.where((call) => call == 'firebase.signOut'), hasLength(2));
      expect(calls.where((call) => call == 'google.signOut'), hasLength(2));
      expect(calls, isNot(contains('credential')));
      expect(requests, isEmpty);
    },
  );

  test(
    'account switching is interactive every time, initialization runs once',
    () async {
      final calls = <String>[];
      final service = GoogleAuthService(
        auth: _Firebase(calls),
        google: _Google(calls),
      );
      await service.acquireFirebaseIdToken();
      await service.acquireFirebaseIdToken();
      expect(calls.where((call) => call == 'initialize'), hasLength(1));
      expect(calls.where((call) => call == 'choose'), hasLength(2));
      expect(calls.where((call) => call == 'firebase.signOut'), hasLength(4));
      expect(calls.where((call) => call == 'google.signOut'), hasLength(4));
    },
  );

  for (final code in ['network-request-failed', 'operation-not-allowed']) {
    test('Firebase $code cleans up and returns a safe typed error', () async {
      final calls = <String>[];
      final firebase = _Firebase(calls)
        ..failure = FirebaseAuthException(
          code: code,
          message: 'unit-private-provider-details',
        );
      final service = GoogleAuthService(auth: firebase, google: _Google(calls));
      await expectLater(
        service.acquireFirebaseIdToken(),
        throwsA(
          isA<GoogleLoginFailure>().having(
            (e) => e.kind,
            'kind',
            code == 'network-request-failed'
                ? GoogleLoginFailureKind.network
                : GoogleLoginFailureKind.configuration,
          ),
        ),
      );
      expect(calls.last, 'google.signOut');
      expect(requests, isEmpty);
    });
  }

  test(
    'success saves only backend token through existing session storage',
    () async {
      var sessionChanges = 0;
      final subscription = TokenStorage.changes.listen((_) => sessionChanges++);
      addTearDown(subscription.cancel);
      await dispatch(
        const GoogleLoginSubmitted(rememberMe: true),
        (state) => state.status == LoginStatus.success,
      );
      expect(await TokenStorage.getToken(), _backendToken);
      expect(await TokenStorage.getAccountId(), 'UNIT_ACCOUNT');
      expect(sessionChanges, 1);
      expect(requests.single.path, '/api/auth/google');
      expect(requests.single.headers['Authorization'], isNull);
      expect(requests.single.extra[ApiClient.boundSession], isTrue);
      expect(jsonDecode(encrypted.single), {
        'token': _backendToken,
        'accountId': 'UNIT_ACCOUNT',
      });
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getString('access_token'), isNull);
      expect(prefs.getString('encrypted_session_v1'), 'unit-sealed-session');
      await TokenStorage.deleteToken();
      expect(await TokenStorage.getToken(), isNull);
      expect(prefs.getBool('remember_login'), isNull);
      expect(provider.attempts, 1); // Logout never silently signs Google in.
    },
  );

  test(
    'phone-required waits for explicit confirmation and reuses only Firebase token',
    () async {
      await requirePhone();
      expect(requests, hasLength(1));
      reply = (_) => _json(_success);
      await dispatch(
        const GooglePhoneSubmitted(' 0901234567 '),
        (state) => state.status == LoginStatus.success,
      );
      expect(requests, hasLength(2));
      expect(requests.last.data, {
        'idToken': _firebaseToken,
        'soDienThoai': '0901234567',
      });
      expect(provider.attempts, 1);
      expect(await TokenStorage.getToken(), _backendToken);
    },
  );

  test(
    'used phone keeps form editable until user confirms another number',
    () async {
      await requirePhone();
      reply = (_) => _json({'code': 'PHONE_ALREADY_USED'}, 409);
      final failure = await dispatch(
        const GooglePhoneSubmitted('0901234567'),
        (state) => state.phoneError != null,
      );
      expect(failure.requiresGooglePhone, isTrue);
      expect(failure.phoneError, contains('đã được sử dụng'));
      expect(await TokenStorage.getToken(), isNull);
      expect(requests, hasLength(2));
      reply = (_) => _json(_success);
      await dispatch(
        const GooglePhoneSubmitted('0907654321'),
        (state) => state.status == LoginStatus.success,
      );
      expect(requests.last.data['soDienThoai'], '0907654321');
      expect(requests, hasLength(3));
    },
  );

  test(
    'invalid phone makes no request; accepts exactly 9 to 15 ASCII digits',
    () async {
      await requirePhone();
      for (final phone in [
        '',
        '12345678',
        '1234567890123456',
        '+84901234567',
        '09012abc45',
        '٠٩٠١٢٣٤٥٦٧',
      ]) {
        expect(AuthValidation.googlePhoneError(phone), isNotNull);
      }
      for (final phone in ['123456789', '123456789012345']) {
        expect(AuthValidation.googlePhoneError(phone), isNull);
      }
      await dispatch(
        const GooglePhoneSubmitted('123'),
        (state) => state.phoneError != null,
      );
      expect(requests, hasLength(1));
      expect(await TokenStorage.getToken(), isNull);
    },
  );

  test(
    'cancel phone forgets pending token and leaves SnapLease signed out',
    () async {
      await requirePhone();
      await dispatch(
        const GoogleLoginCancelled(),
        (state) => !state.requiresGooglePhone,
      );
      expect(await TokenStorage.getToken(), isNull);
      await expectLater(
        repository.confirmGooglePhone('0901234567'),
        throwsA(isA<GoogleLoginFailure>()),
      );
      expect(requests, hasLength(1));
    },
  );

  test(
    'account chooser cancellation returns initial state without API/session',
    () async {
      provider.result = () async => null;
      await dispatch(
        const GoogleLoginSubmitted(),
        (state) => state.status == LoginStatus.initial,
      );
      expect(requests, isEmpty);
      expect(await TokenStorage.getToken(), isNull);
    },
  );

  for (final status in [401, 409, 503]) {
    test(
      'HTTP $status never opens phone form or retries automatically',
      () async {
        reply =
            (_) => _json({
              'code':
                  status == 409
                      ? 'PHONE_ALREADY_USED'
                      : 'PHONE_REQUIRED_FOR_GOOGLE_SIGNUP',
            }, status);
        final result = await dispatch(
          const GoogleLoginSubmitted(),
          (state) => state.status == LoginStatus.failure,
        );
        expect(result.requiresGooglePhone, isFalse);
        expect(
          result.googleError,
          status == 503
              ? contains('chưa sẵn sàng')
              : contains('Không thể đăng nhập'),
        );
        expect(requests, hasLength(1));
        expect(await TokenStorage.getToken(), isNull);
        await expectLater(
          repository.confirmGooglePhone('0901234567'),
          throwsA(isA<GoogleLoginFailure>()),
        );
      },
    );
  }

  test(
    'network failure after phone submission is distinct and does not replay signup',
    () async {
      await requirePhone();
      reply =
          (request) =>
              throw DioException(
                requestOptions: request,
                type: DioExceptionType.receiveTimeout,
              );
      final result = await dispatch(
        const GooglePhoneSubmitted('0901234567'),
        (state) => state.status == LoginStatus.failure,
      );
      expect(result.googleError, contains('kiểm tra mạng'));
      expect(result.requiresGooglePhone, isFalse);
      expect(requests, hasLength(2));
      expect(await TokenStorage.getToken(), isNull);
      await expectLater(
        repository.confirmGooglePhone('0901234567'),
        throwsA(isA<GoogleLoginFailure>()),
      );
      expect(requests, hasLength(2));
    },
  );

  test('malformed successful response cannot create a session', () async {
    reply = (_) => _json({'accessToken': null});
    await dispatch(
      const GoogleLoginSubmitted(),
      (state) => state.status == LoginStatus.failure,
    );
    expect(await TokenStorage.getToken(), isNull);
  });

  test(
    'rapid Google/password presses share a single in-flight operation',
    () async {
      final gate = Completer<String?>();
      provider.result = () => gate.future;
      final loading = bloc.stream.firstWhere(
        (state) => state.status == LoginStatus.loading,
      );
      bloc.add(const GoogleLoginSubmitted());
      await loading;
      bloc.add(const GoogleLoginSubmitted());
      bloc.add(
        const LoginSubmitted(
          emailOrPhone: 'unit-user',
          password: 'unit-password',
        ),
      );
      await Future<void>.delayed(Duration.zero);
      expect(provider.attempts, 1);
      expect(requests, isEmpty);
      final completed = bloc.stream.firstWhere(
        (state) => state.status == LoginStatus.success,
      );
      gate.complete(_firebaseToken);
      await completed;
      expect(requests, hasLength(1));
    },
  );

  test(
    'late Google response cannot replace a session changed during the request',
    () async {
      final gate = Completer<ResponseBody>();
      final started = Completer<void>();
      reply = (_) {
        started.complete();
        return gate.future;
      };
      bloc.add(const GoogleLoginSubmitted());
      await started.future;
      await TokenStorage.saveToken('unit-newer-session');
      final finished = bloc.stream.firstWhere(
        (state) => state.status == LoginStatus.initial,
      );
      gate.complete(_json(_success));
      await finished;
      expect(await TokenStorage.getToken(), 'unit-newer-session');
    },
  );

  test('repeated phone confirmations send only one signup request', () async {
    await requirePhone();
    final gate = Completer<ResponseBody>();
    final started = Completer<void>();
    reply = (_) {
      started.complete();
      return gate.future;
    };
    bloc.add(const GooglePhoneSubmitted('0901234567'));
    await started.future;
    bloc.add(const GooglePhoneSubmitted('0901234567'));
    await Future<void>.delayed(Duration.zero);
    expect(requests, hasLength(2));
    final finished = bloc.stream.firstWhere(
      (state) => state.status == LoginStatus.success,
    );
    gate.complete(_json(_success));
    await finished;
    expect(requests, hasLength(2));
  });

  test(
    'leaving login while account chooser is open cannot create a session',
    () async {
      final gate = Completer<String?>();
      provider.result = () => gate.future;
      await dispatch(
        const GoogleLoginSubmitted(),
        (state) => state.status == LoginStatus.loading,
      );
      final closing = bloc.close();
      gate.complete(_firebaseToken);
      await closing;
      expect(await TokenStorage.getToken(), isNull);
      await expectLater(
        repository.confirmGooglePhone('0901234567'),
        throwsA(isA<GoogleLoginFailure>()),
      );
    },
  );

  Future<void> openLogin(WidgetTester tester) async {
    // Create the event controller in the widget test's FakeAsync zone.
    await tester.runAsync(bloc.close);
    bloc = LoginBloc(authRepository: repository);
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final router = GoRouter(
      initialLocation: '/login',
      routes: [
        GoRoute(
          path: '/login',
          builder:
              (_, _) =>
                  BlocProvider.value(value: bloc, child: const LoginView()),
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
    final google = find.widgetWithText(OutlinedButton, 'Đăng nhập bằng Google');
    await tester.ensureVisible(google);
    await tester.tap(google);
    await tester.pumpAndSettle();
  }

  testWidgets('Google success navigates through the existing login listener', (
    tester,
  ) async {
    await openLogin(tester);
    expect(find.text('UNIT_HOME'), findsOneWidget);
    expect(await TokenStorage.getToken(), _backendToken);
  });

  testWidgets(
    'phone form validates, preserves used number, then completes on confirmation',
    (tester) async {
      reply = (_) => _json({'code': 'PHONE_REQUIRED_FOR_GOOGLE_SIGNUP'}, 400);
      await openLogin(tester);
      expect(find.text('Bổ sung số điện thoại'), findsOneWidget);
      expect(find.byType(TextField), findsOneWidget);
      await tester.tap(find.byType(PrimaryButton));
      await tester.pumpAndSettle();
      expect(find.text('Số điện thoại phải gồm 9–15 chữ số.'), findsOneWidget);
      expect(requests, hasLength(1));
      await tester.enterText(find.byType(TextField), '0901234567');
      reply = (_) => _json({'code': 'PHONE_ALREADY_USED'}, 409);
      await tester.tap(find.byType(PrimaryButton));
      await tester.pumpAndSettle();
      expect(
        find.text('Số điện thoại đã được sử dụng. Vui lòng nhập số khác.'),
        findsOneWidget,
      );
      expect(
        tester.widget<TextField>(find.byType(TextField)).controller?.text,
        '0901234567',
      );
      await tester.enterText(find.byType(TextField), '0907654321');
      reply = (_) => _json(_success);
      await tester.tap(find.byType(PrimaryButton));
      await tester.pumpAndSettle();
      expect(find.text('UNIT_HOME'), findsOneWidget);
    },
  );

  testWidgets(
    'cancel phone returns to normal login without a SnapLease session',
    (tester) async {
      reply = (_) => _json({'code': 'PHONE_REQUIRED_FOR_GOOGLE_SIGNUP'}, 400);
      await openLogin(tester);
      await tester.tap(find.text('Hủy'));
      await tester.pumpAndSettle();
      expect(find.byType(TextField), findsNWidgets(2));
      expect(find.text('Bổ sung số điện thoại'), findsNothing);
      expect(await TokenStorage.getToken(), isNull);
      expect(requests, hasLength(1));
    },
  );

  testWidgets('HTTP 503 ends loading and shows service unavailable message', (
    tester,
  ) async {
    reply = (_) => _json({}, 503);
    await openLogin(tester);
    expect(
      find.text(
        'Dịch vụ đăng nhập Google chưa sẵn sàng. Vui lòng thử lại sau.',
      ),
      findsOneWidget,
    );
    expect(
      tester
          .widget<SnapLoadingOverlay>(find.byType(SnapLoadingOverlay))
          .loading,
      isFalse,
    );
    expect(find.text('Bổ sung số điện thoại'), findsNothing);
    expect(await TokenStorage.getToken(), isNull);
  });

  testWidgets(
    'Android Back cancels the phone form without creating a session',
    (tester) async {
      reply = (_) => _json({'code': 'PHONE_REQUIRED_FOR_GOOGLE_SIGNUP'}, 400);
      await openLogin(tester);
      await tester.binding.handlePopRoute();
      await tester.pumpAndSettle();
      expect(find.text('Bổ sung số điện thoại'), findsNothing);
      expect(find.byType(TextField), findsNWidgets(2));
      expect(await TokenStorage.getToken(), isNull);
      expect(requests, hasLength(1));
    },
  );

  testWidgets('phone form scrolls with keyboard insets on a narrow screen', (
    tester,
  ) async {
    reply = (_) => _json({'code': 'PHONE_REQUIRED_FOR_GOOGLE_SIGNUP'}, 400);
    await openLogin(tester);
    tester.view.physicalSize = const Size(320, 640);
    tester.view.viewInsets = const FakeViewPadding(bottom: 280);
    addTearDown(tester.view.resetViewInsets);
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '0901234567');
    final cancel = find.text('Hủy');
    await tester.ensureVisible(cancel);
    await tester.tap(cancel);
    await tester.pumpAndSettle();
    expect(await TokenStorage.getToken(), isNull);
    expect(requests, hasLength(1));
  });
}
