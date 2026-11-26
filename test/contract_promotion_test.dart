import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:rentcam/core/formatters/app_money_formatter.dart';
import 'package:rentcam/core/theme/app_theme.dart';
import 'package:rentcam/core/widgets/app_text.dart';
import 'package:rentcam/features/contract/data/contract_detail_data.dart';
import 'package:rentcam/features/contract/data/repositories/contract_repository.dart';
import 'package:rentcam/features/contract/presentation/contract_page.dart';
import 'package:rentcam/features/contract/presentation/widgets/contract_payment_card.dart';
import 'package:rentcam/features/contract/presentation/widgets/contract_promotion_card.dart';
import 'package:rentcam/features/contract/presentation/widgets/contract_rental_devices_section.dart';

import 'contract_handover_test.dart' show fixture;
import 'helpers/catalog_image_stub.dart';

// Schema33-shaped fixtures only; no customer, API, or business write is used.
Map<String, dynamic> _data() => {
  ...fixture(status: 'DA_KY'),
  'tongTien': 900000,
  'tongTienCoc': 3000000,
  'tongTienGoc': 1400000,
  'khuyenMaiDaApDung': <String, dynamic>{
    'tongTienTruocKhuyenMai': 1000000,
    'phanTramKhuyenMaiDaApDung': 10,
    'soTienKhuyenMaiDaApDung': 100000,
    'tongTienSauKhuyenMai': 900000,
  },
  'datTheoDongMay': <Map<String, dynamic>>[
    <String, dynamic>{
      'maDongMay': 'UNIT_MODEL',
      'tenDongMay': 'Camera kiểm thử có tên dòng máy dài',
      'soLuong': 2,
      'donGiaTieuChuan': 225000,
      'thanhTien': 900000,
      'giaGoc': 350000,
      'donGiaTruocKhuyenMai': 250000,
      'donGiaSauKhuyenMai': 225000,
      'phanTramKhuyenMaiDaApDung': 10,
      'soTienKhuyenMaiDaApDung': 100000,
    },
  ],
  'chiTiet': [],
  'thanhToan': [
    {
      'maThanhToan': 'UNIT_DEPOSIT',
      'maHopDong': 'HDTEST',
      'loaiThanhToan': 'TIEN_COC',
      'trangThai': 'THANH_CONG',
      'soTien': 3000000,
      'phuongThuc': 'CHUYEN_KHOAN',
    },
  ],
  'phuLuc': [],
};

