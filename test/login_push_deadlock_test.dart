import 'dart:async';
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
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
import 'package:rentcam/core/widgets/snap_loading_view.dart';
import 'package:rentcam/features/auth/data/auth_repository.dart';
import 'package:rentcam/features/auth/data/google_auth_service.dart';
import 'package:rentcam/features/auth/login/bloc/login_bloc.dart';
import 'package:rentcam/features/auth/login/bloc/login_event.dart';
import 'package:rentcam/features/auth/login/bloc/login_state.dart';
import 'package:rentcam/features/auth/login/presentation/login_page.dart';
import 'package:rentcam/features/notification/data/push_service.dart';

// Every HTTP request is intercepted here. No trial API or provider is contacted.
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

ResponseBody _json(Object body, [int status = 200]) => ResponseBody.fromString(
  jsonEncode(body),
  status,
  headers: {
    Headers.contentTypeHeader: [Headers.jsonContentType],
  },
);

const _loginReply = {
  'accessToken': 'unit-new-session',
  'maTaiKhoan': 'UNIT_ACCOUNT',
};

class _Permission extends Fake implements NotificationSettings {
  @override
  AuthorizationStatus get authorizationStatus => AuthorizationStatus.authorized;
}

class _Messaging extends Fake implements FirebaseMessaging {
  final registered = StreamController<String>.broadcast(sync: true);
  final messages = StreamController<RemoteMessage>.broadcast(sync: true);
  final opened = StreamController<RemoteMessage>.broadcast(sync: true);
  final unregisterGate = Completer<void>();
  RemoteMessage? initialMessage;
  int registrations = 0;
  int unregistrations = 0;
  bool enabled = true;

  @override
  Stream<String> get onRegistered => registered.stream;

  @override
  Future<RemoteMessage?> getInitialMessage() async => initialMessage;

  @override
  Future<void> register({
    String? vapidKey,
    String? serviceWorkerScriptPath,
  }) async {
    registrations++;
    registered.add('unit-fid');
  }

  @override
  Future<void> unregister() {
    unregistrations++;
    return unregisterGate.future;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) {
    if (invocation.memberName == #requestPermission) {
      return Future<NotificationSettings>.value(
        enabled ? _Permission() : _DeniedPermission(),
      );
    }
    return super.noSuchMethod(invocation);
  }
}

class _DeniedPermission extends _Permission {
  @override
  AuthorizationStatus get authorizationStatus => AuthorizationStatus.denied;
}

class _Push extends PushService {
  final _Messaging fake;
  _Push(this.fake);

  @override
  FirebaseMessaging get messaging => fake;

  @override
  Stream<RemoteMessage> get foregroundMessages => fake.messages.stream;

  @override
  Stream<RemoteMessage> get openedMessages => fake.opened.stream;
}

