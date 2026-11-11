import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../../core/constants/app_sizes.dart';
import '../../../core/widgets/snap_loading_view.dart';
import '../../../core/widgets/retro_camera_loader.dart';
import '../../../domain/entities/branch.dart';
import '../../catalog/data/catalog_repository.dart';
import '../domain/branch_repository.dart';
import '../data/branch_location_service.dart';
import 'branch_cubit.dart';
import 'branch_map_card.dart';

class BranchDirectoryPage extends StatelessWidget {
  const BranchDirectoryPage({super.key, this.repository});
  final BranchRepository? repository;
  @override
  Widget build(BuildContext context) => BlocProvider(
    create:
        (_) => BranchCubit(
          repository: repository ?? CatalogRepository(),
          locationService: DeviceBranchLocationService(),
        )..load(),
    child: Scaffold(
      appBar: AppBar(title: const Text('Chi nhánh SnapLease')),
      body: SafeArea(
        child: BlocBuilder<BranchCubit, BranchState>(
          builder: (context, state) {
            if (state.loading) {
              return const SnapLoadingView(
                message: 'Đang tải chi nhánh',
                size: RetroCameraLoader.large,
              );
            }
            if (state.error != null) {
              return Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Text('Chưa tải được danh sách chi nhánh.'),
                    TextButton(
                      onPressed: context.read<BranchCubit>().load,
                      child: const Text('Thử lại'),
                    ),
                  ],
                ),
              );
            }
            return RefreshIndicator(
              onRefresh: context.read<BranchCubit>().load,
              child: ListView(
                padding: const EdgeInsets.all(AppSizes.pageMargin),
                physics: const AlwaysScrollableScrollPhysics(),
                children: [
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 12),
                    child: Text(
                      'Địa chỉ nhận và trả thiết bị tại các chi nhánh.',
                    ),
                  ),
                  if (const bool.fromEnvironment('MAPBOX_ENABLED')) ...[
                    BranchMapCard(
                      key: ObjectKey(state.branches),
                      repository: _LoadedBranches(state.branches),
                    ),
                    const SizedBox(height: 20),
                  ],
                  if (state.branches.isEmpty)
                    const Padding(
                      padding: EdgeInsets.all(32),
                      child: Text('Chưa có dữ liệu chi nhánh.'),
                    ),
                  for (final branch in state.branches)
                    Card(
                      elevation: 0,
                      margin: const EdgeInsets.only(bottom: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(16),
                        side: BorderSide(
                          color: Theme.of(context).colorScheme.outlineVariant,
                        ),
                      ),
                      child: ListTile(
                        contentPadding: const EdgeInsets.all(16),
                        leading: Icon(
                          Icons.storefront_outlined,
                          color: Theme.of(context).colorScheme.primary,
                        ),
                        title: Text(
                          branch.name,
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        subtitle: Padding(
                          padding: const EdgeInsets.only(top: 6),
                          child: Text(branch.address ?? 'Chưa có địa chỉ'),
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

class _LoadedBranches implements BranchRepository {
  const _LoadedBranches(this.branches);
  final List<Branch> branches;
  @override
  Future<List<Branch>> getBranches() async => branches;
}
