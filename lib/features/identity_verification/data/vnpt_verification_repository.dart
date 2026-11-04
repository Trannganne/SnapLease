import 'dart:typed_data';

import 'package:dio/dio.dart';

import '../../../core/network/api_client.dart';
import '../../../core/storage/token_storage.dart';
import '../models/vnpt_ekyc.dart';

class VnptVerificationRepository {
  // Share the latch across reopened panels/repository instances in this session.
  // It contains only local document IDs and a session counter, never photos/tokens.
  static final _unconfirmedAttempts = <(int, String)>{};
  final Dio _dio;
  final bool enabled;

  VnptVerificationRepository({Dio? dio, this.enabled = VnptEkycConfig.enabled})
    : _dio = dio ?? ApiClient.instance;

  bool hasUnconfirmedAttempt(String documentId) {
    _unconfirmedAttempts.removeWhere(
      (key) => key.$1 != TokenStorage.generation,
    );
    return _unconfirmedAttempts.contains((TokenStorage.generation, documentId));
  }

  Options _options(String token, {bool verification = false}) => Options(
    headers: {'Authorization': 'Bearer $token'},
    extra: {ApiClient.boundSession: true},
    // Six sequential provider requests can exceed the shared client's 10 s.
    receiveTimeout: verification ? const Duration(minutes: 5) : null,
    sendTimeout: verification ? const Duration(seconds: 60) : null,
  );

  Future<VnptDocument> loadDocument({
    required String documentId,
    required String sessionToken,
    CancelToken? cancelToken,
  }) async {
    final session = TokenStorage.generation;
    try {
      final response = await _dio.get(
        '/api/giay-to/cua-toi',
        options: _options(sessionToken),
        cancelToken: cancelToken,
      );
      if (response.data is List) {
        for (final item in response.data as List) {
          if (item is Map && item['maGiayTo'] == documentId) {
            final document = VnptDocument.fromJson(
              Map<String, dynamic>.from(item),
            );
            if (document.automaticOutcome != null) {
              _unconfirmedAttempts.remove((session, documentId));
            }
            return document;
          }
        }
      }
      throw const VnptFailure('Không tìm thấy giấy tờ trong hồ sơ của bạn.');
    } on DioException {
      throw const VnptFailure('Không thể tải kết quả VNPT. Vui lòng tải lại.');
    }
  }

  Future<void> validateStoredImages({
    required VnptDocument document,
    required String sessionToken,
    CancelToken? cancelToken,
  }) async {
    for (final url in [document.frontUrl, document.backUrl]) {
      final uri = Uri.tryParse(url ?? '');
      // Only send this session's credential to the protected API image route.
      if (uri == null ||
          uri.hasScheme ||
          uri.hasAuthority ||
          uri.hasQuery ||
          uri.hasFragment ||
          uri.pathSegments.length != 4 ||
          !uri.path.startsWith('/api/giay-to/anh/') ||
          uri.pathSegments.last.isEmpty ||
          uri.pathSegments.last.contains('/') ||
          uri.pathSegments.last.contains('\\') ||
          uri.pathSegments.last == '..') {
        throw const VnptFailure('Đường dẫn ảnh giấy tờ không hợp lệ.');
      }
      try {
        final response = await _dio.get<List<int>>(
          uri.path,
          options: _options(sessionToken)..responseType = ResponseType.bytes,
          cancelToken: cancelToken,
        );
        VnptImage.fromBytes(Uint8List.fromList(response.data ?? []));
      } on DioException {
        throw const VnptFailure(
          'Không đọc được ảnh CCCD đã lưu. Vui lòng tải lại hồ sơ.',
        );
      } on VnptFailure catch (failure) {
        throw VnptFailure(
          'Ảnh CCCD đã lưu chưa đáp ứng yêu cầu VNPT. ${failure.message} '
          'Vui lòng liên hệ nhân viên; không tải lại giấy tờ trùng số.',
        );
      }
    }
  }

  Future<VnptVerificationResult> verify({
    required String documentId,
    required VnptImage selfie,
    required String sessionToken,
    CancelToken? cancelToken,
  }) async {
    if (!enabled) {
      throw const VnptFailure(
        'Lượt xác minh VNPT thật chưa được bật cho bản chạy này.',
      );
    }
    final attempt = (TokenStorage.generation, documentId);
    if (!_unconfirmedAttempts.add(attempt)) {
      throw const VnptFailure(
        'Lượt xác minh trước chưa rõ kết quả. Chỉ tải lại hồ sơ, không gửi lại ảnh.',
        uncertain: true,
      );
    }
    try {
      final response = await _dio.post(
        '/api/giay-to/${Uri.encodeComponent(documentId)}/vnpt-xac-minh',
        data: {'selfieBase64': selfie.dataUrl},
        options: _options(sessionToken, verification: true),
        cancelToken: cancelToken,
      );
      if (response.statusCode != 200 || response.data is! Map) {
        throw const VnptFailure(
          'Chưa xác định được kết quả VNPT. Hãy tải lại kết quả.',
          uncertain: true,
        );
      }
      final result = VnptVerificationResult.fromJson(
        Map<String, dynamic>.from(response.data as Map),
      );
      if (result.documentId != documentId) {
        throw const VnptFailure(
          'Kết quả VNPT không khớp giấy tờ. Hãy tải lại hồ sơ.',
          uncertain: true,
        );
      }
      return result;
    } on DioException catch (error) {
      final status = error.response?.statusCode;
      final body = error.response?.data;
      final code =
          body is Map && body['code'] is String ? body['code'] as String : null;
      const messages = {
        'VNPT_EKYC_DISABLED':
            'Máy chủ chưa bật xác minh VNPT. Vui lòng thử lại khi được thông báo.',
        'VNPT_SELFIE_REQUIRED': 'Vui lòng chụp ảnh chân dung.',
        'VNPT_IMAGE_SIZE': 'Mỗi ảnh phải lớn hơn 0 và không quá 5 MB.',
        'VNPT_IMAGE_FORMAT': 'VNPT chỉ chấp nhận ảnh JPEG hoặc PNG hợp lệ.',
        'VNPT_IMAGE_RESOLUTION':
            'Ảnh cần cạnh ngắn tối thiểu 600 px và cạnh dài tối thiểu 900 px.',
      };
      final uncertain =
          status == null ||
          status == 409 ||
          status == 499 ||
          (status >= 500 && !(status == 503 && code == 'VNPT_EKYC_DISABLED'));
      if (!uncertain) _unconfirmedAttempts.remove(attempt);
      throw VnptFailure(
        messages[code] ??
            (status == 401
                ? 'Phiên đăng nhập đã hết hạn. Vui lòng đăng nhập lại.'
                : status == 403
                ? 'Bạn không có quyền xác minh giấy tờ này.'
                : status == 409
                ? 'Giấy tờ đã có kết quả tự động. Hãy tải lại kết quả.'
                : 'VNPT chưa hoàn tất xác minh. Hãy tải lại kết quả, không tự gửi lại ảnh.'),
        code: messages.containsKey(code) ? code : null,
        uncertain: uncertain,
      );
    }
  }
}
