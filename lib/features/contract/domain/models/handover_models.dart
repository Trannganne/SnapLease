import 'contract_promotion.dart';

class BookedContractDevice {
  final String modelId;
  final String name;
  final int quantity;
  final num? pricePerDay;
  final num? rentalTotal;
  final DateTime? start;
  final DateTime? end;
  final String? imageUrl;
  // Catalog price is distinct from the saved transaction's pre-promotion price.
  final num? catalogPrice;
  final num? priceBeforePromotion;
  final num? priceAfterPromotion;
  final num? promotionPercent;
  // Backend amount for the entire booked line, including quantity/rental days.
  final num? promotionDiscount;

  const BookedContractDevice({
    required this.modelId,
    required this.name,
    required this.quantity,
    required this.pricePerDay,
    this.rentalTotal,
    this.start,
    this.end,
    this.imageUrl,
    this.catalogPrice,
    this.priceBeforePromotion,
    this.priceAfterPromotion,
    this.promotionPercent,
    this.promotionDiscount,
  });

  factory BookedContractDevice.fromJson(
    Map<String, dynamic> json,
  ) => BookedContractDevice(
    modelId: json['maDongMay'] as String? ?? '',
    name: json['tenDongMay'] as String? ?? json['maDongMay'] as String? ?? '',
    quantity: (json['soLuong'] as num?)?.toInt() ?? 0,
    pricePerDay: json['donGiaTieuChuan'] as num?,
    rentalTotal: json['thanhTien'] as num?,
    catalogPrice: optionalPromotionNumber(json['giaGoc']),
    priceBeforePromotion: optionalPromotionNumber(json['donGiaTruocKhuyenMai']),
    priceAfterPromotion: optionalPromotionNumber(json['donGiaSauKhuyenMai']),
    promotionPercent: optionalPromotionNumber(
      json['phanTramKhuyenMaiDaApDung'],
    ),
    promotionDiscount: optionalPromotionNumber(json['soTienKhuyenMaiDaApDung']),
    start: apiDate(json['ngayBatDau']),
    end: apiDate(json['ngayKetThuc']),
    imageUrl:
        json['anhDaiDien'] is String
            ? (json['anhDaiDien'] as String).trim()
            : null,
  );

  bool get hasPromotion => hasAppliedPromotion(
    before: priceBeforePromotion,
    after: priceAfterPromotion,
    percent: promotionPercent,
    discount: promotionDiscount,
  );
}

class HandoverImage {
  final String type;
  final String url;
  final String? description;
  const HandoverImage({
    required this.type,
    required this.url,
    this.description,
  });
  factory HandoverImage.fromJson(Map<String, dynamic> json) => HandoverImage(
    type: json['loai'] as String? ?? '',
    url: json['duongDanAnh'] as String? ?? '',
    description: json['moTa'] as String?,
  );
}

class AssignedContractDevice {
  final String detailId;
  final String deviceId;
  final String modelId;
  final String? serial;
  final String? handoverCondition;
  final DateTime? handedOverAt;
  final DateTime? returnedAt;
  final List<HandoverImage> images;
  const AssignedContractDevice({
    required this.detailId,
    required this.deviceId,
    required this.modelId,
    this.serial,
    this.handoverCondition,
    this.handedOverAt,
    this.returnedAt,
    this.images = const [],
  });

  factory AssignedContractDevice.fromJson(Map<String, dynamic> json) =>
      AssignedContractDevice(
        detailId: json['maChiTietHopDong'] as String? ?? '',
        deviceId: json['maThietBi'] as String? ?? '',
        modelId: json['maDongMay'] as String? ?? '',
        serial: json['soSerial'] as String?,
        handoverCondition: json['tinhTrangLucGiao'] as String?,
        handedOverAt: apiDate(json['ngayGiaoThucTe']),
        returnedAt: apiDate(json['ngayNhanThucTe']),
        images: List.unmodifiable(
          apiRows(json['anhBienBan']).map(HandoverImage.fromJson),
        ),
      );
}

DateTime? apiDate(dynamic value) =>
    value is String ? DateTime.tryParse(value) : null;
List<Map<String, dynamic>> apiRows(dynamic value) =>
    value is List
        ? value
            .whereType<Map>()
            .map((row) => Map<String, dynamic>.from(row))
            .toList()
        : const [];
