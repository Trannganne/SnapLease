import 'package:dio/dio.dart';
import 'dart:io' show HttpDate;
import '../../../core/network/api_client.dart';
import '../../../core/network/customer_error_message.dart';
import '../../../core/storage/token_storage.dart';
import 'google_auth_service.dart';

class AuthRepository {
  final Dio _dio;
  final GoogleAuthService _googleAuth;
  String? _pendingGoogleIdToken;
  int _googleAttempt = 0;

  AuthRepository({Dio? dio, GoogleAuthService? googleAuth})
    : _dio = dio ?? ApiClient.instance,
      _googleAuth = googleAuth ?? GoogleAuthService.instance;

  void cancelGoogleLogin() {
    _googleAttempt++;
    _pendingGoogleIdToken = null;
  }

  Future<Map<String, dynamic>?> startGoogleLogin() async {
    cancelGoogleLogin();
    final attempt = _googleAttempt;
    final token = await _googleAuth.acquireFirebaseIdToken();
    // Closing the login page while the chooser is open cancels the exchange.
    if (token == null || attempt != _googleAttempt) return null;
    _pendingGoogleIdToken = token;
    return _exchangeGoogleToken();
  }

  Future<Map<String, dynamic>> confirmGooglePhone(String phone) =>
      _exchangeGoogleToken(phone: phone);

  Future<Map<String, dynamic>> _exchangeGoogleToken({String? phone}) async {
    final token = _pendingGoogleIdToken;
    if (token == null) throw const GoogleLoginFailure();
    try {
      final response = await _dio.post(
        '/api/auth/google',
        data: {'idToken': token, 'soDienThoai': phone},
        options: Options(extra: {ApiClient.boundSession: true}),
      );
      final data = response.data;
      if (response.statusCode != 200 ||
          data is! Map ||
          data['accessToken'] is! String ||
          (data['accessToken'] as String).trim().isEmpty ||
          (data['maTaiKhoan'] != null && data['maTaiKhoan'] is! String)) {
        throw const GoogleLoginFailure();
      }
      cancelGoogleLogin();
      return Map<String, dynamic>.from(data);
    } on DioException catch (error) {
      final status = error.response?.statusCode;
      final data = error.response?.data;
      final code = data is Map ? data['code'] : null;
      if ((status == 400 && code == 'PHONE_REQUIRED_FOR_GOOGLE_SIGNUP') ||
          (status == 409 && code == 'PHONE_ALREADY_USED' && phone != null)) {
        // Keep the token in memory only while waiting for explicit confirmation.
        throw GoogleLoginFailure(code: code as String);
      }
      cancelGoogleLogin();
      throw GoogleLoginFailure(
        kind:
            status == 503
                ? GoogleLoginFailureKind.unavailable
                : error.response == null
                ? GoogleLoginFailureKind.network
                : GoogleLoginFailureKind.rejected,
      );
    } catch (_) {
      cancelGoogleLogin();
      rethrow;
    }
  }

  Future<ContactUpdateResult> updateContact({
    required String email,
    required String soDienThoai,
    required String sessionToken,
  }) async {
    try {
      final response = await _dio.put(
        '/api/auth/lien-he',
        data: {'email': email.trim(), 'soDienThoai': soDienThoai.trim()},
        options: Options(
          headers: {'Authorization': 'Bearer $sessionToken'},
          extra: {ApiClient.boundSession: true},
        ),
      );
      final data = response.data;
      if (response.statusCode != 200 ||
          data is! Map ||
          data['email'] is! String ||
          data['soDienThoai'] is! String ||
          data['emailDaXacMinh'] is! bool ||
          data['yeuCauDangNhapLai'] is! bool) {
        throw const ContactUpdateFailure(
          message:
              'Chưa xác nhận được kết quả. Vui lòng mở lại hồ sơ để kiểm tra.',
        );
      }
      return ContactUpdateResult(
        email: data['email'] as String,
        soDienThoai: data['soDienThoai'] as String,
        emailDaXacMinh: data['emailDaXacMinh'] as bool,
        yeuCauDangNhapLai: data['yeuCauDangNhapLai'] as bool,
      );
    } on DioException catch (error) {
      final data = error.response?.data;
      final code = data is Map ? data['code'] : null;
      final status = error.response?.statusCode;
      throw ContactUpdateFailure(
        code: (status == 400 || status == 409) && code is String ? code : null,
        message: customerErrorMessage(
          error,
          fallback: 'Không thể cập nhật thông tin liên hệ. Vui lòng thử lại.',
        ),
      );
    }
  }

