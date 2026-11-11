import 'extension_models.dart';
import 'contract_return_deadline.dart';

enum ContractStatus { all, active, pending, completed, cancelled }

class ContractSummaryModel {
  final String id;
  final ContractStatus status;
  final String imagePath;
  final String deviceName;
  final String packageInfo;
  final DateTime? pickupDate;
  final DateTime? returnDate;
  final String branchName;
  final String? statusAlertMessage;
  final num? totalAmount;
  final DateTime? bookedAt;
  final int? deviceCount;
  final num? paidAmount;
  final num? depositAmount;
  final String? originalStatus;
  final ExtensionSummary? extension;
  final ContractReturnDeadline? returnDeadline;

  const ContractSummaryModel({
    required this.id,
    required this.status,
    required this.imagePath,
    required this.deviceName,
    required this.packageInfo,
    required this.pickupDate,
    required this.returnDate,
    required this.branchName,
    this.statusAlertMessage,
    required this.totalAmount,
    this.originalStatus,
    this.extension,
    this.returnDeadline,
    this.bookedAt,
    this.deviceCount,
    this.paidAmount,
    this.depositAmount,
  });
}

class RentalJournal {
  final int? bookedCount;
  final int? cancelledCount;
  final num? totalPaid;
  final List<ContractSummaryModel> contracts;
  const RentalJournal({
    this.bookedCount,
    this.cancelledCount,
    this.totalPaid,
    this.contracts = const [],
  });
}
