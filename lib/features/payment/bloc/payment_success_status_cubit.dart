import 'package:flutter_bloc/flutter_bloc.dart';
import '../../contract/data/repositories/contract_repository.dart';

/// The contract badge is independent of the successful deposit payment.
class PaymentSuccessStatusCubit extends Cubit<String?> {
  final ContractRepository repository;
  int _request = 0;

  PaymentSuccessStatusCubit({required this.repository}) : super(null);

  Future<void> load(String contractId) async {
    if (isClosed) return;
    final request = ++_request;
    emit(null);
    try {
      final json = await repository.getContractById(contractId);
      if (isClosed || request != _request) return;
      if (json['maHopDong'] != contractId) return;
      final status = json['trangThai'];
      emit(status is String ? status : null);
    } catch (_) {
      // An unavailable contract stays unknown; paid deposit never implies a
      // contract transition, and the pre-payment snapshot may be stale.
      if (!isClosed && request == _request) emit(null);
    }
  }
}
