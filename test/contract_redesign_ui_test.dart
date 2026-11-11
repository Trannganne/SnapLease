import 'helpers/catalog_image_stub.dart';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:rentcam/core/theme/app_theme.dart';
import 'package:rentcam/features/contract/data/contract_detail_data.dart';
import 'package:rentcam/features/contract/data/repositories/contract_repository.dart';
import 'package:rentcam/features/contract/presentation/contract_page.dart';
import 'package:rentcam/features/contract/presentation/widgets/contract_rental_devices_section.dart';
import 'package:rentcam/features/contract/presentation/widgets/contract_payment_card.dart';

// Offline fixtures only. No values or identities are copied into product UI.
Map<String, dynamic> data({String status = 'CHO_KY'}) => {
  'maHopDong': 'HD-UI-OFFLINE',
  'ngayTaoHopDong': '2026-11-05T09:00:00',
  'thoiGianBanGiao': '2026-11-07T08:00:00',
  'thoiGianTraDuKien': '2026-11-09T08:00:00',
  'trangThai': status,
  'tongTien': 800000,
  'tongTienCoc': 4000000,
  'thanhToan': [],
  'phuLuc': [],
  'khachThue': {
    'hoTen': 'Khách hàng kiểm thử',
    'cccd': 'TEST-ID-ONLY',
    'soDienThoai': 'SĐT kiểm thử',
  },
  'chiNhanh': {
    'tenCuaHang': 'Chi nhánh kiểm thử',
    'diaChi': 'Địa chỉ chi nhánh kiểm thử',
    'soDienThoai': 'Hotline kiểm thử',
  },
  'datTheoDongMay': [
    {
      'maDongMay': 'A',
      'tenDongMay': 'Camera A có tên model dài',
      'soLuong': 2,
      'donGiaTieuChuan': 100000,
      'thanhTien': 400000,
      'ngayBatDau': '2026-11-07T08:00:00',
      'ngayKetThuc': '2026-11-09T08:00:00',
    },
    {
      'maDongMay': 'B',
      'tenDongMay': 'Ống kính B',
      'soLuong': 1,
      'donGiaTieuChuan': 200000,
      'thanhTien': 400000,
      'ngayBatDau': '2026-11-07T08:00:00',
      'ngayKetThuc': '2026-11-09T08:00:00',
    },
  ],
  'chiTiet': [
    {
      'maChiTietHopDong': 'CT-A1',
      'maDongMay': 'A',
      'maThietBi': 'DEVICE-A1',
      'soSerial': 'SERIAL-A1',
      'anhBienBan': [],
    },
  ],
};

class OfflineRepository extends ContractRepository {
  final Map<String, dynamic> response;
  int writes = 0;
  OfflineRepository(this.response);
  @override
  Future<Map<String, dynamic>> getContractById(String id) async => response;
  @override
  Future<void> cancelContract(String id) async {
    writes++;
    throw StateError('No writes in UI tests');
  }

  @override
  Future<List<int>> getHandoverImage(String url) async =>
      throw StateError('Offline image unavailable');
}

