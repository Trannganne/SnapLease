const returnOutsideWorkingHoursMessage =
    'Vui lòng chọn giờ trả trong thời gian hoạt động của cửa hàng.';
const pickupOutsideWorkingHoursMessage =
    'Vui lòng chọn giờ nhận trong thời gian hoạt động của chi nhánh.';

class BranchWorkingHoursFailure implements Exception {
  final String message;
  const BranchWorkingHoursFailure(this.message);
  @override
  String toString() => message;
}

class BranchWorkingInterval {
  final Duration opening, closing;
  const BranchWorkingInterval(this.opening, this.closing);

  bool contains(Duration time) => time >= opening && time < closing;

  String get label => '${_format(opening)}–${_format(closing)}';
  static String _format(Duration value) =>
      '${value.inHours.toString().padLeft(2, '0')}:${(value.inMinutes % 60).toString().padLeft(2, '0')}'
      '${value.inSeconds % 60 == 0 ? '' : ':${(value.inSeconds % 60).toString().padLeft(2, '0')}'}';

  static Duration parseTime(Object? value) {
    final match =
        value is String
            ? RegExp(
              r'^(\d{2}):(\d{2})(?::(\d{2})(?:\.(\d{1,7}))?)?$',
            ).firstMatch(value)
            : null;
    if (match == null) throw const FormatException('Thiếu giờ hoạt động.');
    final hour = int.parse(match[1]!);
    final minute = int.parse(match[2]!);
    final second = int.parse(match[3] ?? '0');
    final fraction = (match[4] ?? '').padRight(7, '0');
    if (hour > 23 || minute > 59 || second > 59 || fraction[6] != '0') {
      throw const FormatException('Giờ hoạt động không hợp lệ.');
    }
    return Duration(
      hours: hour,
      minutes: minute,
      seconds: second,
      microseconds: int.parse(fraction.substring(0, 6)),
    );
  }
}

/// Rental dates are Vietnamese wall-clock values, kept unchanged by validation.
class BranchWorkingHours {
  final String branchId;
  final Map<int, List<BranchWorkingInterval>> week;
  BranchWorkingHours._(this.branchId, this.week);

  factory BranchWorkingHours.fromJson(
    String branchId,
    Map<String, dynamic> json,
  ) {
    if (json['muiGio'] != 'Asia/Ho_Chi_Minh' ||
        json['tuan'] is! List ||
        json['ngoaiLe'] is! List ||
        (json['ngoaiLe'] as List).isNotEmpty) {
      // Current API only defines its weekly schedule and an empty exception list.
      // Unknown date-specific data must not silently fall back to weekly hours.
      throw const FormatException(
        'Chưa xác định được lịch hoạt động của chi nhánh.',
      );
    }
    final week = <int, List<BranchWorkingInterval>>{};
    for (final row in json['tuan'] as List) {
      if (row is! Map ||
          row['maCuaHang'] != branchId ||
          row['ngayTrongTuan'] is! int ||
          row['ngayTrongTuan'] < 0 ||
          row['ngayTrongTuan'] > 6) {
        throw const FormatException('Lịch hoạt động không khớp chi nhánh.');
      }
      final opening = BranchWorkingInterval.parseTime(row['gioMoCua']);
      final closing = BranchWorkingInterval.parseTime(row['gioDongCua']);
      if (closing <= opening) {
        throw const FormatException('Giờ hoạt động không hợp lệ.');
      }
      (week[row['ngayTrongTuan'] as int] ??= []).add(
        BranchWorkingInterval(opening, closing),
      );
    }
    if (week.length != 7) {
      throw const FormatException('Chưa có đủ lịch tuần của chi nhánh.');
    }
    return BranchWorkingHours._(
      branchId,
      Map<int, List<BranchWorkingInterval>>.unmodifiable(
        week.map(
          (day, intervals) => MapEntry(
            day,
            List<BranchWorkingInterval>.unmodifiable(intervals),
          ),
        ),
      ),
    );
  }

  List<BranchWorkingInterval> intervalsOn(DateTime date) =>
      week[date.weekday % 7] ?? const [];

  bool allowsReturn(DateTime date) => intervalsOn(date).any(
    (interval) => interval.contains(
      Duration(
        hours: date.hour,
        minutes: date.minute,
        seconds: date.second,
        milliseconds: date.millisecond,
        microseconds: date.microsecond,
      ),
    ),
  );

  bool allowsPickup(DateTime date) => allowsReturn(date);

  List<int> returnMinutesOn(DateTime date) => [
    for (var minute = 0; minute < 24 * 60; minute++)
      if (intervalsOn(
        date,
      ).any((interval) => interval.contains(Duration(minutes: minute))))
        minute,
  ];

  String labelOn(DateTime date) =>
      intervalsOn(date).map((interval) => interval.label).join(', ');
}
