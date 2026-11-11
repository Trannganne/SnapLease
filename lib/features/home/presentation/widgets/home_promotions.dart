import 'package:flutter/material.dart';
import '../../../../core/constants/app_sizes.dart';

class HomePromotions extends StatelessWidget {
  const HomePromotions({super.key});

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Ưu đãi dành cho bạn',
          style: TextStyle(
            fontSize: 20,
            fontWeight: FontWeight.w700,
            letterSpacing: -.4,
          ),
        ),
        const SizedBox(height: AppSizes.spacingM),
        LayoutBuilder(
          builder: (context, constraints) {
            const first = _PromotionCard(
              title: 'Ưu đãi khách hàng mới',
              description: 'Tiết kiệm 10% cho lần thuê đầu tiên.',
              icon: Icons.card_giftcard_rounded,
              gradient: [Color(0xFFC4491F), Color(0xFFA42F24)],
              foreground: Colors.white,
            );
            const second = _PromotionCard(
              title: 'Thuê nhiều, tiết kiệm hơn',
              description: 'Giảm 10% khi thuê từ 3 thiết bị trong cùng đơn.',
              icon: Icons.photo_camera_back_outlined,
              gradient: [Color(0xFFFFE5A0), Color(0xFFF5C05B)],
              foreground: Color(0xFF633500),
            );
            final textScale = MediaQuery.textScalerOf(context).scale(14) / 14;
            if (constraints.maxWidth >= 340 && textScale <= 1.25) {
              return const IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Expanded(child: first),
                    SizedBox(width: AppSizes.pageMargin),
                    Expanded(child: second),
                  ],
                ),
              );
            }
            return const Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [first, SizedBox(height: AppSizes.pageMargin), second],
            );
          },
        ),
        const SizedBox(height: AppSizes.spacingS + 4),
        Text(
          'Ưu đãi không cộng dồn. Mức giảm tối đa theo hai chương trình này là 10%.',
          style: TextStyle(
            fontSize: 12,
            height: 1.5,
            color: colors.onSurfaceVariant,
          ),
        ),
      ],
    );
  }
}

class _PromotionCard extends StatelessWidget {
  const _PromotionCard({
    required this.title,
    required this.description,
    required this.icon,
    required this.gradient,
    required this.foreground,
  });

  final String title;
  final String description;
  final IconData icon;
  final List<Color> gradient;
  final Color foreground;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(AppSizes.spacingM),
    decoration: BoxDecoration(
      borderRadius: BorderRadius.circular(18),
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: gradient,
      ),
      border: Border.all(color: foreground.withValues(alpha: .12)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'GIẢM',
                style: TextStyle(
                  color: foreground,
                  fontSize: 12,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 1.5,
                ),
              ),
            ),
            Container(
              padding: const EdgeInsets.all(AppSizes.spacingS),
              decoration: BoxDecoration(
                color: foreground.withValues(alpha: .12),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(icon, color: foreground, size: 22),
            ),
          ],
        ),
        const SizedBox(height: AppSizes.spacingS),
        Text(
          '10%',
          style: TextStyle(
            color: foreground,
            fontSize: 48,
            height: 1.05,
            fontWeight: FontWeight.w900,
            letterSpacing: -2,
          ),
        ),
        const SizedBox(height: AppSizes.spacingM),
        Text(
          title,
          style: TextStyle(
            color: foreground,
            fontSize: 15,
            height: 1.35,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: AppSizes.spacingS),
        Text(
          description,
          style: TextStyle(color: foreground, fontSize: 12, height: 1.5),
        ),
      ],
    ),
  );
}
