/// Schema33 amounts have two decimal places. Keep arithmetic in hundredths,
/// including C# decimal Math.Round's default midpoint-to-even behaviour.
abstract final class RentalMoney {
  static BigInt cents(num value) {
    if (!value.isFinite) throw const FormatException('Số tiền không hợp lệ.');
    final parts = value.toString().toLowerCase().split('e');
    final decimal = parts.first.split('.');
    final digits = BigInt.parse(decimal.join());
    final scale =
        (decimal.length == 2 ? decimal.last.length : 0) -
        (parts.length == 2 ? int.parse(parts.last) : 0);
    return scale <= 2
        ? digits * BigInt.from(10).pow(2 - scale)
        : _roundEven(digits, BigInt.from(10).pow(scale - 2));
  }

  static BigInt _roundEven(BigInt numerator, BigInt denominator) {
    final sign = numerator.isNegative ? -BigInt.one : BigInt.one;
    final positive = numerator.abs();
    final whole = positive ~/ denominator;
    final twiceRemainder = positive.remainder(denominator) * BigInt.two;
    final up =
        twiceRemainder > denominator ||
        (twiceRemainder == denominator && whole.isOdd);
    return (up ? whole + BigInt.one : whole) * sign;
  }

  static BigInt afterPercent(BigInt amount, num percent) => _roundEven(
    amount * (BigInt.from(10000) - cents(percent)),
    BigInt.from(10000),
  );

  static num amount(BigInt cents) => cents.toInt() / 100;
  static num sum(Iterable<num> values) =>
      amount(values.fold(BigInt.zero, (total, value) => total + cents(value)));
}

class RentalPromotion {
  final Map<String, dynamic> raw;
  const RentalPromotion._(this.raw);

  static RentalPromotion? parse(Object? value) =>
      value is Map
          ? RentalPromotion._(Map<String, dynamic>.unmodifiable(value))
          : null;

  num? get percent => raw['percent'] is num ? raw['percent'] as num : null;
  List<String>? get codes =>
      raw['codes'] is List &&
              (raw['codes'] as List).every((code) => code is String)
          ? List<String>.unmodifiable(raw['codes'] as List)
          : null;
  bool get isComplete => percent != null && codes != null;

  static String label(List<String> codes) => codes
      .map(
        (code) => switch (code) {
          'KHACH_HANG_MOI_10' => 'Ưu đãi khách hàng mới',
          'THUE_3_THIET_BI_10' => 'Ưu đãi thuê từ 3 thiết bị',
          _ => 'Ưu đãi tiền thuê',
        },
      )
      .toSet()
      .join(' / ');
}

class RentalQuoteLine {
  final Map<String, dynamic> raw;
  final int quantity, days;
  final RentalPromotion? promotion;

  RentalQuoteLine(
    Map<String, dynamic> json, {
    required int fallbackQuantity,
    required int fallbackDays,
    RentalPromotion? sharedPromotion,
  }) : raw = Map.unmodifiable(json),
       quantity = (json['soLuong'] as num?)?.toInt() ?? fallbackQuantity,
       days = (json['soNgayTinhPhi'] as num?)?.toInt() ?? fallbackDays,
       promotion =
           json['phanTramKhuyenMai'] is num && json['maKhuyenMai'] is List
               ? RentalPromotion.parse({
                 'percent': json['phanTramKhuyenMai'],
                 'codes': json['maKhuyenMai'],
               })
               : sharedPromotion;

  num get rental => raw['tongTienThue'] as num;
  num get deposit => raw['tongTienCoc'] as num;
  num? get originalUnit => raw['giaThueNgay'] as num?;
  num? get catalogPercent => raw['phanTramGiamGia'] as num?;
  BigInt get multiplier => BigInt.from(days * quantity);
  BigInt? get originalTotal =>
      originalUnit == null
          ? null
          : RentalMoney.cents(originalUnit!) * multiplier;
  BigInt? get catalogUnit =>
      originalUnit == null || catalogPercent == null
          ? null
          : RentalMoney.afterPercent(
            RentalMoney.cents(originalUnit!),
            catalogPercent!,
          );
  BigInt? get catalogTotal =>
      catalogUnit == null ? null : catalogUnit! * multiplier;
}

/// A hold contains one quote per selected line. Never turn its aggregate daily
/// price back into a unit price or infer eligibility from quantity/customer data.
class RentalPricing {
  final List<RentalQuoteLine> lines;
  final RentalPromotion? promotion;
  final bool catalogOnly;

  RentalPricing.fromJson(Map<String, dynamic> json, {required int quantity})
    : promotion = RentalPromotion.parse(json['khuyenMai']),
      catalogOnly = json['catalogOnly'] == true,
      lines = List.unmodifiable([
        for (final row
            in json['baoGia'] is List ? json['baoGia'] as List : [json])
          RentalQuoteLine(
            Map<String, dynamic>.from(row as Map),
            fallbackQuantity: quantity,
            fallbackDays: (json['soNgayTinhPhi'] as num?)?.toInt() ?? 1,
            sharedPromotion: RentalPromotion.parse(json['khuyenMai']),
          ),
      ]);

