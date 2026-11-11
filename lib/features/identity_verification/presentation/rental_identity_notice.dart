import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import '../../../core/widgets/app_notice_dialog.dart';
import '../../../core/widgets/reservation_timer.dart';
import '../../rental/bloc/rental_bloc.dart';
import '../models/rental_identity_check.dart';

final _openNotices = <NavigatorState>{};

// Returns true only after the existing identity screen rereads an approved profile.
Future<bool> showRentalIdentityNotice(
  BuildContext context,
  RentalIdentityCheck check, {
  bool openIdentity = true,
}) async {
  if (!context.mounted || ModalRoute.of(context)?.isCurrent == false) {
    return false;
  }
  if (check.status == RentalIdentityStatus.incomplete && openIdentity) {
    return await context.push<bool>(
          '/identity-verification',
          extra: {'beforeReservation': true},
        ) ==
        true;
  }
  final navigator = Navigator.of(context, rootNavigator: true);
  if (!_openNotices.add(navigator)) return false;
  try {
    final pending = check.status == RentalIdentityStatus.pending;
    final rejected = check.status == RentalIdentityStatus.rejected;
    final bloc = context.read<RentalBloc>();
    final rental = bloc.state;
    final understood = await showAppNoticeDialog(
      context,
      title:
          pending
              ? 'Giấy tờ đang chờ xác minh'
              : rejected
              ? 'Giấy tờ bị từ chối'
              : 'Cần hoàn thiện thông tin CCCD',
      message:
          pending
              ? 'Giấy tờ của Quý khách đã được tiếp nhận và đang chờ cửa hàng xác minh. Vui lòng quay lại tiếp tục đặt thuê sau khi hồ sơ được duyệt.'
              : rejected
              ? '${check.reason?.isNotEmpty == true ? 'Lý do: ${check.reason}\n\n' : ''}Vui lòng liên hệ cửa hàng để được hướng dẫn bổ sung giấy tờ. Giấy tờ cần được duyệt trước khi tiếp tục thuê.'
              : 'Vui lòng hoàn thiện và xác nhận đủ thông tin CCCD cùng hai mặt ảnh. Nếu giấy tờ đã lưu không khớp hồ sơ, hãy liên hệ cửa hàng để kiểm tra.',
      action: 'Đã hiểu',
      secondaryAction: 'Về trang chủ',
      details:
          rental.maGiuCho != null && rental.initialTimeRemaining != null
              ? BlocBuilder<RentalBloc, RentalState>(
                bloc: bloc,
                builder: (context, current) {
                  if (current.maGiuCho == null ||
                      current.isReservationExpired) {
                    return const Text('Lượt giữ chỗ đã hết hạn hoặc kết thúc.');
                  }
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Thời gian giữ chỗ hiện có:'),
                      ReservationTimer(
                        initialTimeRemaining:
                            current.initialTimeRemaining ?? Duration.zero,
                        stopwatch: bloc.reservationStopwatch,
                        isSyncing: current.isSyncingReservation,
                        onExpired:
                            () => bloc.add(const CheckReservationStatus()),
                        onResume:
                            () => bloc.add(const FetchActiveReservation()),
                      ),
                    ],
                  );
                },
              )
              : null,
    );
    if (understood == false && context.mounted) context.go('/');
  } finally {
    _openNotices.remove(navigator);
  }
  return false;
}
