import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show debugPrint, kDebugMode;
import 'dart:typed_data';
import 'dart:convert';
import 'package:shared_preferences/shared_preferences.dart';
import '../../services/appendix_pdf_service.dart';
import '../../../../core/network/api_client.dart';
import '../../../../core/network/api_config.dart';
import '../../domain/models/extension_models.dart';
import '../../domain/models/settlement_view.dart';
import '../../domain/models/contract_cancellation_summary.dart';
import '../../../../core/storage/token_storage.dart';
import 'package:crypto/crypto.dart';
import '../../../auth/data/auth_repository.dart';

class HandoverConfirmationFailure implements Exception {
  final String message;
  final bool uncertain;
  const HandoverConfirmationFailure(this.message, {this.uncertain = false});

  @override
  String toString() => message;
}

class ContractRepository {
  final Dio _dio;

  ContractRepository({Dio? dio}) : _dio = dio ?? ApiClient.instance;

  Future<bool> isCurrentCustomer(String customerId) async {
    final token = await TokenStorage.getToken();
    if (token == null || token.isEmpty) return false;
    final me = await AuthRepository(dio: _dio).getMe(sessionToken: token);
    return me['vaiTro'] == 'KHACH_HANG' && me['maKhachThue'] == customerId;
  }

  Future<void> confirmHandover(
    String id, {
    required String sessionToken,
  }) async {
    try {
      final response = await _dio.post(
        '/api/hop-dong/${Uri.encodeComponent(id)}/xac-nhan-ban-giao',
        options: Options(
          headers: {'Authorization': 'Bearer $sessionToken'},
          extra: {ApiClient.boundSession: true},
        ),
      );
      final data = response.data;
      if (response.statusCode != 200 ||
          data is! Map ||
          data['maHopDong'] != id ||
          data['trangThai'] != 'DANG_THUE' ||
          data['daXacNhanBanGiao'] != true) {
        throw const HandoverConfirmationFailure(
          'Chưa rõ kết quả xác nhận. Vui lòng tải lại hợp đồng để kiểm tra.',
          uncertain: true,
        );
      }
    } on DioException catch (error) {
      final status = error.response?.statusCode;
      final uncertain = status == null || status == 408 || status >= 500;
      final body = error.response?.data;
      final message = body is Map ? body['loi'] : null;
      throw HandoverConfirmationFailure(
        uncertain
            ? 'Chưa rõ kết quả xác nhận. Vui lòng tải lại hợp đồng để kiểm tra.'
            : message is String && message.trim().isNotEmpty
            ? message
            : switch (status) {
              401 => 'Phiên đăng nhập đã hết hạn.',
              403 => 'Bạn không có quyền xác nhận bàn giao hợp đồng này.',
              404 || 405 =>
                'Không tìm thấy hợp đồng hoặc chức năng xác nhận bàn giao trên máy chủ. Vui lòng liên hệ cửa hàng.',
              _ => 'Không thể xác nhận bàn giao. Vui lòng thử lại sau.',
            },
        uncertain: uncertain,
      );
    }
  }

  // Only a recovery key is local; financial state always comes from Backend.
  Future<Map<String, dynamic>?> pendingSettlementOperation(String id) async {
    final raw = (await SharedPreferences.getInstance()).getString(
      'settlement_operation_$id',
    );
    return raw == null
        ? null
        : Map<String, dynamic>.from(jsonDecode(raw) as Map);
  }

  Future<void> rememberSettlementOperation(
    String id,
    Map<String, dynamic>? marker,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    if (marker == null) {
      await prefs.remove('settlement_operation_$id');
    } else {
      await prefs.setString('settlement_operation_$id', jsonEncode(marker));
    }
  }

  Future<Map<String, dynamic>> reconcileSettlementOperation(
    String id,
    String operation,
    String kind,
  ) async {
    final response = await _dio.get(
      '/api/hop-dong/$id/quyet-toan/thao-tac/$operation',
      queryParameters: {'loai': kind},
    );
    final json = Map<String, dynamic>.from(response.data as Map);
    if (json['maHopDong'] != id || json['daGhiNhan'] is! bool) {
      throw const FormatException('Chưa đối soát được thao tác.');
    }
    return json;
  }

