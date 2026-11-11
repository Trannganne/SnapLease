import 'dart:convert';
import 'package:flutter/services.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:intl/intl.dart';
import '../../../core/formatters/app_money_formatter.dart';
import '../../../core/formatters/rental_time_formatter.dart';

class AppendixPdfService {
  Future<Uint8List> generate(Map<String, dynamic> row) async {
    if (row['maBamTepPdf'] != null ||
        row['kyLucUtc'] != null ||
        row['trangThai'] == 'DA_HIEU_LUC') {
      throw StateError('Phụ lục đã cố định phải sử dụng bản PDF đã lưu.');
    }
    final snapshot = Map<String, dynamic>.from(
      jsonDecode(row['noiDungJson'] as String) as Map,
    );
    final appendixId = row['maPhuLuc'];
    final contractId = row['maHopDong'];
    if (appendixId is! String ||
        appendixId.trim().isEmpty ||
        contractId is! String ||
        contractId.trim().isEmpty ||
        snapshot['MaPhuLuc'] != appendixId ||
        snapshot['MaHopDong'] != contractId) {
      throw const FormatException(
        'Thông tin phụ lục không khớp nội dung đã xác nhận.',
      );
    }
    final days = snapshot['soNgay'];
    final fee = snapshot['ChiPhiPhatSinh'];
    final payment = snapshot['thanhToan'];
    if (days is! num ||
        !days.isFinite ||
        days <= 0 ||
        fee is! num ||
        !fee.isFinite ||
        fee < 0 ||
        payment is! String ||
        payment.trim().isEmpty) {
      throw const FormatException(
        'Phụ lục thiếu thỏa thuận thời gian hoặc chi phí gia hạn.',
      );
    }
    final previous = _rentalTime(snapshot['HieuLucTu']);
    final extended = _rentalTime(snapshot['ThoiHanTraMoi']);
    final created = _instant(row['ngayLap']);
    final approved =
        row['duyetLucUtc'] == null ? null : _instant(row['duyetLucUtc']);
    final font = pw.Font.ttf(
      await rootBundle.load('assets/fonts/times_new_roman.ttf'),
    );
    final bold = pw.Font.ttf(
      await rootBundle.load('assets/fonts/times_new_roman_bold.ttf'),
    );
    final dateTime = DateFormat("HH:mm 'ngày' dd/MM/yyyy");
    const money = AppMoneyFormatter();
    final pdf = pw.Document();
    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.symmetric(horizontal: 44, vertical: 36),
        theme: pw.ThemeData.withFont(base: font, bold: bold).copyWith(
          defaultTextStyle: const pw.TextStyle(fontSize: 12, lineSpacing: 1.5),
        ),
        build:
            (_) => [
              pw.Center(
                child: pw.Text(
                  'CỘNG HÒA XÃ HỘI CHỦ NGHĨA VIỆT NAM',
                  style: pw.TextStyle(fontWeight: pw.FontWeight.bold),
                ),
              ),
              pw.Center(child: pw.Text('Độc lập – Tự do – Hạnh phúc')),
              pw.SizedBox(height: 12),
              pw.Center(
                child: pw.Text(
                  'PHỤ LỤC GIA HẠN\nHỢP ĐỒNG THUÊ THIẾT BỊ',
                  textAlign: pw.TextAlign.center,
                  style: pw.TextStyle(
                    fontSize: 15,
                    fontWeight: pw.FontWeight.bold,
                  ),
                ),
              ),
              pw.SizedBox(height: 6),
              pw.Center(child: pw.Text('Số phụ lục: $appendixId')),
              pw.Center(child: pw.Text('Kèm theo Hợp đồng số: $contractId')),
              pw.Center(
                child: pw.Text(
                  'Ngày lập: ${DateFormat('dd/MM/yyyy').format(created)}',
                ),
              ),
              pw.SizedBox(height: 12),
              pw.Text(
                'Căn cứ Hợp đồng thuê thiết bị số $contractId đã giao kết giữa Bên thuê (Bên A) và Bên cho thuê (Bên B), hai bên thống nhất điều chỉnh thời hạn thuê và chi phí gia hạn như sau:',
                textAlign: pw.TextAlign.justify,
              ),
              ..._article('Điều 1. Điều chỉnh thời hạn thuê', [
                '1. Thời hạn trả thiết bị trước gia hạn: ${dateTime.format(previous)}.',
                '2. Thời hạn trả thiết bị sau gia hạn: ${dateTime.format(extended)}.',
                '3. Thời gian gia hạn theo thỏa thuận: ${NumberFormat.decimalPattern('vi_VN').format(days)} ngày. Các mốc thời gian nêu trong phụ lục được xác định theo giờ Việt Nam.',
              ]),
              ..._article('Điều 2. Chi phí gia hạn và thanh toán', [
                '1. Tổng chi phí gia hạn phát sinh: ${money.format(fee)} (đồng Việt Nam).',
                '2. Bên A có trách nhiệm thanh toán chi phí gia hạn theo thỏa thuận: ${payment.trim()}. Phương thức thực hiện theo hợp đồng gốc.',
                '3. Phụ lục này không điều chỉnh tiền đặt cọc hoặc các khoản tài chính khác của hợp đồng gốc khi không có thỏa thuận điều chỉnh riêng.',
              ]),
              ..._article('Điều 3. Hiệu lực và điều khoản chung', [
                '1. Phụ lục này là bộ phận không tách rời của hợp đồng thuê gốc. Các nội dung không được sửa đổi tại phụ lục tiếp tục được thực hiện theo hợp đồng gốc.',
                '2. Phụ lục có hiệu lực khi các bên hoàn tất thủ tục ký và xác nhận hợp lệ theo phương thức đã thỏa thuận.',
              ]),
              pw.SizedBox(height: 14),
              pw.Row(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Expanded(child: _confirmation('BÊN THUÊ (BÊN A)')),
                  pw.SizedBox(width: 20),
                  pw.Expanded(
                    child: _confirmation(
                      'BÊN CHO THUÊ (BÊN B)',
                      note:
                          approved == null
                              ? null
                              : 'Thời điểm chấp thuận gia hạn:\n${dateTime.format(approved)} (giờ Việt Nam)',
                    ),
                  ),
                ],
              ),
            ],
      ),
    );
    return pdf.save();
  }

  static DateTime _rentalTime(dynamic raw) {
    if (raw is! String) {
      throw const FormatException('Phụ lục thiếu thời hạn thuê.');
    }
    return RentalTimeFormatter.instant(
      raw,
      vietnamLocal: true,
    ).toUtc().add(const Duration(hours: 7));
  }

  static DateTime _instant(dynamic raw) {
    if (raw is! String) {
      throw const FormatException('Phụ lục thiếu thời điểm lập hoặc xác nhận.');
    }
    return RentalTimeFormatter.instant(
      raw,
    ).toUtc().add(const Duration(hours: 7));
  }

  static List<pw.Widget> _article(String title, List<String> paragraphs) => [
    pw.NewPage(freeSpace: 60),
    pw.Padding(
      padding: const pw.EdgeInsets.only(top: 10, bottom: 5),
      child: pw.Text(
        title,
        style: pw.TextStyle(fontWeight: pw.FontWeight.bold),
      ),
    ),
    for (final paragraph in paragraphs)
      pw.Padding(
        padding: const pw.EdgeInsets.only(bottom: 4),
        child: pw.Text(paragraph, textAlign: pw.TextAlign.justify),
      ),
  ];

  static pw.Widget _confirmation(String title, {String? note}) => pw.Column(
    crossAxisAlignment: pw.CrossAxisAlignment.center,
    children: [
      pw.Text(
        title,
        textAlign: pw.TextAlign.center,
        style: pw.TextStyle(fontWeight: pw.FontWeight.bold),
      ),
      pw.Text(
        '(Ký hoặc xác nhận theo thỏa thuận)',
        textAlign: pw.TextAlign.center,
        style: const pw.TextStyle(fontSize: 11),
      ),
      pw.SizedBox(height: 28),
      if (note != null)
        pw.Text(
          note,
          textAlign: pw.TextAlign.center,
          style: const pw.TextStyle(fontSize: 11),
        ),
    ],
  );
}
