import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:crypto/crypto.dart';
import 'package:dio/dio.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as image;
import 'package:pdf/pdf.dart';
import 'package:rentcam/features/contract/data/repositories/contract_document_repository.dart';
import 'package:rentcam/features/contract/data/repositories/dio_contract_signing_repository.dart';
import 'package:rentcam/features/contract/domain/models/rental_terms.dart';
import 'package:rentcam/features/contract/presentation/bloc/contract_signing_cubit.dart';
import 'package:rentcam/features/contract/presentation/bloc/contract_signing_state.dart';
import 'package:rentcam/features/contract/services/contract_pdf_service.dart';

const _asset = 'assets/signatures/snaplease_store_signature.png';

ContractModel _contract({
  String branchId = 'CH001',
  String lessorName = 'SNAPLEASE',
  String status = 'CHO_KY',
  String? termsVersion = RentalTerms.version,
}) => ContractModel(
  contractId: 'HD_OFFLINE_STORE_SIGNATURE',
  date: DateTime(2026, 11, 4),
  lessorName: lessorName,
  lessorAddress: 'Địa chỉ cửa hàng kiểm thử offline',
  lessorPhone: '',
  lesseeName: 'Khách kiểm thử có họ và tên dài để kiểm tra xuống dòng an toàn',
  lesseeId: '',
  lesseePhone: '',
  deviceName: 'Máy ảnh kiểm thử',
  deviceModel: 'OFFLINE',
  quantity: 1,
  pricePerDay: 100000,
  pickupDate: DateTime(2026, 11, 10, 8),
  returnDate: DateTime(2026, 11, 12, 8),
  rentalDays: 2,
  branchName: 'Chi nhánh kiểm thử $branchId',
  branchId: branchId,
  rentalTotal: 200000,
  deposit: 500000,
  totalAmount: 700000,
  status: status,
  termsVersion: termsVersion,
);

// Inspect the actual emitted PDF objects and graphics, rather than widget
// structure. This reader only handles the plain objects/Flate streams emitted
// by the project's PDF writer; it is not a general PDF parser.
class _PdfAudit {
  _PdfAudit(Uint8List bytes) {
    final source = latin1.decode(bytes);
    expect(source, startsWith('%PDF-'));
    expect(source.trimRight(), endsWith('%%EOF'));
    for (final match in RegExp(
      r'(\d+) 0 obj\b(.*?)\bendobj\b',
      dotAll: true,
    ).allMatches(source)) {
      objects[int.parse(match[1]!)] = match[2]!;
    }
    expect(objects, isNotEmpty);
  }

  final objects = <int, String>{};

  List<int> get rgbImages =>
      objects.entries
          .where(
            (entry) =>
                RegExp(r'/ColorSpace\s*/DeviceRGB').hasMatch(entry.value) &&
                RegExp(r'/Subtype\s*/Image\b').hasMatch(entry.value),
          )
          .map((entry) => entry.key)
          .toList();

  int number(int object, String key) =>
      int.parse(RegExp('/$key\\s+(\\d+)').firstMatch(objects[object]!)![1]!);

  List<int> stream(int object) {
    final body = objects[object]!;
    final start = RegExp(r'\bstream\r?\n').firstMatch(body)!.end;
    final raw = latin1.encode(
      body.substring(start, start + number(object, 'Length')),
    );
    return body.substring(0, start).contains('/FlateDecode')
        ? ZLibDecoder().convert(raw)
        : raw;
  }

  List<_PageGraphics> get pages {
    final result = <_PageGraphics>[];
    for (final body in objects.values.where(
      (body) => RegExp(r'/Type\s*/Page\b').hasMatch(body),
    )) {
      final contentRef =
          RegExp(r'/Contents\s*(?:\[([^\]]*)\]|(\d+ 0 R))').firstMatch(body)!;
      final contents = contentRef[1] ?? contentRef[2]!;
      final graphics = _PageGraphics();
      for (final ref in RegExp(r'(\d+) 0 R').allMatches(contents)) {
        graphics.read(latin1.decode(stream(int.parse(ref[1]!))));
      }
      result.add(graphics);
    }
    return result;
  }
}

