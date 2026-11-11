import 'package:dio/dio.dart';
import '../../../core/network/api_client.dart';
import '../../contract/data/contract_detail_data.dart';
import '../../contract/data/repositories/contract_repository.dart';
import '../../contract/services/contract_pdf_service.dart';
import '../domain/rental_activity.dart';

/// Read-only facade over the existing owned-contract and contract-detail APIs.
/// Loaded only when a shortcut is opened, not on the home screen.
class RentalActivityRepository {
  RentalActivityRepository({Dio? dio}) : _dio = dio ?? ApiClient.instance;
  final Dio _dio;

  Future<List<ContractModel>> load(RentalActivityKind kind) async {
    final response = await _dio.get('/api/hop-dong/cua-toi');
    if (response.data is! List) throw const FormatException();
    final ids = <String>{};
    for (final row in response.data as List) {
      if (row is! Map ||
          row['maHopDong'] is! String ||
          (row['maHopDong'] as String).isEmpty) {
        throw const FormatException();
      }
      if (kind == RentalActivityKind.settlement &&
          !['CHO_HOAN_TRA', 'HOAN_THANH'].contains(row['trangThai'])) {
        continue;
      }
      if (kind == RentalActivityKind.renewal &&
          row['trangThai'] != 'DANG_THUE') {
        continue;
      }
      ids.add(row['maHopDong'] as String);
    }
    final repository = ContractRepository(dio: _dio);
    // Keep requests bounded for an account with a long rental history.
    final contracts = <ContractModel>[];
    final pending = ids.toList();
    for (var start = 0; start < pending.length; start += 4) {
      final batch = pending.skip(start).take(4);
      contracts.addAll(
        await Future.wait(
          batch.map((id) async {
            final data = await repository.getContractById(id);
            return ContractDetailData.fromJson(data, id).contract;
          }),
        ),
      );
    }
    return List.unmodifiable(contracts);
  }
}
