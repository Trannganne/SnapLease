import '../../contract/data/contract_detail_data.dart';
import '../../contract/data/repositories/contract_repository.dart';
import '../../contract/services/contract_pdf_service.dart';
import '../domain/models/payment_model.dart';

/// Resolves booking information only for the verified initial VNPAY deposit.
class InitialDepositContractResolver {
  final ContractRepository repository;

  const InitialDepositContractResolver({required this.repository});

  Future<ContractModel?> resolve(
    PaymentModel payment, {
    required String paymentId,
    ContractModel? initialContract,
  }) async {
    if (paymentId.isEmpty ||
        payment.maThanhToan != paymentId ||
        payment.trangThai != 'THANH_CONG' ||
        payment.loaiThanhToan != 'TIEN_COC' ||
        payment.nhaCungCap != 'VNPAY' ||
        payment.phuongThuc != 'VI_DIEN_TU' ||
        payment.maHopDong.trim().isEmpty ||
        !payment.soTien.isFinite ||
        payment.soTien <= 0) {
      return null;
    }

    if (initialContract != null && _matches(initialContract, payment)) {
      return initialContract;
    }

    try {
      final json = await repository.getContractById(payment.maHopDong);
      final contract =
          ContractDetailData.fromJson(json, payment.maHopDong).contract;
      return _matches(contract, payment) ? contract : null;
    } catch (_) {
      // A verified payment can still use the existing result view when the
      // booking information is missing, invalid, or temporarily unavailable.
      return null;
    }
  }

  bool _matches(ContractModel contract, PaymentModel payment) =>
      contract.contractId == payment.maHopDong &&
      contract.deposit == payment.soTien &&
      contract.rentalTotal.isFinite &&
      contract.rentalTotal >= 0 &&
      contract.totalAmount.isFinite &&
      contract.quantity > 0 &&
      contract.bookedDevices.isNotEmpty &&
      contract.deviceName.trim().isNotEmpty &&
      contract.branchName.trim().isNotEmpty &&
      contract.rentalDays > 0 &&
      contract.returnDate.isAfter(contract.pickupDate);
}
