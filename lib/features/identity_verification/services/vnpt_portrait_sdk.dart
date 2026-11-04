import 'dart:convert';

import 'package:flutter/services.dart';

import '../../../core/network/api_config.dart';
import '../models/vnpt_ekyc.dart';

/// Broker-provided APP authorization, never Token ID/Token Key/Access Token.
/// This is a local bridge input, not an invented backend HTTP contract.
class VnptPortraitSession {
  final String authorization;
  final DateTime expiresAt;
  final String comparisonImageHash;
  final String clientSession;
  final String challengeCode;
  final Map<String, String> gatewayUrls;

  const VnptPortraitSession({
    required this.authorization,
    required this.expiresAt,
    required this.comparisonImageHash,
    required this.clientSession,
    required this.challengeCode,
    required this.gatewayUrls,
  });
}

/// SDK evidence only. Completion/matching/liveness never grants HOP_LE locally.
class VnptPortraitEvidence {
  final VnptImage selfie;
  final String compareFaceJson;
  final String livenessFaceJson;
  final String? clientSession;

  const VnptPortraitEvidence({
    required this.selfie,
    required this.compareFaceJson,
    required this.livenessFaceJson,
    this.clientSession,
  });
}

class VnptPortraitSdk {
  static const _channel = MethodChannel('vn.rentcam.rentcam/vnpt_portrait');
  static final _attemptedSessions = <String>{};
  final String backendBaseUrl;
  bool _busy = false;

  VnptPortraitSdk({String? backendBaseUrl})
    : backendBaseUrl = backendBaseUrl ?? ApiConfig.baseUrl;

  /// Native advanced oval capture with all SDK service calls disabled.
  Future<VnptImage?> capture() async {
    final data = await _invoke('capturePortrait', const {});
    if (data == null) return null;
    if (data['serviceCallsEnabled'] != false) {
      throw const VnptFailure('Chế độ chụp SDK không hợp lệ.');
    }
    return _image(data);
  }

  /// Not called by the current static-image backend flow. Requires a real broker
  /// and server-side evidence binding/finalization before enabling in the UI.
  Future<VnptPortraitEvidence> verify({
    required VnptPortraitSession session,
    required bool consent,
  }) async {
    if (!consent) {
      throw const VnptFailure('Cần đồng ý trước khi xác minh bằng SDK.');
    }
    final origin = Uri.tryParse(backendBaseUrl);
    final ttl = session.expiresAt.difference(DateTime.now());
    if (origin == null ||
        origin.scheme != 'https' ||
        origin.host.isEmpty ||
        origin.host.endsWith('vnpt.vn') ||
        origin.userInfo.isNotEmpty ||
        origin.hasQuery ||
        origin.hasFragment ||
        ttl <= Duration.zero ||
        ttl > const Duration(minutes: 15) ||
        !RegExp(r'^Bearer [^\s]+$').hasMatch(session.authorization) ||
        session.authorization.length > 8192 ||
        [
          session.comparisonImageHash,
          session.clientSession,
          session.challengeCode,
        ].any((v) => v.trim().isEmpty)) {
      throw const VnptFailure('Chưa có phiên proxy SDK hợp lệ từ máy chủ.');
    }
    for (final key in ['upload', 'compare', 'liveness', 'maskedFace', 'log']) {
      final uri = Uri.tryParse(session.gatewayUrls[key] ?? '');
      if (uri == null ||
          uri.scheme != origin.scheme ||
          uri.host != origin.host ||
          uri.port != origin.port ||
          uri.userInfo.isNotEmpty ||
          uri.hasQuery ||
          uri.hasFragment) {
        throw const VnptFailure('Đường dẫn proxy SDK chưa hợp lệ.');
      }
    }
    final attempt =
        '$backendBaseUrl|${session.clientSession}|${session.challengeCode}';
    if (!_attemptedSessions.add(attempt)) {
      throw const VnptFailure(
        'Phiên SDK đã được sử dụng. Kiểm tra kết quả trên máy chủ, không gửi lại.',
        uncertain: true,
      );
    }
    Map<Object?, Object?>? data;
    try {
      data = await _invoke('verifyPortrait', {
        'consent': true,
        'backendBaseUrl': backendBaseUrl,
        'sessionAuthorization': session.authorization,
        'expiresAtEpochMs': session.expiresAt.millisecondsSinceEpoch,
        'comparisonImageHash': session.comparisonImageHash,
        'clientSession': session.clientSession,
        'challengeCode': session.challengeCode,
        'gatewayUrls': session.gatewayUrls,
      });
    } on VnptFailure catch (error) {
      if (!error.uncertain) _attemptedSessions.remove(attempt);
      rethrow;
    }
    if (data == null ||
        data['serviceCallsEnabled'] != true ||
        !_isObject(data['compareFaceResult']) ||
        !_isObject(data['livenessFaceResult'])) {
      throw const VnptFailure(
        'Lượt SDK chưa rõ kết quả. Kiểm tra trạng thái, không tự gửi lại.',
        uncertain: true,
      );
    }
    VnptImage selfie;
    try {
      selfie = _image(data);
    } on VnptFailure {
      throw const VnptFailure(
        'Ảnh SDK chưa hợp lệ. Kiểm tra trạng thái, không gửi lại.',
        uncertain: true,
      );
    }
    return VnptPortraitEvidence(
      selfie: selfie,
      compareFaceJson: data['compareFaceResult'] as String,
      livenessFaceJson: data['livenessFaceResult'] as String,
      clientSession:
          data['clientSession'] is String
              ? data['clientSession'] as String
              : null,
    );
  }

  Future<Map<Object?, Object?>?> _invoke(
    String method,
    Map<String, Object?> args,
  ) async {
    if (_busy) {
      throw const VnptFailure('Đang có một lượt camera VNPT.');
    }
    _busy = true;
    try {
      return await _channel.invokeMapMethod<Object?, Object?>(method, args);
    } on MissingPluginException {
      throw const VnptFailure(
        'VNPT Portrait SDK chưa có trong bản ứng dụng này.',
      );
    } on PlatformException catch (error) {
      final preflight = const [
        'SDK_BUSY',
        'SDK_SESSION_REQUIRED',
        'CAMERA_ACCESS_DENIED',
        'SDK_LAUNCH_FAILED',
        'PROVIDER_CREDENTIALS_FORBIDDEN',
      ].contains(error.code);
      throw VnptFailure(
        error.code == 'CAMERA_ACCESS_DENIED'
            ? 'Vui lòng cấp quyền Camera trong Cài đặt ứng dụng.'
            : 'Chưa hoàn tất VNPT Portrait SDK. Kiểm tra trạng thái trước khi thử lại.',
        code: error.code,
        uncertain: method == 'verifyPortrait' && !preflight,
      );
    } finally {
      _busy = false;
    }
  }

  VnptImage _image(Map<Object?, Object?> data) {
    final bytes = data['selfieBytes'];
    if (bytes is! Uint8List) {
      throw const VnptFailure('SDK chưa trả về ảnh hợp lệ.');
    }
    return VnptImage.fromBytes(bytes);
  }

  bool _isObject(Object? value) {
    if (value is! String) return false;
    try {
      final json = jsonDecode(value);
      return json is Map && json.isNotEmpty;
    } catch (_) {
      return false;
    }
  }
}
