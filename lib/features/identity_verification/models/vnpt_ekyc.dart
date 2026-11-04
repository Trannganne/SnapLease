import 'dart:convert';
import 'dart:typed_data';

import 'package:image/image.dart' as img;

class VnptEkycConfig {
  // Enable only in a build explicitly approved for live verification.
  static const enabled = bool.fromEnvironment('VNPT_EKYC_ENABLED');
}

class VnptFailure implements Exception {
  final String message;
  final String? code;
  final bool uncertain;

  const VnptFailure(this.message, {this.code, this.uncertain = false});

  @override
  String toString() => message;
}

class VnptImage {
  static const maximumBytes = 5 * 1024 * 1024;
  final Uint8List bytes;
  final String contentType;

  VnptImage._(this.bytes, this.contentType);

  factory VnptImage.fromBytes(Uint8List bytes) {
    if (bytes.isEmpty || bytes.length > maximumBytes) {
      throw const VnptFailure('Ảnh phải lớn hơn 0 và không quá 5 MB.');
    }
    final jpeg =
        bytes.length >= 3 &&
        bytes[0] == 0xff &&
        bytes[1] == 0xd8 &&
        bytes[2] == 0xff;
    const signature = [0x89, 0x50, 0x4e, 0x47, 0x0d, 0x0a, 0x1a, 0x0a];
    final png =
        bytes.length >= signature.length &&
        List.generate(
          signature.length,
          (i) => bytes[i] == signature[i],
        ).every((matches) => matches);
    img.Image? decoded;
    if (jpeg || png) {
      try {
        decoded = img.decodeImage(bytes);
      } catch (_) {
        // Never include image bytes or decoder exceptions in user messages.
      }
    }
    if (decoded == null) {
      throw const VnptFailure('Chỉ chấp nhận ảnh JPEG hoặc PNG đọc được.');
    }
    final shorter =
        decoded.width < decoded.height ? decoded.width : decoded.height;
    final longer =
        decoded.width > decoded.height ? decoded.width : decoded.height;
    if (shorter < 600 || longer < 900) {
      throw const VnptFailure(
        'Ảnh cần cạnh ngắn tối thiểu 600 px và cạnh dài tối thiểu 900 px. Vui lòng chụp lại.',
      );
    }
    return VnptImage._(
      Uint8List.fromList(bytes),
      jpeg ? 'image/jpeg' : 'image/png',
    );
  }

  String get dataUrl => 'data:$contentType;base64,${base64Encode(bytes)}';
}

String? _text(Object? value) => value is String ? value : null;
double? _score(Object? value) =>
    value is num && value.isFinite && value >= 0 && value <= 1
        ? value.toDouble()
        : null;

class VnptDocument {
  final String id;
  final String kind;
  final String? frontUrl;
  final String? backUrl;
  final String? staffStatus;
  final String? provider;
  final String? referenceId;
  final String? automaticOutcome;
  final double? ocrConfidence;
  final double? faceScore;
  final double? livenessScore;
  final DateTime? verifiedAtUtc;

  const VnptDocument({
    required this.id,
    required this.kind,
    this.frontUrl,
    this.backUrl,
    this.staffStatus,
    this.provider,
    this.referenceId,
    this.automaticOutcome,
    this.ocrConfidence,
    this.faceScore,
    this.livenessScore,
    this.verifiedAtUtc,
  });

  factory VnptDocument.fromJson(Map<String, dynamic> json) {
    final id = _text(json['maGiayTo']);
    if (id == null || id.isEmpty) {
      throw const VnptFailure('Máy chủ trả về giấy tờ không hợp lệ.');
    }
    return VnptDocument(
      id: id,
      kind: _text(json['loaiGiayTo']) ?? '',
      frontUrl: _text(json['matTruocUrl']),
      backUrl: _text(json['matSauUrl']),
      staffStatus: _text(json['trangThaiXacMinh']),
      provider: _text(json['nhaCungCapXacMinh']),
      referenceId: _text(json['maThamChieuXacMinh']),
      // Even an unknown, non-null outcome forbids another quota-consuming POST.
      automaticOutcome: _text(json['ketQuaXacMinhTuDong']),
      ocrConfidence: _score(json['doTinCayOcr']),
      faceScore: _score(json['diemSoKhuonMat']),
      livenessScore: _score(json['diemSoSong']),
      verifiedAtUtc: DateTime.tryParse(
        _text(json['xacMinhTuDongLucUtc']) ?? '',
      ),
    );
  }

  bool get canVerify =>
      kind == 'CCCD' &&
      staffStatus == 'CHO_XAC_MINH' &&
      frontUrl?.isNotEmpty == true &&
      backUrl?.isNotEmpty == true &&
      automaticOutcome == null;
}

class VnptVerificationResult {
  final String documentId;
  final String automaticOutcome;
  final double? ocrConfidence;
  final double? faceScore;
  final double? livenessScore;
  final String liveness;
  final String? staffStatus;

  const VnptVerificationResult({
    required this.documentId,
    required this.automaticOutcome,
    required this.liveness,
    this.ocrConfidence,
    this.faceScore,
    this.livenessScore,
    this.staffStatus,
  });

  factory VnptVerificationResult.fromJson(Map<String, dynamic> json) {
    final id = _text(json['maGiayTo']);
    final outcome = _text(json['ketQuaXacMinhTuDong']);
    final liveness = _text(json['liveness']);
    if (id == null || id.isEmpty || outcome == null || liveness == null) {
      throw const VnptFailure(
        'Chưa xác định được kết quả VNPT. Hãy tải lại kết quả, không gửi lại ảnh.',
        uncertain: true,
      );
    }
    return VnptVerificationResult(
      documentId: id,
      automaticOutcome: outcome,
      ocrConfidence: _score(json['doTinCayOcr']),
      faceScore: _score(json['diemSoKhuonMat']),
      livenessScore: _score(json['diemSoSong']),
      liveness: liveness,
      staffStatus: _text(json['trangThaiXacMinh']),
    );
  }
}
