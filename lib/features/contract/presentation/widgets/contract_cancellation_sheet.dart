import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../../../core/constants/app_sizes.dart';
import '../../../../core/widgets/app_text.dart';
import '../../../../core/widgets/primary_button.dart';
import '../bloc/contract_detail_cubit.dart';
import 'contract_cancellation_card.dart';

class ContractCancellationSheet extends StatefulWidget {
  final ContractDetailCubit cubit;
  const ContractCancellationSheet({super.key, required this.cubit});

  @override
  State<ContractCancellationSheet> createState() =>
      _ContractCancellationSheetState();
}

class _ContractCancellationSheetState extends State<ContractCancellationSheet> {
  static const _reasons = [
    'Không còn nhu cầu nữa',
    'Đã tìm thấy thiết bị rẻ hơn',
    'Thiết bị không phù hợp',
    'Khác',
  ];
  final _other = TextEditingController();
  String? _selected;
  bool _confirmStep = false;
  String get _reason =>
      _selected == 'Khác' ? _other.text.trim() : _selected ?? '';
  bool get _valid => _reason.isNotEmpty && _reason.length <= 500;

  @override
  void dispose() {
    _other.dispose();
    super.dispose();
  }

  Future<void> _continue() async {
    FocusScope.of(context).unfocus();
    if (!_valid || !await widget.cubit.prepareCancellation() || !mounted) {
      return;
    }
    if (widget.cubit.state.cancellation.confirmed) {
      Navigator.of(context).pop(true);
    } else {
      setState(() => _confirmStep = true);
    }
  }

  Future<void> _confirm() async {
    FocusScope.of(context).unfocus();
    final reason = widget.cubit.state.cancellation.reason ?? _reason;
    final confirmed = await widget.cubit.requestCancellation(reason);
    if (confirmed && mounted) Navigator.of(context).pop(true);
  }

