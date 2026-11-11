import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';
import '../../../../app/router/app_router.dart';
import '../../../../core/constants/app_sizes.dart';
import '../../../../core/formatters/app_money_formatter.dart';
import '../../../../core/widgets/app_text.dart';
import '../../../../core/widgets/retro_camera_loader.dart';
import '../../../../core/widgets/snap_loading_view.dart';
import '../../data/contract_list_repository.dart';
import '../../domain/models/contract_summary_model.dart';
import '../list/bloc/contract_list_bloc.dart';
import '../list/bloc/contract_list_event.dart';
import '../list/bloc/contract_list_state.dart';
import '../tracking/widgets/contract_status_badge.dart';
import 'rental_journal_view_data.dart';

class RentalJournalPage extends StatelessWidget {
  final ContractListRepository? repository;
  const RentalJournalPage({super.key, this.repository});

  @override
  Widget build(BuildContext context) => BlocProvider(
    create:
        (_) => ContractListBloc(
          repository: repository ?? ContractListRepository(),
          journal: true,
        )..add(LoadContracts()),
    child: const RentalJournalView(),
  );
}

class RentalJournalView extends StatefulWidget {
  const RentalJournalView({super.key});
  @override
  State<RentalJournalView> createState() => _RentalJournalViewState();
}