  BigInt _sum(BigInt Function(RentalQuoteLine) read) =>
      lines.fold(BigInt.zero, (sum, line) => sum + read(line));
  num get rental =>
      RentalMoney.amount(_sum((l) => RentalMoney.cents(l.rental)));
  num get deposit =>
      RentalMoney.amount(_sum((l) => RentalMoney.cents(l.deposit)));
  num get total => RentalMoney.sum([rental, deposit]);
  int get days => lines.first.days;
  bool get hasOriginal => lines.every((l) => l.originalTotal != null);
  bool get hasCatalog => lines.every((l) => l.catalogTotal != null);
  num get originalRental =>
      hasOriginal ? RentalMoney.amount(_sum((l) => l.originalTotal!)) : rental;
  num get dailyTotal => RentalMoney.amount(
    _sum(
      (l) =>
          RentalMoney.cents(
            l.originalUnit ??
                l.raw['donGiaSauGiam'] as num? ??
                (l.rental / l.days / l.quantity),
          ) *
          BigInt.from(l.quantity),
    ),
  );
  num? get catalogDiscount =>
      hasOriginal && hasCatalog
          ? RentalMoney.amount(_sum((l) => l.originalTotal! - l.catalogTotal!))
          : null;

  bool get hasPromotionMetadata =>
      lines.every((l) => l.promotion?.isComplete == true);
  num? get promotionPercent {
    if (!hasPromotionMetadata) return null;
    final percent = lines.first.promotion!.percent!;
    return lines.every((l) => l.promotion!.percent == percent) ? percent : null;
  }

  List<String> get promotionCodes =>
      List.unmodifiable({for (final line in lines) ...?line.promotion?.codes});
  num? get promotionDiscount =>
      !hasPromotionMetadata || !hasCatalog
          ? null
          : RentalMoney.amount(
            _sum((l) => l.catalogTotal! - RentalMoney.cents(l.rental)),
          );
  bool get showPromotion =>
      !catalogOnly &&
      validationError == null &&
      (promotionPercent ?? 0) > 0 &&
      promotionCodes.isNotEmpty &&
      (promotionDiscount ?? 0) > 0;
  String get promotionLabel =>
      '${RentalPromotion.label(promotionCodes)} (-${promotionPercent!.toString().replaceFirst(RegExp(r'\.0$'), '')}%):';

  String? get validationError {
    if (lines.isEmpty) return 'Báo giá không có thiết bị.';
    for (final l in lines) {
      if (l.raw['tongTienThue'] is! num || l.raw['tongTienCoc'] is! num) {
        return 'Báo giá chưa có đủ tiền thuê và tiền cọc. Vui lòng tải lại.';
      }
      if (l.quantity < 1 ||
          l.days < 1 ||
          l.rental < 0 ||
          l.deposit < 0 ||
          !l.rental.isFinite ||
          !l.deposit.isFinite) {
        return 'Báo giá không hợp lệ.';
      }
      if (l.originalUnit != null &&
              (!l.originalUnit!.isFinite || l.originalUnit! < 0) ||
          l.catalogPercent != null &&
              (!l.catalogPercent!.isFinite ||
                  l.catalogPercent! < 0 ||
                  l.catalogPercent! > 100)) {
        return 'Giá gốc hoặc giảm giá catalog không hợp lệ.';
      }
      final unit = l.raw['donGiaSauGiam'] as num?;
      final depositUnit = l.raw['tienCocMotDonVi'] as num?;
      if (unit != null &&
              RentalMoney.cents(unit) * l.multiplier !=
                  RentalMoney.cents(l.rental) ||
          depositUnit != null &&
              RentalMoney.cents(depositUnit) * BigInt.from(l.quantity) !=
                  RentalMoney.cents(l.deposit)) {
        return 'Tiền thuê hoặc tiền cọc trong báo giá không nhất quán. Vui lòng kiểm tra lại.';
      }
      final p = l.promotion;
      if (p?.isComplete != true) continue;
      if (p!.percent! < 0 ||
          p.percent! > 100 ||
          (p.percent! > 0 && p.codes!.isEmpty) ||
          (p.percent == 0 && p.codes!.isNotEmpty) ||
          (catalogOnly && p.percent != 0)) {
        return 'Thông tin khuyến mãi trong báo giá không nhất quán.';
      }
      if (promotion?.isComplete == true &&
          (promotion!.percent != p.percent ||
              promotion!.codes!
                  .toSet()
                  .difference(p.codes!.toSet())
                  .isNotEmpty ||
              p.codes!
                  .toSet()
                  .difference(promotion!.codes!.toSet())
                  .isNotEmpty)) {
        return 'Thông tin khuyến mãi trong báo giá không nhất quán.';
      }
      if (l.catalogUnit != null &&
          RentalMoney.afterPercent(l.catalogUnit!, p.percent!) * l.multiplier !=
              RentalMoney.cents(l.rental)) {
        return 'Tiền thuê sau giảm không khớp báo giá. Vui lòng kiểm tra lại.';
      }
    }
    return null;
  }
}

class ContractPriceReview {
  final String contractId;
  final num? quotedRental, quotedDeposit, rental, deposit;
  const ContractPriceReview({
    required this.contractId,
    this.quotedRental,
    this.quotedDeposit,
    this.rental,
    this.deposit,
  });
  bool get verified => rental != null && deposit != null;
}
