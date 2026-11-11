import 'package:flutter/material.dart';
import 'package:table_calendar/table_calendar.dart';
import 'app_text.dart';
import 'primary_button.dart';
import '../formatters/rental_time_formatter.dart';
import '../../features/device_detail/data/device_detail_repository.dart';
import '../../features/branches/data/branch_working_hours_repository.dart';
import '../../features/branches/domain/branch_working_hours.dart';
import 'branch_return_time_picker.dart';

class AppAvailabilityCalendar extends StatefulWidget {
  final DateTime? currentPickup;
  final DateTime? currentReturn;
  final String? branchId;
  final String deviceId;
  final int quantity;
  final String? reservationId;
  final bool fixedPickup;

  const AppAvailabilityCalendar({
    super.key,
    this.currentPickup,
    this.currentReturn,
    required this.branchId,
    required this.deviceId,
    required this.quantity,
    this.reservationId,
    this.fixedPickup = false,
  });

  static Future<Map<String, DateTime>?> show(
    BuildContext context, {
    DateTime? currentPickup,
    DateTime? currentReturn,
    required String? branchId,
    required String deviceId,
    required int quantity,
    String? reservationId,
    bool fixedPickup = false,
  }) {
    return showModalBottomSheet<Map<String, DateTime>>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder:
          (ctx) => AppAvailabilityCalendar(
            currentPickup: currentPickup,
            currentReturn: currentReturn,
            branchId: branchId,
            deviceId: deviceId,
            quantity: quantity,
            reservationId: reservationId,
            fixedPickup: fixedPickup,
          ),
    );
  }

  @override
  State<AppAvailabilityCalendar> createState() =>
      _AppAvailabilityCalendarState();
}

class _AppAvailabilityCalendarState extends State<AppAvailabilityCalendar> {
  late DateTime _firstDay;
  late DateTime _lastDay;
  late DateTime _focusedDay;
  DateTime? _rangeStart;
  DateTime? _rangeEnd;
  TimeOfDay? _pickupTime;
  TimeOfDay? _returnTime;

  final DeviceDetailRepository _repository = DeviceDetailRepository();
  bool _isLoading = false;
  String? _error;
  final _hoursRepository = BranchWorkingHoursRepository();
  BranchWorkingHours? _workingHours;
  bool _hoursLoading = false;
  String? _hoursError;
  int _hoursRequest = 0;

  final Map<DateTime, String> _availabilityCache = {};
  final Set<String> _loadedMonths = {};
  final Set<String> _fetchingKeys = {};
  int _availabilityGeneration = 0;
  int? _currentMonth;
  int? _currentYear;

  @override
  void initState() {
    super.initState();
    _syncCalendarDates(resetSelection: true);
    _fetchMonthData(_focusedDay);
    _loadWorkingHours();
  }

  @override
  void didUpdateWidget(AppAvailabilityCalendar oldWidget) {
    super.didUpdateWidget(oldWidget);
    _syncCalendarDates(
      resetSelection:
          oldWidget.currentPickup != widget.currentPickup ||
          oldWidget.currentReturn != widget.currentReturn ||
          oldWidget.fixedPickup != widget.fixedPickup,
    );
    if (oldWidget.branchId != widget.branchId ||
        oldWidget.deviceId != widget.deviceId ||
        oldWidget.quantity != widget.quantity ||
        oldWidget.reservationId != widget.reservationId ||
        oldWidget.fixedPickup != widget.fixedPickup) {
      // Invalidate pending requests too, including an earlier A -> B -> A visit.
      _availabilityGeneration++;
      _availabilityCache.clear();
      _loadedMonths.clear();
      _fetchingKeys.clear();
      _currentMonth = null;
      _currentYear = null;
      _isLoading = false;
      _error = null;
    }
    if (oldWidget.branchId != widget.branchId ||
        oldWidget.fixedPickup != widget.fixedPickup) {
      _loadWorkingHours();
    }
    _fetchMonthData(_focusedDay);
  }

  bool _isWithinBounds(DateTime day) {
    final date = DateUtils.dateOnly(day);
    return !date.isBefore(_firstDay) && !date.isAfter(_lastDay);
  }

  DateTime _clampFocusedDay(DateTime day) {
    final date = DateUtils.dateOnly(day);
    if (date.isBefore(_firstDay)) return _firstDay;
    if (date.isAfter(_lastDay)) return _lastDay;
    return date;
  }

