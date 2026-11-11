import 'dart:io' show SocketException;
import 'package:dio/dio.dart';

/// Converts transport failures and untrusted server text at the UI boundary.
/// Never changes the response, request, or business/reconciliation decisions.
String customerErrorMessage(
  Object? error, {
  String fallback = 'Chưa thể tải dữ liệu. Vui lòng thử lại.',
}) {
  const offline =
      'Không có kết nối Internet. Vui lòng kiểm tra mạng và thử lại.';
  const unavailable = 'Không thể kết nối đến hệ thống. Vui lòng thử lại sau.';
  const server = 'Hệ thống đang gặp sự cố. Vui lòng thử lại sau ít phút.';
  const timeout = 'Kết nối mất quá nhiều thời gian. Vui lòng thử lại.';
  const expired = 'Phiên đăng nhập đã hết hạn. Vui lòng đăng nhập lại.';
  bool networkUnavailable(SocketException socket) =>
      const [100, 101, 10050, 10051].contains(socket.osError?.errorCode);

  if (error is DioException) {
    final status = error.response?.statusCode;
    if (status == 401) return expired;
    if (status != null && status >= 500) return server;
    if (status == 408 ||
        status == 504 ||
        const [
          DioExceptionType.connectionTimeout,
          DioExceptionType.sendTimeout,
          DioExceptionType.receiveTimeout,
        ].contains(error.type)) {
      return timeout;
    }
    if (error.type == DioExceptionType.connectionError ||
        error.error is SocketException) {
      final cause = error.error;
      return cause is SocketException && networkUnavailable(cause)
          ? offline
          : unavailable;
    }
    if (status == 429) return 'Thao tác quá nhanh. Vui lòng chờ rồi thử lại.';
    final body = error.response?.data;
    if (status != null && status >= 400 && status < 500 && body is Map) {
      for (final key in ['loi', 'title', 'detail']) {
        final value = body[key];
        if (value is String && value.trim().isNotEmpty) {
          return customerErrorMessage(value, fallback: fallback);
        }
      }
    }
    return fallback;
  }
  if (error is SocketException) {
    return networkUnavailable(error) ? offline : unavailable;
  }
  if (error == null) return fallback;
  final message =
      error
          .toString()
          .replaceFirst(
            RegExp(
              r'^(?:(?:Exception|FormatException|Bad state|StateError):\s*)+',
            ),
            '',
          )
          .trim();
  // Older repositories wrap errors in strings. Keep those diagnostics out of UI.
  if (RegExp(
    r'\b(?:HTTP|status(?: code)?)[\s:=]*(?:401)\b',
    caseSensitive: false,
  ).hasMatch(message)) {
    return expired;
  }
  if (RegExp(
    r'\b(?:HTTP|status(?: code)?)[\s:=]*5\d\d\b',
    caseSensitive: false,
  ).hasMatch(message)) {
    return server;
  }
  if (RegExp(
    r'connectionTimeout|receiveTimeout|sendTimeout|timed? out|timeout',
    caseSensitive: false,
  ).hasMatch(message)) {
    return timeout;
  }
  if (RegExp(
    r'SocketException|connection error|connectionError|connection refused|failed host lookup',
    caseSensitive: false,
  ).hasMatch(message)) {
    return unavailable;
  }
  if (message.isEmpty ||
      message.length > 500 ||
      RegExp(
        r'https?://|\b(?:\d{1,3}\.){3}\d{1,3}\b|\b(?:DioException|FormatException|TypeError|StackTrace|SqlException|SQLException|database|SQL|SQLSTATE|table|column|constraint|Npgsql|Postgres|SQLite|backend|DbUpdateException|InvalidOperationException)\b|\b(?:System|Microsoft)\.|\b(?:SELECT|INSERT|UPDATE|DELETE)\b.+\b(?:FROM|INTO|SET)\b|\bHTTP\s*\d{3}\b|status code|#\d+\s|<html|is not a subtype|access_token|Bearer\s',
        caseSensitive: false,
      ).hasMatch(message)) {
    return fallback;
  }
  // Business messages in the app are Vietnamese; programming errors are not.
  return RegExp(r'[À-ỹĐđ]').hasMatch(message) ? message : fallback;
}
