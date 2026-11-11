import 'package:flutter/material.dart';
import '../../../../core/constants/app_sizes.dart';
import '../../../../core/widgets/app_text.dart';
import '../../../../core/widgets/primary_button.dart';
import '../bloc/contract_detail_cubit.dart';
import 'contract_section_card.dart';

class ContractHandoverConfirmationCard extends StatelessWidget {
  final ContractDetailState state;
  final ValueChanged<bool> onAgreed;
  final VoidCallback onConfirm;
  final VoidCallback onReload;

  const ContractHandoverConfirmationCard({
    super.key,
    required this.state,
    required this.onAgreed,
    required this.onConfirm,
    required this.onReload,
  });

  @override
  Widget build(BuildContext context) {
    final contract = state.data?.contract;
    if (contract == null) return const SizedBox.shrink();
    final action = state.handover;
    final confirmed = contract.daXacNhanBanGiao == true;
    final missingState =
        contract.status == 'DANG_THUE' && contract.daXacNhanBanGiao == null;
    if (!state.showHandoverConfirmation) {
      return const SizedBox.shrink();
    }
    final busy = state.loading || action.submitting;
    return ContractSectionCard(
      key: const ValueKey('contract-handover-confirmation'),
      title: 'Xác nhận nhận thiết bị',
      icon: confirmed ? Icons.check_circle_outline : Icons.fact_check_outlined,
      child:
          confirmed
              ? const AppText(
                'Đã xác nhận nhận thiết bị',
                fontWeight: FontWeight.w600,
              )
              : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (missingState)
                    const AppText(
                      'Chưa có trạng thái xác nhận bàn giao từ máy chủ. Vui lòng tải lại hoặc liên hệ cửa hàng.',
                    )
                  else if (action.isOwner) ...[
                    CheckboxListTile(
                      key: const ValueKey('handover-agreement'),
                      contentPadding: EdgeInsets.zero,
                      controlAffinity: ListTileControlAffinity.leading,
                      value: action.agreed,
                      onChanged:
                          busy || action.uncertain || state.error != null
                              ? null
                              : (value) => onAgreed(value == true),
                      title: const AppText(
                        'Tôi đã kiểm tra và đồng ý với thông tin bàn giao thiết bị.',
                      ),
                    ),
                    const SizedBox(height: AppSizes.spacingS),
                    PrimaryButton(
                      key: const ValueKey('confirm-handover'),
                      text: 'Xác nhận bàn giao',
                      isLoading: action.submitting,
                      onPressed:
                          !busy &&
                                  !action.uncertain &&
                                  state.error == null &&
                                  action.agreed
                              ? onConfirm
                              : null,
                    ),
                  ],
                  if (action.error != null) ...[
                    const SizedBox(height: AppSizes.spacingS),
                    AppText(
                      action.error!,
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ],
                  if (missingState ||
                      action.error != null ||
                      action.uncertain ||
                      state.error != null)
                    TextButton.icon(
                      onPressed: busy ? null : onReload,
                      icon: const Icon(Icons.refresh),
                      label: const Text('Tải lại hợp đồng'),
                    ),
                ],
              ),
    );
  }
}