class _Repository extends ContractRepository {
  final Map<String, dynamic> data;
  int gets = 0;
  _Repository(this.data);
  @override
  Future<Map<String, dynamic>> getContractById(String id) async {
    gets++;
    return data;
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  for (final scenario in [
    (kind: 'discount', days: 2),
    (kind: 'discount', days: 3),
    (kind: 'no-discount', days: 2),
    (kind: 'missing-before', days: 2),
    (kind: 'missing-after', days: 2),
    (kind: 'mismatched-after', days: 2),
    (kind: 'catalog-only', days: 2),
  ]) {
    testWidgets(
      'contract rental costs ${scenario.kind}, ${scenario.days} days',
      (tester) async {
        final data = _data();
        data['thoiGianTraDuKien'] = '2026-10-${10 + scenario.days}T09:00:00';
        final promotion = data['khuyenMaiDaApDung'] as Map<String, dynamic>;
        switch (scenario.kind) {
          case 'no-discount':
            promotion.addAll({
              'tongTienTruocKhuyenMai': 900000,
              'phanTramKhuyenMaiDaApDung': 0,
              'soTienKhuyenMaiDaApDung': 0,
            });
          case 'missing-before':
            promotion.remove('tongTienTruocKhuyenMai');
          case 'missing-after':
            promotion.remove('tongTienSauKhuyenMai');
          case 'mismatched-after':
            promotion.addAll({
              'tongTienSauKhuyenMai': 850000,
              'soTienKhuyenMaiDaApDung': 150000,
              'phanTramKhuyenMaiDaApDung': 15,
            });
          case 'catalog-only':
            data.remove('khuyenMaiDaApDung');
        }
        final model = ContractDetailData.fromJson(data, 'HDTEST').contract;
        await tester.pumpWidget(
          MaterialApp(
            theme: AppTheme.lightTheme,
            home: Scaffold(
              body: SingleChildScrollView(
                child: ContractPaymentCard(
                  contract: model,
                  onViewPayments: () {},
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();

        const money = AppMoneyFormatter();
        void expectAmount(String label, num value) {
          final row =
              find
                  .ancestor(
                    of: find.text(label),
                    matching: find.byType(LayoutBuilder),
                  )
                  .first;
          expect(
            find.descendant(of: row, matching: find.text(money.format(value))),
            findsOneWidget,
          );
        }

        final days = scenario.days;
        if (scenario.kind == 'discount') {
          expectAmount('Giá thuê gốc ($days ngày)', 1000000);
          expectAmount('Giá thuê sau giảm ($days ngày)', 900000);
          expect(find.text('Tiền thuê ($days ngày)'), findsNothing);
        } else {
          expectAmount('Tiền thuê ($days ngày)', 900000);
          expect(find.text('Giá thuê gốc ($days ngày)'), findsNothing);
          expect(find.text('Giá thuê sau giảm ($days ngày)'), findsNothing);
        }
        expect(find.text(money.format(100000)), findsNothing);
        expect(find.text(money.format(1400000)), findsNothing);
        expectAmount('Cọc theo hợp đồng', 3000000);
        expectAmount('Tổng dự kiến', 3900000);
        expectAmount('Tiền cọc còn thiếu', 0);
        expect(model.rentalDays, days);
        expect(model.rentalTotal, 900000);
        expect(model.totalAmount, 3900000);
        expect(model.deposit, 3000000);
        expect(model.payments.depositPaid, 3000000);
        expect(model.payments.rentalRemaining, isNull);
        expect(model.payments.totalRemaining, isNull);
        expect(model.payments.receipts.single.status, 'THANH_CONG');
        expect(tester.takeException(), isNull);
      },
    );
  }

  test(
    'maps all backend promotion values without replacing contract money',
    () {
      final model = ContractDetailData.fromJson(_data(), 'HDTEST').contract;
      final line = model.bookedDevices.single;
      expect(model.originalCatalogTotal, 1400000);
      expect(model.promotion!.totalBefore, 1000000);
      expect(model.promotion!.percent, 10);
      expect(model.promotion!.discountAmount, 100000);
      expect(model.promotion!.totalAfter, 900000);
      expect(model.promotion!.isApplied, isTrue);
      expect(line.catalogPrice, 350000);
      expect(line.priceBeforePromotion, 250000);
      expect(line.priceAfterPromotion, 225000);
      expect(line.promotionPercent, 10);
      expect(line.promotionDiscount, 100000);
      expect(line.pricePerDay, 225000);
      expect(line.rentalTotal, 900000);
      expect(line.hasPromotion, isTrue);
      expect(model.rentalTotal, 900000);
      expect(model.deposit, 3000000);
      expect(model.totalAmount, 3900000);
      expect(model.payments.depositPaid, 3000000);
      final copied = model.copyWith(status: 'DANG_THUE');
      expect(copied.promotion, same(model.promotion));
      expect(copied.originalCatalogTotal, 1400000);
      expect(copied.bookedDevices, same(model.bookedDevices));
      expect(copied.payments, same(model.payments));
    },
  );

  test(
    'nullable or old payload never infers discounts from catalog prices',
    () {
      final data =
          _data()
            ..remove('khuyenMaiDaApDung')
            ..remove('tongTienGoc');
      final line = (data['datTheoDongMay'] as List).single as Map;
      for (final field in [
        'giaGoc',
        'donGiaTruocKhuyenMai',
        'donGiaSauKhuyenMai',
        'phanTramKhuyenMaiDaApDung',
        'soTienKhuyenMaiDaApDung',
      ]) {
        line.remove(field);
      }
      final old = ContractDetailData.fromJson(data, 'HDTEST').contract;
      expect(old.promotion, isNull);
      expect(old.originalCatalogTotal, isNull);
      expect(old.bookedDevices.single.pricePerDay, 225000);
      expect(old.bookedDevices.single.hasPromotion, isFalse);
      line['giaGoc'] = 999000;
      data['tongTienGoc'] = 3996000;
      data['khuyenMaiDaApDung'] = null;
      final catalogOnly = ContractDetailData.fromJson(data, 'HDTEST').contract;
      expect(catalogOnly.promotion, isNull);
      expect(catalogOnly.bookedDevices.single.hasPromotion, isFalse);
    },
  );

  test(
    'malformed optional numbers become nullable without breaking the contract',
    () {
      for (final value in [null, '10', true, -1, double.nan, double.infinity]) {
        final data = _data();
        data['tongTienGoc'] = value;
        final promotion = data['khuyenMaiDaApDung'] as Map;
        for (final key in promotion.keys.toList()) {
          promotion[key] = value;
        }
        final line = (data['datTheoDongMay'] as List).single as Map;
        for (final key in [
          'giaGoc',
          'donGiaTruocKhuyenMai',
          'donGiaSauKhuyenMai',
          'phanTramKhuyenMaiDaApDung',
          'soTienKhuyenMaiDaApDung',
        ]) {
          line[key] = value;
        }
        final model = ContractDetailData.fromJson(data, 'HDTEST').contract;
        expect(model.originalCatalogTotal, isNull);
        expect(model.promotion!.isApplied, isFalse);
        expect(model.bookedDevices.single.hasPromotion, isFalse);
        expect(model.rentalTotal, 900000);
        expect(model.deposit, 3000000);
      }
      final data = _data()..['khuyenMaiDaApDung'] = 'invalid';
      expect(
        ContractDetailData.fromJson(data, 'HDTEST').contract.promotion,
        isNull,
      );
    },
  );

  for (final value in [null, 0, 101]) {
    test('missing/zero/invalid percent $value never produces a promotion', () {
      final data = _data();
      (data['khuyenMaiDaApDung'] as Map)['phanTramKhuyenMaiDaApDung'] = value;
      ((data['datTheoDongMay'] as List).single
              as Map)['phanTramKhuyenMaiDaApDung'] =
          value;
      final model = ContractDetailData.fromJson(data, 'HDTEST').contract;
      expect(model.promotion!.isApplied, isFalse);
      expect(model.bookedDevices.single.hasPromotion, isFalse);
    });
  }

  test(
    'preserves decimal API values instead of deriving or rounding a new discount',
    () {
      final data = _data();
      (data['khuyenMaiDaApDung'] as Map).addAll(<String, dynamic>{
        'tongTienTruocKhuyenMai': 1000000.75,
        'phanTramKhuyenMaiDaApDung': 10.25,
        'soTienKhuyenMaiDaApDung': 102500.08,
        'tongTienSauKhuyenMai': 897500.67,
      });
      final line = (data['datTheoDongMay'] as List).single as Map;
      line['soTienKhuyenMaiDaApDung'] = 2000000.25;
      line['phanTramKhuyenMaiDaApDung'] = 10.25;
      final model = ContractDetailData.fromJson(data, 'HDTEST').contract;
      expect(model.promotion!.percent, 10.25);
      expect(model.promotion!.discountAmount, 102500.08);
      expect(model.promotion!.totalAfter, 897500.67);
      expect(model.bookedDevices.single.promotionDiscount, 2000000.25);
      // A line discount covers quantity/days, so it can exceed a daily unit price.
      expect(model.bookedDevices.single.hasPromotion, isTrue);
      expect(model.rentalTotal, 900000);
    },
  );

  for (final setup in [
    (const Size(320, 640), 1.0),
    (const Size(360, 780), 1.0),
    (const Size(390, 844), 1.0),
    (const Size(412, 915), 1.4),
  ]) {
    testWidgets('promotion detail fits ${setup.$1}, text scale ${setup.$2}', (
      tester,
    ) async {
      tester.view.physicalSize = setup.$1;
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final repository = _Repository(_data());
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          builder:
              (context, child) => MediaQuery(
                data: MediaQuery.of(
                  context,
                ).copyWith(textScaler: TextScaler.linear(setup.$2)),
                child: child!,
              ),
          home: ContractPage(
            contractId: 'HDTEST',
            repository: repository,
            imageRepository: NoModelImages(),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final card = find.byKey(const ValueKey('contract-applied-promotion'));
      expect(card, findsOneWidget);
      for (final label in [
        'Ưu đãi đã áp dụng',
        'Tổng tiền trước khuyến mãi',
        'Khuyến mãi đã áp dụng',
        'Số tiền được giảm',
        'Tổng tiền sau khuyến mãi',
      ]) {
        expect(find.text(label), findsOneWidget);
      }
      const money = AppMoneyFormatter();
      for (final amount in [1000000, 100000, 900000]) {
        expect(
          find.descendant(of: card, matching: find.text(money.format(amount))),
          findsOneWidget,
        );
      }
      expect(
        find.descendant(of: card, matching: find.text('10%')),
        findsOneWidget,
      );
      final oldPrice = tester.widget<AppText>(
        find.byWidgetPredicate(
          (widget) =>
              widget is AppText &&
              widget.style?.decoration == TextDecoration.lineThrough,
        ),
      );
      expect(oldPrice.text, '${money.format(250000)} / ngày');
      expect(find.text('${money.format(225000)} / ngày'), findsOneWidget);
      expect(find.text('Giảm 10%'), findsOneWidget);
      expect(
        find.text('Giảm cho dòng thuê: ${money.format(100000)}'),
        findsOneWidget,
      );
      expect(find.text('Đã thanh toán cọc'), findsOneWidget);
      await tester.ensureVisible(card);
      await tester.pump();
      expect(repository.gets, 1);
      expect(tester.takeException(), isNull);
    });
  }

  testWidgets('new offer and device sections fit 320px at 200% text scale', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final model = ContractDetailData.fromJson(_data(), 'HDTEST').contract;
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.lightTheme,
        builder:
            (context, child) => MediaQuery(
              data: MediaQuery.of(
                context,
              ).copyWith(textScaler: const TextScaler.linear(2)),
              child: child!,
            ),
        home: Scaffold(
          body: SingleChildScrollView(
            padding: const EdgeInsets.all(12),
            child: Column(
              children: [
                ContractPromotionCard(promotion: model.promotion!),
                ContractRentalDevicesSection(
                  contract: model,
                  imageRepository: NoModelImages(),
                ),
              ],
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Ưu đãi đã áp dụng'), findsOneWidget);
    expect(find.text('Giảm 10%'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'zero or absent promotion leaves no redundant offer card or crossed price',
    (tester) async {
      for (final absent in [true, false]) {
        final data = _data();
        if (absent) {
          data.remove('khuyenMaiDaApDung');
        } else {
          (data['khuyenMaiDaApDung'] as Map).addAll(<String, dynamic>{
            'phanTramKhuyenMaiDaApDung': 0,
            'soTienKhuyenMaiDaApDung': 0,
            'tongTienSauKhuyenMai': 1000000,
          });
        }
        final line = (data['datTheoDongMay'] as List).single as Map;
        line['phanTramKhuyenMaiDaApDung'] = null;
        final model = ContractDetailData.fromJson(data, 'HDTEST').contract;
        await tester.pumpWidget(
          MaterialApp(
            home: Scaffold(
              body: SingleChildScrollView(
                child: Column(
                  children: [
                    if (model.promotion != null)
                      ContractPromotionCard(promotion: model.promotion!),
                    ContractRentalDevicesSection(
                      contract: model,
                      imageRepository: NoModelImages(),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
        await tester.pumpAndSettle();
        expect(find.text('Ưu đãi đã áp dụng'), findsNothing);
        expect(find.text('Giảm 10%'), findsNothing);
        expect(
          find.byWidgetPredicate(
            (widget) =>
                widget is AppText &&
                widget.style?.decoration == TextDecoration.lineThrough,
          ),
          findsNothing,
        );
        expect(tester.takeException(), isNull);
      }
    },
  );
}