  Future<SettlementView> getSettlement(String contractId) async {
    try {
      final response = await _dio.get('/api/hop-dong/$contractId/quyet-toan');
      return SettlementView.fromJson(
        Map<String, dynamic>.from(response.data as Map),
        contractId,
      );
    } on DioException catch (error) {
      throw _settlementFailure(error);
    }
  }

  Future<void> sendSettlementFeedback(
    String contractId, {
    required String hash,
    required String operationId,
    required String type,
    String? paymentId,
    String? reason,
    String? feedbackId,
    num? expectedAmount,
    String? replySeenAt,
  }) async {
    try {
      await _dio.post(
        '/api/hop-dong/$contractId/quyet-toan/phan-hoi',
        data: {
          'operationId': operationId,
          'maBamQuyetToan': hash,
          'loai': type,
          'maThanhToan': paymentId,
          'lyDo': reason,
          'phanHoiId': feedbackId,
          'soTienXacNhan': expectedAmount,
          'traLoiLucUtcDaXem': replySeenAt,
        },
      );
    } on DioException catch (error) {
      throw _settlementFailure(error, writing: true);
    }
  }

  Future<String> createSettlementCollection(
    String contractId, {
    required String hash,
    required String operationId,
  }) async {
    try {
      final response = await _dio.post(
        '/api/hop-dong/$contractId/quyet-toan/thu-them',
        data: {
          'operationId': operationId,
          'maBamQuyetToan': hash,
          'phuongThuc': 'VI_DIEN_TU',
        },
      );
      final json = Map<String, dynamic>.from(response.data as Map);
      if (json['maThanhToan'] is! String || json['maHopDong'] != contractId) {
        throw const SettlementFailure(
          'Chưa xác định khoản thu. Hãy tải lại để đối soát.',
          uncertain: true,
        );
      }
      return json['maThanhToan'] as String;
    } on DioException catch (error) {
      throw _settlementFailure(error, writing: true);
    }
  }

  SettlementFailure _settlementFailure(
    DioException error, {
    bool writing = false,
  }) {
    final status = error.response?.statusCode;
    final uncertain =
        writing && (status == null || status == 408 || status >= 500);
    final body = error.response?.data;
    final message =
        body is Map ? body['loi'] ?? body['title'] ?? body['detail'] : null;
    return SettlementFailure(
      uncertain
          ? 'Chưa rõ kết quả. Không gửi lại; hãy tải lại để đối soát.'
          : message?.toString() ?? 'Không thể tải hoặc xử lý quyết toán.',
      uncertain: uncertain,
    );
  }

  Future<Map<String, dynamic>> getAppendix(String id) async =>
      Map<String, dynamic>.from(
        (await _dio.get('/api/gia-han/$id')).data as Map,
      );
  Future<Uint8List> loadAppendixPdf(String id) async {
    var row = await getAppendix(id);
    if (row['maBamTepPdf'] == null) {
      if (row['trangThai'] != 'CHO_KY') {
        throw StateError(
          'Chưa có bản PDF đã lưu của phụ lục này. Vui lòng liên hệ cửa hàng.',
        );
      }
      final bytes = await AppendixPdfService().generate(row);
      try {
        await _dio.put(
          '/api/gia-han/$id/tep-pdf',
          data: Stream.fromIterable([bytes]),
          options: Options(
            headers: {
              'Content-Type': 'application/pdf',
              'Content-Length': bytes.length,
            },
          ),
        );
      } on DioException {
        row = await getAppendix(id);
        if (row['maBamTepPdf'] == null) rethrow;
      }
    }
    final response = await _dio.get<List<int>>(
      '/api/gia-han/$id/tep-pdf',
      options: Options(responseType: ResponseType.bytes),
    );
    return Uint8List.fromList(response.data!);
  }

  Future<Map<String, dynamic>> getCancellation(String id) async {
    try {
      return Map<String, dynamic>.from(
        (await _dio.get('/api/hop-dong/$id/huy-truoc-ban-giao')).data as Map,
      );
    } on DioException catch (error) {
      throw _cancellationFailure(error);
    }
  }