  Future<void> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    final generation = TokenStorage.generation;
    final token = await TokenStorage.getToken();
    if (token == null ||
        TokenStorage.isChanging ||
        generation != TokenStorage.generation) {
      throw const ChangePasswordFailure(authenticationRequired: true);
    }
    try {
      final response = await _dio.put(
        '/api/auth/doi-mat-khau',
        data: {'matKhauCu': currentPassword, 'matKhauMoi': newPassword},
        options: Options(
          headers: {'Authorization': 'Bearer $token'},
          extra: {ApiClient.boundSession: true},
        ),
      );
      if (response.statusCode != 204) {
        throw const ChangePasswordFailure(
          message:
              'Chưa xác nhận được kết quả đổi mật khẩu. Vui lòng đăng nhập lại để kiểm tra.',
        );
      }
    } on DioException catch (error) {
      final status = error.response?.statusCode;
      if (status == 401) {
        throw const ChangePasswordFailure(authenticationRequired: true);
      }
      final data = error.response?.data;
      final message = data is Map ? data['loi'] : null;
      if (status == 400 && message is String && message.isNotEmpty) {
        throw ChangePasswordFailure(
          message: customerErrorMessage(message),
          currentPasswordError: message.contains('Mật khẩu hiện tại'),
        );
      }
      throw ChangePasswordFailure(
        message:
            error.response == null
                ? 'Không thể kết nối đến máy chủ. Vui lòng kiểm tra mạng. Nếu yêu cầu đã được gửi, hãy đăng nhập lại để kiểm tra kết quả.'
                : status == 429
                ? 'Thao tác quá nhanh. Vui lòng chờ rồi thử lại.'
                : 'Không thể đổi mật khẩu lúc này. Vui lòng thử lại sau.',
      );
    }
  }

  Future<void> requestEmailVerification() async {
    final generation = TokenStorage.generation;
    final token = await TokenStorage.getToken();
    if (token == null ||
        TokenStorage.isChanging ||
        generation != TokenStorage.generation) {
      throw const PasswordRecoveryFailure(
        RecoveryFailureKind.authenticationRequired,
      );
    }
    await _passwordRequest(
      '/api/auth/email/xac-minh/gui',
      null,
      expectedStatus: 202,
      sessionToken: token,
    );
  }

  Future<void> verifyEmail(String token) => _passwordRequest(
    '/api/auth/email/xac-minh',
    {'token': token},
    expectedStatus: 204,
  );

  Future<void> requestPasswordRecovery(String email) async {
    await _passwordRequest('/api/auth/quen-mat-khau', {
      'emailHoacSoDienThoai': email.trim(),
    }, expectedStatus: 202);
  }

  Future<void> resetPassword({
    required String resetToken,
    required String newPassword,
  }) async {
    await _passwordRequest('/api/auth/dat-lai-mat-khau', {
      'resetToken': resetToken,
      'matKhauMoi': newPassword,
    }, expectedStatus: 204);
  }

  Future<void> _passwordRequest(
    String path,
    Map<String, String>? data, {
    required int expectedStatus,
    String? sessionToken,
  }) async {
    try {
      final response = await _dio.post(
        path,
        data: data,
        options: Options(
          extra: {ApiClient.boundSession: true},
          headers:
              sessionToken == null
                  ? null
                  : {'Authorization': 'Bearer $sessionToken'},
        ),
      );
      if (response.statusCode != expectedStatus) {
        throw const PasswordRecoveryFailure(
          RecoveryFailureKind.unknown,
          uncertain: true,
        );
      }
    } on DioException catch (e) {
      final status = e.response?.statusCode;
      if (status == 401 && sessionToken != null) {
        throw const PasswordRecoveryFailure(
          RecoveryFailureKind.authenticationRequired,
        );
      }
      if (status == 400 &&
          e.response?.data is Map &&
          e.response?.data['code'] == 'EMAIL_REQUIRED') {
        throw const PasswordRecoveryFailure(RecoveryFailureKind.emailRequired);
      }
      if (status == 409 &&
          e.response?.data is Map &&
          e.response?.data['code'] == 'VERIFIED_EMAIL_ALREADY_USED') {
        throw const PasswordRecoveryFailure(RecoveryFailureKind.emailConflict);
      }
      if (status == 429) {
        DateTime? retryAt;
        final value = e.response?.headers.value('retry-after');
        if (value != null) {
          final seconds = int.tryParse(value);
          if (seconds != null && seconds >= 0) {
            retryAt = DateTime.now().toUtc().add(Duration(seconds: seconds));
          } else {
            try {
              retryAt = HttpDate.parse(value).toUtc();
            } catch (_) {}
          }
        }
        throw PasswordRecoveryFailure(
          RecoveryFailureKind.rateLimited,
          retryAt: retryAt,
        );
      }
      if (status == 400 &&
          e.response?.data is Map &&
          e.response?.data['code'] == 'INVALID_AUTH_LINK') {
        throw const PasswordRecoveryFailure(RecoveryFailureKind.invalidLink);
      }
      if (status == 400) {
        throw const PasswordRecoveryFailure(RecoveryFailureKind.validation);
      }
      if (e.response == null) {
        throw const PasswordRecoveryFailure(
          RecoveryFailureKind.network,
          uncertain: true,
        );
      }
      throw PasswordRecoveryFailure(
        RecoveryFailureKind.unknown,
        uncertain: status != null && status >= 500,
      );
    }
  }

  Future<Map<String, dynamic>> getMe({required String sessionToken}) async {
    final response = await _dio.get(
      '/api/auth/me',
      options: Options(
        headers: {'Authorization': 'Bearer $sessionToken'},
        extra: {ApiClient.boundSession: true},
      ),
    );
    return Map<String, dynamic>.from(response.data as Map);
  }

  Future<Map<String, dynamic>> login(String username, String password) async {
    try {
      final response = await _dio.post(
        '/api/auth/login',
        data: {'tenDangNhap': username, 'matKhau': password},
        // A rejected login must not invalidate an unrelated existing session.
        options: Options(extra: {ApiClient.boundSession: true}),
      );

      return response.data as Map<String, dynamic>;
    } on DioException catch (e) {
      if (e.response != null) {
        if (e.response?.statusCode == 400) {
          throw Exception(
            e.response?.data['loi'] ?? 'Thông tin đăng nhập không hợp lệ.',
          );
        } else if (e.response?.statusCode == 401) {
          throw Exception('Sai mật khẩu hoặc tài khoản không tồn tại.');
        }
      }
      throw Exception(customerErrorMessage(e));
    } catch (e) {
      throw Exception(customerErrorMessage(e));
    }
  }

  Future<Map<String, dynamic>> register(
    String username,
    String email,
    String phone,
    String password,
  ) async {
    try {
      final response = await _dio.post(
        '/api/auth/register',
        data: {
          'tenDangNhap': username,
          'email': email,
          'soDienThoai': phone,
          'matKhau': password,
        },
      );

      return response.data as Map<String, dynamic>;
    } on DioException catch (e) {
      if (e.response != null) {
        if (e.response?.statusCode == 400 || e.response?.statusCode == 409) {
          throw Exception(
            e.response?.data['loi'] ?? 'Đã xảy ra lỗi, vui lòng thử lại.',
          );
        }
      }
      throw Exception(customerErrorMessage(e));
    } catch (e) {
      throw Exception(customerErrorMessage(e));
    }
  }
}