class _PageGraphics {
  final images =
      <({int object, double x, double y, double width, double height})>[];
  final textBaselines = <double>[];

  void read(String content) {
    var matrix = <double>[1, 0, 0, 1, 0, 0];
    final stack = <List<double>>[];
    final operations = RegExp(
      r'(?<!\S)(q|Q)(?!\S)|((?:-?[\d.]+\s+){6})(cm|Tm)|/I(\d+)\s+Do|((?:-?[\d.]+\s+){2})Td',
    );
    for (final op in operations.allMatches(content)) {
      if (op[1] == 'q') {
        stack.add(List.of(matrix));
      } else if (op[1] == 'Q') {
        matrix = stack.removeLast();
      } else if (op[2] != null) {
        final next =
            op[2]!.trim().split(RegExp(r'\s+')).map(double.parse).toList();
        if (op[3] == 'Tm') {
          textBaselines.add(
            matrix[1] * next[4] + matrix[3] * next[5] + matrix[5],
          );
        } else {
          final m = matrix;
          final n = next;
          matrix = [
            m[0] * n[0] + m[2] * n[1],
            m[1] * n[0] + m[3] * n[1],
            m[0] * n[2] + m[2] * n[3],
            m[1] * n[2] + m[3] * n[3],
            m[0] * n[4] + m[2] * n[5] + m[4],
            m[1] * n[4] + m[3] * n[5] + m[5],
          ];
        }
      } else if (op[5] != null) {
        final position =
            op[5]!.trim().split(RegExp(r'\s+')).map(double.parse).toList();
        textBaselines.add(
          matrix[1] * position[0] + matrix[3] * position[1] + matrix[5],
        );
      } else {
        images.add((
          object: int.parse(op[4]!),
          x: matrix[4],
          y: matrix[5],
          width: matrix[0],
          height: matrix[3],
        ));
      }
    }
  }
}

class _NoRegeneration extends ContractPdfService {
  @override
  Future<Uint8List> generateContractPdf(
    ContractModel contract, {
    Uint8List? signaturePngBytes,
  }) => throw StateError('Stored PDFs must not be regenerated.');
}

