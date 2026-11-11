import '../../contract/domain/models/extension_models.dart';
import '../../contract/domain/models/contract_return_deadline.dart';
import '../../contract/services/contract_pdf_service.dart';

enum RentalActivityKind {
  settlement(
    'Quyết toán',
    'Xem quyết toán và hoàn cọc sau khi nhận trả thiết bị.',
  ),
  renewal(
    'Gia hạn',
    'Chọn hợp đồng đủ điều kiện để xem và gửi yêu cầu gia hạn.',
  ),
  renewalHistory(
    'Lịch sử gia hạn',
    'Các yêu cầu và phụ lục đã được máy chủ ghi nhận.',
  ),
  handoverHistory(
    'Lịch sử bàn giao',
    'Các lần bàn giao và nhận trả thiết bị đã được ghi nhận.',
  );

  const RentalActivityKind(this.title, this.description);
  final String title;
  final String description;
}

class RentalActivityEntry {
  const RentalActivityEntry({
    required this.contract,
    required this.title,
    required this.description,
    this.occurredAt,
    this.appendixId,
  });
  final ContractModel contract;
  final String title;
  final String description;
  final DateTime? occurredAt;
  final String? appendixId;
}

List<RentalActivityEntry> rentalActivityEntries(
  RentalActivityKind kind,
  List<ContractModel> contracts,
  DateTime now,
) {
  final entries = <RentalActivityEntry>[];
  for (final contract in contracts) {
    switch (kind) {
      case RentalActivityKind.settlement:
        if (['CHO_HOAN_TRA', 'HOAN_THANH'].contains(contract.status)) {
          entries.add(
            RentalActivityEntry(
              contract: contract,
              title:
                  contract.status == 'HOAN_THANH'
                      ? 'Hợp đồng hoàn tất'
                      : 'Thiết bị đã được nhận trả',
              description:
                  'Xem quyết toán, khoản hoàn cọc và nghĩa vụ còn lại.',
            ),
          );
        }
      case RentalActivityKind.renewal:
        if (contract.returnDeadline.canRequestExtensionAt(now)) {
          entries.add(
            RentalActivityEntry(
              contract: contract,
              title:
                  contract.deviceName.isEmpty
                      ? contract.contractId
                      : contract.deviceName,
              description: 'Đủ điều kiện xem luồng gia hạn',
              occurredAt: contract.effectiveReturnDate,
            ),
          );
        }
      case RentalActivityKind.renewalHistory:
        for (final row in contract.extensions) {
          final extension = ExtensionSummary.fromJson(row);
          if (extension.id.isEmpty) continue;
          entries.add(
            RentalActivityEntry(
              contract: contract,
              title: extension.label,
              description:
                  extension.listMessage ??
                  'Xem chi tiết yêu cầu và phụ lục gia hạn.',
              appendixId: extension.id,
              occurredAt: DateTime.tryParse(row['ngayLap']?.toString() ?? ''),
            ),
          );
        }
      case RentalActivityKind.handoverHistory:
        for (final device in contract.assignedDevices) {
          final serial = device.serial?.trim();
          final description =
              serial == null || serial.isEmpty
                  ? 'Thiết bị ${device.deviceId}'
                  : 'Serial: $serial';
          if (device.handedOverAt != null) {
            entries.add(
              RentalActivityEntry(
                contract: contract,
                title: 'Bàn giao thiết bị',
                description: description,
                occurredAt: device.handedOverAt,
              ),
            );
          }
          if (device.returnedAt != null) {
            entries.add(
              RentalActivityEntry(
                contract: contract,
                title: 'Nhận trả thiết bị',
                description: description,
                occurredAt: device.returnedAt,
              ),
            );
          }
        }
    }
  }
  entries.sort((a, b) {
    if (a.occurredAt == null) return b.occurredAt == null ? 0 : 1;
    if (b.occurredAt == null) return -1;
    return ContractReturnDeadline.rentalUtc(
      b.occurredAt!,
    ).compareTo(ContractReturnDeadline.rentalUtc(a.occurredAt!));
  });
  return List.unmodifiable(entries);
}