class _GoogleAuth extends GoogleAuthService {
  @override
  Future<String?> acquireFirebaseIdToken() async => 'unit-firebase-id-token';
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late HttpClientAdapter originalAdapter;
  const notifications = MethodChannel('vn.rentcam.rentcam/notifications');
  late List<MethodCall> nativeCalls;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    TokenStorage.beforeSessionChange = null;
    TokenStorage.sessionCleanups.clear();
    originalAdapter = ApiClient.instance.httpClientAdapter;
    nativeCalls = [];
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(notifications, (call) async {
          nativeCalls.add(call);
          return call.method == 'show' ? true : null;
        });
  });

  tearDown(() {
    TokenStorage.beforeSessionChange = null;
    ApiClient.instance.httpClientAdapter = originalAdapter;
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(notifications, null);
  });

  test('expired push binding cannot deadlock session cleanup or login', () async {
    SharedPreferences.setMockInitialValues({
      'flutter.access_token': 'unit-expired-session',
      'flutter.session_account_id': 'UNIT_OLD_ACCOUNT',
    });
    final messaging = _Messaging();
    final push = _Push(messaging);
    final acceptedBinding = Completer<void>();
    var loginRequests = 0;
    ApiClient.instance.httpClientAdapter = _Http((request) {
      if (request.path == '/api/thong-bao/fcm-token') {
        if (request.headers['Authorization'] == 'Bearer unit-expired-session') {
          return _json({}, 401);
        }
        if (!acceptedBinding.isCompleted) acceptedBinding.complete();
        return _json({'id': 'UNIT_DEVICE'});
      }
      if (request.path == '/api/auth/login') {
        loginRequests++;
        return _json(_loginReply);
      }
      if (request.method == 'DELETE') return _json({}, 204);
      throw StateError('Unexpected mocked request');
    });
    LoginBloc? bloc;
    try {
      final cleared = TokenStorage.changes.first;
      await push.start();
      // Regression: onError -> deleteToken -> unlink -> same _binding Future.
      await cleared.timeout(const Duration(seconds: 1));
      expect(await TokenStorage.getToken(), isNull);
      expect(TokenStorage.isChanging, isFalse);
      expect(messaging.unregisterGate.isCompleted, isFalse);

      bloc = LoginBloc(authRepository: AuthRepository());
      final completed = bloc.stream.firstWhere(
        (state) => state.status == LoginStatus.success,
      );
      bloc.add(
        const LoginSubmitted(
          emailOrPhone: 'unit.customer',
          password: 'unit-only-not-a-real-password',
        ),
      );
      await completed.timeout(const Duration(seconds: 1));
      expect(await TokenStorage.getToken(), 'unit-new-session');
      expect(await TokenStorage.getAccountId(), 'UNIT_ACCOUNT');
      expect(loginRequests, 1);
      expect(messaging.registrations, 1);

      // Optional transport cleanup can be slow; new registration stays ordered.
      messaging.unregisterGate.complete();
      await acceptedBinding.future.timeout(const Duration(seconds: 1));
      expect(messaging.registrations, 2);
    } finally {
      messaging.enabled = false;
      if (!messaging.unregisterGate.isCompleted) {
        messaging.unregisterGate.complete();
      }
      if (bloc != null) await bloc.close();
      await push.dispose();
      await messaging.registered.close();
      await messaging.messages.close();
      await messaging.opened.close();
    }
  });

  Future<void> flushPush() async {
    for (var i = 0; i < 20; i++) {
      await Future<void>.delayed(Duration.zero);
    }
  }

  Future<_Push> startPush(
    _Messaging messaging,
    FutureOr<ResponseBody> Function(RequestOptions) reply,
  ) async {
    messaging.unregisterGate.complete();
    ApiClient.instance.httpClientAdapter = _Http(reply);
    final push = _Push(messaging);
    addTearDown(() async {
      await push.dispose();
      await messaging.registered.close();
      await messaging.messages.close();
      await messaging.opened.close();
    });
    await push.start();
    await flushPush();
    return push;
  }

  test(
    'Google login uses backend session for existing FCM registration and logout',
    () async {
      final requests = <RequestOptions>[];
      final messaging = _Messaging();
      await startPush(messaging, (request) {
        requests.add(request);
        if (request.path == '/api/auth/google') {
          return _json(_loginReply);
        }
        return request.method == 'DELETE'
            ? _json({}, 204)
            : _json({'id': 'UNIT_DEVICE'});
      });
      final bloc = LoginBloc(
        authRepository: AuthRepository(googleAuth: _GoogleAuth()),
      );
      addTearDown(bloc.close);
      final completed = bloc.stream.firstWhere(
        (state) => state.status == LoginStatus.success,
      );
      bloc.add(const GoogleLoginSubmitted());
      await completed.timeout(const Duration(seconds: 2));
      await flushPush();
      expect(requests.first.data, {
        'idToken': 'unit-firebase-id-token',
        'soDienThoai': null,
      });
      final registration = requests.singleWhere(
        (request) => request.path == '/api/thong-bao/fcm-token',
      );
      expect(registration.headers['Authorization'], 'Bearer unit-new-session');
      expect(registration.data, {'fid': 'unit-fid', 'platform': 'ANDROID'});
      await TokenStorage.deleteToken();
      await flushPush();
      expect(requests.last.method, 'DELETE');
      expect(requests.last.headers['Authorization'], 'Bearer unit-new-session');
      expect(await TokenStorage.getToken(), isNull);
    },
  );

  const incoming = RemoteMessage(
    messageId: 'unit-message',
    data: {
      'notificationId': 'UNIT_NOTICE',
      'eventCode': 'RETURN_DUE_24H',
      'targetType': 'HOP_DONG',
      'targetId': 'UNIT_CONTRACT',
    },
    notification: RemoteNotification(
      title: 'SNAPLEASE',
      body: 'Bạn có thông báo mới.',
    ),
  );

  test(
    'login registers FID once and logout removes the captured binding',
    () async {
      final requests = <RequestOptions>[];
      final messaging = _Messaging();
      final push = await startPush(messaging, (request) {
        requests.add(request);
        return request.method == 'DELETE'
            ? _json({}, 204)
            : _json({'id': 'UNIT_DEVICE'});
      });
      expect(requests, isEmpty);
      await TokenStorage.saveToken('unit-session', accountId: 'UNIT_ACCOUNT');
      await flushPush();
      messaging.registered.add('unit-fid');
      await flushPush();
      expect(requests.where((r) => r.method == 'POST'), hasLength(1));
      expect(requests.single.data, {'fid': 'unit-fid', 'platform': 'ANDROID'});
      expect(requests.single.extra[ApiClient.boundSession], isTrue);
      expect(
        (await SharedPreferences.getInstance()).getString(
          'push_device_registration_id',
        ),
        'UNIT_DEVICE',
      );
      await TokenStorage.deleteToken();
      await flushPush();
      final cleanup = requests.last;
      expect(cleanup.method, 'DELETE');
      expect(cleanup.path, '/api/thong-bao/fcm-token/UNIT_DEVICE');
      expect(cleanup.headers['Authorization'], 'Bearer unit-session');
      expect(cleanup.extra[ApiClient.sessionCleanup], isTrue);
      expect(nativeCalls.where((c) => c.method == 'cancelAll'), isNotEmpty);
      expect(push.pendingNotificationId, isNull);
    },
  );

  test(
    'restored device binding is revoked even when permission is now denied',
    () async {
      SharedPreferences.setMockInitialValues({
        'access_token': 'unit-restored-session',
        'push_device_registration_id': 'UNIT_RESTORED_DEVICE',
      });
      final requests = <RequestOptions>[];
      final messaging = _Messaging()..enabled = false;
      await startPush(messaging, (request) {
        requests.add(request);
        return _json({}, 204);
      });
      expect(messaging.registrations, 0);
      expect(messaging.unregistrations, 1);
      expect(requests.single.method, 'DELETE');
      expect(
        requests.single.path,
        '/api/thong-bao/fcm-token/UNIT_RESTORED_DEVICE',
      );
      expect(
        requests.single.headers['Authorization'],
        'Bearer unit-restored-session',
      );
      expect(
        (await SharedPreferences.getInstance()).getString(
          'push_device_registration_id',
        ),
        isNull,
      );
    },
  );

  test(
    'foreground push preserves payload and displays one card per notification',
    () async {
      SharedPreferences.setMockInitialValues({'access_token': 'unit-session'});
      final messaging = _Messaging();
      final push = await startPush(
        messaging,
        (_) => _json({'id': 'UNIT_DEVICE'}),
      );
      var updates = 0;
      final subscription = push.updates.stream.listen((_) => updates++);
      addTearDown(subscription.cancel);
      final opened = <String>[];
      final openSubscription = push.opens.stream.listen(opened.add);
      addTearDown(openSubscription.cancel);
      messaging.messages.add(incoming);
      // Backend retries can have a different transport message ID.
      messaging.messages.add(
        const RemoteMessage(
          messageId: 'unit-redelivery',
          data: {'notificationId': 'UNIT_NOTICE'},
          notification: RemoteNotification(
            title: 'SNAPLEASE',
            body: 'Bạn có thông báo mới.',
          ),
        ),
      );
      await flushPush();
      final shown = nativeCalls.where((c) => c.method == 'show').toList();
      expect(shown, hasLength(1));
      expect(shown.single.arguments, {
        'notificationId': 'UNIT_NOTICE',
        'messageId': 'unit-message',
        'title': 'SNAPLEASE',
        'body': 'Bạn có thông báo mới.',
      });
      expect(updates, 2);
      expect(push.pendingNotificationId, isNull);
      messaging.opened.add(incoming);
      messaging.opened.add(incoming);
      await flushPush();
      expect(opened, ['UNIT_NOTICE']);
    },
  );

  test(
    'signed-out messages and data-only refreshes never create a local card',
    () async {
      final messaging = _Messaging();
      await startPush(messaging, (_) => _json({'id': 'UNIT_DEVICE'}));
      messaging.messages.add(incoming);
      await flushPush();
      await TokenStorage.saveToken('unit-session');
      await flushPush();
      messaging.messages.add(
        const RemoteMessage(
          messageId: 'unit-silent',
          data: {'notificationId': 'UNIT_SILENT'},
        ),
      );
      await flushPush();
      expect(nativeCalls.where((c) => c.method == 'show'), isEmpty);
    },
  );

  test(
    'initial tap survives login and duplicate open callbacks are ignored',
    () async {
      final messaging = _Messaging()..initialMessage = incoming;
      final push = await startPush(
        messaging,
        (_) => _json({'id': 'UNIT_DEVICE'}),
      );
      expect(push.pendingNotificationId, 'UNIT_NOTICE');
      final opened = <String>[];
      final subscription = push.opens.stream.listen(opened.add);
      addTearDown(subscription.cancel);
      await TokenStorage.saveToken('unit-session');
      await flushPush();
      expect(opened, ['UNIT_NOTICE']);
      messaging.opened.add(incoming);
      messaging.opened.add(incoming);
      await flushPush();
      expect(opened, ['UNIT_NOTICE']);
      expect(nativeCalls.where((c) => c.method == 'show'), isEmpty);
    },
  );

  test(
    'old DELETE finishes before same-device binding for the new account',
    () async {
      SharedPreferences.setMockInitialValues({
        'access_token': 'unit-old-session',
      });
      final requests = <RequestOptions>[];
      final deleteGate = Completer<ResponseBody>();
      addTearDown(() {
        if (!deleteGate.isCompleted) deleteGate.complete(_json({}, 204));
      });
      final messaging = _Messaging();
      await startPush(messaging, (request) {
        requests.add(request);
        return request.method == 'DELETE'
            ? deleteGate.future
            : _json({'id': 'UNIT_DEVICE'});
      });
      await TokenStorage.saveToken('unit-new-session');
      await flushPush();
      expect(requests.map((r) => r.method), ['POST', 'DELETE']);
      expect(await TokenStorage.getToken(), 'unit-new-session');
      deleteGate.complete(_json({}, 204));
      await flushPush();
      expect(requests.map((r) => r.method), ['POST', 'DELETE', 'POST']);
      expect(requests.last.headers['Authorization'], 'Bearer unit-new-session');
    },
  );

  test(
    'late registration is revoked with its old credential before a new binding',
    () async {
      SharedPreferences.setMockInitialValues({
        'access_token': 'unit-old-session',
      });
      final requests = <RequestOptions>[];
      final oldBinding = Completer<ResponseBody>();
      addTearDown(() {
        if (!oldBinding.isCompleted) {
          oldBinding.complete(_json({'id': 'UNIT_DEVICE'}));
        }
      });
      final messaging = _Messaging();
      await startPush(messaging, (request) {
        requests.add(request);
        if (request.method == 'DELETE') return _json({}, 204);
        if (request.headers['Authorization'] == 'Bearer unit-old-session') {
          return oldBinding.future;
        }
        return _json({'id': 'UNIT_DEVICE'});
      });
      await TokenStorage.saveToken('unit-new-session');
      await flushPush();
      expect(requests, hasLength(1));
      oldBinding.complete(_json({'id': 'UNIT_DEVICE'}));
      await flushPush();
      expect(requests.map((r) => r.method), ['POST', 'DELETE', 'POST']);
      expect(requests[1].headers['Authorization'], 'Bearer unit-old-session');
      expect(requests.last.headers['Authorization'], 'Bearer unit-new-session');
      expect(await TokenStorage.getToken(), 'unit-new-session');
    },
  );

  testWidgets(
    'cold-start tap opens the authenticated notification after the router frame',
    (tester) async {
      SharedPreferences.setMockInitialValues({'access_token': 'unit-session'});
      ApiClient.instance.httpClientAdapter = _Http((request) {
        if (request.path == '/api/auth/me') {
          return _json({
            'maTaiKhoan': 'UNIT_ACCOUNT',
            'tenDangNhap': 'unit.customer',
            'vaiTro': 'ADMIN',
          });
        }
        if (request.path == '/api/dong-may') {
          return _json({'duLieu': [], 'tongSo': 0});
        }
        if (const [
          '/api/hop-dong/cua-toi',
          '/api/danh-muc',
          '/api/thuong-hieu',
          '/api/cua-hang',
        ].contains(request.path)) {
          return _json([]);
        }
        if (request.path == '/api/thong-bao/UNIT_NOTICE') {
          return _json({
            'maThongBao': 'UNIT_NOTICE',
            'loai': 'HOP_DONG',
            'tieuDe': 'UNIT_PUSH_DETAIL',
            'noiDung': 'UNIT_PUSH_BODY',
            'thoiGianGui': '2026-11-06T01:00:00Z',
            'daDoc': true,
          });
        }
        return _json({});
      });
      final push = PushService.instance;
      await tester.pumpWidget(const RentCamApp());
      push.pendingNotificationId = 'UNIT_NOTICE';
      push.opens.add('UNIT_NOTICE');
      push.opens.add('UNIT_NOTICE');
      for (var i = 0; i < 12; i++) {
        await tester.pump(const Duration(milliseconds: 50));
      }
      expect(
        AppRouter
            .router
            .routerDelegate
            .currentConfiguration
            .last
            .matchedLocation,
        '/notification/UNIT_NOTICE',
      );
      expect(find.text('UNIT_PUSH_DETAIL'), findsWidgets);
      expect(push.pendingNotificationId, isNull);
      expect(AppRouter.router.canPop(), isTrue);
      AppRouter.router.pop();
      await tester.pumpAndSettle();
      expect(
        AppRouter
            .router
            .routerDelegate
            .currentConfiguration
            .last
            .matchedLocation,
        AppRouter.home,
      );
      await tester.pumpWidget(const SizedBox());
    },
  );

  test(
    'late cleanup 401 uses its original session and preserves the new one',
    () async {
      SharedPreferences.setMockInitialValues({
        'flutter.access_token': 'unit-current-session',
        'flutter.session_account_id': 'UNIT_CURRENT_ACCOUNT',
      });
      String? authorization;
      ApiClient.instance.httpClientAdapter = _Http((request) {
        authorization = request.headers['Authorization'] as String?;
        return _json({}, 401);
      });
      await expectLater(
        ApiClient.instance.delete<void>(
          '/api/thong-bao/fcm-token/UNIT_OLD_DEVICE',
          options: Options(
            headers: {'Authorization': 'Bearer unit-old-session'},
            extra: {'sessionCleanup': true},
          ),
        ),
        throwsA(isA<DioException>()),
      );
      expect(authorization, 'Bearer unit-old-session');
      expect(await TokenStorage.getToken(), 'unit-current-session');
      expect(await TokenStorage.getAccountId(), 'UNIT_CURRENT_ACCOUNT');
    },
  );

  Future<void> showLogin(WidgetTester tester, ResponseBody reply) async {
    ApiClient.instance.httpClientAdapter = _Http((_) => reply);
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
    await tester.pump();
    await tester.enterText(find.byType(TextField).at(0), 'unit.customer');
    await tester.enterText(find.byType(TextField).at(1), 'unit-only-password');
    final button = find.byType(PrimaryButton);
    await tester.ensureVisible(button);
    await tester.tap(button);
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 50));
    }
  }

  testWidgets('successful login ends loading and navigates home', (
    tester,
  ) async {
    await showLogin(tester, _json(_loginReply));
    expect(find.text('UNIT_HOME'), findsOneWidget);
    expect(find.text('Đang đăng nhập'), findsNothing);
  });

  testWidgets('rejected login ends loading and displays the server error', (
    tester,
  ) async {
    await showLogin(tester, _json({}, 401));
    expect(
      find.text('Sai mật khẩu hoặc tài khoản không tồn tại.'),
      findsOneWidget,
    );
    expect(find.text('UNIT_HOME'), findsNothing);
    expect(
      tester
          .widget<SnapLoadingOverlay>(find.byType(SnapLoadingOverlay))
          .loading,
      isFalse,
    );
  });
}
