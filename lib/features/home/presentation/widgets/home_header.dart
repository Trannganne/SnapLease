import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';
import '../../../../app/router/app_router.dart';
import '../../../cart/bloc/cart_bloc.dart';
import '../../../cart/bloc/cart_state.dart';

class HomeHeader extends StatelessWidget {
  const HomeHeader({super.key, this.displayName = '', this.onNotifications});
  final String displayName;
  final VoidCallback? onNotifications;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
              decoration: BoxDecoration(
                color:
                    theme.brightness == Brightness.dark
                        ? Colors.white
                        : Colors.transparent,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Image.asset(
                'assets/images/logo.png',
                width: 152,
                height: 49,
                fit: BoxFit.contain,
                semanticLabel: 'SnapLease',
              ),
            ),
            const Spacer(),
            IconButton(
              tooltip: 'Thông báo',
              onPressed: onNotifications ?? () => context.go('/?tab=3'),
              icon: const Icon(Icons.notifications_none_rounded),
              style: IconButton.styleFrom(
                foregroundColor: colors.onSurface,
                backgroundColor: colors.surface,
              ),
            ),
            const SizedBox(width: 4),
            BlocBuilder<CartBloc, CartState>(
              builder:
                  (context, state) => IconButton(
                    tooltip: 'Giỏ hàng',
                    onPressed: () => context.push(AppRouter.cart),
                    style: IconButton.styleFrom(
                      foregroundColor: colors.onSurface,
                      backgroundColor: colors.surface,
                    ),
                    icon: Badge(
                      isLabelVisible: state.totalLinesCount > 0,
                      label: Text('${state.totalLinesCount}'),
                      child: const Icon(Icons.shopping_bag_outlined),
                    ),
                  ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        Text(
          'Xin chào,',
          style: TextStyle(fontSize: 14, color: colors.onSurfaceVariant),
        ),
        const SizedBox(height: 3),
        Text(
          displayName.isEmpty ? 'Chào mừng bạn' : displayName,
          key: const ValueKey('home-display-name'),
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 24,
            height: 1.16,
            letterSpacing: -.6,
            fontWeight: FontWeight.w700,
            color: colors.onSurface,
          ),
        ),
      ],
    );
  }
}
