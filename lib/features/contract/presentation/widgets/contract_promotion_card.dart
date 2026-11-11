import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../../../core/formatters/app_money_formatter.dart';
import '../../../../core/widgets/app_text.dart';
import '../../domain/models/contract_promotion.dart';
import 'contract_section_card.dart';

class ContractPromotionCard extends StatelessWidget {
  final ContractPromotion promotion;
  const ContractPromotionCard({super.key, required this.promotion});

  @override
  Widget build(BuildContext context) {
    if (!promotion.isApplied) return const SizedBox.shrink();
    const money = AppMoneyFormatter();
    return ContractSectionCard(
      key: const ValueKey('contract-applied-promotion'),
      title: 'Ưu đãi đã áp dụng',
      icon: Icons.local_offer_outlined,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _PromotionValue(
            'Tổng tiền trước khuyến mãi',
            money.format(promotion.totalBefore),
          ),
          const SizedBox(height: 12),
          _PromotionValue(
            'Khuyến mãi đã áp dụng',
            '${NumberFormat('0.##', 'vi_VN').format(promotion.percent)}%',
          ),
          const SizedBox(height: 12),
          _PromotionValue(
            'Số tiền được giảm',
            money.format(promotion.discountAmount),
            emphasis: true,
          ),
          const Divider(height: 24),
          _PromotionValue(
            'Tổng tiền sau khuyến mãi',
            money.format(promotion.totalAfter),
            emphasis: true,
          ),
        ],
      ),
    );
  }
}

class _PromotionValue extends StatelessWidget {
  final String label;
  final String value;
  final bool emphasis;
  const _PromotionValue(this.label, this.value, {this.emphasis = false});

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    final labelWidget = AppText(
      label,
      fontSize: 13,
      color: colors.onSurfaceVariant,
    );
    final valueWidget = AppText(
      value,
      fontSize: 14,
      fontWeight: emphasis ? FontWeight.w700 : FontWeight.w600,
      color: emphasis ? colors.primary : colors.onSurface,
    );
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth < 320 ||
            MediaQuery.textScalerOf(context).scale(14) > 20) {
          return Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [labelWidget, const SizedBox(height: 4), valueWidget],
          );
        }
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(flex: 3, child: labelWidget),
            const SizedBox(width: 12),
            Flexible(
              flex: 2,
              child: Align(alignment: Alignment.topRight, child: valueWidget),
            ),
          ],
        );
      },
    );
  }
}