  Future<String> cancellationOperationKey(String id) async {
    final account = await TokenStorage.getAccountId();
    final token = await TokenStorage.getToken();
    final scope = sha256.convert(utf8.encode(account ?? token ?? 'signed-out'));
    return 'cancellation_operation_${scope}_$id';
  }

  Future<Map<String, dynamic>?> pendingCancellationOperation(String key) async {
    final raw = (await SharedPreferences.getInstance()).getString(key);
    return raw == null
        ? null
        : Map<String, dynamic>.from(jsonDecode(raw) as Map);
  }

  Future<void> rememberCancellationOperation(
    String key,
    Map<String, dynamic>? value,
  ) async {
    final prefs = await SharedPreferences.getInstance();
    if (value == null) {
      await prefs.remove(key);
    } else {
      await prefs.setString(key, jsonEncode(value));
    }
  }

  Future<Map<String, dynamic>> requestCancellation(
    String id,
    String reason, {
    required String operationId,
    String? sessionToken,
  }) async {
    try {
      final response = await _dio.post(
        '/api/hop-dong/$id/huy-truoc-ban-giao',
        data: {'lyDo': reason, 'operationId': operationId},
        options: Options(
          headers: {
            if (sessionToken != null) 'Authorization': 'Bearer $sessionToken',
          },
          extra: {ApiClient.boundSession: true},
        ),
      );
      final data = response.data;
      if (response.statusCode != 200 ||
          data is! Map ||
          data['maHopDong'] != id ||
          data['trangThai'] != 'DA_HUY') {
        throw const CancellationFailure(
          'Chưa xác định kết quả hủy. Vui lòng đối soát trước khi thử lại.',
          uncertain: true,
        );
      }
      return Map<String, dynamic>.from(data);
    } on DioException catch (e) {
      throw _cancellationFailure(e);
    }
  }

  CancellationFailure _cancellationFailure(DioException error) {
    final status = error.response?.statusCode;
    final data = error.response?.data;
    final uncertain = status == null || status == 408 || status >= 500;
    return CancellationFailure(
      uncertain
          ? 'Chưa xác định kết quả hủy. Vui lòng đối soát; thử lại sẽ giữ nguyên mã thao tác và lý do.'
          : data is Map && data['loi'] is String
          ? data['loi'] as String
          : switch (status) {
            400 =>
              'Lý do hoặc mã thao tác hủy không hợp lệ. Lý do tối đa 500 ký tự.',
            401 => 'Phiên đăng nhập đã hết hạn. Vui lòng đăng nhập lại.',
            403 => 'Bạn không có quyền hủy hợp đồng này.',
            404 => 'Không tìm thấy hợp đồng thuộc tài khoản của bạn.',
            409 =>
              'Hợp đồng không còn đủ điều kiện hủy hoặc dữ liệu đã thay đổi. Vui lòng tải lại.',
            _ => 'Không thể hủy hợp đồng. Vui lòng thử lại.',
          },
      uncertain: uncertain,
    );
  }

  Future<ExtensionQuote> previewExtension(String id, DateTime date) async {
    try {
      final response = await _dio.get(
        '/api/hop-dong/$id/du-kien-gia-han',
        queryParameters: {'thoiHanTraMoi': date.toIso8601String()},
      );
      return ExtensionQuote.fromJson(Map<String, dynamic>.from(response.data));
    } on DioException catch (error) {
      final data = error.response?.data;
      if (data is Map && data['coTheGiaHan'] is bool) {
        return ExtensionQuote.fromJson(Map<String, dynamic>.from(data));
      }
      throw _extensionFailure(error);
    }
  }

  Future<Map<String, dynamic>> requestExtension(
    String id,
    DateTime date,
    String reason,
  ) async {
    try {
      final response = await _dio.post(
        '/api/hop-dong/$id/yeu-cau-gia-han',
        data: {
          'thoiHanTraMoi': date.toIso8601String(),
          'lyDoGiaHan': reason.trim(),
          'ghiChu': null,
        },
      );
      final data = Map<String, dynamic>.from(response.data);
      if (response.statusCode != 201 ||
          data['maHopDong'] != id ||
          data['maPhuLuc'] is! String ||
          data['trangThai'] != 'CHO_XAC_NHAN') {
        throw const ExtensionFailure(
          'Chưa xác định kết quả gửi yêu cầu. Hãy tải lại hợp đồng.',
          uncertain: true,
        );
      }
      return data;
    } on DioException catch (error) {
      throw _extensionFailure(error, posting: true);
    }
  }

