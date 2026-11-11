import '../../../core/widgets/snap_loading_view.dart';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import '../../../core/widgets/app_text.dart';
import '../../../core/widgets/primary_button.dart';
import '../bloc/identity_verification_bloc.dart';
import '../bloc/identity_verification_event.dart';
import '../bloc/identity_verification_state.dart';
import '../services/identity_scanner.dart';
import 'widgets/cccd_image_picker_card.dart';
import 'widgets/capture_requirements_card.dart';
import 'widgets/security_card.dart';
import 'widgets/verification_progress.dart';
import 'widgets/verification_result_review.dart';
import '../../../core/widgets/reservation_timer.dart';
import '../../rental/bloc/rental_bloc.dart';
import 'custom_camera_page.dart';
import 'qr_scanner_page.dart';
import 'rental_identity_notice.dart';
import '../../../core/storage/token_storage.dart';
import '../../account/presentation/contact_details_section.dart';

class IdentityVerificationPage extends StatelessWidget {
  final bool fromAccount;
  final bool beforeReservation;
  const IdentityVerificationPage({
    super.key,
    this.fromAccount = false,
    this.beforeReservation = false,
  });

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create:
          (context) =>
              IdentityVerificationBloc()..add(const LoadSavedIdentity()),
      child: IdentityVerificationView(
        fromAccount: fromAccount,
        beforeReservation: beforeReservation,
      ),
    );
  }
}

class IdentityVerificationView extends StatefulWidget {
  final bool fromAccount;
  final bool beforeReservation;
  const IdentityVerificationView({
    super.key,
    this.fromAccount = false,
    this.beforeReservation = false,
  });

  @override
  State<IdentityVerificationView> createState() =>
      _IdentityVerificationViewState();
}

