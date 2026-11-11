import '../domain/models/contract_summary_model.dart';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart' show debugPrint, kDebugMode;
import '../../../core/network/api_client.dart';
import 'repositories/contract_repository.dart';
import 'contract_detail_data.dart';
import '../domain/models/extension_models.dart';
import '../domain/models/contract_return_deadline.dart';

class ContractListRepository {
  final Dio _dio;
  ContractListRepository({Dio? dio}) : _dio = dio ?? ApiClient.instance;

  Future<RentalJournal> getJournal() async {
    try {
      final response = await _dio.get('/api/hop-dong/cua-toi/nhat-ky');
      final data = response.data;
      if (data is! Map || data['lichSu'] is! List) {
        throw const FormatException();
      }
      return RentalJournal(
        bookedCount: _number(data['soHopDongDaDat'])?.toInt(),
        cancelledCount: _number(data['soHopDongDaHuy'])?.toInt(),
        totalPaid: _number(data['tongTienDaThanhToan']),
        contracts: await _mapContracts(
          data['lichSu'] as List,
          optionalDetails: true,
        ),
      );
    } on DioException catch (error) {
      throw Exception(switch (error.response?.statusCode) {
        401 => 'Phiên đăng nhập đã hết hạn. Vui lòng đăng nhập lại.',
        403 => 'Tài khoản chưa có quyền xem nhật ký đặt thuê.',
        404 => 'Nhật ký đặt thuê hiện chưa khả dụng. Vui lòng thử lại sau.',
        _ when error.response == null =>
          'Không thể kết nối đến máy chủ. Vui lòng kiểm tra mạng.',
        _ => 'Không thể tải nhật ký đặt thuê. Vui lòng thử lại.',
      });
    } on FormatException {
      throw Exception(
        'Dữ liệu nhật ký đặt thuê chưa hợp lệ. Vui lòng thử lại sau.',
      );
    }
  }

  static num? _number(Object? value) {
    final number =
        value is num
            ? value
            : value is String
            ? num.tryParse(value)
            : null;
    return number?.isFinite == true ? number : null;
  }

  static DateTime? _date(Object? value) =>
      value is String ? DateTime.tryParse(value) : null;

  Future<List<ContractSummaryModel>> getContracts() async {
    try {
      late final List data;
      Response<dynamic>? response;
      // Keep list diagnostics separate from the detail reads below.
      try {
        response = await _dio.get('/api/hop-dong/cua-toi');
        data = response.data as List;
      } catch (error) {
        if (kDebugMode) {
          final status =
              error is DioException
                  ? error.response?.statusCode
                  : response?.statusCode;
          final type =
              error is DioException
                  ? 'DioException.${error.type.name}'
                  : error.runtimeType;
          debugPrint(
            '[contracts] endpoint=GET /api/hop-dong/cua-toi '
            'status=${status ?? 'none'} exception=$type',
          );
        }
        rethrow;
      }
      if (kDebugMode) {
        debugPrint(
          '[contracts] endpoint=GET /api/hop-dong/cua-toi '
          'status=${response.statusCode ?? 'none'} exception=none',
        );
      }

      return await _mapContracts(data);
    } catch (e) {
      if (e is DioException) rethrow;
      throw Exception('Lỗi khi tải danh sách hợp đồng: $e');
    }
  }

  Future<List<ContractSummaryModel>> _mapContracts(
    List data, {
    bool optionalDetails = false,
  }) async {
    return Future.wait(
      data.map((json) async {
        if (json is! Map ||
            json['maHopDong'] is! String ||
            (json['maHopDong'] as String).isEmpty) {
          throw const FormatException();
        }
        // The list endpoint omits supplements. Re-read renewable contracts so
        // approved dates and pending requests remain consistent with details.
        DateTime? returnDate = _date(json['thoiGianTraDuKien']);
        ExtensionSummary? extension;
        ContractReturnDeadline? returnDeadline;
        var originalStatus = json['trangThai'] as String? ?? '';
        if ([
          'DA_KY',
          'CHO_BAN_GIAO',
          'DANG_THUE',
          'CHO_HOAN_TRA',
        ].contains(json['trangThai'])) {
          try {
            final detail = await ContractRepository(
              dio: _dio,
            ).getContractById(json['maHopDong']);
            final model =
                ContractDetailData.fromJson(detail, json['maHopDong']).contract;
            returnDate = model.effectiveReturnDate;
            extension = model.latestExtension;
            returnDeadline = model.returnDeadline;
            // Journal filters and badges reflect its response, without
            // inferring a different business status from supplemental data.
            if (!optionalDetails) {
              originalStatus = model.status ?? originalStatus;
            }
          } catch (_) {
            if (!optionalDetails) rethrow;
            // Optional renewal guidance must not hide the journal itself.
          }
        }
        ContractStatus parseStatus(String statusStr) {
          switch (statusStr) {
            case 'CHO_KY':
            case 'DA_KY':
            case 'CHO_BAN_GIAO':
              return ContractStatus.pending;
            case 'DANG_THUE':
            case 'CHO_HOAN_TRA':
              return ContractStatus.active;
            case 'HOAN_THANH':
              return ContractStatus.completed;
            case 'DA_HUY':
              return ContractStatus.cancelled;
            default:
              return ContractStatus.all;
          }
        }

        final thietBi =
            json['thietBi'] is Map ? json['thietBi'] as Map : const {};
        final hinhAnh = thietBi['hinhAnh'] ?? '';
        final tenDongMay = thietBi['tenDongMay'] ?? 'Không rõ thiết bị';
        final soLuong = _number(json['soLuongThietBi'])?.toInt();
        final name =
            soLuong != null && soLuong > 1
                ? '$tenDongMay và ${soLuong - 1} thiết bị khác'
                : tenDongMay;

        return ContractSummaryModel(
          id: json['maHopDong'] ?? '',
          status: parseStatus(originalStatus),
          originalStatus: originalStatus,
          imagePath: hinhAnh,
          deviceName: name,
          packageInfo: 'Gói thuê thiết bị',
          pickupDate: _date(json['thoiGianBanGiao']),
          returnDate: returnDate,
          branchName: json['tenCuaHang'] ?? '',
          extension: extension,
          returnDeadline: returnDeadline,
          statusAlertMessage:
              extension?.listMessage ??
              (json['trangThai'] == 'CHO_KY'
                  ? 'Bạn có hợp đồng đang chờ ký.'
                  : null),
          totalAmount: _number(json['tongTien']),
          bookedAt: _date(json['ngayTaoHopDong']),
          deviceCount: soLuong,
          paidAmount: _number(json['soTienDaThanhToan']),
          depositAmount: _number(json['tongTienCoc']),
        );
      }),
    );
  }
}
