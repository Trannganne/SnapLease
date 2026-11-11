import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/constants/app_sizes.dart';
import '../../../core/widgets/snap_loading_view.dart';
import '../../../core/widgets/retro_camera_loader.dart';
import '../bloc/rental_activity_cubit.dart';
import '../data/rental_activity_repository.dart';
import '../domain/rental_activity.dart';

class RentalActivityPage extends StatelessWidget {
  const RentalActivityPage({super.key, required this.kind, this.repository});
  final RentalActivityKind kind;
  final RentalActivityRepository? repository;

  @override
  Widget build(BuildContext context) => BlocProvider(
    create:
        (_) =>
            RentalActivityCubit(kind, repository ?? RentalActivityRepository())
              ..load(),
    child: _ActivityView(kind: kind),
  );
}

class _ActivityView extends StatefulWidget {
  const _ActivityView({required this.kind});
  final RentalActivityKind kind;
  @override
  State<_ActivityView> createState() => _ActivityViewState();
}

class _ActivityViewState extends State<_ActivityView>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        (ModalRoute.of(context)?.isCurrent ?? false)) {
      context.read<RentalActivityCubit>().load();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  Future<void> _open(RentalActivityEntry entry) async {
    final id = Uri.encodeComponent(entry.contract.contractId);
    switch (widget.kind) {
      case RentalActivityKind.settlement:
        await context.push('/contract/$id/settlement');
      case RentalActivityKind.renewal:
        await context.push('/contract/$id?action=renewal');
      case RentalActivityKind.renewalHistory:
        await context.push(
          Uri(
            path: '/contract/${entry.contract.contractId}',
            queryParameters: {
              'action': 'renewal',
              'appendixId': entry.appendixId!,
            },
          ).toString(),
        );
      case RentalActivityKind.handoverHistory:
        await context.push('/contract/tracking', extra: entry.contract);
    }
    if (mounted) context.read<RentalActivityCubit>().load();
  }

  bool get _restyled => widget.kind != RentalActivityKind.renewal;

  IconData _activityIcon([RentalActivityEntry? entry]) => switch (widget.kind) {
    RentalActivityKind.handoverHistory =>
      entry?.title == 'Nhận trả thiết bị'
          ? Icons.assignment_return_outlined
          : Icons.local_shipping_outlined,
    RentalActivityKind.renewalHistory => Icons.event_repeat_outlined,
    RentalActivityKind.settlement => Icons.account_balance_wallet_outlined,
    RentalActivityKind.renewal => Icons.event_repeat_outlined,
  };

  ({String label, Color color})? _statusBadge(RentalActivityEntry entry) {
    final colors = Theme.of(context).colorScheme;
    final success =
        Theme.of(context).extension<AppColorsExtension>()?.success ??
        colors.primary;
    if (widget.kind == RentalActivityKind.settlement &&
        entry.contract.status == 'HOAN_THANH') {
      return (label: 'Hợp đồng hoàn tất', color: success);
    }
    if (widget.kind != RentalActivityKind.renewalHistory) return null;
    for (final row in entry.contract.extensions) {
      if (row['maPhuLuc'] != entry.appendixId) continue;
      return switch (row['trangThai']) {
        'CHO_XAC_NHAN' => (label: 'Chờ duyệt', color: colors.primary),
        'CHO_KY' => (label: 'Chờ ký phụ lục', color: colors.primary),
        'DA_HIEU_LUC' => (label: 'Có hiệu lực', color: success),
        'DA_XAC_NHAN' => (label: 'Đã xác nhận', color: success),
        'TU_CHOI' => (label: 'Đã từ chối', color: colors.error),
        'HET_HAN_KY' ||
        'HET_HAN_XU_LY' => (label: 'Hết hạn', color: colors.onSurfaceVariant),
        'DA_HUY' => (label: 'Đã hủy', color: colors.onSurfaceVariant),
        'DONG_QUY_TRINH_CU' => (
          label: 'Đã đóng',
          color: colors.onSurfaceVariant,
        ),
        _ => null,
      };
    }
    return null;
  }

