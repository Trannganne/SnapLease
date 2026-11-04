enum ReturnDeadlineWarning { none, dueSoon, overdue }

/// A read-only reminder; it never changes contract status or calculates money.
class ContractReturnDeadline {
  final String contractId;
  final String? status;
  final DateTime due;
  final DateTime? serverTimeUtc;
  final DateTime receivedAtUtc;
  final bool hasOutstandingDevices;
  final bool anyDeviceReturned;
  final bool canExtend;
  final bool pendingExtension;

  const ContractReturnDeadline({
    required this.contractId,
    required this.status,
    required this.due,
    required this.receivedAtUtc,
    this.serverTimeUtc,
    this.hasOutstandingDevices = false,
    this.anyDeviceReturned = false,
    this.canExtend = false,
    this.pendingExtension = false,
  });

  // Schema33 rental datetime2 values without an offset are Vietnam wall time.
  // An explicit offset has already been normalized to UTC by DateTime.parse.
  static DateTime rentalUtc(DateTime value) =>
      value.isUtc
          ? value
          : DateTime.utc(
            value.year,
            value.month,
            value.day,
            value.hour,
            value.minute,
            value.second,
            value.millisecond,
            value.microsecond,
          ).subtract(const Duration(hours: 7));

  DateTime get dueUtc => rentalUtc(due);
  DateTime get vietnamDue => dueUtc.add(const Duration(hours: 7));

  DateTime nowUtc(DateTime deviceNow) {
    if (serverTimeUtc == null) return deviceNow.toUtc();
    final elapsed = deviceNow.toUtc().difference(receivedAtUtc.toUtc());
    return serverTimeUtc!.toUtc().add(
      elapsed.isNegative ? Duration.zero : elapsed,
    );
  }

  bool get needsReturn => status == 'DANG_THUE' && hasOutstandingDevices;

  ReturnDeadlineWarning warningAt(DateTime deviceNow) {
    if (!needsReturn) return ReturnDeadlineWarning.none;
    final remaining = dueUtc.difference(nowUtc(deviceNow));
    if (remaining.isNegative) return ReturnDeadlineWarning.overdue;
    return remaining <= const Duration(hours: 24)
        ? ReturnDeadlineWarning.dueSoon
        : ReturnDeadlineWarning.none;
  }

  bool canRequestExtensionAt(DateTime deviceNow) =>
      needsReturn &&
      canExtend &&
      !anyDeviceReturned &&
      !pendingExtension &&
      dueUtc.difference(nowUtc(deviceNow)) >= const Duration(hours: 24);

  Duration? nextChangeAfter(DateTime deviceNow) {
    if (!needsReturn) return null;
    final now = nowUtc(deviceNow);
    for (final boundary in [
      dueUtc.subtract(const Duration(hours: 24)),
      dueUtc.add(const Duration(microseconds: 1)),
    ]) {
      if (boundary.isAfter(now)) return boundary.difference(now);
    }
    return null;
  }
}