class _IdentityVerificationViewState extends State<IdentityVerificationView> {
  bool get fromAccount => widget.fromAccount;
  bool _continuing = false;

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: fromAccount || context.watch<RentalBloc>().state.maGiuCho == null,
      onPopInvokedWithResult: (didPop, result) async {
        if (didPop) return;
        final shouldCancel = await showCancelReservationDialog(context);
        if (shouldCancel && context.mounted) {
          context.read<RentalBloc>().add(const CancelReservation());
          if (context.canPop()) {
            context.pop();
          } else {
            context.go(
              '/device/${context.read<RentalBloc>().state.selectedDevice?.id}',
            );
          }
        }
      },
      child: Scaffold(
        backgroundColor: Theme.of(context).colorScheme.surface,
        appBar: AppBar(
          backgroundColor: Theme.of(context).colorScheme.surface,
          elevation: 0,
          leading: IconButton(
            icon: Icon(
              Icons.arrow_back,
              color: Theme.of(context).colorScheme.onSurface,
            ),
            onPressed: () async {
              if (fromAccount ||
                  context.read<RentalBloc>().state.maGiuCho == null) {
                context.pop();
                return;
              }
              final shouldCancel = await showCancelReservationDialog(context);
              if (shouldCancel && context.mounted) {
                context.read<RentalBloc>().add(const CancelReservation());
                if (context.canPop()) {
                  context.pop();
                } else {
                  context.go(
                    '/device/${context.read<RentalBloc>().state.selectedDevice?.id}',
                  );
                }
              }
            },
          ),
          title: AppText(
            fromAccount ? 'Thông tin cá nhân' : 'Thông tin CCCD',
            fontSize: 16,
            fontWeight: FontWeight.bold,
            color: Theme.of(context).colorScheme.onSurface,
          ),
          centerTitle: true,
          actions: [
            if (!fromAccount)
              Padding(
                padding: const EdgeInsets.only(right: 16.0),
                child: Center(
                  child: Builder(
                    builder: (context) {
                      final initialTimeRemaining = context.select(
                        (RentalBloc bloc) => bloc.state.initialTimeRemaining,
                      );
                      final isSyncing = context.select(
                        (RentalBloc bloc) => bloc.state.isSyncingReservation,
                      );
                      final stopwatch =
                          context.read<RentalBloc>().reservationStopwatch;

                      if (initialTimeRemaining != null) {
                        return Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (kDebugMode)
                              IconButton(
                                icon: const Icon(
                                  Icons.bug_report,
                                  color: Colors.orange,
                                ),
                                onPressed: () => _showDebugDialog(context),
                              ),
                            ReservationTimer(
                              initialTimeRemaining: initialTimeRemaining,
                              stopwatch: stopwatch,
                              isSyncing: isSyncing,
                              onExpired: () {
                                context.read<RentalBloc>().add(
                                  const CheckReservationStatus(),
                                );
                              },
                              onResume: () {
                                context.read<RentalBloc>().add(
                                  const FetchActiveReservation(),
                                );
                              },
                            ),
                          ],
                        );
                      }
                      if (kDebugMode) {
                        return IconButton(
                          icon: const Icon(
                            Icons.bug_report,
                            color: Colors.orange,
                          ),
                          onPressed: () => _showDebugDialog(context),
                        );
                      }
                      return const SizedBox.shrink();
                    },
                  ),
                ),
              ),
          ],
        ),
        body: MultiBlocListener(
          listeners: [
            BlocListener<IdentityVerificationBloc, IdentityVerificationState>(
              listener: (context, state) {
                if ((state.status == IdentityVerificationStatus.error ||
                        state.status ==
                            IdentityVerificationStatus.confirmError) &&
                    state.errorMessage != null) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(state.errorMessage!),
                      backgroundColor: Theme.of(context).colorScheme.error,
                    ),
                  );
                } else if (state.status ==
                    IdentityVerificationStatus.verificationSuccess) {
                  if (fromAccount) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text(
                          'Đã lưu thông tin. Kết quả xác minh do nhân viên duyệt.',
                        ),
                      ),
                    );
                    context.pop(true);
                    return;
                  }
                  final rentalState = context.read<RentalBloc>().state;
                  if (!rentalState.isReservationExpired) {
                    _continueRental(context);
                  }
                } else if (state.status ==
                    IdentityVerificationStatus.verificationFailed) {
                  // context.push(
                  //   '/identity-verification/error',
                  //   extra: context.read<IdentityVerificationBloc>(),
                  // );
                }
              },
            ),
            BlocListener<RentalBloc, RentalState>(
              listenWhen:
                  (previous, current) =>
                      !fromAccount &&
                      previous.isReservationExpired !=
                          current.isReservationExpired,
              listener: (context, state) {
                if (state.isReservationExpired) {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text(
                        'Thời gian giữ chỗ đã hết hạn. Vui lòng thực hiện lại.',
                      ),
                    ),
                  );
                  if (context.canPop()) {
                    context.pop();
                  } else if (state.selectedDevice != null) {
                    context.go('/device/${state.selectedDevice!.id}');
                  } else {
                    context.go('/');
                  }
                }
              },
            ),
          ],
          child: BlocBuilder<
            IdentityVerificationBloc,
            IdentityVerificationState
          >(
            builder: (context, state) {
              if (state.isLoadingProfile) {
                return const SnapLoadingView(
                  message: 'Đang kiểm tra hồ sơ đã lưu',
                );
              }
              if (state.profileError != null) {
                return Center(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        AppText(state.profileError!),
                        TextButton(
                          onPressed:
                              () => context
                                  .read<IdentityVerificationBloc>()
                                  .add(const LoadSavedIdentity()),
                          child: const Text('Thử lại'),
                        ),
                      ],
                    ),
                  ),
                );
              }
              if (state.savedProfile?.isCompleteForRental == true &&
                  state.savedDocumentMatchesProfile &&
                  (state.extractedData == null ||
                      state.status ==
                          IdentityVerificationStatus.verificationSuccess)) {
                return _savedProfile(context, state);
              }
              final isCompleted =
                  state.frontImage != null && state.backImage != null;
              final isReviewing =
                  state.extractedData != null &&
                  (state.status == IdentityVerificationStatus.success ||
                      state.status == IdentityVerificationStatus.confirming ||
                      state.status == IdentityVerificationStatus.confirmError);

              return SnapLoadingOverlay(
                loading:
                    state.status == IdentityVerificationStatus.loading ||
                    state.status == IdentityVerificationStatus.confirming,
                message:
                    state.status == IdentityVerificationStatus.confirming
                        ? 'Đang xác nhận thông tin CCCD'
                        : 'Đang trích xuất thông tin CCCD',
                avoidKeyboardInsets: false,
                child: Column(
                  children: [
                    Expanded(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (fromAccount && state.savedProfile != null)
                              ContactDetailsSection(
                                profile: state.savedProfile!,
                              ),
                            if (isReviewing)
                              VerificationResultReview(
                                data: state.extractedData!,
                                frontImage: state.frontImage,
                                backImage: state.backImage,
                              )
                            else ...[
                              const VerificationProgress(
                                currentStep: 1,
                                totalSteps: 2,
                              ),
                              SizedBox(height: 24),
                              const AppText(
                                'Đọc thông tin CCCD',
                                fontSize: 24,
                                fontWeight: FontWeight.bold,
                              ),
                              const SizedBox(height: 8),
                              AppText(
                                'Vui lòng cung cấp ảnh rõ nét của hai mặt Căn cước công dân để tiếp tục quá trình thuê thiết bị.',
                                color:
                                    Theme.of(
                                      context,
                                    ).colorScheme.onSurfaceVariant,
                                fontSize: 14,
                              ),
                              const SizedBox(height: 24),
                              SecurityCard(isCompleted: isCompleted),
                              const SizedBox(height: 24),
                              CccdImagePickerCard(
                                sideTitle: 'Mặt trước CCCD',
                                cardTitle: 'Tải ảnh mặt trước CCCD',
                                cardSubtitle: 'Hỗ trợ JPG, PNG (Tối đa 10MB)',
                                selectedImage: state.frontImage,
                                onCameraTap: () async {
                                  final path = await Navigator.push<String>(
                                    context,
                                    MaterialPageRoute(
                                      builder:
                                          (_) => CustomCameraPage(
                                            isFront: true,
                                            fromAccount: fromAccount,
                                          ),
                                    ),
                                  );
                                  if (path != null && context.mounted) {
                                    context
                                        .read<IdentityVerificationBloc>()
                                        .add(SetFrontImage(path));
                                  }
                                },
                                onGalleryTap:
                                    () => context
                                        .read<IdentityVerificationBloc>()
                                        .add(
                                          const PickFrontImage(
                                            ImageSource.gallery,
                                          ),
                                        ),
                                onRetake: () async {
                                  final path = await Navigator.push<String>(
                                    context,
                                    MaterialPageRoute(
                                      builder:
                                          (_) => CustomCameraPage(
                                            isFront: true,
                                            fromAccount: fromAccount,
                                          ),
                                    ),
                                  );
                                  if (path != null && context.mounted) {
                                    context
                                        .read<IdentityVerificationBloc>()
                                        .add(SetFrontImage(path));
                                  }
                                },
                                onDelete:
                                    () => context
                                        .read<IdentityVerificationBloc>()
                                        .add(RemoveFrontImage()),
                              ),
                              if (state.status ==
                                      IdentityVerificationStatus.error &&
                                  state.errorMessage != null &&
                                  state.errorMessage!.contains('QR') &&
                                  state.frontImage != null)
                                Padding(
                                  padding: const EdgeInsets.only(top: 12.0),
                                  child: InkWell(
                                    onTap: () async {
                                      final qrData =
                                          await Navigator.push<String>(
                                            context,
                                            MaterialPageRoute(
                                              builder:
                                                  (_) => const QrScannerPage(),
                                            ),
                                          );
                                      if (qrData != null && context.mounted) {
                                        context
                                            .read<IdentityVerificationBloc>()
                                            .add(SetManuallyScannedQr(qrData));
                                      }
                                    },
                                    borderRadius: BorderRadius.circular(12),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                        vertical: 12,
                                        horizontal: 16,
                                      ),
                                      decoration: BoxDecoration(
                                        color: Theme.of(context)
                                            .colorScheme
                                            .errorContainer
                                            .withValues(alpha: 0.3),
                                        border: Border.all(
                                          color:
                                              Theme.of(
                                                context,
                                              ).colorScheme.error,
                                        ),
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                      child: Row(
                                        children: [
                                          Icon(
                                            Icons.qr_code_scanner,
                                            color:
                                                Theme.of(
                                                  context,
                                                ).colorScheme.error,
                                          ),
                                          const SizedBox(width: 12),
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                AppText(
                                                  'Quét mã QR trực tiếp',
                                                  fontWeight: FontWeight.w600,
                                                  color:
                                                      Theme.of(
                                                        context,
                                                      ).colorScheme.error,
                                                ),
                                                AppText(
                                                  'Dùng camera quét mã QR nếu ảnh chụp không rõ',
                                                  fontSize: 12,
                                                  color:
                                                      Theme.of(context)
                                                          .colorScheme
                                                          .onSurfaceVariant,
                                                ),
                                              ],
                                            ),
                                          ),
                                          Icon(
                                            Icons.chevron_right,
                                            color:
                                                Theme.of(
                                                  context,
                                                ).colorScheme.error,
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                ),
                              const SizedBox(height: 24),
                              CccdImagePickerCard(
                                sideTitle: 'Mặt sau CCCD',
                                cardTitle: 'Tải ảnh mặt sau CCCD',
                                cardSubtitle:
                                    'Bao gồm dải mã vạch chip điện tử',
                                selectedImage: state.backImage,
                                onCameraTap: () async {
                                  final path = await Navigator.push<String>(
                                    context,
                                    MaterialPageRoute(
                                      builder:
                                          (_) => CustomCameraPage(
                                            isFront: false,
                                            fromAccount: fromAccount,
                                          ),
                                    ),
                                  );
                                  if (path != null && context.mounted) {
                                    context
                                        .read<IdentityVerificationBloc>()
                                        .add(SetBackImage(path));
                                  }
                                },
                                onGalleryTap:
                                    () => context
                                        .read<IdentityVerificationBloc>()
                                        .add(
                                          const PickBackImage(
                                            ImageSource.gallery,
                                          ),
                                        ),
                                onRetake: () async {
                                  final path = await Navigator.push<String>(
                                    context,
                                    MaterialPageRoute(
                                      builder:
                                          (_) => CustomCameraPage(
                                            isFront: false,
                                            fromAccount: fromAccount,
                                          ),
                                    ),
                                  );
                                  if (path != null && context.mounted) {
                                    context
                                        .read<IdentityVerificationBloc>()
                                        .add(SetBackImage(path));
                                  }
                                },
                                onDelete:
                                    () => context
                                        .read<IdentityVerificationBloc>()
                                        .add(RemoveBackImage()),
                              ),
                              const SizedBox(height: 24),
                              const CaptureRequirementsCard(),
                              const SizedBox(height: 24),
                              Row(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  SizedBox(
                                    width: 24,
                                    height: 24,
                                    child: Checkbox(
                                      value: state.isConsentAccepted,
                                      onChanged: (value) {
                                        if (value != null) {
                                          context
                                              .read<IdentityVerificationBloc>()
                                              .add(ToggleConsent(value));
                                        }
                                      },
                                      activeColor:
                                          Theme.of(context).colorScheme.primary,
                                    ),
                                  ),
                                  SizedBox(width: 8),
                                  Expanded(
                                    child: AppText(
                                      'Tôi xác nhận các hình ảnh trên là chính chủ và đồng ý cho SNAPLEASE sử dụng để xác minh danh tính và tạo hợp đồng thuê thiết bị.',
                                      fontSize: 12,
                                      color:
                                          Theme.of(
                                            context,
                                          ).colorScheme.onSurfaceVariant,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 40),
                            ],
                          ],
                        ),
                      ),
                    ),
                    if (!isReviewing)
                      Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 12,
                        ).copyWith(
                          bottom: MediaQuery.of(context).padding.bottom + 12,
                        ),
                        decoration: BoxDecoration(
                          color: Theme.of(context).colorScheme.surface,
                          border: Border(
                            top: BorderSide(
                              color: Theme.of(context).colorScheme.outline,
                            ),
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.05),
                              offset: const Offset(0, -4),
                              blurRadius: 10,
                            ),
                          ],
                        ),
                        child: SizedBox(
                          width: double.infinity,
                          child: PrimaryButton(
                            text: 'Trích xuất thông tin',
                            onPressed:
                                state.isReadyToSubmit && isCompleted
                                    ? () => context
                                        .read<IdentityVerificationBloc>()
                                        .add(SubmitVerification())
                                    : null,
                            isLoading:
                                state.status ==
                                IdentityVerificationStatus.loading,
                            showLoadingAnimation: false,
                          ),
                        ),
                      ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _savedProfile(BuildContext context, IdentityVerificationState state) {
    final label = switch (state.savedDocumentStatus) {
      'HOP_LE' => 'Giấy tờ đã được xác minh',
      'CHO_XAC_MINH' => 'Đã cập nhật giấy tờ · Chờ nhân viên xác minh',
      'TU_CHOI' =>
        'Giấy tờ bị từ chối. Vui lòng liên hệ nhân viên để cập nhật.',
      _ => 'Chưa có giấy tờ hợp lệ trong hồ sơ',
    };
    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (fromAccount) ContactDetailsSection(profile: state.savedProfile!),
          AppText(label, fontWeight: FontWeight.w600),
          VerificationResultReview.savedProfile(profile: state.savedProfile!),
          if (!fromAccount && state.savedDocumentStatus != 'HOP_LE')
            const Padding(
              padding: EdgeInsets.only(bottom: 16),
              child: AppText(
                'Chỉ bắt đầu giữ chỗ sau khi hồ sơ đầy đủ và giấy tờ được cửa hàng xác minh hợp lệ.',
              ),
            ),
          if (!state.savedDocumentMatchesProfile)
            const Padding(
              padding: EdgeInsets.only(bottom: 16),
              child: AppText(
                'Thông tin hồ sơ chưa khớp giấy tờ hai mặt đã lưu. Vui lòng liên hệ nhân viên để kiểm tra.',
              ),
            ),
          PrimaryButton(
            text: fromAccount ? 'Quay lại Tài khoản' : 'Tiếp tục thuê',
            onPressed:
                fromAccount
                    ? () => context.pop()
                    : () => _continueRental(context),
          ),
        ],
      ),
    );
  }

  Future<void> _continueRental(BuildContext context) async {
    if (_continuing) return;
    _continuing = true;
    final bloc = context.read<RentalBloc>();
    final session = TokenStorage.generation;
    try {
      final identity = await bloc.checkRentalIdentity();
      if (!context.mounted || session != TokenStorage.generation) return;
      if (!identity.isEligible) {
        await showRentalIdentityNotice(context, identity, openIdentity: false);
        return;
      }
      if (widget.beforeReservation || bloc.state.maGiuCho == null) {
        if (context.canPop()) context.pop(true);
        return;
      }
      final valid = await bloc.validateHeldReturnTime();
      if (!context.mounted) return;
      if (!valid) {
        final issue = bloc.state.identityCheck;
        if (issue != null) {
          await showRentalIdentityNotice(context, issue, openIdentity: false);
        }
        return;
      }
      bloc.add(const LoadCustomerProfile());
      context.pushReplacement('/rental-confirmation');
    } catch (_) {
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Không thể kiểm tra hồ sơ mới nhất. Vui lòng thử lại.',
            ),
          ),
        );
      }
    } finally {
      _continuing = false;
    }
  }

  void _showDebugDialog(BuildContext context) {
    if (!kDebugMode) return;
    showDialog(
      context: context,
      builder:
          (ctx) => StatefulBuilder(
            builder: (ctx, setState) {
              return AlertDialog(
                title: const Text('Chẩn đoán OCR Cơ quan cấp'),
                content: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      SwitchListTile(
                        title: const Text(
                          'Bật mode chẩn đoán (thu thập toạ độ khi chụp ảnh)',
                          style: TextStyle(fontSize: 14),
                        ),
                        value: ScanDebugData.enableDebug,
                        onChanged: (val) {
                          setState(() {
                            ScanDebugData.enableDebug = val;
                          });
                        },
                      ),
                      if (ScanDebugData.enableDebug) ...[
                        const Divider(),
                        const Text(
                          'Kết quả Scanner:',
                          style: TextStyle(fontWeight: FontWeight.bold),
                        ),
                        if (!ScanDebugData.isScanned)
                          const Text(
                            'Trạng thái: CHƯA QUÉT (Đang chờ nộp ảnh)',
                            style: TextStyle(
                              fontSize: 13,
                              color: Colors.orange,
                              fontWeight: FontWeight.bold,
                            ),
                          )
                        else ...[
                          if (ScanDebugData.barcodeDiagnostic != null)
                            Text(
                              ScanDebugData.barcodeDiagnostic!,
                              style: const TextStyle(
                                fontSize: 13,
                                color: Colors.blue,
                              ),
                            ),
                          if (ScanDebugData.qrException != null)
                            Text(
                              'Exception: ${ScanDebugData.qrException}',
                              style: const TextStyle(
                                fontSize: 13,
                                color: Colors.red,
                              ),
                            ),
                          Text(
                            'Số barcode tìm thấy: ${ScanDebugData.barcodeCount}',
                            style: const TextStyle(fontSize: 13),
                          ),
                          if (ScanDebugData.barcodeTypes.isNotEmpty)
                            Text(
                              'Loại: ${ScanDebugData.barcodeTypes.join(", ")}',
                              style: const TextStyle(fontSize: 13),
                            ),
                        ],

                        if (ScanDebugData.rawCapturedImagePath != null) ...[
                          const SizedBox(height: 8),
                          const Text(
                            'Ảnh RAW (chưa crop):',
                            style: TextStyle(fontWeight: FontWeight.bold),
                          ),
                          AspectRatio(
                            aspectRatio: 3 / 4,
                            child: Stack(
                              children: [
                                Image.file(
                                  File(ScanDebugData.rawCapturedImagePath!),
                                  fit: BoxFit.contain,
                                ),
                                if (ScanDebugData.cropRect != null)
                                  Positioned.fill(
                                    child: CustomPaint(
                                      painter: _CropRectPainter(
                                        ScanDebugData.cropRect!,
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                        ],

                        if (ScanDebugData.frontImagePath != null) ...[
                          const SizedBox(height: 16),
                          const Text(
                            'Ảnh toàn thẻ sau crop (File quét gốc):',
                            style: TextStyle(fontWeight: FontWeight.bold),
                          ),
                          if (ScanDebugData.frontImageSize != null)
                            Text(
                              'Kích thước ảnh: ${ScanDebugData.frontImageSize!.width}x${ScanDebugData.frontImageSize!.height} px',
                              style: const TextStyle(fontSize: 12),
                            ),
                          const SizedBox(height: 4),
                          AspectRatio(
                            aspectRatio:
                                (ScanDebugData.frontImageSize?.width ?? 3) /
                                (ScanDebugData.frontImageSize?.height ?? 4),
                            child: Stack(
                              children: [
                                Image.file(
                                  File(ScanDebugData.frontImagePath!),
                                  fit: BoxFit.contain,
                                ),
                                if (ScanDebugData.fallbackCropRect != null &&
                                    ScanDebugData.frontImageSize != null)
                                  Positioned.fill(
                                    child: CustomPaint(
                                      painter: _OcrRectPainter([
                                        ScanDebugData.fallbackCropRect!,
                                      ], ScanDebugData.frontImageSize!),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          if (ScanDebugData.fallbackCropRect != null)
                            Text(
                              'Vùng vẽ tay: x=${ScanDebugData.fallbackCropRect!.left}, y=${ScanDebugData.fallbackCropRect!.top}, w=${ScanDebugData.fallbackCropRect!.width}, h=${ScanDebugData.fallbackCropRect!.height}',
                              style: const TextStyle(
                                fontSize: 12,
                                color: Colors.red,
                              ),
                            ),
                        ],

                        if (ScanDebugData.fallbackImagePath != null) ...[
                          const SizedBox(height: 16),
                          const Text(
                            'Ảnh crop QR dự phòng (File quét fallback):',
                            style: TextStyle(fontWeight: FontWeight.bold),
                          ),
                          if (ScanDebugData.fallbackCropRect != null)
                            Text(
                              'Kích thước crop: ${ScanDebugData.fallbackCropRect!.width}x${ScanDebugData.fallbackCropRect!.height} px',
                              style: const TextStyle(fontSize: 12),
                            ),
                          const SizedBox(height: 4),
                          SizedBox(
                            height: 200,
                            width: MediaQuery.of(context).size.width,
                            child: InteractiveViewer(
                              panEnabled: true,
                              minScale: 1.0,
                              maxScale: 4.0,
                              child: Image.file(
                                File(ScanDebugData.fallbackImagePath!),
                                fit: BoxFit.contain,
                              ),
                            ),
                          ),
                        ],
                      ],
                      if (ScanDebugData.backImagePath != null &&
                          ScanDebugData.imageSize != null) ...[
                        const Divider(),
                        const Text(
                          'Các dòng ứng viên (Nơi Cấp):',
                          style: TextStyle(fontWeight: FontWeight.bold),
                        ),
                        ...ScanDebugData.issuerTexts.map(
                          (e) => Text(e, style: const TextStyle(fontSize: 12)),
                        ),
                        const SizedBox(height: 12),
                        AspectRatio(
                          aspectRatio:
                              ScanDebugData.imageSize!.width /
                              ScanDebugData.imageSize!.height,
                          child: Stack(
                            children: [
                              Image.file(
                                File(ScanDebugData.backImagePath!),
                                fit: BoxFit.fill,
                              ),
                              Positioned.fill(
                                child: CustomPaint(
                                  painter: _OcrRectPainter(
                                    ScanDebugData.issuerRects,
                                    ScanDebugData.imageSize!,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ] else if (ScanDebugData.enableDebug) ...[
                        const Padding(
                          padding: EdgeInsets.only(top: 8.0),
                          child: Text(
                            'Vui lòng chụp ảnh để xem dữ liệu chẩn đoán.',
                            style: TextStyle(fontSize: 12, color: Colors.grey),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(ctx),
                    child: const Text('Đóng'),
                  ),
                ],
              );
            },
          ),
    );
  }
}

class _OcrRectPainter extends CustomPainter {
  final List<Rect> rects;
  final Size imageSize;

  _OcrRectPainter(this.rects, this.imageSize);

  @override
  void paint(Canvas canvas, Size size) {
    if (imageSize.width == 0 || imageSize.height == 0) return;

    final paint =
        Paint()
          ..color = Colors.red
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.0;

    final scaleX = size.width / imageSize.width;
    final scaleY = size.height / imageSize.height;

    for (final rect in rects) {
      canvas.drawRect(
        Rect.fromLTRB(
          rect.left * scaleX,
          rect.top * scaleY,
          rect.right * scaleX,
          rect.bottom * scaleY,
        ),
        paint,
      );
    }
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => true;
}

class _CropRectPainter extends CustomPainter {
  final Rect cropRect;
  _CropRectPainter(this.cropRect);

  @override
  void paint(Canvas canvas, Size size) {
    // Debug drawing for cropRect omitted to avoid math crash without full image size.
  }

  @override
  bool shouldRepaint(covariant CustomPainter oldDelegate) => false;
}