class _RentalJournalViewState extends State<RentalJournalView>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void _reload() => context.read<ContractListBloc>().add(LoadContracts());

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        (ModalRoute.of(context)?.isCurrent ?? false)) {
      _reload();
    }
  }

  Future<void> _refresh() async {
    final bloc = context.read<ContractListBloc>();
    final completed = bloc.stream.firstWhere(
      (state) =>
          state.status == ContractListStatus.loaded ||
          state.status == ContractListStatus.error,
    );
    bloc.add(LoadContracts());
    try {
      await completed;
    } on StateError {
      // A disposed page closes its stream while a refresh is still pending.
    }
  }

  Future<void> _openDetails(ContractSummaryModel contract) async {
    await context.push('/contract/${Uri.encodeComponent(contract.id)}');
    if (mounted) _reload();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Nhật ký đặt thuê')),
    body: SafeArea(
      child: BlocBuilder<ContractListBloc, ContractListState>(
        builder: (context, state) {
          final groups = RentalJournalViewData.groupByMonth(
            state.filteredContracts,
          );
          final activity =
              RentalJournalViewData.groupByMonth(state.allContracts)
                  .where((group) => group.month != null)
                  .toList()
                  .reversed
                  .toList();
          final initialLoading =
              state.journal == null &&
              (state.status == ContractListStatus.initial ||
                  state.status == ContractListStatus.loading);
          return RefreshIndicator(
            onRefresh: _refresh,
            child: CustomScrollView(
              key: const ValueKey('rental-journal-scroll'),
              physics: const AlwaysScrollableScrollPhysics(),
              slivers: [
                if (initialLoading)
                  const SliverFillRemaining(
                    hasScrollBody: false,
                    child: SnapLoadingView(
                      message: 'Đang tải nhật ký đặt thuê',
                    ),
                  )
                else if (state.status == ContractListStatus.error &&
                    state.journal == null)
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: _error(state.errorMessage),
                  )
                else ...[
                  SliverPadding(
                    padding: const EdgeInsets.all(AppSizes.pageMargin),
                    sliver: SliverToBoxAdapter(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          const AppText(
                            'Hoạt động thuê của bạn',
                            fontSize: 22,
                            fontWeight: FontWeight.bold,
                          ),
                          const SizedBox(height: AppSizes.spacingS),
                          AppText(
                            'Nhìn lại những lần đặt thuê và trạng thái hiện tại.',
                            color:
                                Theme.of(context).colorScheme.onSurfaceVariant,
                          ),
                          const SizedBox(height: AppSizes.spacingL),
                          if (state.journal != null) _overview(state.journal!),
                          if (state.status == ContractListStatus.loading) ...[
                            const SizedBox(height: AppSizes.spacingS),
                            const SnapLoadingProgress(
                              label: 'Đang làm mới nhật ký đặt thuê',
                            ),
                          ],
                          if (state.status == ContractListStatus.error)
                            _error(state.errorMessage),
                          if (activity.isNotEmpty) ...[
                            const SizedBox(height: AppSizes.spacingL),
                            _activityChart(activity),
                          ],
                          const SizedBox(height: AppSizes.spacingL),
                          const AppText(
                            'Dòng thời gian đặt thuê',
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                          ),
                          const SizedBox(height: AppSizes.spacingS),
                        ],
                      ),
                    ),
                  ),
                  SliverToBoxAdapter(child: _filters(state.selectedFilter)),
                  if (groups.isEmpty)
                    SliverFillRemaining(
                      hasScrollBody: false,
                      child: _empty(state.allContracts.isEmpty),
                    )
                  else
                    for (final group in groups) ...[
                      SliverToBoxAdapter(
                        child: Padding(
                          padding: const EdgeInsets.fromLTRB(
                            AppSizes.pageMargin,
                            AppSizes.spacingL,
                            AppSizes.pageMargin,
                            AppSizes.spacingS,
                          ),
                          child: AppText(
                            group.month == null
                                ? 'Chưa xác định thời gian'
                                : 'Tháng ${DateFormat('MM/yyyy').format(group.month!)}',
                            fontWeight: FontWeight.w600,
                            color:
                                Theme.of(context).colorScheme.onSurfaceVariant,
                          ),
                        ),
                      ),
                      SliverPadding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: AppSizes.pageMargin,
                        ),
                        sliver: SliverList.builder(
                          itemCount: group.contracts.length,
                          itemBuilder:
                              (context, index) => _timelineEntry(
                                group.contracts[index],
                                index == group.contracts.length - 1,
                              ),
                        ),
                      ),
                    ],
                  const SliverToBoxAdapter(
                    child: SizedBox(height: AppSizes.spacingL),
                  ),
                ],
              ],
            ),
          );
        },
      ),
    ),
  );

  Widget _overview(RentalJournal journal) {
    final colors = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(AppSizes.spacingL),
          decoration: BoxDecoration(
            color: colors.primary,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(
                Icons.account_balance_wallet_outlined,
                color: colors.onPrimary,
                size: 28,
              ),
              const SizedBox(height: AppSizes.spacingM),
              AppText('Tổng tiền đã thanh toán', color: colors.onPrimary),
              const SizedBox(height: AppSizes.spacingS),
              AppText(
                const AppMoneyFormatter().format(journal.totalPaid),
                fontSize: 28,
                fontWeight: FontWeight.bold,
                color: colors.onPrimary,
              ),
            ],
          ),
        ),
        const SizedBox(height: AppSizes.spacingS),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(
              child: _metric(
                Icons.receipt_long_outlined,
                'Tổng số đơn đã đặt',
                journal.bookedCount,
              ),
            ),
            const SizedBox(width: AppSizes.spacingS),
            Expanded(
              child: _metric(
                Icons.cancel_outlined,
                'Tổng số đơn đã hủy',
                journal.cancelledCount,
              ),
            ),
          ],
        ),
      ],
    );
  }

  Widget _metric(IconData icon, String label, int? value) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(AppSizes.spacingM),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colors.outlineVariant.withValues(alpha: 0.5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: colors.primary, size: 22),
          const SizedBox(height: AppSizes.spacingS),
          AppText(
            value?.toString() ?? 'Chưa xác định',
            fontSize: 24,
            fontWeight: FontWeight.bold,
          ),
          const SizedBox(height: 4),
          AppText(label, fontSize: 13, color: colors.onSurfaceVariant),
        ],
      ),
    );
  }

  Widget _activityChart(List<RentalJournalMonth> activity) {
    final colors = Theme.of(context).colorScheme;
    final maximum = activity.fold(
      1,
      (max, group) =>
          group.contracts.length > max ? group.contracts.length : max,
    );
    return Container(
      key: const ValueKey('journal-activity-chart'),
      padding: const EdgeInsets.all(AppSizes.spacingM),
      decoration: BoxDecoration(
        color: colors.surfaceContainerHighest.withValues(alpha: 0.25),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const AppText(
            'Hoạt động theo tháng',
            fontSize: 16,
            fontWeight: FontWeight.w600,
          ),
          const SizedBox(height: 4),
          AppText(
            'Số hợp đồng được tạo',
            fontSize: 12,
            color: colors.onSurfaceVariant,
          ),
          const SizedBox(height: AppSizes.spacingM),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            reverse: true,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (final group in activity)
                  Semantics(
                    label:
                        '${DateFormat('MM/yyyy').format(group.month!)}: ${group.contracts.length} hợp đồng',
                    child: ExcludeSemantics(
                      child: SizedBox(
                        width: 64,
                        child: Column(
                          children: [
                            AppText(
                              '${group.contracts.length}',
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                            ),
                            const SizedBox(height: AppSizes.spacingS),
                            SizedBox(
                              height: 80,
                              child: Align(
                                alignment: Alignment.bottomCenter,
                                child: Container(
                                  key: ValueKey(
                                    'journal-bar-${group.month!.year}-${group.month!.month}',
                                  ),
                                  width: 24,
                                  height: 80 * group.contracts.length / maximum,
                                  decoration: BoxDecoration(
                                    color: colors.primary.withValues(
                                      alpha: group == activity.last ? 1 : 0.4,
                                    ),
                                    borderRadius: const BorderRadius.vertical(
                                      top: Radius.circular(6),
                                    ),
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: AppSizes.spacingS),
                            AppText(
                              DateFormat('MM/yy').format(group.month!),
                              fontSize: 12,
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _filters(ContractStatus selected) => SingleChildScrollView(
    scrollDirection: Axis.horizontal,
    padding: const EdgeInsets.symmetric(horizontal: AppSizes.pageMargin),
    child: Row(
      children: [
        for (final entry
            in const {
              ContractStatus.all: 'Tất cả',
              ContractStatus.pending: 'Đang xử lý',
              ContractStatus.active: 'Đang thuê',
              ContractStatus.completed: 'Hoàn thành',
              ContractStatus.cancelled: 'Đã hủy',
            }.entries)
          Padding(
            padding: const EdgeInsets.only(right: AppSizes.spacingS),
            child: ChoiceChip(
              label: Text(entry.value),
              selected: selected == entry.key,
              showCheckmark: false,
              onSelected:
                  (_) => context.read<ContractListBloc>().add(
                    ChangeContractStatusFilter(entry.key),
                  ),
            ),
          ),
      ],
    ),
  );

  Widget _timelineEntry(ContractSummaryModel contract, bool last) {
    final colors = Theme.of(context).colorScheme;
    final date = RentalJournalViewData.createdAt(contract);
    return Material(
      key: ValueKey('journal-entry-${contract.id}'),
      color: Colors.transparent,
      child: InkWell(
        borderRadius: BorderRadius.circular(AppSizes.borderRadius),
        onTap: () => _openDetails(contract),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: AppSizes.spacingS),
          child: IntrinsicHeight(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                SizedBox(
                  width: 32,
                  child: Column(
                    children: [
                      Container(
                        width: 28,
                        height: 28,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: colors.primary.withValues(alpha: 0.1),
                        ),
                        child: Icon(
                          Icons.event_note_outlined,
                          size: 16,
                          color: colors.primary,
                        ),
                      ),
                      if (!last)
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.only(top: 6),
                            child: VerticalDivider(
                              width: 2,
                              thickness: 2,
                              color: colors.outlineVariant,
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: AppSizes.spacingS),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: AppSizes.spacingM),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        AppText(
                          'Ngày đặt thuê: ${date == null ? 'Chưa xác định' : DateFormat('dd/MM/yyyy • HH:mm').format(date)}',
                          fontSize: 12,
                          color: colors.onSurfaceVariant,
                        ),
                        const SizedBox(height: AppSizes.spacingS),
                        AppText(
                          contract.deviceName,
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 4),
                        AppText(
                          contract.id,
                          fontSize: 12,
                          color: colors.onSurfaceVariant,
                        ),
                        const SizedBox(height: AppSizes.spacingS),
                        AppText(
                          contract.branchName.isEmpty
                              ? 'Chưa có thông tin chi nhánh'
                              : contract.branchName,
                          fontSize: 13,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          color: colors.onSurfaceVariant,
                        ),
                        const SizedBox(height: AppSizes.spacingS),
                        ContractStatusBadge(
                          status: RentalJournalViewData.status(
                            contract.originalStatus,
                          ),
                        ),
                        const SizedBox(height: AppSizes.spacingS),
                        AppText(
                          'Đã thanh toán: ${const AppMoneyFormatter().format(contract.paidAmount)}',
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                        const SizedBox(height: AppSizes.spacingS),
                        Row(
                          children: [
                            AppText(
                              'Xem chi tiết',
                              color: colors.primary,
                              fontSize: 13,
                              fontWeight: FontWeight.w600,
                            ),
                            const SizedBox(width: 4),
                            Icon(
                              Icons.arrow_forward,
                              size: 16,
                              color: colors.primary,
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _error(String? message) => Padding(
    padding: const EdgeInsets.all(AppSizes.spacingL),
    child: Column(
      mainAxisAlignment: MainAxisAlignment.center,
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          Icons.cloud_off_outlined,
          color: Theme.of(context).colorScheme.error,
          size: 40,
        ),
        const SizedBox(height: AppSizes.spacingM),
        AppText(
          message ?? 'Không thể tải nhật ký đặt thuê.',
          textAlign: TextAlign.center,
        ),
        const SizedBox(height: AppSizes.spacingS),
        TextButton.icon(
          onPressed: _reload,
          icon: const Icon(Icons.refresh),
          label: const Text('Thử lại'),
        ),
      ],
    ),
  );

  Widget _empty(bool noHistory) => Padding(
    padding: const EdgeInsets.all(AppSizes.spacingL),
    child: Column(
      mainAxisAlignment: MainAxisAlignment.center,
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(
          Icons.history_outlined,
          size: 48,
          color: Theme.of(context).colorScheme.onSurfaceVariant,
        ),
        const SizedBox(height: AppSizes.spacingM),
        AppText(
          noHistory
              ? 'Hành trình thuê của bạn bắt đầu từ đây'
              : 'Chưa có lượt đặt thuê trong nhóm này.',
          fontSize: 18,
          fontWeight: FontWeight.w600,
          textAlign: TextAlign.center,
        ),
        if (noHistory) ...[
          const SizedBox(height: AppSizes.spacingS),
          const AppText(
            'Khám phá thiết bị cho ý tưởng tiếp theo của bạn.',
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: AppSizes.spacingM),
          OutlinedButton.icon(
            onPressed: () => context.go('${AppRouter.home}?tab=explore'),
            icon: const Icon(Icons.explore_outlined),
            label: const Text('Khám phá thiết bị'),
          ),
        ],
      ],
    ),
  );
}
