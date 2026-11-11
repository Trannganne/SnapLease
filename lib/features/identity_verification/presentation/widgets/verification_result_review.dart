import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:image_picker/image_picker.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/widgets/app_text.dart';
import '../../../../core/widgets/primary_button.dart';
import '../../bloc/identity_verification_bloc.dart';
import '../../bloc/identity_verification_event.dart';
import '../../bloc/identity_verification_state.dart';
import '../../services/identity_scanner.dart';
import '../../../../domain/entities/customer_profile.dart';

class VerificationResultReview extends StatelessWidget {
  final ExtractedIdentityData data;
  final bool readOnly;
  final XFile? frontImage;
  final XFile? backImage;

  const VerificationResultReview({
    super.key,
    required this.data,
    required this.frontImage,
    required this.backImage,
    this.readOnly = false,
  });

  VerificationResultReview.savedProfile({
    super.key,
    required CustomerProfile profile,
  }) : readOnly = true,
       frontImage = null,
       backImage = null,
       data = ExtractedIdentityData(
         cccd: IdentityField(profile.cccd ?? '', 'Hồ sơ'),
         hoTen: IdentityField(profile.hoTen, 'Hồ sơ'),
         ngaySinh: IdentityField(profile.ngaySinh ?? '', 'Hồ sơ'),
         gioiTinh: IdentityField(profile.gioiTinh ?? '', 'Hồ sơ'),
         quocTich: IdentityField(profile.quocTich ?? '', 'Hồ sơ'),
         diaChiThuongTru: IdentityField(profile.diaChiThuongTru ?? '', 'Hồ sơ'),
         ngayCap: IdentityField(profile.ngayCap ?? '', 'Hồ sơ'),
         noiCap: IdentityField(profile.noiCap ?? '', 'Hồ sơ'),
       );

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final success =
        Theme.of(context).extension<AppColorsExtension>()?.success ??
        AppColors.success;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const SizedBox(height: 24),
        if (!readOnly) ...[
          Center(
            child: Container(
              width: 80,
              height: 80,
              decoration: BoxDecoration(
                color: success.withValues(alpha: 0.1),
                shape: BoxShape.circle,
              ),
              child: Icon(Icons.check_circle_rounded, size: 52, color: success),
            ),
          ),
          const SizedBox(height: 16),
        ],
        AppText(
          readOnly ? 'Thông tin cá nhân & Giấy tờ' : 'Trích xuất thành công',
          fontSize: 24,
          fontWeight: FontWeight.bold,
          textAlign: readOnly ? TextAlign.start : TextAlign.center,
        ),
        const SizedBox(height: 8),
        AppText(
          readOnly
              ? 'Thông tin đã lưu từ máy chủ.'
              : 'Vui lòng kiểm tra lại thông tin được trích xuất từ CCCD trước khi tiếp tục.',
          color: colors.onSurfaceVariant,
          fontSize: 14,
          textAlign: readOnly ? TextAlign.start : TextAlign.center,
        ),
        const SizedBox(height: 24),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: colors.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: colors.outlineVariant),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Icon(Icons.badge_outlined, color: colors.primary, size: 22),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: AppText(
                      'Thông tin CCCD',
                      fontSize: 16,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ),
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: Divider(height: 1),
              ),
              _buildField(context, 'Họ tên', data.hoTen),
              const SizedBox(height: 16),
              _buildField(context, 'Số CCCD', data.cccd),
              const SizedBox(height: 16),
              _buildPair(
                context,
                _buildField(context, 'Ngày sinh', data.ngaySinh),
                _buildField(context, 'Giới tính', data.gioiTinh),
              ),
              const SizedBox(height: 16),
              _buildPair(
                context,
                _buildField(context, 'Quốc tịch', data.quocTich),
                _buildField(context, 'Ngày cấp', data.ngayCap),
              ),
              const SizedBox(height: 16),
              _buildField(context, 'Nơi cấp', data.noiCap),
              const SizedBox(height: 16),
              _buildField(context, 'Địa chỉ thường trú', data.diaChiThuongTru),
            ],
          ),
        ),
        if (!readOnly) ...[
          const SizedBox(height: 24),
          const AppText('Ảnh CCCD', fontSize: 16, fontWeight: FontWeight.w600),
          const SizedBox(height: 12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: _buildImage(context, 'Mặt trước CCCD', frontImage),
              ),
              const SizedBox(width: 12),
              Expanded(child: _buildImage(context, 'Mặt sau CCCD', backImage)),
            ],
          ),
          const SizedBox(height: 20),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: colors.primary.withValues(alpha: 0.06),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(Icons.info_outline, color: colors.primary, size: 20),
                const SizedBox(width: 8),
                Expanded(
                  child: AppText(
                    'Thông tin được trích xuất tự động bằng OCR/QR. Vui lòng kiểm tra và chỉnh sửa nếu cần.',
                    color: colors.onSurfaceVariant,
                    fontSize: 13,
                  ),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 24),
        if (!readOnly)
          BlocBuilder<IdentityVerificationBloc, IdentityVerificationState>(
            builder: (context, state) {
              final isLoading =
                  state.status == IdentityVerificationStatus.confirming;
              return Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (state.savedDocumentNumber == data.cccd?.value.trim() &&
                      state.savedDocumentId != null &&
                      state.savedDocumentHasImages &&
                      state.savedDocumentStatus == 'CHO_XAC_MINH')
                    const Padding(
                      padding: EdgeInsets.only(bottom: 16),
                      child: AppText(
                        'Giấy tờ này đã có trên máy chủ. Xác nhận chỉ lưu thông tin, giữ nguyên ảnh đã gửi. API hiện chưa hỗ trợ thay ảnh của giấy tờ đã gửi.',
                      ),
                    ),
                  PrimaryButton(
                    text: 'Xác nhận và tiếp tục',
                    onPressed:
                        data.isValid && !isLoading
                            ? () => context
                                .read<IdentityVerificationBloc>()
                                .add(ConfirmVerification())
                            : null,
                    isLoading: isLoading,
                    showLoadingAnimation: false,
                  ),
                  const SizedBox(height: 12),
                  TextButton(
                    onPressed:
                        isLoading
                            ? null
                            : () {
                              context.read<IdentityVerificationBloc>()
                                ..add(RemoveFrontImage())
                                ..add(RemoveBackImage());
                            },
                    child: AppText(
                      'Chụp lại CCCD',
                      color: Theme.of(context).colorScheme.primary,
                    ),
                  ),
                ],
              );
            },
          ),
      ],
    );
  }

  Widget _buildField(BuildContext context, String label, IdentityField? field) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            AppText(
              label,
              color: Theme.of(context).colorScheme.onSurfaceVariant,
              fontSize: 14,
            ),
            if (field != null)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: Theme.of(context).colorScheme.primaryContainer,
                  borderRadius: BorderRadius.circular(4),
                ),
                child: AppText(
                  field.source,
                  fontSize: 10,
                  fontWeight: FontWeight.bold,
                  color: Theme.of(context).colorScheme.onPrimaryContainer,
                ),
              ),
          ],
        ),
        const SizedBox(height: 4),
        AppText(
          field == null || field.value.trim().isEmpty
              ? (readOnly ? 'Chưa có thông tin' : 'Không đọc được')
              : field.value,
          fontWeight: FontWeight.w600,
          fontSize: 16,
          color:
              field == null
                  ? Theme.of(context).colorScheme.error
                  : Theme.of(context).colorScheme.onSurface,
        ),
      ],
    );
  }

  Widget _buildPair(BuildContext context, Widget first, Widget second) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 300 ||
            MediaQuery.textScalerOf(context).scale(14) > 18) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [first, const SizedBox(height: 16), second],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: first),
            const SizedBox(width: 16),
            Expanded(child: second),
          ],
        );
      },
    );
  }

  Widget _buildImage(BuildContext context, String label, XFile? image) {
    final colors = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Material(
          color: colors.surface,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(color: colors.outlineVariant),
          ),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            onTap:
                image == null
                    ? null
                    : () => showDialog<void>(
                      context: context,
                      builder:
                          (context) => Dialog(
                            child: Padding(
                              padding: const EdgeInsets.all(12),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Row(
                                    children: [
                                      Expanded(child: AppText(label)),
                                      IconButton(
                                        tooltip: 'Đóng',
                                        onPressed:
                                            () => Navigator.of(context).pop(),
                                        icon: const Icon(Icons.close),
                                      ),
                                    ],
                                  ),
                                  Flexible(
                                    child: InteractiveViewer(
                                      maxScale: 4,
                                      child: _photo(context, label, image),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                    ),
            child: AspectRatio(
              aspectRatio: 1.586,
              child: Padding(
                padding: const EdgeInsets.all(4),
                child: _photo(context, label, image),
              ),
            ),
          ),
        ),
        const SizedBox(height: 8),
        AppText(label, fontSize: 13, textAlign: TextAlign.center),
      ],
    );
  }

  Widget _photo(BuildContext context, String label, XFile? image) {
    Widget unavailable() => Center(
      child: Icon(
        Icons.image_not_supported_outlined,
        semanticLabel: 'Không thể hiển thị $label',
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
    );
    if (image == null) return unavailable();
    return Image.file(
      File(image.path),
      fit: BoxFit.contain,
      semanticLabel: label,
      errorBuilder: (_, _, _) => unavailable(),
    );
  }
}