// All requests terminate here: no network, real OTP or backend writes.
class _OfflineSigningAdapter implements HttpClientAdapter {
  final requests = <String>[];
  Uint8List? uploaded;
  String? savedHash;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add('${options.method} ${options.path}');
    Map<String, Object> body;
    if (options.path.endsWith('/tep-pdf')) {
      uploaded = Uint8List.fromList(
        await requestStream!.fold<List<int>>(
          [],
          (bytes, chunk) => bytes..addAll(chunk),
        ),
      );
      savedHash = sha256.convert(uploaded!).toString();
      body = {'maBamTepPdf': savedHash!};
    } else if (options.path.endsWith('/yeu-cau-ky')) {
      expect(uploaded, isNotNull);
      expect(options.data, {'daDongYDieuKhoan': true});
      body = {
        'maXacNhan': 'OFFLINE_ONLY',
        'emailMask': 't***@example.invalid',
        'hetHanLuc': '2026-11-04T10:00:00Z',
      };
    } else {
      expect(options.path, endsWith('/ky'));
      expect(options.data, {
        'maXacNhan': 'OFFLINE_ONLY',
        'maOtp': '123456',
        'daDongYDieuKhoan': true,
      });
      body = {'maHopDong': 'HD_OFFLINE_STORE_SIGNATURE', 'trangThai': 'DA_KY'};
    }
    return ResponseBody.fromString(
      jsonEncode(body),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Uint8List storePng;
  late Uint8List customerPng;
  final previews = Directory('build/contract_store_signature');

  setUpAll(() async {
    storePng = (await rootBundle.load(_asset)).buffer.asUint8List();
    final customer = image.Image(width: 100, height: 50, numChannels: 4);
    image.fill(customer, color: image.ColorRgba8(20, 40, 160, 128));
    customerPng = image.encodePng(customer);
    await previews.create(recursive: true);
  });

  for (final branch in ['CH001', 'CH002', 'CH_NEW_OFFLINE']) {
    test(
      'authorized SnapLease branch $branch includes one store image before OTP',
      () async {
        final contract = _contract(branchId: branch);
        final pdf = await ContractPdfService().generateContractPdf(contract);
        final audit = _PdfAudit(pdf);
        expect(audit.rgbImages, hasLength(1));
        final store = audit.rgbImages.single;
        expect(audit.number(store, 'Width'), 433);
        expect(audit.number(store, 'Height'), 577);
        expect(audit.pages.expand((page) => page.images), hasLength(1));
        expect(contract.status, 'CHO_KY');
        expect(contract.signedAt, isNull);
        if (branch == 'CH001') {
          await File('${previews.path}/draft.pdf').writeAsBytes(pdf);
        }
      },
    );
  }

  test('another lessor does not inherit the SnapLease signature', () async {
    final audit = _PdfAudit(
      await ContractPdfService().generateContractPdf(
        _contract(lessorName: 'Another store'),
      ),
    );
    expect(audit.rgbImages, isEmpty);
    expect(audit.pages.expand((page) => page.images), isEmpty);
  });

  for (final terms in [RentalTerms.version, null]) {
    test(
      'signature layout, original pixels and alpha survive ${terms ?? 'legacy'} PDF',
      () async {
        final pdf = await ContractPdfService().generateContractPdf(
          _contract(termsVersion: terms),
          signaturePngBytes: customerPng,
        );
        final audit = _PdfAudit(pdf);
        expect(audit.rgbImages, hasLength(2));
        final store = audit.rgbImages.singleWhere(
          (id) => audit.number(id, 'Width') == 433,
        );
        final customer = audit.rgbImages.singleWhere((id) => id != store);
        final source = image.decodePng(storePng)!;
        final rgba = source.getBytes(order: image.ChannelOrder.rgba);
        final rgb = <int>[];
        final alpha = <int>[];
        for (var i = 0; i < rgba.length; i += 4) {
          rgb.addAll(rgba.sublist(i, i + 3));
          alpha.add(rgba[i + 3]);
        }
        expect(sha256.convert(audit.stream(store)), sha256.convert(rgb));
        expect(
          sha256.convert(audit.stream(audit.number(store, 'SMask'))),
          sha256.convert(alpha),
        );
        expect(alpha.any((a) => a == 0), isTrue);
        expect(alpha.any((a) => a > 0), isTrue);

        final page = audit.pages.singleWhere((page) => page.images.isNotEmpty);
        expect(page.images, hasLength(2));
        final right = page.images.singleWhere((draw) => draw.object == store);
        final left = page.images.singleWhere((draw) => draw.object == customer);
        final a4 = PdfPageFormat.a4;
        expect(left.x + left.width, lessThan(a4.width / 2));
        expect(right.x, greaterThan(a4.width / 2));
        expect(right.x + right.width, lessThanOrEqualTo(a4.width - 32));
        expect(right.y, greaterThanOrEqualTo(32));
        expect(right.y + right.height, lessThan(a4.height - 32));
        expect(right.width / right.height, closeTo(433 / 577, 0.0001));
        expect(left.width / left.height, closeTo(2, 0.0001));
        final bottom = math.min(left.y, right.y);
        final top = math.max(left.y + left.height, right.y + right.height);
        expect(page.textBaselines, isNotEmpty);
        expect(
          page.textBaselines.where((y) => y + 10 > bottom && y - 3 < top),
          isEmpty,
        );
        await File(
          '${previews.path}/${terms == null ? 'legacy' : 'with_customer_signature'}.pdf',
        ).writeAsBytes(pdf);
      },
    );
  }

  test(
    'regenerating a draft does not accumulate store signatures or modify earlier bytes',
    () async {
      final service = ContractPdfService();
      final first = await service.generateContractPdf(_contract());
      final firstHash = sha256.convert(first);
      for (var i = 0; i < 2; i++) {
        final next = _PdfAudit(await service.generateContractPdf(_contract()));
        expect(next.rgbImages, hasLength(1));
        expect(next.pages.expand((page) => page.images), hasLength(1));
      }
      expect(sha256.convert(first), firstHash);
    },
  );

  for (final status in [
    'DA_KY',
    'CHO_BAN_GIAO',
    'DANG_THUE',
    'CHO_HOAN_TRA',
    'HOAN_THANH',
  ]) {
    test('generator refuses to replace $status PDF', () async {
      await expectLater(
        ContractPdfService().generateContractPdf(_contract(status: status)),
        throwsStateError,
      );
    });
  }

  test(
    'reopening a signed contract returns stored bytes without adding signatures',
    () async {
      final stored = await ContractPdfService().generateContractPdf(
        _contract(),
        signaturePngBytes: customerPng,
      );
      final originalHash = sha256.convert(stored);
      final dio = Dio();
      addTearDown(dio.close);
      var reads = 0;
      dio.interceptors.add(
        InterceptorsWrapper(
          onRequest: (options, handler) {
            expect(options.method, 'GET');
            expect(
              options.path,
              '/api/hop-dong/HD_OFFLINE_STORE_SIGNATURE/tep-pdf',
            );
            reads++;
            handler.resolve(
              Response<List<int>>(
                requestOptions: options,
                data: stored,
                statusCode: 200,
              ),
            );
          },
        ),
      );
      final repository = ContractDocumentRepository(
        dio: dio,
        pdfService: _NoRegeneration(),
      );
      for (var i = 0; i < 2; i++) {
        final reopened = await repository.load(_contract(status: 'DA_KY'));
        expect(reopened, stored);
        expect(sha256.convert(reopened), originalHash);
        expect(_PdfAudit(reopened).rgbImages, hasLength(2));
      }
      expect(reads, 2);
    },
  );

  test(
    'final PDF bytes are uploaded once before OTP and remain identical after confirmation',
    () async {
      final contract = _contract();
      final pdf = await ContractPdfService().generateContractPdf(
        contract,
        signaturePngBytes: customerPng,
      );
      final digest = sha256.convert(pdf).toString();
      final adapter = _OfflineSigningAdapter();
      final dio = Dio()..httpClientAdapter = adapter;
      addTearDown(dio.close);
      final signing = ContractSigningCubit(
        DioContractSigningRepository(dio: dio),
      );
      addTearDown(signing.close);
      await signing.requestOtp(contract, pdf, true);
      expect(signing.state, isA<ContractSigningOtpSent>());
      expect(contract.status, 'CHO_KY');
      expect(adapter.uploaded, pdf);
      expect(adapter.savedHash, digest);
      expect(_PdfAudit(adapter.uploaded!).rgbImages, hasLength(2));
      final otp = signing.state as ContractSigningOtpSent;
      await signing.verifyOtp(
        contract,
        otp.maXacNhan,
        '123456',
        otp.emailMask,
        otp.expiredAt,
        true,
      );
      expect(signing.state, isA<ContractSigningSuccess>());
      expect(
        (signing.state as ContractSigningSuccess).updatedContract.status,
        'DA_KY',
      );
      expect(sha256.convert(pdf).toString(), digest);
      expect(sha256.convert(adapter.uploaded!).toString(), digest);
      const base = '/api/hop-dong/HD_OFFLINE_STORE_SIGNATURE';
      expect(adapter.requests, [
        'PUT $base/tep-pdf',
        'POST $base/yeu-cau-ky',
        'PUT $base/ky',
      ]);
    },
  );
}
