import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../../../app/router/app_router.dart';
import '../../domain/rental_activity.dart';

class HomeQuickActions extends StatelessWidget {
  const HomeQuickActions({super.key});
  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final actions = <({String label, IconData icon, String path, String key})>[
      (
        label: 'QUYẾT TOÁN',
        icon: Icons.account_balance_wallet_outlined,
        path:
            '${AppRouter.rentalActivities}/${RentalActivityKind.settlement.name}',
        key: 'settlement',
      ),
      (
        label: 'GIA HẠN',
        icon: Icons.event_repeat_outlined,
        path:
            '${AppRouter.rentalActivities}/${RentalActivityKind.renewal.name}',
        key: 'renewal',
      ),
      (
        label: 'LỊCH SỬ GIA HẠN',
        icon: Icons.history_rounded,
        path:
            '${AppRouter.rentalActivities}/${RentalActivityKind.renewalHistory.name}',
        key: 'renewalHistory',
      ),
      (
        label: 'CHI NHÁNH',
        icon: Icons.storefront_outlined,
        path: AppRouter.branches,
        key: 'branches',
      ),
      (
        label: 'LỊCH SỬ BÀN GIAO',
        icon: Icons.assignment_return_outlined,
        path:
            '${AppRouter.rentalActivities}/${RentalActivityKind.handoverHistory.name}',
        key: 'handoverHistory',
      ),
    ];
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = (constraints.maxWidth - 20) / 3;
        final scale = MediaQuery.textScalerOf(context).scale(12) / 12;
        return Wrap(
          spacing: 10,
          runSpacing: 10,
          alignment: WrapAlignment.center,
          children:
              actions
                  .map(
                    (action) => SizedBox(
                      width: width,
                      child: Material(
                        color: colors.surface,
                        elevation: 0,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                          side: BorderSide(
                            color: colors.outline.withValues(alpha: .6),
                          ),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: InkWell(
                          key: ValueKey('shortcut-${action.key}'),
                          onTap: () => context.push(action.path),
                          child: Padding(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 12,
                            ),
                            child: Column(
                              children: [
                                Container(
                                  width: 44,
                                  height: 44,
                                  decoration: BoxDecoration(
                                    color: colors.primary.withValues(
                                      alpha: .08,
                                    ),
                                    borderRadius: BorderRadius.circular(14),
                                  ),
                                  child: Icon(
                                    action.icon,
                                    size: 24,
                                    color: colors.primary,
                                  ),
                                ),
                                const SizedBox(height: 9),
                                SizedBox(
                                  height: 32 * scale,
                                  child: Center(
                                    child: Text(
                                      action.label,
                                      textAlign: TextAlign.center,
                                      style: TextStyle(
                                        fontSize: 11,
                                        height: 1.3,
                                        fontWeight: FontWeight.w700,
                                        color: colors.onSurface,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                  )
                  .toList(),
        );
      },
    );
  }
}
