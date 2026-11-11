import 'dart:convert';
import 'dart:io';
import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/pdf.dart';
import 'package:rentcam/core/formatters/app_money_formatter.dart';
import 'package:rentcam/features/contract/data/contract_detail_data.dart';
import 'package:rentcam/features/contract/data/repositories/contract_repository.dart';
import 'package:rentcam/features/contract/domain/models/rental_terms.dart';
import 'package:rentcam/features/contract/services/appendix_pdf_service.dart';
import 'package:rentcam/features/contract/services/contract_pdf_service.dart';
import 'contract_handover_test.dart' show fixture;

Map<String, dynamic> _appendix({String? previous, String? extended}) => {
  'maPhuLuc': 'PL_PDF_OFFLINE', 'maHopDong': 'HD_PDF_OFFLINE',
  'ngayLap': '2026-11-05T23:30:00Z', 'trangThai': 'CHO_KY',
  'duyetLucUtc': '2026-11-06T01:15:00Z',
  'maBamNoiDung': 'UNCHANGED_CONTENT_HASH', 'maBamTepPdf': null,
  // The PDF must use the approved snapshot amounts, not mutable DTO values.
  'chiPhiPhatSinh': 99999999,
  'noiDungJson': jsonEncode({
    'MaPhuLuc': 'PL_PDF_OFFLINE',
    'MaHopDong': 'HD_PDF_OFFLINE',
    'HieuLucTu': previous ?? '2026-11-10T09:15:00',
    'ThoiHanTraMoi': extended ?? '2026-11-12T10:15:00',
    'ChiPhiPhatSinh': 123456.75,
    'soNgay': 3,
    'thanhToan': 'Quyết toán khi trả máy',
    'dieuKhoan': List.filled(
      30,
      'POLICY_SNAPSHOT_MUST_NOT_BE_PRINTED: hủy 30%, trả trễ, đặt cọc.',
    ),
  }),
};

ContractModel _contract() =>
    ContractDetailData.fromJson({
      ...fixture(status: 'CHO_KY'),
      'maHopDong': 'HD_PDF_OFFLINE',
      'ngayKy': null,
      'phienBanDieuKhoan': '2026-11-02',
      'khachThue': {
        'hoTen': 'Khách hàng kiểm thử PDF',
        'cccd': 'OFFLINE-IDENTITY',
        'soDienThoai': 'OFFLINE-PHONE',
      },
      'chiNhanh': {
        'tenCuaHang': 'Chi nhánh kiểm thử PDF',
        'diaChi': 'Địa chỉ kiểm thử',
        'soDienThoai': 'OFFLINE-STORE',
      },
      'thoiGianBanGiao': '2026-11-10T09:15:00',
      'thoiGianTraDuKien': '2026-11-12T10:15:00',
      'tongTien': 123456.75,
      'tongTienCoc': 2345678.50,
      'datTheoDongMay': [
        {
          'maDongMay': 'DM1',
          'tenDongMay': 'Thiết bị Alpha',
          'soLuong': 2,
          'donGiaTieuChuan': 20000,
          'thanhTien': 100000.25,
        },
        {
          'maDongMay': 'DM2',
          'tenDongMay': 'Thiết bị Beta',
          'soLuong': 1,
          'donGiaTieuChuan': 10000,
          'thanhTien': 23456.50,
        },
      ],
    }, 'HD_PDF_OFFLINE').contract;

int _pageCount(Uint8List bytes) =>
    RegExp(r'/Type\s*/Page\b').allMatches(latin1.decode(bytes)).length;

