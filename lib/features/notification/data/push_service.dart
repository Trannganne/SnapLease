import 'dart:async';
import 'package:dio/dio.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';
import '../../../core/network/api_client.dart';
import '../../../core/storage/token_storage.dart';

/// Push is transport only. Targets are resolved by authenticated Backend APIs.
class PushService with WidgetsBindingObserver {
  static final instance = PushService();
  static const _deviceIdKey = 'push_device_registration_id';
  static const _notifications = MethodChannel(
    'vn.rentcam.rentcam/notifications',
  );
  final updates = StreamController<void>.broadcast();
  final opens = StreamController<String>.broadcast();
  final _seen = <String>{};
  final _received = <String>{};
  final _subscriptions = <StreamSubscription<dynamic>>[];
  String? _deviceId;
  String? _boundFid;
  String? pendingNotificationId;
  int _generation = 0;
  Future<void> _binding = Future.value();
  Future<void> _transport = Future.value();
  bool _started = false;
  FirebaseMessaging get messaging => FirebaseMessaging.instance;
  Stream<RemoteMessage> get foregroundMessages => FirebaseMessaging.onMessage;
  Stream<RemoteMessage> get openedMessages =>
      FirebaseMessaging.onMessageOpenedApp;
  bool get _isAndroid =>
      !kIsWeb && defaultTargetPlatform == TargetPlatform.android;

  Future<void> start() async {
    if (_started) return;
    _started = true;
    WidgetsBinding.instance.addObserver(this);
    TokenStorage.beforeSessionChange = unlink;
    _subscriptions.add(
      TokenStorage.changes.listen((_) => unawaited(syncSession())),
    );
    _subscriptions.add(
      messaging.onRegistered.listen((fid) {
        final generation = _generation;
        _binding = _binding.then((_) => _bind(fid, generation)).catchError((
          Object _,
        ) {
          updates.add(null);
        });
      }),
    );
    _subscriptions.add(foregroundMessages.listen(_receive));
    _subscriptions.add(openedMessages.listen(_open));
    final generation = _generation;
    final prefs = await SharedPreferences.getInstance();
    if (generation == _generation) _deviceId = prefs.getString(_deviceIdKey);
    if (_isAndroid) {
      try {
        await _notifications.invokeMethod<void>('initialize');
      } on MissingPluginException {
        // Other platforms and isolated Dart tests have no Android presenter.
      } on PlatformException {
        // Inbox and device registration must remain usable.
      }
    }
    try {
      final initial = await messaging.getInitialMessage();
      if (initial != null) _open(initial);
    } catch (_) {
      updates.add(null);
    }
    await syncSession();
  }

  Future<void> _receive(RemoteMessage message) async {
    updates.add(null);
    final notification = message.notification;
    if (!_isAndroid || notification == null || message.messageId == null) {
      return;
    }
    final generation = _generation;
    final token = await TokenStorage.getToken();
    if (token == null || generation != _generation || TokenStorage.isChanging) {
      return;
    }
    final id = message.data['notificationId'];
    if (id is! String || id.isEmpty || !_received.add(id)) return;
    if (_received.length > 128) _received.remove(_received.first);
    try {
      final shown = await _notifications.invokeMethod<bool>('show', {
        'notificationId': id,
        'messageId': message.messageId,
        'title': notification.title,
        'body': notification.body,
      });
      if (shown != true) _received.remove(id);
    } on MissingPluginException {
      _received.remove(id);
    } on PlatformException {
      _received.remove(id);
    }
  }

