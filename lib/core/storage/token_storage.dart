import 'dart:async';
import 'dart:convert';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

class TokenStorage {
  static const String _tokenKey = 'access_token';
  static const String _accountKey = 'session_account_id';
  static const String _rememberKey = 'remember_login';
  static const String _sessionKey = 'encrypted_session_v1';
  static const _crypto = MethodChannel('vn.rentcam.rentcam/crypto');
  static final _sessions = Expando<_Session>();
  static int generation = 0;
  static int _changing = 0;
  static bool get isChanging => _changing > 0;
  static final _willChange = StreamController<void>.broadcast(sync: true);
  static Stream<void> get willChange => _willChange.stream;
  static final Set<Future<void> Function()> sessionCleanups = {};
  static final _changes = StreamController<void>.broadcast(sync: true);
  static Stream<void> get changes => _changes.stream;
  static Future<void> Function()? beforeSessionChange;

  // Legacy credentials are readable until bootstrap so existing session cleanup
  // can still capture them. main always restores before starting app services.
  static _Session _session(SharedPreferences prefs) =>
      _sessions[prefs] ??= _Session(
        token: prefs.getString(_tokenKey),
        accountId: prefs.getString(_accountKey),
      );

  // Run once per launch, before Router, AccountCubit and PushService. Old plain
  // credentials have no recorded consent and must not restore a login.
  static Future<void> restoreSession() async {
    final prefs = await SharedPreferences.getInstance();
    _sessions[prefs] = _Session();
    try {
      final encrypted = prefs.getString(_sessionKey);
      if (prefs.getBool(_rememberKey) == true && encrypted != null) {
        final plain = await _crypto.invokeMethod<String>('decryptSession', {
          'data': encrypted,
        });
        final data = jsonDecode(plain ?? 'null');
        if (data is! Map ||
            data['token'] is! String ||
            (data['token'] as String).trim().isEmpty ||
            (data['accountId'] != null && data['accountId'] is! String)) {
          throw const FormatException();
        }
        _sessions[prefs] = _Session(
          token: data['token'] as String,
          accountId: data['accountId'] as String?,
          rememberMe: true,
        );
      }
    } on Exception {
      // Unreadable/invalidated Keystore data requires a fresh login.
    }
    await prefs.remove(_tokenKey);
    await prefs.remove(_accountKey);
    if (_session(prefs).token == null) {
      await prefs.remove(_rememberKey);
      await prefs.remove(_sessionKey);
      await prefs.remove('persistedMaGiuCho');
    }
  }

  static Future<String> _encrypt(_Session session) async {
    final encrypted = await _crypto.invokeMethod<String>('encryptSession', {
      'data': jsonEncode({
        'token': session.token,
        'accountId': session.accountId,
      }),
    });
    if (encrypted == null || encrypted.isEmpty) {
      throw const FormatException('Cannot store session');
    }
    return encrypted;
  }

  // Keep the existing opaque-token/session interface used throughout the app.
  // Session events never contain credentials.
  static Future<void> saveToken(
    String token, {
    String? accountId,
    bool rememberMe = false,
  }) async {
    generation++;
    _changing++;
    _willChange.add(null);
    try {
      for (final cleanup in List.of(sessionCleanups)) {
        await cleanup();
      }
      await beforeSessionChange?.call();
      final prefs = await SharedPreferences.getInstance();
      final session = _Session(
        token: token,
        accountId: accountId == null || accountId.isEmpty ? null : accountId,
        rememberMe: rememberMe,
      );
      final encrypted = rememberMe ? await _encrypt(session) : null;
      // Replace any old remembered session only after login/encryption succeeds.
      await prefs.setBool(_rememberKey, false);
      await prefs.remove(_sessionKey);
      await prefs.remove(_tokenKey);
      await prefs.remove(_accountKey);
      await prefs.remove('persistedMaGiuCho');
      if (encrypted != null) {
        await prefs.setString(_sessionKey, encrypted);
        await prefs.setBool(_rememberKey, true);
      }
      _sessions[prefs] = session;
      _changes.add(null);
    } finally {
      _changing--;
    }
  }

  static Future<String?> getToken() async =>
      _session(await SharedPreferences.getInstance()).token;

  static Future<String?> getAccountId() async =>
      _session(await SharedPreferences.getInstance()).accountId;

  static Future<bool> bindAccount(
    String token,
    String accountId,
    int expectedGeneration,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    final session = _session(prefs);
    if (isChanging ||
        generation != expectedGeneration ||
        session.token != token) {
      return false;
    }
    if (session.accountId == accountId) return true;
    if (session.rememberMe) {
      final encrypted = await _encrypt(
        _Session(token: token, accountId: accountId, rememberMe: true),
      );
      if (isChanging || generation != expectedGeneration) return false;
      await prefs.setString(_sessionKey, encrypted);
    }
    if (isChanging || generation != expectedGeneration) return false;
    session.accountId = accountId;
    return generation == expectedGeneration;
  }

  static Future<void> deleteToken() async {
    generation++;
    _changing++;
    _willChange.add(null);
    try {
      for (final cleanup in List.of(sessionCleanups)) {
        await cleanup();
      }
      await beforeSessionChange?.call();
    } finally {
      try {
        // Invalid credentials must be removed even if optional push cleanup fails.
        final prefs = await SharedPreferences.getInstance();
        _sessions[prefs] = _Session();
        await prefs.remove(_rememberKey);
        await prefs.remove(_sessionKey);
        await prefs.remove(_tokenKey);
        await prefs.remove(_accountKey);
        await prefs.remove('persistedMaGiuCho');
        _changes.add(null);
      } finally {
        _changing--;
      }
    }
  }
}

class _Session {
  final String? token;
  String? accountId;
  final bool rememberMe;
  _Session({this.token, this.accountId, this.rememberMe = false});
}
