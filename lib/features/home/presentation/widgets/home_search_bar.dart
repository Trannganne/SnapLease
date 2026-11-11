import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../../explore/bloc/explore_bloc.dart';
import '../../../explore/bloc/explore_event.dart';
import '../../../explore/bloc/explore_state.dart';
import 'search_filter_bottom_sheet.dart';

class HomeSearchBar extends StatefulWidget {
  const HomeSearchBar({super.key, this.onNavigateToExplore});
  final VoidCallback? onNavigateToExplore;
  @override
  State<HomeSearchBar> createState() => _HomeSearchBarState();
}

class _HomeSearchBarState extends State<HomeSearchBar> {
  late final TextEditingController _input;
  @override
  void initState() {
    super.initState();
    _input = TextEditingController(
      text: context.read<ExploreBloc>().state.keyword,
    );
  }

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  void _search(String value) {
    context.read<ExploreBloc>().add(
      ExploreCriteriaChanged(keyword: value.trim()),
    );
    FocusScope.of(context).unfocus();
    widget.onNavigateToExplore?.call();
  }

  void _filters() {
    FocusScope.of(context).unfocus();
    final bloc = context.read<ExploreBloc>();
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder:
          (_) => SearchFilterBottomSheet(
            initialCategoryId: bloc.state.categoryId,
            initialBranchId: bloc.state.branchId,
            categories: bloc.state.categories,
            branches: bloc.state.branches,
            onApply: (category, branch) {
              bloc.add(
                ExploreCriteriaChanged(categoryId: category, branchId: branch),
              );
              widget.onNavigateToExplore?.call();
            },
          ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return BlocListener<ExploreBloc, ExploreState>(
      listenWhen: (a, b) => a.keyword != b.keyword,
      listener: (_, state) {
        if (_input.text != state.keyword) {
          _input.value = TextEditingValue(
            text: state.keyword,
            selection: TextSelection.collapsed(offset: state.keyword.length),
          );
        }
      },
      child: Row(
        children: [
          Expanded(
            child: Container(
              decoration: BoxDecoration(
                color: colors.surface,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                  color: colors.primary.withValues(alpha: .25),
                ),
                boxShadow: [
                  BoxShadow(
                    color: colors.primary.withValues(alpha: .05),
                    blurRadius: 16,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: TextField(
                key: const ValueKey('explore-search'),
                controller: _input,
                textInputAction: TextInputAction.search,
                onSubmitted: _search,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  hintText: 'Tìm máy ảnh, ống kính…',
                  hintStyle: TextStyle(
                    fontSize: 13,
                    color: colors.onSurfaceVariant,
                  ),
                  prefixIcon: Icon(Icons.search_rounded, color: colors.primary),
                  suffixIcon:
                      _input.text.isEmpty
                          ? null
                          : IconButton(
                            tooltip: 'Xóa tìm kiếm',
                            icon: const Icon(Icons.close_rounded, size: 18),
                            onPressed: () {
                              _input.clear();
                              setState(() {});
                              _search('');
                            },
                          ),
                  border: InputBorder.none,
                  enabledBorder: InputBorder.none,
                  focusedBorder: InputBorder.none,
                  contentPadding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 16,
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 10),
          BlocBuilder<ExploreBloc, ExploreState>(
            builder: (context, state) {
              final count =
                  [
                    state.categoryId,
                    state.brandId,
                    state.branchId,
                  ].where((id) => id != null).length;
              return IconButton.filled(
                key: const ValueKey('explore-filter'),
                tooltip: 'Bộ lọc tìm kiếm',
                onPressed: _filters,
                style: IconButton.styleFrom(
                  minimumSize: const Size(52, 52),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(15),
                  ),
                  backgroundColor: colors.primary,
                  foregroundColor: colors.onPrimary,
                ),
                icon: Badge(
                  isLabelVisible: count > 0,
                  label: Text('$count'),
                  child: const Icon(Icons.tune_rounded),
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}
