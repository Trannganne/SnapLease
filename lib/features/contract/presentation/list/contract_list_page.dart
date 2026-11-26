import 'package:flutter/material.dart';
import 'package:rentcam/core/formatters/app_money_formatter.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart';

import '../../../../core/constants/app_sizes.dart';
import '../../../../core/widgets/app_text.dart';
import '../../../../core/widgets/app_image.dart';

import '../../../../core/widgets/user_avatar.dart';
import '../../../account/presentation/bloc/account_cubit.dart';
import '../../data/contract_list_repository.dart';
import '../../domain/models/contract_summary_model.dart';
import 'bloc/contract_list_bloc.dart';
import 'bloc/contract_list_event.dart';
import 'bloc/contract_list_state.dart';
import '../../../../core/widgets/snap_loading_view.dart';
import '../../../../core/widgets/retro_camera_loader.dart';
import '../../../../core/navigation/app_route_observer.dart';
import '../widgets/contract_return_warning.dart';
import '../../../../app/router/app_router.dart';
import '../../../../core/formatters/rental_time_formatter.dart';
import '../tracking/widgets/contract_status_badge.dart';
import '../tracking/models/contract_tracking_status.dart';

class ContractListPage extends StatelessWidget {
  final bool journal;
  const ContractListPage({super.key, this.journal = false});

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create:
          (context) => ContractListBloc(
            repository: ContractListRepository(),
            journal: journal,
          )..add(LoadContracts()),
      child: ContractListView(journal: journal),
    );
  }
}

class ContractListView extends StatefulWidget {
  final bool journal;
  const ContractListView({super.key, this.journal = false});

  @override
  State<ContractListView> createState() => _ContractListViewState();
}