void main() {
  for (final size in [const Size(390, 844), const Size(320, 640)]) {
    testWidgets('detail hierarchy and full contract content fit $size', (
      tester,
    ) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      final repository = OfflineRepository(data());
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          builder:
              (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(
                  textScaler: TextScaler.linear(size.width == 320 ? 2 : 1),
                ),
                child: child!,
              ),
          home: ContractPage(
            imageRepository: NoModelImages(),
            contractId: 'HD-UI-OFFLINE',
            repository: repository,
          ),
        ),
      );
      await tester.pumpAndSettle();
      final parties = find.byKey(const ValueKey('contract-parties'));
      final devices = find.byKey(const ValueKey('contract-rental-devices'));
      final payment = find.byType(ContractPaymentCard);
      expect(
        tester.getTopLeft(parties).dy,
        lessThan(tester.getTopLeft(devices).dy),
      );
      expect(
        tester.getTopLeft(devices).dy,
        lessThan(tester.getTopLeft(payment).dy),
      );
      expect(
        tester.getTopLeft(payment).dy,
        lessThan(tester.getTopLeft(find.text('Pháp lý & xác thực')).dy),
      );
      for (final text in [
        'Ngày lập',
        'BÊN CHO THUÊ',
        'BÊN THUÊ',
        'SNAPLEASE',
        'Khách hàng kiểm thử',
        'TEST-ID-ONLY',
        'SĐT kiểm thử',
        'Hotline kiểm thử',
        'Camera A có tên model dài',
        'Ống kính B',
        'Số lượng thuê: 2',
        'Số lượng thuê: 1',
        'Đã gán 1/2 thiết bị',
        'Đã gán 0/1 thiết bị',
        'Serial: SERIAL-A1',
        'Tình trạng giao: Chưa bàn giao',
        'Giao thực tế: Chưa bàn giao',
        '100.000 đ / ngày',
        '200.000 đ / ngày',
        'Tiền cọc còn thiếu',
        'Tiền thuê còn thiếu',
        'Tổng còn phải thanh toán',
        'Chưa xác định',
        'Lưu ý trong quá trình thuê',
      ]) {
        // intl may use a non-breaking space before the currency symbol.
        if (text.contains(' đ / ngày')) {
          expect(find.textContaining(text.split(' đ').first), findsWidgets);
        } else {
          expect(find.text(text), findsWidgets, reason: text);
        }
      }
      final scrollable =
          find
              .descendant(
                of: find.byType(SingleChildScrollView).first,
                matching: find.byType(Scrollable),
              )
              .first;
      final position = tester.state<ScrollableState>(scrollable).position;
      for (
        double offset = 0;
        offset <= position.maxScrollExtent;
        offset += 180
      ) {
        position.jumpTo(offset);
        await tester.pump();
        expect(tester.takeException(), isNull);
      }
      expect(
        tester
            .widget<ElevatedButton>(
              find.byKey(const ValueKey('contract-primary-action')),
            )
            .onPressed,
        isNull,
      );
      expect(repository.writes, 0);
    });
  }

  testWidgets(
    'each model retains its own assigned devices and delivery evidence',
    (tester) async {
      final response = data(status: 'DANG_THUE');
      final assigned = (response['chiTiet'] as List).single as Map;
      assigned['ngayGiaoThucTe'] = '2026-11-07T08:15:00';
      assigned['tinhTrangLucGiao'] = 'Ngoại quan và chức năng đã kiểm tra';
      final contract =
          ContractDetailData.fromJson(response, 'HD-UI-OFFLINE').contract;
      await tester.pumpWidget(
        MaterialApp(
          theme: AppTheme.lightTheme,
          home: Scaffold(
            body: SingleChildScrollView(
              child: ContractRentalDevicesSection(
                imageRepository: NoModelImages(),
                contract: contract,
              ),
            ),
          ),
        ),
      );
      final first = find.byKey(const ValueKey('contract-device-model:A'));
      final second = find.byKey(const ValueKey('contract-device-model:B'));
      expect(
        find.descendant(of: first, matching: find.text('Serial: SERIAL-A1')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: second, matching: find.text('Serial: SERIAL-A1')),
        findsNothing,
      );
      expect(
        find.descendant(of: first, matching: find.text('Đã bàn giao')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: second, matching: find.text('Chưa gán thiết bị')),
        findsOneWidget,
      );
      expect(
        find.text('Tình trạng giao: Ngoại quan và chức năng đã kiểm tra'),
        findsOneWidget,
      );
      expect(find.text('Giao thực tế: 08:15 • 07/11/2026'), findsOneWidget);
      expect(
        find.textContaining('Thuê: 08:00 • 07/11/2026 → 08:00 • 09/11/2026'),
        findsNWidgets(2),
      );
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('unknown handover evidence is not presented as delivered', (
    tester,
  ) async {
    final contract =
        ContractDetailData.fromJson(
          data(status: 'DANG_THUE'),
          'HD-UI-OFFLINE',
        ).contract;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: ContractRentalDevicesSection(
              imageRepository: NoModelImages(),
              contract: contract,
            ),
          ),
        ),
      ),
    );
    expect(find.text('Thiếu thông tin bàn giao'), findsOneWidget);
    expect(find.text('Đã bàn giao'), findsNothing);
    expect(
      find.text('Giao thực tế: Chưa có thông tin ngày giao thực tế'),
      findsOneWidget,
    );
  });

  for (final status in ['UNKNOWN', 'DA_HUY']) {
    testWidgets('$status without delivery evidence retains unknown handover', (
      tester,
    ) async {
      final contract =
          ContractDetailData.fromJson(
            data(status: status),
            'HD-UI-OFFLINE',
          ).contract;
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: ContractRentalDevicesSection(
                imageRepository: NoModelImages(),
                contract: contract,
              ),
            ),
          ),
        ),
      );
      expect(find.text('Chưa có thông tin bàn giao'), findsOneWidget);
      expect(
        find.text('Giao thực tế: Chưa có thông tin ngày giao thực tế'),
        findsOneWidget,
      );
      expect(find.text('Đã bàn giao'), findsNothing);
      expect(find.text('Chưa bàn giao'), findsNothing);
    });
  }

  testWidgets('large quantity and repeated model lines preserve every line', (
    tester,
  ) async {
    final response = data();
    final rows = List<Map<String, dynamic>>.from(
      response['datTheoDongMay'] as List,
    );
    response['datTheoDongMay'] = rows;
    rows.add({
      ...Map<String, dynamic>.from(rows.first as Map),
      'soLuong': 999,
      'donGiaTieuChuan': 150000,
    });
    final contract =
        ContractDetailData.fromJson(response, 'HD-UI-OFFLINE').contract;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: ContractRentalDevicesSection(
              imageRepository: NoModelImages(),
              contract: contract,
            ),
          ),
        ),
      ),
    );
    expect(
      find.byKey(const ValueKey('contract-device-model:A')),
      findsOneWidget,
    );
    expect(find.text('Số lượng thuê: 1001'), findsOneWidget);
    expect(find.text('Đã gán 1/1001 thiết bị'), findsOneWidget);
    expect(find.text('Dòng thuê • Số lượng: 2'), findsOneWidget);
    expect(find.text('Dòng thuê • Số lượng: 999'), findsOneWidget);
    expect(find.textContaining('150.000'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets(
    'offline visual preview of the overview and device cards',
    (tester) async {
      const fontDirectory = String.fromEnvironment('UI_PREVIEW_FONT_DIR');
      await tester.runAsync(() async {
        final roboto = FontLoader('Roboto');
        for (final name in [
          'roboto-regular.ttf',
          'roboto-medium.ttf',
          'roboto-bold.ttf',
        ]) {
          roboto.addFont(
            File(
              '$fontDirectory/$name',
            ).readAsBytes().then((bytes) => ByteData.sublistView(bytes)),
          );
        }
        await roboto.load();
        final icons = FontLoader('MaterialIcons')..addFont(
          File(
            '$fontDirectory/materialicons-regular.otf',
          ).readAsBytes().then((bytes) => ByteData.sublistView(bytes)),
        );
        await icons.load();
      });
      tester.view.physicalSize = const Size(390, 844);
      tester.view.devicePixelRatio = 1;
      addTearDown(() {
        tester.view.resetPhysicalSize();
        tester.view.resetDevicePixelRatio();
      });
      const boundaryKey = ValueKey('contract-ui-preview');
      await tester.pumpWidget(
        RepaintBoundary(
          key: boundaryKey,
          child: MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: AppTheme.lightTheme,
            home: ContractPage(
              imageRepository: NoModelImages(),
              contractId: 'HD-UI-OFFLINE',
              repository: OfflineRepository(data()),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      Future<void> capture(String name) async {
        final boundary = tester.renderObject<RenderRepaintBoundary>(
          find.byKey(boundaryKey),
        );
        await tester.runAsync(() async {
          final image = await boundary.toImage(pixelRatio: 2);
          final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
          image.dispose();
          final directory = Directory('.dart_tool/contract_ui_preview');
          await directory.create(recursive: true);
          await File(
            '${directory.path}/$name.png',
          ).writeAsBytes(bytes!.buffer.asUint8List());
        });
      }

      await capture('contract-overview');
      await Scrollable.ensureVisible(
        tester.element(find.byKey(const ValueKey('contract-rental-devices'))),
        alignment: 0,
      );
      await tester.pumpAndSettle();
      await capture('contract-devices');
      await Scrollable.ensureVisible(
        tester.element(find.byType(ContractPaymentCard)),
        alignment: 0,
      );
      await tester.pumpAndSettle();
      await capture('contract-payments');
      expect(tester.takeException(), isNull);
    },
    skip: const String.fromEnvironment('UI_PREVIEW_FONT_DIR').isEmpty,
  );
}