  Widget _metadata(IconData icon, String text, {bool emphasized = false}) {
    final colors = Theme.of(context).colorScheme;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 16, color: colors.onSurfaceVariant),
        const SizedBox(width: AppSizes.spacingS),
        Expanded(
          child: Text(
            text,
            style: TextStyle(
              fontSize: 13,
              height: 1.4,
              fontWeight: emphasized ? FontWeight.w600 : FontWeight.normal,
              color: emphasized ? colors.primary : colors.onSurfaceVariant,
            ),
          ),
        ),
      ],
    );
  }

  Widget _entryDetails(RentalActivityEntry entry) {
    final colors = Theme.of(context).colorScheme;
    final badge = _statusBadge(entry);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _metadata(
          Icons.receipt_long_outlined,
          entry.contract.contractId,
          emphasized: true,
        ),
        if (entry.contract.branchName.isNotEmpty) ...[
          const SizedBox(height: AppSizes.spacingS),
          _metadata(Icons.storefront_outlined, entry.contract.branchName),
        ],
        if (entry.occurredAt != null) ...[
          const SizedBox(height: AppSizes.spacingS),
          _metadata(
            Icons.schedule_outlined,
            DateFormat('HH:mm • dd/MM/yyyy').format(
              entry.occurredAt!.isUtc
                  ? entry.occurredAt!.add(const Duration(hours: 7))
                  : entry.occurredAt!,
            ),
          ),
        ],
        if (badge != null) ...[
          const SizedBox(height: AppSizes.spacingS),
          Container(
            key: ValueKey(
              'activity-status-${entry.contract.contractId}-${entry.appendixId ?? ''}',
            ),
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: badge.color.withValues(alpha: .08),
              borderRadius: BorderRadius.circular(AppSizes.borderRadius),
            ),
            child: Text(
              badge.label,
              style: TextStyle(
                color: badge.color,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ] else if (widget.kind == RentalActivityKind.settlement) ...[
          const SizedBox(height: AppSizes.spacingS),
          Text(
            entry.title,
            style: TextStyle(fontSize: 13, color: colors.onSurfaceVariant),
          ),
        ],
        const SizedBox(height: AppSizes.spacingS),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(AppSizes.spacingS),
          decoration: BoxDecoration(
            color: colors.primary.withValues(alpha: .04),
            borderRadius: BorderRadius.circular(AppSizes.borderRadius),
          ),
          child: Text(
            entry.description,
            style: TextStyle(
              fontSize: 13,
              height: 1.4,
              color: colors.onSurfaceVariant,
            ),
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: Text(widget.kind.title)),
      body: SafeArea(
        child: BlocBuilder<RentalActivityCubit, RentalActivityState>(
          builder: (context, state) {
            if (state.loading) {
              return const SnapLoadingView(
                message: 'Đang tải hoạt động thuê',
                size: RetroCameraLoader.large,
              );
            }
            if (state.error != null) {
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Icon(Icons.cloud_off_outlined, size: 40),
                      const SizedBox(height: 16),
                      Text(state.error!, textAlign: TextAlign.center),
                      TextButton(
                        onPressed: context.read<RentalActivityCubit>().load,
                        child: const Text('Thử lại'),
                      ),
                    ],
                  ),
                ),
              );
            }
            return RefreshIndicator(
              onRefresh: context.read<RentalActivityCubit>().load,
              child: ListView(
                padding: const EdgeInsets.all(AppSizes.pageMargin),
                physics: const AlwaysScrollableScrollPhysics(),
                children: [
                  Padding(
                    padding:
                        _restyled
                            ? const EdgeInsets.only(top: 4, bottom: 16)
                            : const EdgeInsets.symmetric(vertical: 12),
                    child: Container(
                      padding: EdgeInsets.all(
                        _restyled ? AppSizes.spacingM : 0,
                      ),
                      decoration:
                          _restyled
                              ? BoxDecoration(
                                color: colors.primary.withValues(alpha: .06),
                                borderRadius: BorderRadius.circular(16),
                              )
                              : null,
                      child: Row(
                        children: [
                          if (_restyled) ...[
                            Icon(
                              _activityIcon(),
                              color: colors.primary,
                              size: 28,
                            ),
                            const SizedBox(width: AppSizes.spacingM),
                          ],
                          Expanded(
                            child: Text(
                              widget.kind.description,
                              style: TextStyle(
                                color: colors.onSurfaceVariant,
                                height: _restyled ? 1.4 : null,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  if (state.entries.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(
                        vertical: 56,
                        horizontal: 20,
                      ),
                      child: Column(
                        children: [
                          Icon(
                            Icons.inventory_2_outlined,
                            size: 48,
                            color: colors.primary,
                          ),
                          const SizedBox(height: 20),
                          Text(
                            'Chưa có dữ liệu ${widget.kind.title.toLowerCase()}',
                            textAlign: TextAlign.center,
                            style: Theme.of(context).textTheme.titleMedium,
                          ),
                          const SizedBox(height: 8),
                          const Text(
                            'Dữ liệu sẽ xuất hiện khi hoạt động được ghi nhận.',
                            textAlign: TextAlign.center,
                          ),
                        ],
                      ),
                    ),
                  for (final entry in state.entries)
                    Container(
                      margin: const EdgeInsets.only(bottom: 12),
                      decoration:
                          _restyled
                              ? BoxDecoration(
                                borderRadius: BorderRadius.circular(18),
                                boxShadow: [
                                  BoxShadow(
                                    color: colors.shadow.withValues(alpha: .05),
                                    blurRadius: 16,
                                    offset: const Offset(0, 4),
                                  ),
                                ],
                              )
                              : null,
                      child: Card(
                        elevation: 0,
                        margin: EdgeInsets.zero,
                        color: _restyled ? colors.surface : null,
                        surfaceTintColor: _restyled ? Colors.transparent : null,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(
                            _restyled ? 18 : 16,
                          ),
                          side: BorderSide(
                            color:
                                _restyled
                                    ? colors.outlineVariant.withValues(
                                      alpha: .35,
                                    )
                                    : colors.outlineVariant,
                          ),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: ListTile(
                          key: ValueKey(
                            'activity-${entry.contract.contractId}-${entry.appendixId ?? entry.title}-${entry.occurredAt}',
                          ),
                          contentPadding: const EdgeInsets.symmetric(
                            horizontal: 16,
                            vertical: 10,
                          ),
                          title:
                              _restyled
                                  ? Row(
                                    children: [
                                      Container(
                                        padding: const EdgeInsets.all(10),
                                        decoration: BoxDecoration(
                                          color: (widget.kind ==
                                                          RentalActivityKind
                                                              .handoverHistory &&
                                                      entry.title ==
                                                          'Nhận trả thiết bị'
                                                  ? colors.tertiary
                                                  : colors.primary)
                                              .withValues(alpha: .08),
                                          borderRadius: BorderRadius.circular(
                                            14,
                                          ),
                                        ),
                                        child: Icon(
                                          _activityIcon(entry),
                                          color:
                                              widget.kind ==
                                                          RentalActivityKind
                                                              .handoverHistory &&
                                                      entry.title ==
                                                          'Nhận trả thiết bị'
                                                  ? colors.tertiary
                                                  : colors.primary,
                                          size: 24,
                                        ),
                                      ),
                                      const SizedBox(width: AppSizes.spacingS),
                                      Expanded(
                                        child: Text(
                                          widget.kind ==
                                                  RentalActivityKind.settlement
                                              ? entry
                                                      .contract
                                                      .deviceName
                                                      .isNotEmpty
                                                  ? entry.contract.deviceName
                                                  : 'Hợp đồng ${entry.contract.contractId}'
                                              : widget.kind ==
                                                  RentalActivityKind
                                                      .renewalHistory
                                              ? 'Phụ lục ${entry.appendixId}'
                                              : entry.title,
                                          style: TextStyle(
                                            color: colors.onSurface,
                                            fontSize: 16,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: AppSizes.spacingS),
                                      Icon(
                                        Icons.chevron_right_rounded,
                                        color: colors.primary,
                                        size: 20,
                                      ),
                                    ],
                                  )
                                  : Text(
                                    entry.title,
                                    style: const TextStyle(
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                          subtitle: Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child:
                                _restyled
                                    ? _entryDetails(entry)
                                    : Text(
                                      [
                                        entry.contract.contractId,
                                        if (entry
                                            .contract
                                            .branchName
                                            .isNotEmpty)
                                          entry.contract.branchName,
                                        if (entry.occurredAt != null)
                                          DateFormat(
                                            'HH:mm • dd/MM/yyyy',
                                          ).format(
                                            entry.occurredAt!.isUtc
                                                ? entry.occurredAt!.add(
                                                  const Duration(hours: 7),
                                                )
                                                : entry.occurredAt!,
                                          ),
                                        entry.description,
                                      ].join('\n'),
                                    ),
                          ),
                          trailing:
                              _restyled
                                  ? null
                                  : const Icon(Icons.chevron_right_rounded),
                          onTap: () => _open(entry),
                        ),
                      ),
                    ),
                ],
              ),
            );
          },
        ),
      ),
    );
  }
}
