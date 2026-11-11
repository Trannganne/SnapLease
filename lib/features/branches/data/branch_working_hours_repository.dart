import 'package:dio/dio.dart';
import '../../../core/network/api_client.dart';
import '../domain/branch_working_hours.dart';

class BranchWorkingHoursRepository {
  final Dio _dio;
  BranchWorkingHoursRepository({Dio? dio}) : _dio = dio ?? ApiClient.instance;

  Future<BranchWorkingHours> getWorkingHours(String branchId) async {
    try {
      final response = await _dio.get(
        '/api/cua-hang/${Uri.encodeComponent(branchId)}/lich-lam-viec',
      );
      if (response.statusCode != 200 || response.data is! Map) {
        throw const FormatException();
      }
      return BranchWorkingHours.fromJson(
        branchId,
        Map<String, dynamic>.from(response.data as Map),
      );
    } on DioException {
      throw const BranchWorkingHoursFailure(
        'Không thể tải giờ hoạt động của cửa hàng. Vui lòng thử lại.',
      );
    } on FormatException {
      throw const BranchWorkingHoursFailure(
        'Chưa xác định được giờ hoạt động của cửa hàng. Vui lòng thử lại.',
      );
    }
  }

  Future<void> validateReturnTime(
    String branchId,
    DateTime returnDate, {
    DateTime? pickupDate,
  }) async {
    final hours = await getWorkingHours(branchId);
    if (!hours.allowsReturn(returnDate)) {
      throw const BranchWorkingHoursFailure(returnOutsideWorkingHoursMessage);
    }
    if (pickupDate != null && !hours.allowsPickup(pickupDate)) {
      throw const BranchWorkingHoursFailure(pickupOutsideWorkingHoursMessage);
    }
  }
}
