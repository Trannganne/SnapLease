import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/widgets/app_text.dart';
import '../../../../core/widgets/primary_button.dart';
import '../../bloc/vnpt_verification_cubit.dart';
import '../../models/vnpt_ekyc.dart';
import '../selfie_camera_page.dart';

class VnptVerificationPanel extends StatelessWidget {
  final String documentId;
  final ValueChanged<String>? onStatusChanged;

  const VnptVerificationPanel({
    super.key,
    required this.documentId,
    this.onStatusChanged,
  });

  @override
  Widget build(BuildContext context) => BlocProvider(
    create:
        (_) => VnptVerificationCubit(
          documentId: documentId,
          capture: () => context.push<VnptImage>(SelfieCameraPage.routePath),
        )..load(),
    child: BlocListener<VnptVerificationCubit, VnptVerificationState>(
      listenWhen:
          (previous, current) =>
              previous.documentStatus != current.documentStatus &&
              current.documentStatus != null,
      listener: (_, state) => onStatusChanged?.call(state.documentStatus!),
      child: const VnptVerificationContent(),
    ),
  );
}

class VnptVerificationContent extends StatelessWidget {
  const VnptVerificationContent({super.key});

  String _outcomeLabel(VnptVerificationState state) {
    if (state.documentStatus == 'HOP_LE') {
      return 'Xác minh danh tính thành công.';
    }
    if (state.documentStatus == 'TU_CHOI') {
      return 'Giấy tờ bị từ chối. Vui lòng liên hệ nhân viên.';
    }
    final outcome =
        state.document?.automaticOutcome ?? state.result?.automaticOutcome;
    return switch (outcome) {
      'DAT' || 'CAN_DUYET' =>
        state.documentStatus == 'CHO_XAC_MINH'
            ? 'Đang chờ nhân viên xử lý.'
            : 'Chưa xác nhận được trạng thái giấy tờ. Vui lòng tải lại kết quả.',
      'KHONG_DAT' => 'Kết quả VNPT chưa đạt. Đang chờ nhân viên xử lý.',
      'CHO_XU_LY' =>
        'VNPT đang xử lý. Bạn có thể tải lại kết quả, không gửi lại ảnh.',
      'LOI_NHA_CUNG_CAP' =>
        'Lượt VNPT gặp lỗi. Đang chờ nhân viên xử lý; không gửi lại ảnh.',
      null =>
        state.uncertain
            ? 'Lượt xác minh trước chưa rõ kết quả. Chỉ tải lại kết quả, không gửi lại ảnh.'
            : 'Chụp chân dung chính diện, mở mắt, rõ mặt, chỉ một người, không lóa sáng.',
      _ =>
        'Giấy tờ đã có kết quả tự động. Vui lòng liên hệ nhân viên để kiểm tra.',
    };
  }

  @override
  Widget build(
    BuildContext context,
  ) => BlocBuilder<VnptVerificationCubit, VnptVerificationState>(
    builder: (context, state) {
      final cubit = context.read<VnptVerificationCubit>();
      return Container(
        margin: const EdgeInsets.only(bottom: 24),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          border: Border.all(
            color: Theme.of(context).colorScheme.outlineVariant,
          ),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const AppText(
              'Bước 2 · Xác minh khuôn mặt',
              fontSize: 16,
              fontWeight: FontWeight.bold,
            ),
            const SizedBox(height: 8),
            const AppText(
              'Chụp khuôn mặt bằng camera trước để đối chiếu với CCCD. Khung oval chỉ hỗ trợ căn chỉnh, không phát hiện khuôn mặt hoặc kiểm tra người thật.',
            ),
            const SizedBox(height: 12),
            if (state.phase == VnptPhase.loading)
              const AppText('Đang tải kết quả VNPT…')
            else if (state.phase == VnptPhase.verifying)
              const AppText(
                'Đang gửi yêu cầu đối chiếu VNPT. Vui lòng chờ kết quả…',
              )
            else
              AppText(_outcomeLabel(state)),
            if (state.phase == VnptPhase.verifying) ...[
              const SizedBox(height: 8),
              const LinearProgressIndicator(),
            ],
            if (state.documentStatus == 'CHO_XAC_MINH' &&
                state.document?.automaticOutcome == null &&
                state.phase != VnptPhase.verifying)
              const AppText('Trạng thái giấy tờ: đang chờ nhân viên xử lý.'),
            if (state.message != null) ...[
              const SizedBox(height: 8),
              AppText(
                state.message!,
                color: Theme.of(context).colorScheme.error,
              ),
            ],
            if (state.selfie != null) ...[
              const SizedBox(height: 12),
              Semantics(
                label: 'Ảnh chân dung vừa chụp, chưa phải kết quả xác minh',
                child: Image.memory(
                  state.selfie!.bytes,
                  height: 180,
                  fit: BoxFit.contain,
                  gaplessPlayback: false,
                ),
              ),
            ],
            if (state.canCapture || state.phase == VnptPhase.capturing) ...[
              const SizedBox(height: 12),
              OutlinedButton.icon(
                onPressed: state.canCapture ? cubit.captureSelfie : null,
                icon: const Icon(Icons.camera_alt),
                label: Text(
                  state.phase == VnptPhase.capturing
                      ? 'Đang mở camera…'
                      : state.selfie == null
                      ? 'Chụp chân dung'
                      : 'Chụp lại chân dung',
                ),
              ),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                controlAffinity: ListTileControlAffinity.leading,
                value: state.consent,
                onChanged:
                    state.canCapture
                        ? (value) => cubit.setConsent(value ?? false)
                        : null,
                title: const AppText(
                  'Tôi đồng ý gửi ảnh hai mặt CCCD và chân dung qua máy chủ tới VNPT để OCR, đối chiếu khuôn mặt và kiểm tra liveness trên ảnh.',
                  fontSize: 12,
                ),
              ),
              PrimaryButton(
                text: 'Gửi đối chiếu VNPT',
                onPressed: state.canSubmit ? cubit.verify : null,
              ),
            ],
            TextButton.icon(
              onPressed:
                  state.busy || state.phase == VnptPhase.sessionEnded
                      ? null
                      : cubit.load,
              icon: const Icon(Icons.refresh),
              label: const Text('Tải lại kết quả VNPT'),
            ),
          ],
        ),
      );
    },
  );
}