  void _syncCalendarDates({bool resetSelection = false}) {
    final today = DateUtils.dateOnly(DateTime.now());
    _firstDay = DateUtils.dateOnly(
      widget.fixedPickup ? widget.currentPickup! : today,
    );
    _lastDay = DateUtils.addDaysToDate(
      _firstDay,
      widget.fixedPickup ? 365 : 180,
    );
    if (resetSelection) {
      _rangeStart = widget.currentPickup;
      _rangeEnd = widget.currentReturn;
      _pickupTime =
          !widget.fixedPickup && widget.currentPickup != null
              ? TimeOfDay.fromDateTime(widget.currentPickup!)
              : null;
      _returnTime =
          !widget.fixedPickup && widget.currentReturn != null
              ? TimeOfDay.fromDateTime(widget.currentReturn!)
              : null;
      _focusedDay = widget.currentPickup ?? _firstDay;
    }
    // Moving the visible month must never choose replacement rental dates.
    _focusedDay = _clampFocusedDay(_focusedDay);
    final pickup = _dateWithTime(_rangeStart, _pickupTime);
    final expiredPickup =
        resetSelection &&
        !widget.fixedPickup &&
        pickup != null &&
        !pickup.isAfter(RentalTimeFormatter.vietnamNow());
    if (expiredPickup ||
        (_rangeStart != null && !_isWithinBounds(_rangeStart!)) ||
        (_rangeEnd != null && !_isWithinBounds(_rangeEnd!))) {
      if (!widget.fixedPickup) _rangeStart = null;
      _rangeEnd = null;
    }
  }

  Future<void> _loadWorkingHours() async {
    final request = ++_hoursRequest;
    final branch = widget.branchId;
    if (widget.fixedPickup || branch == null) {
      _workingHours = null;
      _hoursLoading = false;
      _hoursError = null;
      return;
    }
    setState(() {
      _workingHours = null;
      _hoursLoading = true;
      _hoursError = null;
    });
    try {
      final hours = await _hoursRepository.getWorkingHours(branch);
      if (!mounted || request != _hoursRequest) return;
      setState(() {
        _workingHours = hours;
        _hoursLoading = false;
      });
    } on BranchWorkingHoursFailure catch (error) {
      if (!mounted || request != _hoursRequest) return;
      setState(() {
        _hoursError = error.message;
        _hoursLoading = false;
      });
    }
  }

  String? get _pickupHoursError {
    if (widget.fixedPickup ||
        _rangeStart == null ||
        _pickupTime == null ||
        _hoursLoading ||
        _workingHours == null) {
      return null;
    }
    return _workingHours!.allowsPickup(_dateWithTime(_rangeStart, _pickupTime)!)
        ? null
        : pickupOutsideWorkingHoursMessage;
  }

  String? get _returnHoursError {
    if (widget.fixedPickup ||
        _rangeEnd == null ||
        _returnTime == null ||
        _hoursLoading) {
      return null;
    }
    final hours = _workingHours;
    if (hours == null) {
      return _hoursError ?? 'Chưa xác định được giờ hoạt động của cửa hàng.';
    }
    return hours.allowsReturn(_dateWithTime(_rangeEnd, _returnTime)!)
        ? null
        : returnOutsideWorkingHoursMessage;
  }

  DateTime? _dateWithTime(DateTime? date, TimeOfDay? time) {
    if (date == null || time == null) return null;
    return DateTime(date.year, date.month, date.day, time.hour, time.minute);
  }

  bool get _hasBothTimes => _pickupTime != null && _returnTime != null;

  bool get _isTimeRangeValid {
    final pickup = _dateWithTime(_rangeStart, _pickupTime);
    final dropoff = _dateWithTime(_rangeEnd, _returnTime);
    return pickup != null && dropoff != null && dropoff.isAfter(pickup);
  }