class ContactUpdateResult {
  final String email, soDienThoai;
  final bool emailDaXacMinh, yeuCauDangNhapLai;
  const ContactUpdateResult({
    required this.email,
    required this.soDienThoai,
    required this.emailDaXacMinh,
    required this.yeuCauDangNhapLai,
  });
}

class ContactUpdateFailure implements Exception {
  final String? code;
  final String message;
  const ContactUpdateFailure({this.code, required this.message});
  @override
  String toString() => 'ContactUpdateFailure';
}

class ChangePasswordFailure implements Exception {
  final String? message;
  final bool authenticationRequired;
  final bool currentPasswordError;
  const ChangePasswordFailure({
    this.message,
    this.authenticationRequired = false,
    this.currentPasswordError = false,
  });
  @override
  String toString() => 'ChangePasswordFailure';
}

enum RecoveryFailureKind {
  authenticationRequired,
  emailRequired,
  emailConflict,
  rateLimited,
  invalidLink,
  validation,
  network,
  unknown,
}

class PasswordRecoveryFailure implements Exception {
  final RecoveryFailureKind kind;
  final DateTime? retryAt;
  final bool uncertain;
  const PasswordRecoveryFailure(
    this.kind, {
    this.retryAt,
    this.uncertain = false,
  });
  @override
  String toString() => 'PasswordRecoveryFailure(${kind.name})';
}