class _ContractListViewState extends State<ContractListView>
    with WidgetsBindingObserver, RouteAware {
  ModalRoute<dynamic>? _route;
  bool? _visible;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final bloc = context.read<ContractListBloc>();
    if (bloc.state.selectedFilter == ContractStatus.pending) {
      bloc.add(const ChangeContractStatusFilter(ContractStatus.all));
    }
    final route = ModalRoute.of(context);
    if (_route != route) {
      appRouteObserver.unsubscribe(this);
      _route = route;
      if (route != null) appRouteObserver.subscribe(this, route);
    }
    final visible = TickerMode.of(context);
    if (_visible == false && visible) {
      _refresh();
    }
    _visible = visible;
  }

  void _refresh() {
    if (mounted) context.read<ContractListBloc>().add(LoadContracts());
  }

  Future<void> _pullToRefresh() async {
    final bloc = context.read<ContractListBloc>();
    final completed = bloc.stream.firstWhere(
      (state) =>
          state.status == ContractListStatus.loaded ||
          state.status == ContractListStatus.error,
    );
    bloc.add(LoadContracts());
    await completed;
  }

  @override
  void didPopNext() => _refresh();
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed &&
        _visible == true &&
        (_route?.isCurrent ?? true)) {
      _refresh();
    }
  }

  @override
  void dispose() {
    appRouteObserver.unsubscribe(this);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Theme.of(context).colorScheme.surface,
      appBar:
          widget.journal ? AppBar(title: const Text('Nhật ký đặt thuê')) : null,
      body: SafeArea(
        child: BlocBuilder<ContractListBloc, ContractListState>(
          builder: (context, state) {
            final initialLoading =
                (state.status == ContractListStatus.initial ||
                    state.status == ContractListStatus.loading) &&
                state.allContracts.isEmpty;

            if (!widget.journal && state.status == ContractListStatus.error) {
              return Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(state.errorMessage ?? 'Đã có lỗi xảy ra'),
                    TextButton(
                      onPressed: _refresh,
                      child: const Text('Thử lại'),
                    ),
                  ],
                ),
              );
            }

            if (widget.journal) {
              return RefreshIndicator(
                onRefresh: _pullToRefresh,
                child: CustomScrollView(
                  physics: const AlwaysScrollableScrollPhysics(),
                  slivers: [
                    if (state.journal != null)
                      SliverToBoxAdapter(
                        child: _buildOverview(context, state.journal!),
                      ),
                    SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          vertical: AppSizes.spacingS,
                        ),
                        child: _buildStatusChips(context, state.selectedFilter),
                      ),
                    ),
                    if (state.status == ContractListStatus.loading &&
                        !initialLoading)
                      const SliverToBoxAdapter(
                        child: SnapLoadingProgress(
                          label: 'Đang làm mới nhật ký đặt thuê',
                        ),
                      ),
                    if (state.status == ContractListStatus.error)
                      SliverToBoxAdapter(
                        child: _buildError(context, state.errorMessage),
                      ),
                    if (initialLoading &&
                        state.status != ContractListStatus.error)
                      const SliverFillRemaining(
                        hasScrollBody: false,
                        child: SnapLoadingView(
                          message: 'Đang tải nhật ký đặt thuê',
                          size: RetroCameraLoader.large,
                        ),
                      )
                    else if (state.filteredContracts.isEmpty &&
                        state.status != ContractListStatus.error)
                      SliverFillRemaining(
                        hasScrollBody: false,
                        child: _buildEmpty(context, state),
                      )
                    else
                      SliverPadding(
                        padding: const EdgeInsets.all(AppSizes.pageMargin),
                        sliver: SliverList.builder(
                          itemCount: state.filteredContracts.length,
                          itemBuilder:
                              (context, index) => Padding(
                                padding: const EdgeInsets.only(
                                  bottom: AppSizes.spacingM,
                                ),
                                child: _buildContractCard(
                                  context,
                                  state.filteredContracts[index],
                                ),
                              ),
                        ),
                      ),
                  ],
                ),
              );
            }

            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildHeader(context),
                _buildStatusChips(context, state.selectedFilter),
                if (state.status == ContractListStatus.loading &&
                    !initialLoading)
                  const SnapLoadingProgress(label: 'Đang làm mới hợp đồng thuê')
                else
                  const SizedBox(height: 3),
                Expanded(
                  child:
                      initialLoading
                          ? const SnapLoadingView(
                            message: 'Đang tải hợp đồng thuê',
                            size: RetroCameraLoader.large,
                          )
                          : RefreshIndicator(
                            onRefresh: _pullToRefresh,
                            child:
                                state.status == ContractListStatus.loaded &&
                                        state.filteredContracts.isEmpty
                                    ? CustomScrollView(
                                      physics:
                                          const AlwaysScrollableScrollPhysics(),
                                      slivers: [
                                        SliverFillRemaining(
                                          hasScrollBody: false,
                                          child: _buildEmpty(context, state),
                                        ),
                                      ],
                                    )
                                    : ListView(
                                      physics:
                                          const AlwaysScrollableScrollPhysics(),
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: AppSizes.pageMargin,
                                        vertical: 16,
                                      ),
                                      children: _buildContractListSections(
                                        context,
                                        state,
                                      ),
                                    ),
                          ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildOverview(BuildContext context, RentalJournal journal) {
    final colors = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.all(AppSizes.pageMargin),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const AppText(
            'Tổng quan đặt thuê',
            fontSize: 20,
            fontWeight: FontWeight.bold,
          ),
          const SizedBox(height: AppSizes.spacingM),
          Row(
            children: [
              Expanded(
                child: _buildMetric(
                  context,
                  Icons.receipt_long_outlined,
                  'Tổng đơn đã đặt',
                  journal.bookedCount?.toString() ?? 'Chưa xác định',
                ),
              ),
              const SizedBox(width: AppSizes.spacingS),
              Expanded(
                child: _buildMetric(
                  context,
                  Icons.cancel_outlined,
                  'Đơn đã hủy',
                  journal.cancelledCount?.toString() ?? 'Chưa xác định',
                ),
              ),
            ],
          ),
          const SizedBox(height: AppSizes.spacingS),
          Container(
            padding: const EdgeInsets.all(AppSizes.spacingM),
            decoration: BoxDecoration(
              color: colors.primary.withValues(alpha: 0.08),
              borderRadius: BorderRadius.circular(16),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AppText(
                  'Tổng tiền đã thanh toán',
                  color: colors.onSurfaceVariant,
                ),
                const SizedBox(height: AppSizes.spacingS),
                AppText(
                  const AppMoneyFormatter().format(journal.totalPaid),
                  fontSize: 24,
                  fontWeight: FontWeight.bold,
                  color: colors.primary,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildMetric(
    BuildContext context,
    IconData icon,
    String label,
    String value,
  ) {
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
          Icon(icon, size: 22, color: colors.primary),
          const SizedBox(height: AppSizes.spacingS),
          AppText(value, fontSize: 24, fontWeight: FontWeight.bold),
          const SizedBox(height: 4),
          AppText(label, fontSize: 13, color: colors.onSurfaceVariant),
        ],
      ),
    );
  }

  Widget _buildError(BuildContext context, String? message) => Padding(
    padding: const EdgeInsets.all(AppSizes.pageMargin),
    child: Column(
      children: [
        Icon(
          Icons.cloud_off_outlined,
          color: Theme.of(context).colorScheme.error,
        ),
        const SizedBox(height: AppSizes.spacingS),
        AppText(
          message ?? 'Không thể tải nhật ký đặt thuê.',
          textAlign: TextAlign.center,
        ),
        TextButton.icon(
          onPressed: _refresh,
          icon: const Icon(Icons.refresh),
          label: const Text('Thử lại'),
        ),
      ],
    ),
  );

  Widget _buildEmpty(BuildContext context, ContractListState state) {
    final (title, description, icon) = switch (state.selectedFilter) {
      ContractStatus.all => (
        'Chưa có hợp đồng',
        'Bạn chưa có hợp đồng thuê nào.',
        Icons.description_outlined,
      ),
      ContractStatus.active => (
        'Chưa có hợp đồng đang thuê',
        'Các thiết bị bạn đang thuê sẽ xuất hiện tại đây.',
        Icons.camera_alt_outlined,
      ),
      ContractStatus.completed => (
        'Chưa có hợp đồng hoàn thành',
        'Các hợp đồng đã hoàn thành sẽ xuất hiện tại đây.',
        Icons.task_alt_outlined,
      ),
      ContractStatus.cancelled => (
        'Chưa có hợp đồng đã hủy',
        'Các hợp đồng đã hủy sẽ xuất hiện tại đây.',
        Icons.event_busy_outlined,
      ),
      ContractStatus.pending => (
        'Chưa có hợp đồng chờ xử lý',
        'Các hợp đồng cần hoàn tất sẽ xuất hiện tại đây.',
        Icons.draw_outlined,
      ),
    };
    return Padding(
      padding: const EdgeInsets.all(AppSizes.spacingL),
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(
            widget.journal ? Icons.event_note_outlined : icon,
            size: 56,
            color: Theme.of(context).colorScheme.onSurfaceVariant,
          ),
          const SizedBox(height: AppSizes.spacingM),
          AppText(
            !widget.journal
                ? title
                : state.allContracts.isEmpty
                ? 'Bạn chưa có lượt đặt thuê nào.'
                : 'Chưa có hợp đồng trong nhóm này.',
            fontSize: 18,
            fontWeight: FontWeight.w600,
            textAlign: TextAlign.center,
          ),
          const SizedBox(height: AppSizes.spacingS),
          AppText(
            widget.journal
                ? 'Khám phá thiết bị để chuẩn bị cho khoảnh khắc tiếp theo.'
                : description,
            textAlign: TextAlign.center,
            color:
                widget.journal
                    ? null
                    : Theme.of(context).colorScheme.onSurfaceVariant,
          ),
          if (widget.journal) ...[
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

  List<Widget> _buildContractListSections(
    BuildContext context,
    ContractListState state,
  ) {
    final widgets = <Widget>[];

    final requiresAction =
        state.filteredContracts
            .where(
              (c) =>
                  c.originalStatus == 'CHO_KY' || c.originalStatus == 'DA_KY',
            )
            .toList();
    final others =
        state.filteredContracts
            .where(
              (c) =>
                  c.originalStatus != 'CHO_KY' && c.originalStatus != 'DA_KY',
            )
            .toList();

    if (requiresAction.isNotEmpty &&
        (state.selectedFilter == ContractStatus.all ||
            state.selectedFilter == ContractStatus.pending)) {
      widgets.add(
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: AppText(
            'Cần hoàn tất',
            fontWeight: FontWeight.bold,
            fontSize: 16,
            color: Theme.of(context).colorScheme.primary,
          ),
        ),
      );
      for (var contract in requiresAction) {
        widgets.add(_buildContractCard(context, contract));
        widgets.add(const SizedBox(height: 16));
      }

      if (others.isNotEmpty) {
        widgets.add(
          Padding(
            padding: const EdgeInsets.only(bottom: 12, top: 8),
            child: AppText(
              'Danh sách hợp đồng',
              fontWeight: FontWeight.bold,
              fontSize: 16,
              color: Theme.of(context).colorScheme.onSurface,
            ),
          ),
        );
      }
    }

    for (var contract in others) {
      widgets.add(_buildContractCard(context, contract));
      widgets.add(const SizedBox(height: 16));
    }

    return widgets;
  }

  Widget _buildHeader(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(AppSizes.pageMargin),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 4,
                      vertical: 2,
                    ),
                    decoration: BoxDecoration(
                      color:
                          Theme.of(context).brightness == Brightness.dark
                              ? Colors.white.withValues(alpha: 0.92)
                              : Colors.transparent,
                      borderRadius: BorderRadius.circular(4),
                    ),
                    child: Image.asset('assets/images/logo.png', height: 24),
                  ),
                  const SizedBox(width: 8),
                  AppText(
                    'Hợp đồng',
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                    fontWeight: FontWeight.w600,
                  ),
                ],
              ),
              UserAvatar(
                displayName: context.select<AccountCubit?, String>(
                  (account) => account?.state.avatarLetter ?? '?',
                ),
                radius: 16,
              ),
            ],
          ),
          const SizedBox(height: 24),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    AppText(
                      'Hợp đồng',
                      fontSize: 24,
                      fontWeight: FontWeight.bold,
                      color: Theme.of(context).colorScheme.onSurface,
                    ),
                    const SizedBox(height: 4),
                    AppText(
                      'Theo dõi các hợp đồng thuê của bạn',
                      fontSize: 14,
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                  ],
                ),
              ),
              Row(
                children: [
                  IconButton(
                    onPressed: () {},
                    icon: Icon(
                      Icons.help_outline,
                      color: Theme.of(context).colorScheme.onSurface,
                    ),
                  ),
                  IconButton(
                    onPressed: () {},
                    icon: Icon(
                      Icons.search,
                      color: Theme.of(context).colorScheme.onSurface,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildStatusChips(
    BuildContext context,
    ContractStatus selectedFilter,
  ) {
    final Map<ContractStatus, String> statuses = {
      ContractStatus.all: 'Tất cả',
      ContractStatus.active: 'Đang thuê',
      ContractStatus.completed: 'Hoàn thành',
      ContractStatus.cancelled: 'Đã hủy',
    };

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      padding: const EdgeInsets.symmetric(horizontal: AppSizes.pageMargin),
      child: Row(
        children:
            statuses.entries.map((entry) {
              final isSelected = selectedFilter == entry.key;
              return Padding(
                padding: const EdgeInsets.only(right: 8),
                child: FilterChip(
                  label: AppText(
                    entry.value,
                    color:
                        isSelected
                            ? Theme.of(context).colorScheme.onPrimary
                            : Theme.of(context).colorScheme.onSurface,
                    fontWeight:
                        isSelected ? FontWeight.bold : FontWeight.normal,
                  ),
                  selected: isSelected,
                  onSelected: (_) {
                    context.read<ContractListBloc>().add(
                      ChangeContractStatusFilter(entry.key),
                    );
                  },
                  backgroundColor: Theme.of(
                    context,
                  ).colorScheme.surfaceContainerHighest.withValues(alpha: 0.5),
                  selectedColor: Theme.of(context).colorScheme.primary,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(20),
                    side: BorderSide(
                      color:
                          isSelected
                              ? Colors.transparent
                              : Theme.of(context).colorScheme.outlineVariant,
                    ),
                  ),
                  showCheckmark: false,
                ),
              );
            }).toList(),
      ),
    );
  }

  Widget _buildContractCard(
    BuildContext context,
    ContractSummaryModel contract,
  ) {
    final dateFormatter = DateFormat('dd/MM/yyyy');
    String date(DateTime? value) =>
        value == null ? 'Chưa xác định' : dateFormatter.format(value);
    String bookedDate(DateTime? value) =>
        value == null
            ? 'Chưa xác định'
            : DateFormat('dd/MM/yyyy • HH:mm').format(
              RentalTimeFormatter.instant(
                value.toIso8601String(),
                vietnamLocal: true,
              ).toUtc().add(const Duration(hours: 7)),
            );

    Color badgeColor;
    String badgeText;

    switch (contract.status) {
      case ContractStatus.active:
        badgeColor = Colors.green;
        badgeText =
            contract.originalStatus == 'CHO_HOAN_TRA'
                ? 'Đã nhận trả'
                : 'Đang thuê';
        break;
      case ContractStatus.pending:
        badgeColor = Colors.orange;
        badgeText = 'Chờ bàn giao';
        if (contract.originalStatus == 'CHO_KY') {
          badgeText = 'Chờ ký';
        } else if (contract.originalStatus == 'DA_KY') {
          badgeText = 'Đã ký';
        }
        break;
      case ContractStatus.completed:
        badgeColor = Colors.blue;
        badgeText = 'Hoàn tất';
        break;
      case ContractStatus.cancelled:
        badgeColor = Colors.red;
        badgeText = 'Đã hủy';
        break;
      default:
        badgeColor = Colors.grey;
        badgeText = '';
    }

    return Container(
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: Theme.of(
            context,
          ).colorScheme.outlineVariant.withValues(alpha: 0.5),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.03),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () async {
          await context.push('/contract/${Uri.encodeComponent(contract.id)}');
          if (context.mounted) {
            context.read<ContractListBloc>().add(LoadContracts());
          }
        },
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Header: ID and Badge
            Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: GestureDetector(
                      onTap: () {
                        Clipboard.setData(ClipboardData(text: contract.id));
                        ScaffoldMessenger.of(context).showSnackBar(
                          const SnackBar(
                            content: Text('Đã sao chép mã hợp đồng'),
                          ),
                        );
                      },
                      child: Row(
                        children: [
                          Icon(
                            Icons.receipt_long,
                            size: 16,
                            color:
                                Theme.of(context).colorScheme.onSurfaceVariant,
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: AppText(
                              contract.id,
                              fontWeight: FontWeight.bold,
                              color: Theme.of(context).colorScheme.onSurface,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          const SizedBox(width: 4),
                          Icon(
                            Icons.copy,
                            size: 14,
                            color: Theme.of(context).colorScheme.primary,
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  if (widget.journal)
                    Flexible(
                      child: ContractStatusBadge(
                        status: switch (contract.originalStatus) {
                          'CHO_KY' => ContractTrackingStatus.awaitingSignature,
                          'DA_KY' => ContractTrackingStatus.signed,
                          'CHO_BAN_GIAO' =>
                            ContractTrackingStatus.awaitingHandover,
                          'DANG_THUE' => ContractTrackingStatus.renting,
                          'CHO_HOAN_TRA' =>
                            ContractTrackingStatus.awaitingReturn,
                          'HOAN_THANH' => ContractTrackingStatus.completed,
                          'DA_HUY' => ContractTrackingStatus.cancelled,
                          _ => ContractTrackingStatus.unknown,
                        },
                      ),
                    )
                  else
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: badgeColor.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: AppText(
                        badgeText,
                        color: badgeColor,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                ],
              ),
            ),
            const Divider(height: 1),
            // Body: Image and details
            Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 80,
                    height: 80,
                    decoration: BoxDecoration(
                      color: Theme.of(context)
                          .colorScheme
                          .surfaceContainerHighest
                          .withValues(alpha: 0.3),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    clipBehavior: Clip.antiAlias,
                    child: Center(
                      child: AppImage(
                        imageUrl: contract.imagePath,
                        width: 60,
                        height: 60,
                        fit: BoxFit.contain,
                        iconSize: 32,
                      ),
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        AppText(
                          contract.deviceName,
                          fontWeight: FontWeight.bold,
                          fontSize: 16,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 4),
                        AppText(
                          widget.journal
                              ? 'Số lượng: ${contract.deviceCount ?? 'Chưa xác định'} thiết bị'
                              : contract.packageInfo,
                          fontSize: 13,
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            Icon(
                              Icons.calendar_today,
                              size: 14,
                              color:
                                  Theme.of(
                                    context,
                                  ).colorScheme.onSurfaceVariant,
                            ),
                            const SizedBox(width: 4),
                            Expanded(
                              child: AppText(
                                '${date(contract.pickupDate)} - ${date(contract.returnDate)}',
                                fontSize: 13,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Row(
                          children: [
                            Icon(
                              Icons.location_on_outlined,
                              size: 14,
                              color:
                                  Theme.of(
                                    context,
                                  ).colorScheme.onSurfaceVariant,
                            ),
                            const SizedBox(width: 4),
                            Expanded(
                              child: AppText(
                                contract.branchName,
                                fontSize: 13,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            if (widget.journal)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                child: AppText(
                  'Ngày đặt thuê: ${bookedDate(contract.bookedAt)}',
                  fontSize: 13,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            if (contract.returnDeadline != null)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: ContractReturnWarning(
                  deadline: contract.returnDeadline!,
                  branchName: contract.branchName,
                ),
              ),
            // Alert message (if any)
            if (contract.statusAlertMessage != null)
              Container(
                width: double.infinity,
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 10,
                ),
                color: badgeColor.withValues(alpha: 0.05),
                child: Row(
                  children: [
                    Icon(Icons.info_outline, size: 16, color: badgeColor),
                    const SizedBox(width: 8),
                    Expanded(
                      child: AppText(
                        contract.statusAlertMessage ??
                            (contract.originalStatus == 'DA_KY'
                                ? 'Hợp đồng đã ký. Xem chi tiết chuẩn bị thiết bị và thanh toán.'
                                : 'Theo dõi tình trạng hợp đồng của bạn.'),
                        color: badgeColor,
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ],
                ),
              ),
            const Divider(height: 1),
            // Footer: Total amount and actions
            Padding(
              padding: const EdgeInsets.all(16),
              child: _buildContractFooter(context, contract),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildContractFooter(
    BuildContext context,
    ContractSummaryModel contract,
  ) {
    const currencyFormatter = AppMoneyFormatter();
    final totals = [
      AppText(
        widget.journal ? 'Tổng giá trị hợp đồng' : 'Tổng chi phí thuê',
        fontSize: 12,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
      AppText(
        currencyFormatter.format(contract.totalAmount),
        fontWeight: FontWeight.bold,
        fontSize: 16,
        color: Theme.of(context).colorScheme.primary,
      ),
      if (widget.journal) ...[
        const SizedBox(height: AppSizes.spacingS),
        AppText(
          'Đã thanh toán: ${currencyFormatter.format(contract.paidAmount)}',
          fontSize: 13,
        ),
      ],
    ];
    final total = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: totals,
    );
    final buttons = [
      if (widget.journal)
        TextButton(
          onPressed: () async {
            await context.push('/contract/${Uri.encodeComponent(contract.id)}');
            if (context.mounted) {
              context.read<ContractListBloc>().add(LoadContracts());
            }
          },
          child: const Text('Xem chi tiết'),
        ),
      if (!widget.journal ||
          contract.status == ContractStatus.active ||
          contract.originalStatus == 'CHO_KY' ||
          contract.originalStatus == 'DA_KY')
        ..._buildActionButtons(
          context,
          contract,
        ).where((widget) => widget is! SizedBox),
    ];
    final actions = Wrap(
      alignment: WrapAlignment.end,
      spacing: AppSizes.spacingS,
      runSpacing: AppSizes.spacingS,
      children: buttons,
    );

    if (widget.journal) {
      return Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Expanded(child: total),
          const SizedBox(width: AppSizes.spacingS),
          Flexible(child: actions),
        ],
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        // Measure the existing labels and button padding at the user's text size.
        final totalWidth = totals.whereType<AppText>().fold<double>(0, (
          width,
          text,
        ) {
          final measured = _footerTextWidth(
            context,
            text,
            DefaultTextStyle.of(context).style,
          );
          return measured > width ? measured : width;
        });
        var actionsWidth = 0.0;
        for (final button in buttons.whereType<ButtonStyleButton>()) {
          final label = button.child! as AppText;
          final padding = button.style?.padding
              ?.resolve({})
              ?.resolve(Directionality.of(context));
          final minimumWidth =
              button.style?.minimumSize?.resolve({})?.width ?? 64;
          final labelWidth = _footerTextWidth(
            context,
            label,
            Theme.of(context).textTheme.labelLarge!,
          );
          final paddedWidth = labelWidth + (padding?.horizontal ?? 24);
          actionsWidth +=
              paddedWidth > minimumWidth ? paddedWidth : minimumWidth;
        }
        actionsWidth += AppSizes.spacingS * (buttons.length - 1);

        if (totalWidth + AppSizes.spacingS + actionsWidth <=
            constraints.maxWidth) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.center,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              total,
              const SizedBox(width: AppSizes.spacingS),
              actions,
            ],
          );
        }
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            total,
            const SizedBox(height: AppSizes.spacingS),
            Align(alignment: Alignment.centerRight, child: actions),
          ],
        );
      },
    );
  }

  double _footerTextWidth(
    BuildContext context,
    AppText text,
    TextStyle inheritedStyle,
  ) {
    final painter = TextPainter(
      text: TextSpan(
        text: text.text,
        style: inheritedStyle.merge(
          TextStyle(
            fontFamily: 'Roboto',
            fontSize: text.fontSize ?? 14,
            fontWeight: text.fontWeight ?? FontWeight.normal,
          ),
        ),
      ),
      textDirection: Directionality.of(context),
      textScaler: MediaQuery.textScalerOf(context),
    )..layout();
    final width = painter.width;
    painter.dispose();
    return width;
  }

  List<Widget> _buildActionButtons(
    BuildContext context,
    ContractSummaryModel contract,
  ) {
    if (contract.status == ContractStatus.active) {
      return [
        if (contract.originalStatus != 'CHO_HOAN_TRA' &&
            (contract.extension != null ||
                contract.returnDeadline?.canRequestExtensionAt(
                      DateTime.now(),
                    ) ==
                    true)) ...[
          OutlinedButton(
            onPressed: () async {
              await context.push(
                Uri(
                  path: '/contract/${contract.id}',
                  queryParameters: {
                    if (contract.extension?.id.isNotEmpty == true)
                      'appendixId': contract.extension!.id,
                  },
                ).toString(),
                extra: {'action': 'renewal'},
              );
              if (context.mounted) {
                context.read<ContractListBloc>().add(LoadContracts());
              }
            },
            style: OutlinedButton.styleFrom(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              side: BorderSide(
                color: Theme.of(context).colorScheme.outlineVariant,
              ),
            ),
            child: AppText(
              contract.extension?.status == 'CHO_KY'
                  ? 'Xem phụ lục'
                  : contract.extension?.status == 'TU_CHOI'
                  ? 'Xem kết quả'
                  : contract.extension != null
                  ? 'Xem gia hạn'
                  : 'Gia hạn',
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: Theme.of(context).colorScheme.onSurface,
            ),
          ),
          const SizedBox(width: 8),
        ],
        ElevatedButton(
          onPressed: () async {
            await context.push('/contract/${contract.id}');
            if (context.mounted) {
              context.read<ContractListBloc>().add(LoadContracts());
            }
          },
          style: ElevatedButton.styleFrom(
            backgroundColor: Theme.of(context).colorScheme.primary,
            foregroundColor: Theme.of(context).colorScheme.onPrimary,
            minimumSize: const Size(0, 36),
            padding: const EdgeInsets.symmetric(horizontal: 16),
          ),
          child: const AppText(
            'Theo dõi',
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: Colors.white,
          ),
        ),
      ];
    } else if (contract.status == ContractStatus.pending) {
      if (contract.originalStatus == 'CHO_KY' ||
          contract.originalStatus == 'DA_KY') {
        return [
          ElevatedButton(
            onPressed: () async {
              await context.push('/contract/${contract.id}');
              if (context.mounted) {
                context.read<ContractListBloc>().add(LoadContracts());
              }
            },
            style: ElevatedButton.styleFrom(
              backgroundColor: Theme.of(context).colorScheme.primary,
              foregroundColor: Theme.of(context).colorScheme.onPrimary,
              minimumSize: const Size(0, 36),
              padding: const EdgeInsets.symmetric(horizontal: 16),
            ),
            child: AppText(
              contract.originalStatus == 'CHO_KY'
                  ? 'Tiếp tục ký'
                  : 'Thanh toán',
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: Colors.white,
            ),
          ),
        ];
      }

      return [
        ElevatedButton(
          onPressed: () async {
            await context.push('/contract/${contract.id}');
            if (context.mounted) {
              context.read<ContractListBloc>().add(LoadContracts());
            }
          },
          style: ElevatedButton.styleFrom(
            backgroundColor: Theme.of(context).colorScheme.primary,
            foregroundColor: Theme.of(context).colorScheme.onPrimary,
            minimumSize: const Size(0, 36),
            padding: const EdgeInsets.symmetric(horizontal: 16),
          ),
          child: const AppText(
            'Xem chi tiết',
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: Colors.white,
          ),
        ),
      ];
    } else if (contract.status == ContractStatus.completed ||
        contract.status == ContractStatus.cancelled) {
      return [
        ElevatedButton(
          onPressed: () async {
            await context.push('/contract/${contract.id}');
            if (context.mounted) {
              context.read<ContractListBloc>().add(LoadContracts());
            }
          },
          style: ElevatedButton.styleFrom(
            backgroundColor: Theme.of(context).colorScheme.primary,
            foregroundColor: Theme.of(context).colorScheme.onPrimary,
            minimumSize: const Size(0, 36),
            padding: const EdgeInsets.symmetric(horizontal: 16),
          ),
          child: AppText(
            contract.status == ContractStatus.cancelled
                ? 'Xem chi tiết'
                : 'Xem lại',
            fontSize: 13,
            fontWeight: FontWeight.w600,
            color: Colors.white,
          ),
        ),
      ];
    }
    return [];
  }
}
