import '../../../../core/formatters/rental_time_formatter.dart';
import '../../domain/models/contract_summary_model.dart';
import '../tracking/models/contract_tracking_status.dart';

/// Presentation groups for creation dates, never inferred business events.
class RentalJournalMonth {
  final DateTime? month;
  final List<ContractSummaryModel> contracts;
  const RentalJournalMonth(this.month, this.contracts);
}

class RentalJournalViewData {
  static DateTime? createdAt(ContractSummaryModel contract) {
    final value = contract.bookedAt;
    if (value == null) return null;
    return RentalTimeFormatter.instant(
      value.toIso8601String(),
      vietnamLocal: true,
    ).toUtc().add(const Duration(hours: 7));
  }

  static List<RentalJournalMonth> groupByMonth(
    List<ContractSummaryModel> contracts,
  ) {
    final sorted = List<ContractSummaryModel>.of(contracts)..sort((a, b) {
      final first = createdAt(a);
      final second = createdAt(b);
      if (first == null) return second == null ? 0 : 1;
      if (second == null) return -1;
      return second.compareTo(first);
    });
    final groups = <DateTime?, List<ContractSummaryModel>>{};
    for (final contract in sorted) {
      final date = createdAt(contract);
      final month = date == null ? null : DateTime(date.year, date.month);
      (groups[month] ??= []).add(contract);
    }
    return groups.entries
        .map(
          (entry) =>
              RentalJournalMonth(entry.key, List.unmodifiable(entry.value)),
        )
        .toList(growable: false);
  }

  static ContractTrackingStatus status(String? value) => switch (value) {
    'CHO_KY' => ContractTrackingStatus.awaitingSignature,
    'DA_KY' => ContractTrackingStatus.signed,
    'CHO_BAN_GIAO' => ContractTrackingStatus.awaitingHandover,
    'DANG_THUE' => ContractTrackingStatus.renting,
    'CHO_HOAN_TRA' => ContractTrackingStatus.awaitingReturn,
    'HOAN_THANH' => ContractTrackingStatus.completed,
    'DA_HUY' => ContractTrackingStatus.cancelled,
    _ => ContractTrackingStatus.unknown,
  };
}
