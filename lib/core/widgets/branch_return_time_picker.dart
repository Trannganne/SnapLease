import 'package:flutter/material.dart';
import '../constants/app_sizes.dart';
import 'app_text.dart';

Future<TimeOfDay?> showBranchReturnTimePicker(
  BuildContext context, {
  required List<int> allowedMinutes,
  required String workingHoursLabel,
  TimeOfDay? current,
}) {
  if (allowedMinutes.isEmpty) return Future.value(null);
  return showDialog<TimeOfDay>(
    context: context,
    builder:
        (_) => _BranchReturnTimePicker(
          allowedMinutes: allowedMinutes,
          workingHoursLabel: workingHoursLabel,
          current: current,
        ),
  );
}

class _BranchReturnTimePicker extends StatefulWidget {
  final List<int> allowedMinutes;
  final String workingHoursLabel;
  final TimeOfDay? current;
  const _BranchReturnTimePicker({
    required this.allowedMinutes,
    required this.workingHoursLabel,
    this.current,
  });
  @override
  State<_BranchReturnTimePicker> createState() =>
      _BranchReturnTimePickerState();
}

class _BranchReturnTimePickerState extends State<_BranchReturnTimePicker> {
  late int _selected;
  @override
  void initState() {
    super.initState();
    final current = widget.current;
    final minute = current == null ? null : current.hour * 60 + current.minute;
    _selected =
        widget.allowedMinutes.contains(minute)
            ? minute!
            : widget.allowedMinutes.first;
  }

  String _twoDigits(int value) => value.toString().padLeft(2, '0');
  @override
  Widget build(BuildContext context) {
    final hours =
        widget.allowedMinutes.map((minute) => minute ~/ 60).toSet().toList();
    final minutes =
        widget.allowedMinutes
            .where((minute) => minute ~/ 60 == _selected ~/ 60)
            .toList();
    return AlertDialog(
      title: const Text('Chọn giờ trả'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AppText('Giờ hoạt động: ${widget.workingHoursLabel}'),
          const SizedBox(height: AppSizes.spacingM),
          Row(
            children: [
              Expanded(
                child: DropdownButtonFormField<int>(
                  key: const ValueKey('return-hour'),
                  initialValue: _selected ~/ 60,
                  decoration: const InputDecoration(labelText: 'Giờ'),
                  items: [
                    for (final hour in hours)
                      DropdownMenuItem(
                        value: hour,
                        child: Text(_twoDigits(hour)),
                      ),
                  ],
                  onChanged: (hour) {
                    if (hour != null) {
                      setState(() {
                        final candidate = hour * 60 + _selected % 60;
                        _selected =
                            widget.allowedMinutes.contains(candidate)
                                ? candidate
                                : widget.allowedMinutes.firstWhere(
                                  (minute) => minute ~/ 60 == hour,
                                );
                      });
                    }
                  },
                ),
              ),
              const SizedBox(width: AppSizes.spacingM),
              Expanded(
                child: DropdownButtonFormField<int>(
                  key: ValueKey('return-minute-${_selected ~/ 60}'),
                  initialValue: _selected,
                  decoration: const InputDecoration(labelText: 'Phút'),
                  items: [
                    for (final minute in minutes)
                      DropdownMenuItem(
                        value: minute,
                        child: Text(_twoDigits(minute % 60)),
                      ),
                  ],
                  onChanged: (minute) {
                    if (minute != null) setState(() => _selected = minute);
                  },
                ),
              ),
            ],
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('Hủy'),
        ),
        TextButton(
          onPressed:
              () => Navigator.of(
                context,
              ).pop(TimeOfDay(hour: _selected ~/ 60, minute: _selected % 60)),
          child: const Text('Xác nhận'),
        ),
      ],
    );
  }
}