void _a4Times(Uint8List bytes) {
  final source = latin1.decode(bytes);
  expect(source, startsWith('%PDF-'));
  final boxes = RegExp(
    r'/MediaBox\s*\[\s*0\s+0\s+([\d.]+)\s+([\d.]+)\s*\]',
  ).allMatches(source);
  expect(boxes, isNotEmpty);
  for (final box in boxes) {
    expect(double.parse(box[1]!), closeTo(PdfPageFormat.a4.width, .1));
    expect(double.parse(box[2]!), closeTo(PdfPageFormat.a4.height, .1));
  }
  expect(
    source.contains('TimesNewRoman'),
    isTrue,
    reason: 'PDF must embed the real Times New Roman font.',
  );
  expect(source.contains('/BaseFont /Helvetica'), isFalse);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final artifacts = Directory('build/contract_pdf_templates');
  late bool hasTextTool;

  setUpAll(() async {
    await artifacts.create(recursive: true);
    try {
      hasTextTool = (await Process.run('pdftotext', ['-v'])).exitCode == 0;
    } on ProcessException {
      hasTextTool = false;
    }
  });

  Future<String> extract(Uint8List bytes, String name) async {
    final file = File('${artifacts.path}/$name.pdf');
    await file.writeAsBytes(bytes);
    final result = await Process.run('pdftotext', [
      '-layout',
      file.path,
      '-',
    ], stdoutEncoding: utf8);
    expect(result.exitCode, 0, reason: result.stderr.toString());
    final bounds = await Process.run('pdftotext', [
      '-bbox',
      file.path,
      '-',
    ], stdoutEncoding: utf8);
    expect(bounds.exitCode, 0);
    for (final word in RegExp(
      r'<word xMin="([\d.-]+)" yMin="([\d.-]+)" xMax="([\d.-]+)" yMax="([\d.-]+)">([^<]*)</word>',
    ).allMatches(bounds.stdout as String)) {
      expect(
        double.parse(word[1]!),
        greaterThanOrEqualTo(42),
        reason: '$name: text outside left margin: ${word[5]}',
      );
      expect(
        double.parse(word[3]!),
        lessThanOrEqualTo(PdfPageFormat.a4.width - 42),
        reason: '$name: text outside right margin: ${word[5]}',
      );
      expect(
        double.parse(word[2]!),
        greaterThanOrEqualTo(30),
        reason: '$name: text outside top margin: ${word[5]}',
      );
      expect(
        double.parse(word[4]!),
        lessThanOrEqualTo(PdfPageFormat.a4.height - 30),
        reason: '$name: text outside bottom margin: ${word[5]}',
      );
    }
    if (name == 'contract' || name == 'appendix') {
      try {
        final preview = await Process.run('pdftoppm', [
          '-f',
          '1',
          '-l',
          '1',
          '-singlefile',
          '-scale-to',
          '1100',
          '-png',
          file.path,
          '${artifacts.path}/$name',
        ]);
        expect(preview.exitCode, 0, reason: preview.stderr.toString());
      } on ProcessException {
        // Text/bounds audits remain available when the optional raster tool is absent.
      }
    }
    return (result.stdout as String).replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  test(
    'current contract contains complete policy without stale or technical clauses',
    () async {
      if (!hasTextTool) {
        markTestSkipped(
          'PDF text audit requires an available pdftotext executable.',
        );
        return;
      }
      final contract = _contract();
      final version = contract.termsVersion;
      final clauses = List<String>.of(RentalTerms.clauses);
      final bytes = await ContractPdfService().generateContractPdf(contract);
      _a4Times(bytes);
      final text = await extract(bytes, 'contract');
      expect(text, contains('HỢP ĐỒNG THUÊ THIẾT BỊ'));
      for (final value in [
        'Khách hàng kiểm thử PDF',
        'OFFLINE-IDENTITY',
        'OFFLINE-PHONE',
        'Địa chỉ kiểm thử',
        'OFFLINE-STORE',
        'Thiết bị Alpha',
        'Thiết bị Beta',
        '09:15 ngày 10/11/2026',
        '10:15 ngày 12/11/2026',
        '02/11/2026',
        '0%',
        '30%',
        '100%',
        'từ 24 giờ đến dưới 48 giờ',
        'ít nhất 24 giờ',
        '4 giờ làm việc',
        'tối đa 2 giờ',
        'không quá 2 giờ được miễn phí',
        '24 giờ 1 phút tính 2 ngày',
        'thực tế nhận lại thiết bị',
        'ĐẠI DIỆN BÊN THUÊ',
        'ĐẠI DIỆN BÊN CHO THUÊ',
      ]) {
        expect(text, contains(value));
      }
      for (var article = 1; article <= 11; article++) {
        expect(text, contains('Điều $article.'));
      }
      expect(
        text,
        contains(
          const AppMoneyFormatter()
              .format(123456.75)
              .replaceAll(RegExp(r'\s+'), ' '),
        ),
      );
      expect(
        text,
        contains(
          const AppMoneyFormatter()
              .format(2345678.50)
              .replaceAll(RegExp(r'\s+'), ' '),
        ),
      );
      expect(
        text,
        isNot(
          matches(
            RegExp(
              r'\b(backend|API|JSON|schema|OTP|ceil|audit|AI)\b',
              caseSensitive: false,
            ),
          ),
        ),
      );
      expect(text, isNot(contains('10 (mười) ngày')));
      expect(text, isNot(contains('03 (ba) ngày')));
      expect(text, isNot(contains('2026-11-02')));
      expect(contract.termsVersion, version);
      expect(RentalTerms.clauses, clauses);
      expect(contract.status, 'CHO_KY');
    },
  );

  test(
    'appendix is one A4 page, uses snapshot values, and never prints general policy or signing claims',
    () async {
      if (!hasTextTool) {
        markTestSkipped(
          'PDF text audit requires an available pdftotext executable.',
        );
        return;
      }
      final row = _appendix();
      final before = jsonEncode(row);
      final bytes = await AppendixPdfService().generate(row);
      _a4Times(bytes);
      expect(_pageCount(bytes), 1);
      final text = await extract(bytes, 'appendix');
      expect(text, contains('PHỤ LỤC GIA HẠN HỢP ĐỒNG THUÊ THIẾT BỊ'));
      for (final value in [
        'PL_PDF_OFFLINE',
        'HD_PDF_OFFLINE',
        'Ngày lập: 06/11/2026',
        '09:15 ngày 10/11/2026',
        '10:15 ngày 12/11/2026',
        '3 ngày',
        'Điều 1. Điều chỉnh thời hạn thuê',
        'Điều 2. Chi phí gia hạn và thanh toán',
        'Điều 3. Hiệu lực và điều khoản chung',
        'Quyết toán khi trả máy',
        'không tách rời',
        '08:15 ngày 06/11/2026',
        'BÊN THUÊ (BÊN A)',
        'BÊN CHO THUÊ (BÊN B)',
      ]) {
        expect(text, contains(value));
      }
      expect(text, contains('123.456,75'));
      expect(text, isNot(contains('99.999.999')));
      expect(text, isNot(contains('POLICY_SNAPSHOT_MUST_NOT_BE_PRINTED')));
      expect(text, isNot(contains('UNCHANGED_CONTENT_HASH')));
      expect(
        text,
        isNot(
          matches(
            RegExp(
              r'\b(backend|API|JSON|schema|OTP|ceil|audit|AI)\b',
              caseSensitive: false,
            ),
          ),
        ),
      );
      expect(text, isNot(matches(RegExp(r'\d{4}-\d{2}-\d{2}T'))));
      expect(text, isNot(contains('Đã ký')));
      expect(jsonEncode(row), before);
    },
  );

  for (final times in [
    ('2026-11-10T09:15:00', '2026-11-12T10:15:00'),
    ('2026-11-10T09:15:00+07:00', '2026-11-12T10:15:00+07:00'),
    ('2026-11-10T02:15:00Z', '2026-11-12T03:15:00Z'),
  ]) {
    test(
      'appendix displays equivalent Vietnam times for ${times.$1}',
      () async {
        if (!hasTextTool) {
          markTestSkipped(
            'PDF text audit requires an available pdftotext executable.',
          );
          return;
        }
        final row = _appendix(previous: times.$1, extended: times.$2)
          ..remove('duyetLucUtc');
        final text = await extract(
          await AppendixPdfService().generate(row),
          'appendix_timezone_${times.$1.length}',
        );
        expect(text, contains('09:15 ngày 10/11/2026'));
        expect(text, contains('10:15 ngày 12/11/2026'));
        expect(text, isNot(contains('Thời điểm chấp thuận gia hạn')));
      },
    );
  }

  test(
    'appendix missing agreed data never invents days, money or document identities',
    () async {
      for (final field in [
        'soNgay',
        'ChiPhiPhatSinh',
        'thanhToan',
        'HieuLucTu',
      ]) {
        final row = _appendix();
        final snapshot = Map<String, dynamic>.from(
          jsonDecode(row['noiDungJson'] as String) as Map,
        )..remove(field);
        row['noiDungJson'] = jsonEncode(snapshot);
        await expectLater(
          AppendixPdfService().generate(row),
          throwsFormatException,
        );
      }
      final row = _appendix()..['maHopDong'] = 'WRONG_CONTRACT';
      await expectLater(
        AppendixPdfService().generate(row),
        throwsFormatException,
      );
    },
  );

  for (final frozen in [
    {'maBamTepPdf': 'FROZEN'},
    {'trangThai': 'DA_HIEU_LUC'},
    {'kyLucUtc': '2026-11-06T02:00:00Z'},
  ]) {
    test(
      'appendix generator refuses a frozen or signed document: $frozen',
      () async {
        await expectLater(
          AppendixPdfService().generate({..._appendix(), ...frozen}),
          throwsStateError,
        );
      },
    );
  }

  test(
    'reopening a signed appendix reads stored bytes without replacing PDF or snapshot',
    () async {
      final original = await AppendixPdfService().generate(_appendix());
      final digest = sha256.convert(original);
      final calls = <String>[];
      final dio =
          Dio()
            ..interceptors.add(
              InterceptorsWrapper(
                onRequest: (request, handler) {
                  calls.add('${request.method} ${request.path}');
                  expect(request.method, 'GET');
                  handler.resolve(
                    Response(
                      requestOptions: request,
                      statusCode: 200,
                      data:
                          request.path.endsWith('/tep-pdf')
                              ? original
                              : {
                                'maPhuLuc': 'PL_PDF_OFFLINE',
                                'trangThai': 'DA_HIEU_LUC',
                                'maBamTepPdf': digest.toString(),
                                'noiDungJson':
                                    'This must never be parsed or regenerated.',
                              },
                    ),
                  );
                },
              ),
            );
      addTearDown(dio.close);
      final repository = ContractRepository(dio: dio);
      final loaded = await repository.loadAppendixPdf('PL_PDF_OFFLINE');
      expect(loaded, original);
      expect(sha256.convert(loaded), digest);
      expect(calls, [
        'GET /api/gia-han/PL_PDF_OFFLINE',
        'GET /api/gia-han/PL_PDF_OFFLINE/tep-pdf',
      ]);
    },
  );

  test(
    'a long agreed payment note can continue onto another page without truncating content',
    () async {
      if (!hasTextTool) {
        markTestSkipped(
          'PDF text audit requires an available pdftotext executable.',
        );
        return;
      }
      final row = _appendix();
      final snapshot = Map<String, dynamic>.from(
        jsonDecode(row['noiDungJson'] as String) as Map,
      );
      snapshot['thanhToan'] =
          '${List.filled(36, 'Quyết toán chi phí gia hạn theo thỏa thuận khi trả thiết bị.').join(' ')} Phần cuối thỏa thuận thanh toán';
      row['noiDungJson'] = jsonEncode(snapshot);
      final bytes = await AppendixPdfService().generate(row);
      _a4Times(bytes);
      expect(_pageCount(bytes), greaterThan(1));
      final text = await extract(bytes, 'appendix_long');
      expect(text, contains('Phần cuối thỏa thuận thanh toán'));
      expect(text, contains('Điều 3. Hiệu lực và điều khoản chung'));
      expect(text, contains('BÊN CHO THUÊ (BÊN B)'));
    },
  );
}