  void _open(RemoteMessage message) {
    final id = message.data['notificationId'];
    if (id is! String || id.isEmpty || !_seen.add(id)) return;
    if (_seen.length > 128) _seen.remove(_seen.first);
    pendingNotificationId = id;
    opens.add(id);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      updates.add(null);
      unawaited(syncSession());
    }
  }

  Future<void> syncSession() async {
    final generation = _generation;
    final token = await TokenStorage.getToken();
    if (generation != _generation) return;
    if (token == null) {
      unawaited(_queueTransport(() => messaging.unregister()));
      return;
    }
    if (pendingNotificationId case final String id) opens.add(id);
    try {
      final permission = await messaging.requestPermission();
      if (generation != _generation || await TokenStorage.getToken() != token) {
        return;
      }
      if (permission.authorizationStatus == AuthorizationStatus.denied) {
        await unlink(preservePending: true);
        return;
      }
      await _queueTransport(() async {
        if (generation != _generation ||
            await TokenStorage.getToken() != token) {
          return;
        }
        await messaging.register();
      });
    } catch (_) {
      updates.add(null);
    } // In-app notifications remain usable; no false success.
  }

  Future<void> _bind(String fid, int generation) async {
    final token = await TokenStorage.getToken();
    if (generation != _generation || token == null || TokenStorage.isChanging) {
      return;
    }
    if (_boundFid == fid && _deviceId != null) return;
    final response = await ApiClient.instance.post(
      '/api/thong-bao/fcm-token',
      data: {
        'fid': fid,
        'platform':
            defaultTargetPlatform == TargetPlatform.iOS ? 'IOS' : 'ANDROID',
      },
      options: Options(
        headers: {'Authorization': 'Bearer $token'},
        extra: {ApiClient.boundSession: true},
      ),
    );
    final id = (response.data as Map)['id'] as String;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_deviceIdKey, id);
    if (generation == _generation && await TokenStorage.getToken() == token) {
      _deviceId = id;
      _boundFid = fid;
    } else {
      await prefs.remove(_deviceIdKey);
      await _unlinkDevice(id, token);
    }
  }

  Future<void> unlink({bool preservePending = false}) async {
    final oldToken = await TokenStorage.getToken();
    ++_generation;
    final prefs = await SharedPreferences.getInstance();
    final id = _deviceId ?? prefs.getString(_deviceIdKey);
    _deviceId = null;
    _boundFid = null;
    if (oldToken != null && !preservePending) {
      pendingNotificationId = null;
      _seen.clear();
    }
    _received.clear();
    // A binding 401 can be awaiting TokenStorage.deleteToken(), which calls
    // this hook. Waiting for _binding here would wait on that same request.
    // Queue SDK operations in order, but never make auth wait for transport.
    unawaited(_queueTransport(() => messaging.unregister()));
    if (id != null && oldToken != null) {
      // Finish old-session DELETE before a new POST can reuse the same row.
      _binding = _binding.then((_) => _unlinkDevice(id, oldToken));
    }
    await prefs.remove(_deviceIdKey);
    if (_isAndroid) {
      try {
        await _notifications.invokeMethod<void>('cancelAll');
      } on MissingPluginException {
        // No native notifications exist in Dart tests or on other platforms.
      } on PlatformException {
        updates.add(null);
      }
    }
  }

  Future<void> dispose() async {
    WidgetsBinding.instance.removeObserver(this);
    if (TokenStorage.beforeSessionChange == unlink) {
      TokenStorage.beforeSessionChange = null;
    }
    for (final subscription in _subscriptions) {
      await subscription.cancel();
    }
  }

  Future<void> _queueTransport(Future<void> Function() operation) {
    _transport = _transport.then((_) => operation()).catchError((Object _) {
      updates.add(null);
    });
    return _transport;
  }

  Future<void> _unlinkDevice(String id, String oldToken) async {
    try {
      await ApiClient.instance.delete(
        '/api/thong-bao/fcm-token/$id',
        options: Options(
          headers: {'Authorization': 'Bearer $oldToken'},
          extra: {ApiClient.sessionCleanup: true},
        ),
      );
    } catch (_) {
      // Transport unregistration remains queued even if the old binding expired.
      updates.add(null);
    }
  }
}
