/// Optional presentation values supplied by Schema33, never a pricing policy.
num? optionalPromotionNumber(Object? value) =>
    value is num && value.isFinite && value >= 0 ? value : null;

bool hasAppliedPromotion({
  required num? before,
  required num? after,
  required num? percent,
  required num? discount,
}) =>
    optionalPromotionNumber(before) != null &&
    optionalPromotionNumber(after) != null &&
    optionalPromotionNumber(percent) != null &&
    optionalPromotionNumber(discount) != null &&
    before! > 0 &&
    after! < before &&
    percent! > 0 &&
    percent <= 100 &&
    discount! > 0;

class ContractPromotion {
  final num? totalBefore;
  final num? percent;
  final num? discountAmount;
  final num? totalAfter;

  const ContractPromotion({
    this.totalBefore,
    this.percent,
    this.discountAmount,
    this.totalAfter,
  });

  factory ContractPromotion.fromJson(Map<String, dynamic> json) =>
      ContractPromotion(
        totalBefore: optionalPromotionNumber(json['tongTienTruocKhuyenMai']),
        percent: optionalPromotionNumber(json['phanTramKhuyenMaiDaApDung']),
        discountAmount: optionalPromotionNumber(
          json['soTienKhuyenMaiDaApDung'],
        ),
        totalAfter: optionalPromotionNumber(json['tongTienSauKhuyenMai']),
      );

  bool get isApplied =>
      hasAppliedPromotion(
        before: totalBefore,
        after: totalAfter,
        percent: percent,
        discount: discountAmount,
      ) &&
      discountAmount! <= totalBefore!;
}