  ExtensionFailure _extensionFailure(
    DioException error, {
    bool posting = false,
  }) {
    final data = error.response?.data;
    final status = error.response?.statusCode;
    final uncertain =
        posting && (status == null || status == 408 || status >= 500);
    final message =
        data is Map ? data['loi'] ?? data['lyDo'] ?? data['title'] : null;
    return ExtensionFailure(
      uncertain
          ? 'Chưa xác định kết quả gửi yêu cầu. Không tự gửi lại; hãy tải lại để đối soát phụ lục.'
          : message?.toString() ??
              switch (status) {
                401 => 'Phiên đăng nhập đã hết hạn.',
                403 => 'Bạn không có quyền gia hạn hợp đồng này.',
                404 => 'Không tìm thấy hợp đồng thuộc tài khoản của bạn.',
                _ => 'Không thể xử lý gia hạn. Vui lòng thử lại.',
              },
      uncertain: uncertain,
    );
  }

  Future<List<int>> getHandoverImage(String url) async {
    final base = Uri.parse(ApiConfig.baseUrl);
    final uri = base.resolve(url);
    if (!['http', 'https'].contains(uri.scheme) || uri.userInfo.isNotEmpty) {
      throw const FormatException('Đường dẫn ảnh không hợp lệ.');
    }
    // Only the configured API origin receives the authenticated interceptor.
    final sameOrigin = uri.origin == base.origin;
    final client =
        sameOrigin
            ? _dio
            : Dio(
              BaseOptions(
                connectTimeout: const Duration(seconds: 10),
                receiveTimeout: const Duration(seconds: 10),
              ),
            );
    try {
      final response = await client.get<List<int>>(
        uri.toString(),
        options: Options(
          responseType: ResponseType.bytes,
          followRedirects: false,
        ),
      );
      final bytes = response.data;
      if (bytes == null || bytes.isEmpty) {
        throw const FormatException('Ảnh rỗng.');
      }
      return bytes;
    } finally {
      if (!sameOrigin) client.close();
    }
  }

  Future<Map<String, dynamic>> getContractById(String contractId) async {
    Response<dynamic>? response;
    try {
      response = await _dio.get('/api/hop-dong/$contractId');
      final data = Map<String, dynamic>.from(response.data as Map);
      if (kDebugMode) {
        debugPrint(
          '[contracts] endpoint=GET /api/hop-dong/{id} '
          'status=${response.statusCode ?? 'none'} exception=none',
        );
      }
      return data;
    } on DioException catch (e) {
      if (kDebugMode) {
        debugPrint(
          '[contracts] endpoint=GET /api/hop-dong/{id} '
          'status=${e.response?.statusCode ?? 'none'} '
          'exception=DioException.${e.type.name}',
        );
      }
      rethrow;
    } catch (error) {
      if (kDebugMode) {
        debugPrint(
          '[contracts] endpoint=GET /api/hop-dong/{id} '
          'status=${response?.statusCode ?? 'none'} '
          'exception=${error.runtimeType}',
        );
      }
      rethrow;
    }
  }

  Future<void> cancelContract(String contractId) async {
    try {
      final response = await _dio.post('/api/hop-dong/$contractId/huy');
      if (response.statusCode != 200 ||
          response.data is! Map ||
          response.data['maHopDong'] != contractId ||
          response.data['trangThai'] != 'DA_HUY') {
        throw const CancellationFailure(
          'Chưa xác định kết quả hủy trước ký. Vui lòng tải lại để đối soát.',
          uncertain: true,
        );
      }
    } on DioException catch (e) {
      throw _cancellationFailure(e);
    }
  }
}

class SettlementFailure implements Exception {
  final String message;
  final bool uncertain;
  const SettlementFailure(this.message, {this.uncertain = false});
  @override
  String toString() => message;
}
