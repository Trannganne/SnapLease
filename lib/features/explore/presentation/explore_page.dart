import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import '../../../app/router/app_router.dart';
import '../../../core/constants/app_sizes.dart';
import '../../../core/widgets/snap_loading_view.dart';
import '../../../core/widgets/retro_camera_loader.dart';
import '../../home/presentation/widgets/home_search_bar.dart';
import '../../home/presentation/widgets/category_list.dart';
import '../../home/presentation/widgets/product_card.dart';
import '../../cart/bloc/cart_bloc.dart';
import '../../cart/bloc/cart_state.dart';
import '../bloc/explore_bloc.dart';
import '../bloc/explore_event.dart';
import '../bloc/explore_state.dart';

class ExplorePage extends StatefulWidget {
  const ExplorePage({super.key});
  @override
  State<ExplorePage> createState() => _ExplorePageState();
}

class _ExplorePageState extends State<ExplorePage> {
  final ScrollController _scroll = ScrollController();
  @override
  void initState() {
    super.initState();
    _scroll.addListener(_more);
  }

  void _more() {
    if (_scroll.hasClients && _scroll.position.extentAfter < 200) {
      context.read<ExploreBloc>().add(ExploreLoadMore());
    }
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  Widget _message(Widget child) => SliverFillRemaining(
    hasScrollBody: false,
    child: Center(
      child: Padding(padding: const EdgeInsets.all(24), child: child),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      appBar: AppBar(
        titleSpacing: AppSizes.pageMargin,
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
              decoration: BoxDecoration(
                color:
                    theme.brightness == Brightness.dark
                        ? Colors.white.withValues(alpha: 0.92)
                        : Colors.transparent,
                borderRadius: BorderRadius.circular(4),
              ),
              child: Image.asset(
                'assets/images/logo.png',
                height: 24,
                semanticLabel: 'SnapLease',
              ),
            ),
            const SizedBox(width: AppSizes.spacingS),
            const Flexible(
              child: Text(
                'Khám phá',
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 24,
                  letterSpacing: -.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ),
        centerTitle: false,
        backgroundColor: theme.scaffoldBackgroundColor,
        surfaceTintColor: Colors.transparent,
        actions: [
          BlocBuilder<CartBloc, CartState>(
            builder:
                (context, state) => IconButton(
                  tooltip: 'Giỏ hàng',
                  icon: Badge(
                    isLabelVisible: state.totalLinesCount > 0,
                    label: Text('${state.totalLinesCount}'),
                    child: Icon(
                      Icons.shopping_bag_outlined,
                      color: colors.onSurface,
                    ),
                  ),
                  onPressed: () => context.push(AppRouter.cart),
                ),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: SafeArea(
        child: BlocListener<ExploreBloc, ExploreState>(
          listenWhen:
              (a, b) =>
                  a.keyword != b.keyword ||
                  a.categoryId != b.categoryId ||
                  a.brandId != b.brandId ||
                  a.branchId != b.branchId,
          listener: (_, _) {
            if (_scroll.hasClients) _scroll.jumpTo(0);
          },
          child: LayoutBuilder(
            builder:
                (
                  context,
                  constraints,
                ) => BlocBuilder<ExploreBloc, ExploreState>(
                  builder: (context, state) {
                    final columns = constraints.maxWidth >= 700 ? 3 : 2;
                    final cardWidth =
                        (constraints.maxWidth - 24 - (columns - 1) * 12) /
                        columns;
                    final scale = (MediaQuery.textScalerOf(context).scale(14) /
                            14)
                        .clamp(1.0, 1.8);
                    return CustomScrollView(
                      key: const PageStorageKey('explore-scroll'),
                      controller: _scroll,
                      keyboardDismissBehavior:
                          ScrollViewKeyboardDismissBehavior.onDrag,
                      slivers: [
                        SliverToBoxAdapter(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  12,
                                  0,
                                  12,
                                  16,
                                ),
                                child: Text(
                                  'Thiết bị phù hợp cho mọi ý tưởng',
                                  style: TextStyle(
                                    fontSize: 13,
                                    color: colors.onSurfaceVariant,
                                  ),
                                ),
                              ),
                              const Padding(
                                padding: EdgeInsets.symmetric(horizontal: 12),
                                child: HomeSearchBar(),
                              ),
                              const SizedBox(height: 22),
                              const Padding(
                                padding: EdgeInsets.symmetric(horizontal: 12),
                                child: Text(
                                  'Danh mục thiết bị',
                                  style: TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                              ),
                              const SizedBox(height: 6),
                              CategoryList(
                                categories: state.categories,
                                selectedId: state.categoryId,
                                onSelected:
                                    (id) => context.read<ExploreBloc>().add(
                                      ExploreCriteriaChanged(categoryId: id),
                                    ),
                              ),
                              if (state.brands.isNotEmpty) ...[
                                const SizedBox(height: 8),
                                SingleChildScrollView(
                                  scrollDirection: Axis.horizontal,
                                  padding: const EdgeInsets.symmetric(
                                    horizontal: 12,
                                  ),
                                  child: Row(
                                    children: [
                                      Padding(
                                        padding: const EdgeInsets.only(
                                          right: 8,
                                        ),
                                        child: Text(
                                          'Thương hiệu',
                                          style: TextStyle(
                                            fontSize: 12,
                                            color: colors.onSurfaceVariant,
                                          ),
                                        ),
                                      ),
                                      for (final brand in [
                                        (id: null, name: 'Tất cả'),
                                        ...state.brands.map(
                                          (b) => (id: b.id, name: b.name),
                                        ),
                                      ])
                                        Padding(
                                          padding: const EdgeInsets.only(
                                            right: 8,
                                          ),
                                          child: ChoiceChip(
                                            key: ValueKey(
                                              'brand-${brand.id ?? 'all'}',
                                            ),
                                            showCheckmark: false,
                                            selected: state.brandId == brand.id,
                                            onSelected:
                                                (_) => context
                                                    .read<ExploreBloc>()
                                                    .add(
                                                      ExploreCriteriaChanged(
                                                        brandId: brand.id,
                                                      ),
                                                    ),
                                            selectedColor: colors.primary
                                                .withValues(alpha: .10),
                                            label: Text(
                                              brand.name,
                                              style: TextStyle(
                                                fontSize: 12,
                                                color:
                                                    state.brandId == brand.id
                                                        ? colors.primary
                                                        : colors.onSurface,
                                              ),
                                            ),
                                            side: BorderSide(
                                              color:
                                                  state.brandId == brand.id
                                                      ? colors.primary
                                                      : colors.outline,
                                            ),
                                            shape: RoundedRectangleBorder(
                                              borderRadius:
                                                  BorderRadius.circular(24),
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ],
                              Padding(
                                padding: const EdgeInsets.fromLTRB(
                                  12,
                                  16,
                                  12,
                                  8,
                                ),
                                child: Row(
                                  children: [
                                    const Expanded(
                                      child: Text(
                                        'Thiết bị cho bạn',
                                        style: TextStyle(
                                          fontSize: 17,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                        vertical: 5,
                                      ),
                                      decoration: BoxDecoration(
                                        color: colors.primary.withValues(
                                          alpha: .07,
                                        ),
                                        borderRadius: BorderRadius.circular(20),
                                      ),
                                      child: Text(
                                        '${state.totalProducts} thiết bị',
                                        style: TextStyle(
                                          color: colors.primary,
                                          fontSize: 12,
                                          fontWeight: FontWeight.w600,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                        ),
                        if ((state.status == ExploreStatus.initial ||
                                state.status == ExploreStatus.loading) &&
                            state.products.isEmpty)
                          _message(
                            const SnapLoadingView(
                              message: 'Đang tìm thiết bị phù hợp',
                              size: RetroCameraLoader.large,
                            ),
                          )
                        else if (state.status == ExploreStatus.failure &&
                            state.products.isEmpty)
                          _message(
                            Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Icons.wifi_off_rounded, size: 36),
                                const SizedBox(height: 12),
                                Text(
                                  state.errorMessage ??
                                      'Chưa thể tải dữ liệu. Vui lòng thử lại.',
                                ),
                                TextButton(
                                  onPressed:
                                      () => context.read<ExploreBloc>().add(
                                        ExploreRetry(),
                                      ),
                                  child: const Text('Thử lại'),
                                ),
                              ],
                            ),
                          )
                        else if (state.products.isEmpty)
                          _message(
                            Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  Icons.search_off_rounded,
                                  size: 44,
                                  color: colors.primary,
                                ),
                                const SizedBox(height: 14),
                                const Text(
                                  'Không tìm thấy thiết bị phù hợp',
                                  textAlign: TextAlign.center,
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  'Thử thay đổi từ khóa hoặc bộ lọc.',
                                  style: TextStyle(
                                    color: colors.onSurfaceVariant,
                                  ),
                                ),
                              ],
                            ),
                          )
                        else
                          SliverPadding(
                            padding: const EdgeInsets.fromLTRB(12, 4, 12, 20),
                            sliver: SliverGrid(
                              gridDelegate:
                                  SliverGridDelegateWithFixedCrossAxisCount(
                                    crossAxisCount: columns,
                                    crossAxisSpacing: 12,
                                    mainAxisSpacing: 12,
                                    mainAxisExtent:
                                        (cardWidth * 1.95).clamp(320.0, 420.0) *
                                        scale,
                                  ),
                              delegate: SliverChildBuilderDelegate((
                                context,
                                index,
                              ) {
                                final product = state.products[index];
                                final branchNames =
                                    state.branches
                                        .where(
                                          (branch) => product.branchIds
                                              .contains(branch.id),
                                        )
                                        .map((branch) => branch.name)
                                        .toList();
                                return ProductCard(
                                  product: product,
                                  showPromotion: true,
                                  branchLabel:
                                      branchNames.isEmpty
                                          ? null
                                          : branchNames.join(', '),
                                );
                              }, childCount: state.products.length),
                            ),
                          ),
                        if (state.loadMoreStatus ==
                            ExploreLoadMoreStatus.loading)
                          const SliverToBoxAdapter(
                            child: Padding(
                              padding: EdgeInsets.all(20),
                              child: Center(child: SnapButtonLoader()),
                            ),
                          )
                        else if (state.loadMoreStatus ==
                            ExploreLoadMoreStatus.failure)
                          SliverToBoxAdapter(
                            child: Center(
                              child: TextButton(
                                onPressed:
                                    () => context.read<ExploreBloc>().add(
                                      ExploreRetry(),
                                    ),
                                child: const Text('Tải thêm thất bại. Thử lại'),
                              ),
                            ),
                          ),
                      ],
                    );
                  },
                ),
          ),
        ),
      ),
    );
  }
}