  Future<void> _selectTime({required bool pickup}) async {
    if (!pickup &&
        (_hoursLoading || _workingHours == null || _rangeEnd == null)) {
      return;
    }
    final allowed =
        pickup ? const <int>[] : _workingHours!.returnMinutesOn(_rangeEnd!);
    if (!pickup && allowed.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text(returnOutsideWorkingHoursMessage)),
      );
      return;
    }
    final selection =
        !pickup
            ? showBranchReturnTimePicker(
              context,
              allowedMinutes: allowed,
              workingHoursLabel: _workingHours!.labelOn(_rangeEnd!),
              current: _returnTime,
            )
            : showTimePicker(
              context: context,
              initialTime:
                  (pickup ? _pickupTime : _returnTime) ?? TimeOfDay.now(),
              initialEntryMode: TimePickerEntryMode.input,
              helpText: pickup ? 'Chọn giờ nhận' : 'Chọn giờ trả',
              confirmText: 'Xác nhận',
              cancelText: 'Hủy',
              builder:
                  (context, child) => MediaQuery(
                    data: MediaQuery.of(
                      context,
                    ).copyWith(alwaysUse24HourFormat: true),
                    child: child!,
                  ),
            );
    final selected = await selection;
    if (!mounted || selected == null) return;
    setState(() {
      if (pickup) {
        _pickupTime = selected;
      } else {
        _returnTime = selected;
      }
    });
  }

  Widget _timeButton({required bool pickup}) {
    final time = pickup ? _pickupTime : _returnTime;
    final label = pickup ? 'Giờ nhận' : 'Giờ trả';
    final value =
        time == null
            ? 'Chọn giờ'
            : '${time.hour.toString().padLeft(2, '0')}:${time.minute.toString().padLeft(2, '0')}';
    return Expanded(
      child: OutlinedButton.icon(
        key: ValueKey(pickup ? 'rental-pickup-time' : 'rental-return-time'),
        onPressed:
            pickup ||
                    (!_hoursLoading &&
                        _workingHours != null &&
                        _rangeEnd != null)
                ? () => _selectTime(pickup: pickup)
                : null,
        icon: const Icon(Icons.access_time, size: 18),
        label: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [AppText(label, fontSize: 12), AppText(value)],
          ),
        ),
      ),
    );
  }

  String _getCacheKey(int year, int month) {
    return '${_availabilityGeneration}_${widget.branchId}_${widget.deviceId}_${widget.quantity}_${widget.reservationId}_$year-$month';
  }

  Future<void> _fetchMonthData(DateTime date, {bool isFocused = true}) async {
    if (widget.fixedPickup) return;
    if (widget.branchId == null) return;

    final targetMonth = date.month;
    final targetYear = date.year;
    final cacheKey = _getCacheKey(targetYear, targetMonth);

    if (isFocused) {
      if (_currentMonth == targetMonth &&
          _currentYear == targetYear &&
          _error == null) {
        // If it's already loading/loaded for the current focused month, do nothing
      } else {
        setState(() {
          _isLoading = !_loadedMonths.contains(cacheKey);
          _error = null;
          _currentMonth = targetMonth;
          _currentYear = targetYear;
        });
      }
    }

    if (_loadedMonths.contains(cacheKey) || _fetchingKeys.contains(cacheKey)) {
      if (isFocused && _loadedMonths.contains(cacheKey)) {
        setState(() {
          _isLoading = false;
        });
      }
      return;
    }

    _fetchingKeys.add(cacheKey);

    try {
      final list = await _repository.getMonthlyAvailability(
        maCuaHang: widget.branchId!,
        maDongMay: widget.deviceId,
        soLuong: widget.quantity,
        thang: targetMonth,
        nam: targetYear,
        maGiuCho: widget.reservationId,
      );

      if (!mounted || cacheKey != _getCacheKey(targetYear, targetMonth)) return;

      setState(() {
        if (isFocused &&
            _currentMonth == targetMonth &&
            _currentYear == targetYear) {
          _isLoading = false;
        }
        _loadedMonths.add(cacheKey);
        for (var item in list) {
          final d = DateTime.parse(item['ngay'] as String);
          final status = item['trangThai'] as String;
          _availabilityCache[DateTime(d.year, d.month, d.day)] = status;
        }
      });
    } catch (e) {
      if (!mounted || cacheKey != _getCacheKey(targetYear, targetMonth)) return;
      if (isFocused &&
          _currentMonth == targetMonth &&
          _currentYear == targetYear) {
        setState(() {
          _isLoading = false;
          _error = e.toString().replaceAll('Exception: ', '');
        });
      }
    } finally {
      _fetchingKeys.remove(cacheKey);
    }
  }

  void _fetchMissingMonthsForRange(DateTime start, DateTime end) {
    DateTime current = DateTime(start.year, start.month, 1);
    final endMonth = DateTime(end.year, end.month, 1);
    while (!current.isAfter(endMonth)) {
      final cacheKey = _getCacheKey(current.year, current.month);
      if (!_loadedMonths.contains(cacheKey) &&
          !_fetchingKeys.contains(cacheKey)) {
        _fetchMonthData(current, isFocused: false);
      }
      current = DateTime(current.year, current.month + 1, 1);
    }
  }

  void _onDaySelected(DateTime selectedDay, DateTime focusedDay) {
    if (widget.fixedPickup) {
      if (_isDayDisabled(selectedDay)) return;
      setState(() {
        _focusedDay = _clampFocusedDay(focusedDay);
        _rangeEnd = DateTime(
          selectedDay.year,
          selectedDay.month,
          selectedDay.day,
        );
      });
      return;
    }
    if (!isSameDay(_focusedDay, focusedDay)) {
      setState(() {
        _focusedDay = _clampFocusedDay(focusedDay);
      });
    }

    final normalizedSelected = DateTime(
      selectedDay.year,
      selectedDay.month,
      selectedDay.day,
    );
    if (_isDayDisabled(normalizedSelected)) return;

    setState(() {
      if (_rangeStart == null) {
        _rangeStart = normalizedSelected;
        _rangeEnd = null;
      } else if (_rangeEnd == null) {
        if (normalizedSelected.isBefore(_rangeStart!)) {
          _rangeStart = normalizedSelected;
        } else {
          _rangeEnd = normalizedSelected;
          _fetchMissingMonthsForRange(_rangeStart!, _rangeEnd!);
        }
      } else {
        _rangeStart = normalizedSelected;
        _rangeEnd = null;
      }
    });
  }

  bool _isDayDisabled(DateTime day) {
    final normalized = DateTime(day.year, day.month, day.day);
    if (!_isWithinBounds(normalized)) return true;
    if (widget.fixedPickup) {
      final fixed = widget.currentPickup!;
      return !normalized.isAfter(DateTime(fixed.year, fixed.month, fixed.day));
    }
    if (_isLoading || _error != null) return true;
    if (!_availabilityCache.containsKey(normalized)) return true;

    // Do not disable 'DO' days, because the user might pick a valid hour
    // that does not overlap with the occupied time slot.
    return false;
  }

  bool _isRangeValid() {
    if (_rangeStart == null || _rangeEnd == null) return false;
    if (!_isWithinBounds(_rangeStart!) || !_isWithinBounds(_rangeEnd!)) {
      return false;
    }
    if (widget.fixedPickup) return !_isDayDisabled(_rangeEnd!);
    if (RentalTimeFormatter.periodError(
          _dateWithTime(_rangeStart, _pickupTime),
          _dateWithTime(_rangeEnd, _returnTime),
        ) !=
        null) {
      return false;
    }
    if (!_isTimeRangeValid) return false;
    if (_hoursLoading ||
        _hoursError != null ||
        _workingHours == null ||
        _returnHoursError != null) {
      return false;
    }
    if (_isLoading || _error != null) return false;

    // Check all days from start to end inclusive
    final startDay = DateTime(
      _rangeStart!.year,
      _rangeStart!.month,
      _rangeStart!.day,
    );
    final endDay = DateTime(_rangeEnd!.year, _rangeEnd!.month, _rangeEnd!.day);
    for (
      DateTime d = startDay;
      !d.isAfter(endDay);
      d = d.add(const Duration(days: 1))
    ) {
      final normalized = DateTime(d.year, d.month, d.day);
      if (!_availabilityCache.containsKey(normalized)) {
        return false;
      }

      bool isStart = isSameDay(normalized, _rangeStart);
      bool isEnd = isSameDay(normalized, _rangeEnd);

      // Only veto the range if a day STRICTLY BETWEEN start and end is 'DO'.
      // Days at the boundaries might only be partially occupied in hours.
      if (!isStart && !isEnd) {
        if (_availabilityCache[normalized] == 'DO') {
          return false;
        }
      }
    }
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final previousFocus = _focusedDay;
    _syncCalendarDates();
    if (previousFocus.year != _focusedDay.year ||
        previousFocus.month != _focusedDay.month) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _fetchMonthData(_focusedDay);
      });
    }
    return Container(
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(16)),
      ),
      padding: EdgeInsets.only(
        left: 16,
        right: 16,
        top: 16,
        bottom: MediaQuery.of(context).padding.bottom + 16,
      ),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: AppText(
                    widget.fixedPickup
                        ? 'Chọn ngày trả mới'
                        : 'Chọn thời gian thuê',
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.close),
                  onPressed: () => Navigator.of(context).pop(),
                ),
              ],
            ),
            if (widget.branchId == null && !widget.fixedPickup)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 24),
                child: Center(
                  child: AppText(
                    'Vui lòng chọn chi nhánh để xem lịch khả dụng.',
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                    textAlign: TextAlign.center,
                  ),
                ),
              )
            else ...[
              if (_error != null)
                Container(
                  margin: const EdgeInsets.only(top: 8),
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.errorContainer,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        child: AppText(
                          _error!,
                          color: Theme.of(context).colorScheme.onErrorContainer,
                        ),
                      ),
                      TextButton(
                        onPressed: () => _fetchMonthData(_focusedDay),
                        child: const Text('Thử lại'),
                      ),
                    ],
                  ),
                ),

              Stack(
                children: [
                  TableCalendar(
                    locale: 'vi_VN',
                    availableCalendarFormats: const {
                      CalendarFormat.month: 'Month',
                    },
                    calendarStyle: const CalendarStyle(
                      outsideDaysVisible: false,
                    ),
                    firstDay: _firstDay,
                    lastDay: _lastDay,
                    focusedDay: _focusedDay,
                    rangeStartDay: _rangeStart,
                    rangeEndDay: _rangeEnd,
                    rangeSelectionMode:
                        widget.fixedPickup
                            ? RangeSelectionMode.disabled
                            : RangeSelectionMode.toggledOn,
                    enabledDayPredicate:
                        widget.fixedPickup
                            ? (day) => !_isDayDisabled(day)
                            : null,
                    selectedDayPredicate:
                        widget.fixedPickup
                            ? (day) => isSameDay(day, _rangeEnd)
                            : null,
                    onDaySelected: _onDaySelected,
                    onRangeSelected: (start, end, focusedDay) {
                      setState(() {
                        if (start != null && _isDayDisabled(start)) return;
                        _rangeStart = start;
                        _rangeEnd = end;
                        _focusedDay = _clampFocusedDay(focusedDay);
                      });
                      if (start != null && end != null) {
                        _fetchMissingMonthsForRange(start, end);
                      }
                    },
                    onPageChanged: (focusedDay) {
                      _focusedDay = _clampFocusedDay(focusedDay);
                      _fetchMonthData(_focusedDay);
                    },
                    calendarBuilders: CalendarBuilders(
                      markerBuilder: (context, day, events) {
                        final normalized = DateTime(
                          day.year,
                          day.month,
                          day.day,
                        );
                        final status = _availabilityCache[normalized];

                        if (status == 'VANG') {
                          return Positioned(
                            bottom: 4,
                            child: Container(
                              width: 6,
                              height: 6,
                              decoration: const BoxDecoration(
                                shape: BoxShape.circle,
                                color: Colors.amber,
                              ),
                            ),
                          );
                        } else if (status == 'DO') {
                          return Positioned(
                            bottom: 4,
                            child: Container(
                              width: 6,
                              height: 6,
                              decoration: const BoxDecoration(
                                shape: BoxShape.circle,
                                color: Colors.red,
                              ),
                            ),
                          );
                        }
                        return const SizedBox.shrink();
                      },
                      defaultBuilder: (context, day, focusedDay) {
                        final normalized = DateTime(
                          day.year,
                          day.month,
                          day.day,
                        );
                        if (_isDayDisabled(normalized)) {
                          return Center(
                            child: Text(
                              '${day.day}',
                              style: TextStyle(
                                color: Theme.of(
                                  context,
                                ).colorScheme.onSurface.withValues(alpha: 0.3),
                              ),
                            ),
                          );
                        }
                        return null;
                      },
                    ),
                  ),
                  if (_isLoading)
                    Positioned.fill(
                      child: Container(
                        color: Theme.of(
                          context,
                        ).colorScheme.surface.withValues(alpha: 0.5),
                        child: const Center(child: CircularProgressIndicator()),
                      ),
                    ),
                ],
              ),

              if (!widget.fixedPickup) ...[
                const SizedBox(height: 12),
                Row(
                  children: [
                    _timeButton(pickup: true),
                    const SizedBox(width: 12),
                    _timeButton(pickup: false),
                  ],
                ),
                if (_pickupHoursError != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: AppText(
                      _pickupHoursError!,
                      key: const ValueKey('rental-pickup-hours-error'),
                      fontSize: 12,
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                const SizedBox(height: 8),
                if (_hoursLoading)
                  const AppText(
                    'Đang tải giờ hoạt động của cửa hàng...',
                    fontSize: 12,
                  )
                else if (_hoursError != null)
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      AppText(
                        _hoursError!,
                        fontSize: 12,
                        color: Theme.of(context).colorScheme.error,
                      ),
                      TextButton(
                        onPressed: _loadWorkingHours,
                        child: const Text('Tải lại giờ hoạt động'),
                      ),
                    ],
                  )
                else if (_workingHours != null && _rangeEnd != null)
                  AppText(
                    'Giờ hoạt động ngày trả: ${_workingHours!.labelOn(_rangeEnd!)}',
                    fontSize: 12,
                  ),
              ],

              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(
                  color: Theme.of(
                    context,
                  ).colorScheme.surfaceContainerHighest.withValues(alpha: 0.3),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (!widget.fixedPickup)
                      Row(
                        children: [
                          Container(
                            width: 8,
                            height: 8,
                            decoration: const BoxDecoration(
                              shape: BoxShape.circle,
                              color: Colors.amber,
                            ),
                          ),
                          const SizedBox(width: 8),
                          const AppText(
                            'Có lịch thuê, vẫn còn máy',
                            fontSize: 12,
                          ),
                        ],
                      ),
                    const SizedBox(height: 4),
                    if (!widget.fixedPickup)
                      Row(
                        children: [
                          Container(
                            width: 8,
                            height: 8,
                            decoration: const BoxDecoration(
                              shape: BoxShape.circle,
                              color: Colors.red,
                            ),
                          ),
                          const SizedBox(width: 8),
                          const AppText(
                            'Không đủ máy cho ngày thuê',
                            fontSize: 12,
                          ),
                        ],
                      ),
                    const SizedBox(height: 4),
                    AppText(
                      widget.fixedPickup
                          ? 'Ngày trả hiện tại được giữ cố định. API chưa cung cấp lịch khóa cho gia hạn; sau khi chọn, hệ thống kiểm tra toàn bộ khoảng kéo dài và phí. Không có dấu mark không có nghĩa là còn khả dụng.'
                          : '* Lịch tham khảo. Vui lòng chọn khoảng ngày để kiểm tra chính xác.',
                      fontSize: 12,
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 16),
              if (_rangeStart != null &&
                  _rangeEnd != null &&
                  (widget.fixedPickup || _hasBothTimes) &&
                  (widget.fixedPickup ||
                      (!_hoursLoading && _hoursError == null)) &&
                  !_isRangeValid())
                Container(
                  margin: const EdgeInsets.only(bottom: 16),
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.errorContainer,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Row(
                    children: [
                      Icon(
                        Icons.error_outline,
                        color: Theme.of(context).colorScheme.error,
                        size: 16,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: AppText(
                          !widget.fixedPickup && !_isTimeRangeValid
                              ? 'Giờ trả phải sau giờ nhận.'
                              : !widget.fixedPickup && _returnHoursError != null
                              ? _returnHoursError!
                              : (!widget.fixedPickup
                                      ? RentalTimeFormatter.periodError(
                                        _dateWithTime(_rangeStart, _pickupTime),
                                        _dateWithTime(_rangeEnd, _returnTime),
                                      )
                                      : null) ??
                                  'Khoảng thời gian đã chọn có ngày không đủ máy. Vui lòng điều chỉnh.',
                          color: Theme.of(context).colorScheme.onErrorContainer,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ),
                ),

              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.of(context).pop(),
                      child: const AppText('Hủy'),
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: PrimaryButton(
                      text: 'Áp dụng',
                      onPressed:
                          (_rangeStart != null &&
                                  _rangeEnd != null &&
                                  _pickupHoursError == null &&
                                  _isRangeValid())
                              ? () {
                                Navigator.of(context).pop({
                                  'pickup':
                                      widget.fixedPickup
                                          ? _rangeStart!
                                          : _dateWithTime(
                                            _rangeStart,
                                            _pickupTime,
                                          )!,
                                  'return':
                                      widget.fixedPickup
                                          ? _rangeEnd!
                                          : _dateWithTime(
                                            _rangeEnd,
                                            _returnTime,
                                          )!,
                                });
                              }
                              : null, // Disabled if range is invalid or incomplete
                    ),
                  ),
                ],
              ),
            ],
          ],
        ),
      ),
    );
  }
}
