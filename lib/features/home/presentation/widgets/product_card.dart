import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import '../../../../core/constants/app_colors.dart';
import '../../../../core/constants/app_sizes.dart';
import '../../../../core/widgets/app_image.dart';
import '../../../../domain/entities/product.dart';

class ProductCard extends StatelessWidget {
  const ProductCard({
    super.key,
    required this.product,
    this.showAvailability = true,
    this.showAddAction = false,
    this.showReviews = true,
    this.showPromotion = false,
    this.branchLabel,
  });
  final Product product;
  final bool showAvailability, showAddAction, showReviews;
  final bool showPromotion;
  final String? branchLabel;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final hasPromotion = showPromotion && product.hasDiscount;
    void open() => context.push('/device/${Uri.encodeComponent(product.id)}');
    return Material(
      color: colors.surface,
      elevation: 0,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: colors.outline.withValues(alpha: .65)),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: open,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  ColoredBox(
                    color: colors.primary.withValues(alpha: .025),
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: AppImage(
                        imageUrl: product.image,
                        fit: BoxFit.contain,
                        width: double.infinity,
                        height: double.infinity,
                      ),
                    ),
                  ),
                  if (showAvailability && product.available)
                    Positioned(
                      top: hasPromotion ? null : 10,
                      bottom: hasPromotion ? 10 : null,
                      left: hasPromotion ? null : 10,
                      right: hasPromotion ? 10 : null,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 7,
                          vertical: 4,
                        ),
                        decoration: BoxDecoration(
                          color: colors.surface.withValues(alpha: .95),
                          borderRadius: BorderRadius.circular(20),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(
                              Icons.circle,
                              size: 6,
                              color:
                                  Theme.of(
                                    context,
                                  ).extension<AppColorsExtension>()?.success ??
                                  colors.primary,
                            ),
                            const SizedBox(width: 4),
                            Text(
                              'Sẵn máy',
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w600,
                                color: colors.onSurface,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  if (hasPromotion)
                    Positioned(
                      top: 10,
                      left: 10,
                      right: 10,
                      child: IgnorePointer(
                        child: Align(
                          alignment: Alignment.topLeft,
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: _PromotionBadge(
                              percent: product.discountPercent!,
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(10, 10, 10, 10),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      product.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        fontSize: 13,
                        height: 1.2,
                        fontWeight: FontWeight.w700,
                        color: colors.onSurface,
                      ),
                    ),
                    const SizedBox(height: 5),
                    if (showReviews)
                      Row(
                        children: [
                          const Icon(
                            Icons.star_rounded,
                            color: Color(0xFFE5A721),
                            size: 14,
                          ),
                          const SizedBox(width: 3),
                          Text(
                            '${product.rating} (${product.reviewCount})',
                            style: TextStyle(
                              fontSize: 11,
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    if (branchLabel?.isNotEmpty == true) ...[
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          Icon(
                            Icons.location_on_outlined,
                            size: 12,
                            color: colors.onSurfaceVariant,
                          ),
                          const SizedBox(width: 2),
                          Expanded(
                            child: Text(
                              branchLabel!,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 10,
                                color: colors.onSurfaceVariant,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                    const Spacer(),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            product.pricePerDay.split('/')[0],
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                              color: colors.primary,
                            ),
                          ),
                          Text(
                            '/ngày',
                            style: TextStyle(
                              fontSize: 10,
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Expanded(
                          child: SizedBox(
                            height: 32,
                            child: OutlinedButton(
                              onPressed: open,
                              style: OutlinedButton.styleFrom(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 4,
                                ),
                                foregroundColor: colors.primary,
                                side: BorderSide(
                                  color: colors.primary.withValues(alpha: .35),
                                ),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(9),
                                ),
                              ),
                              child: const Text(
                                'Chi tiết',
                                style: TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                ),
                              ),
                            ),
                          ),
                        ),
                        if (showAddAction) ...[
                          const SizedBox(width: 6),
                          SizedBox(
                            width: 32,
                            height: 32,
                            child: IconButton.filled(
                              tooltip: 'Chọn thuê ${product.name}',
                              onPressed: open,
                              padding: EdgeInsets.zero,
                              icon: const Icon(Icons.add, size: 18),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PromotionBadge extends StatelessWidget {
  final num percent;
  const _PromotionBadge({required this.percent});

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final label =
        percent % 1 == 0 ? percent.toInt().toString() : percent.toString();
    return Container(
      key: const ValueKey('product-promotion-badge'),
      padding: const EdgeInsets.symmetric(
        horizontal: AppSizes.spacingS,
        vertical: 5,
      ),
      decoration: BoxDecoration(
        color: colors.error,
        borderRadius: BorderRadius.circular(AppSizes.borderRadius),
      ),
      child: Text(
        'GIẢM $label%',
        maxLines: 1,
        style: TextStyle(
          color: colors.onError,
          fontSize: 11,
          fontWeight: FontWeight.w800,
          letterSpacing: .2,
        ),
      ),
    );
  }
}