  @override
  Widget build(
    BuildContext context,
  ) => BlocBuilder<ContractDetailCubit, ContractDetailState>(
    bloc: widget.cubit,
    builder: (context, state) {
      final action = state.cancellation;
      final colors = Theme.of(context).colorScheme;
      final insets = MediaQuery.viewInsetsOf(context);
      return PopScope(
        canPop: !action.busy,
        child: Padding(
          padding: EdgeInsets.only(bottom: insets.bottom),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxHeight: (MediaQuery.sizeOf(context).height * .9 -
                      insets.bottom)
                  .clamp(0, double.infinity),
            ),
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(
                AppSizes.spacingM,
                0,
                AppSizes.spacingM,
                AppSizes.spacingL,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      const Expanded(
                        child: AppText(
                          'Hủy hợp đồng thuê',
                          fontSize: 18,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      IconButton(
                        tooltip: 'Đóng',
                        onPressed:
                            action.busy
                                ? null
                                : () => Navigator.of(context).pop(false),
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                  const SizedBox(height: AppSizes.spacingS),
                  if (!_confirmStep) ...[
                    AppText(
                      'Vui lòng chọn lý do bạn muốn hủy hợp đồng.',
                      color: colors.onSurfaceVariant,
                    ),
                    const SizedBox(height: AppSizes.spacingM),
                    RadioGroup<String>(
                      groupValue: _selected,
                      onChanged: (value) {
                        if (!action.busy) setState(() => _selected = value);
                      },
                      child: Column(
                        children: [
                          for (final reason in _reasons)
                            Padding(
                              padding: const EdgeInsets.only(
                                bottom: AppSizes.spacingS,
                              ),
                              child: RadioListTile<String>(
                                value: reason,
                                enabled: !action.busy,
                                title: AppText(reason),
                                activeColor: colors.primary,
                                tileColor:
                                    _selected == reason
                                        ? colors.primary.withValues(alpha: .06)
                                        : colors.surface,
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(
                                    AppSizes.borderRadius * 1.5,
                                  ),
                                  side: BorderSide(
                                    color:
                                        _selected == reason
                                            ? colors.primary
                                            : colors.outline.withValues(
                                              alpha: .5,
                                            ),
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
                    ),
                    if (_selected == 'Khác')
                      TextField(
                        key: const ValueKey('cancellation-other-reason'),
                        controller: _other,
                        enabled: !action.busy,
                        maxLength: 500,
                        minLines: 2,
                        maxLines: 4,
                        onChanged: (_) => setState(() {}),
                        decoration: InputDecoration(
                          labelText: 'Lý do cụ thể',
                          hintText: 'Nhập lý do hủy hợp đồng',
                          counterText: '${_other.text.length}/500',
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(
                              AppSizes.borderRadius,
                            ),
                          ),
                        ),
                      ),
                  ] else ...[
                    AppText(
                      'Lý do hủy: ${action.reason ?? _reason}',
                      fontWeight: FontWeight.w600,
                    ),
                    const SizedBox(height: AppSizes.spacingM),
                    if (state.data?.contract.status == 'CHO_KY')
                      const AppText(
                        'Hợp đồng chưa ký sẽ được hủy trực tiếp và kết thúc lượt giữ chỗ. Luồng hủy trước ký không có hồ sơ đối soát hủy riêng.',
                        fontSize: 13,
                      )
                    else ...[
                      const AppText(
                        'Chính sách khấu trừ tham khảo',
                        fontWeight: FontWeight.w600,
                      ),
                      const SizedBox(height: AppSizes.spacingS),
                      const AppText(
                        '• Từ 48 giờ trước hẹn nhận: 0% tiền cọc đã thu.\n• Từ 24 đến dưới 48 giờ: 30%.\n• Dưới 24 giờ hoặc sau hẹn nhận, chưa bàn giao: 100%.',
                        fontSize: 13,
                      ),
                      const SizedBox(height: AppSizes.spacingM),
                      if (state.data?.contract.cancellationReconciliation
                          case final reconciliation?)
                        CancellationAmounts(reconciliation: reconciliation)
                      else
                        const AppText(
                          'Số tiền hoàn lại( nếu có) được xác định theo điều khoản hợp đồng và các khoản đã thanh toán. ',
                          fontSize: 13,
                        ),
                      const SizedBox(height: AppSizes.spacingM),
                      const AppText(
                        'Sau khi xác nhân, hợp đồng sẽ được hủy và lịch thuê không còn hiệu lực. Việc hoàn tiền sẽ được xử lý theo chính sách của SnapLease.',
                        fontSize: 13,
                      ),
                    ],
                  ],
                  if (action.error != null) ...[
                    const SizedBox(height: AppSizes.spacingM),
                    Semantics(
                      liveRegion: true,
                      child: AppText(
                        action.error!,
                        color: colors.error,
                        fontSize: 13,
                      ),
                    ),
                  ],
                  const SizedBox(height: AppSizes.spacingM),
                  PrimaryButton(
                    text: _confirmStep ? 'Xác nhận hủy hợp đồng' : 'Tiếp tục',
                    isLoading: action.busy,
                    onPressed:
                        action.busy || !_valid
                            ? null
                            : _confirmStep
                            ? _confirm
                            : _continue,
                  ),
                  if (_confirmStep) ...[
                    if (action.uncertain)
                      TextButton(
                        onPressed:
                            action.busy
                                ? null
                                : () async {
                                  if (await widget.cubit
                                          .prepareCancellation() &&
                                      mounted &&
                                      widget
                                          .cubit
                                          .state
                                          .cancellation
                                          .confirmed) {
                                    if (context.mounted) {
                                      Navigator.of(context).pop(true);
                                    }
                                  }
                                },
                        child: const Text('Đối soát kết quả'),
                      ),
                    TextButton(
                      onPressed:
                          action.busy || action.uncertain
                              ? null
                              : () => setState(() => _confirmStep = false),
                      child: const Text('Quay lại chọn lý do'),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
}
