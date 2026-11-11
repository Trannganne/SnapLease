import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import '../../../core/constants/app_sizes.dart';
import '../../account/presentation/bloc/account_cubit.dart';
import 'widgets/home_banner.dart';
import 'widgets/home_header.dart';
import 'widgets/home_quick_actions.dart';
import 'widgets/home_promotions.dart';

class HomePage extends StatelessWidget {
  const HomePage({
    super.key,
    this.onNavigateToExplore,
    this.onNavigateToNotifications,
    this.account,
  });
  final VoidCallback? onNavigateToExplore;
  final VoidCallback? onNavigateToNotifications;
  final AccountCubit? account;

  @override
  Widget build(BuildContext context) {
    final sharedAccount = account ?? context.read<AccountCubit?>();
    final view = BlocBuilder<AccountCubit, AccountState>(
      bloc: sharedAccount,
      builder: (context, state) {
        final name = state.profile?.hoTen.trim();
        return HomeView(
          displayName: name?.isNotEmpty == true ? name! : state.username.trim(),
          onNavigateToExplore: onNavigateToExplore,
          onNavigateToNotifications: onNavigateToNotifications,
        );
      },
    );
    if (sharedAccount != null) return view;
    return BlocProvider<AccountCubit>(
      create: (_) => AccountCubit()..load(),
      child: view,
    );
  }
}

class HomeView extends StatelessWidget {
  const HomeView({
    super.key,
    this.displayName = '',
    this.onNavigateToExplore,
    this.onNavigateToNotifications,
  });
  final String displayName;
  final VoidCallback? onNavigateToExplore;
  final VoidCallback? onNavigateToNotifications;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    void explore() {
      if (onNavigateToExplore != null) {
        onNavigateToExplore!();
      } else {
        context.go('/?tab=explore');
      }
    }

    return Scaffold(
      backgroundColor: theme.scaffoldBackgroundColor,
      body: SafeArea(
        child: SingleChildScrollView(
          key: const PageStorageKey('home-scroll'),
          padding: const EdgeInsets.fromLTRB(
            AppSizes.pageMargin,
            12,
            AppSizes.pageMargin,
            24,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              HomeHeader(
                displayName: displayName,
                onNotifications: onNavigateToNotifications,
              ),
              const SizedBox(height: 22),
              HomeBanner(onExplore: explore),
              const SizedBox(height: 24),
              const HomePromotions(),
              const SizedBox(height: 24),
              const Text(
                'Tiện ích nhanh',
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -.4,
                ),
              ),
              const SizedBox(height: 5),
              Text(
                'Quản lý hành trình thuê của bạn',
                style: TextStyle(fontSize: 13, color: colors.onSurfaceVariant),
              ),
              const SizedBox(height: 16),
              const HomeQuickActions(),
              const SizedBox(height: 22),
              Material(
                color: colors.primary.withValues(alpha: .06),
                borderRadius: BorderRadius.circular(18),
                child: InkWell(
                  key: const ValueKey('home-explore'),
                  onTap: explore,
                  borderRadius: BorderRadius.circular(18),
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: colors.surface,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Icon(
                            Icons.camera_alt_outlined,
                            color: colors.primary,
                            size: 25,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Sẵn sàng cho ý tưởng mới?',
                                style: TextStyle(
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                  color: colors.onSurface,
                                ),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'Khám phá máy ảnh và thiết bị',
                                style: TextStyle(
                                  fontSize: 12,
                                  color: colors.onSurfaceVariant,
                                ),
                              ),
                            ],
                          ),
                        ),
                        Icon(
                          Icons.arrow_forward_rounded,
                          color: colors.primary,
                          size: 20,
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
