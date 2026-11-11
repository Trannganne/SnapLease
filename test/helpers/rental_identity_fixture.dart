import 'package:rentcam/features/identity_verification/data/identity_verification_repository.dart';

Map<String, dynamic> rentalProfileFixture() => {
  'hoTen': 'Offline customer',
  'soDienThoai': '0000000000',
  'cccd': 'OFFLINE_ID',
  'ngaySinh': '1990-01-01',
  'gioiTinh': 'NAM',
  'quocTich': 'VN',
  'diaChiThuongTru': 'Offline address',
  'ngayCap': '2020-01-01',
  'noiCap': 'Offline issuer',
  'daXacNhanThongTin': true,
};

Map<String, dynamic> rentalDocumentFixture({String status = 'HOP_LE'}) => {
  'maGiayTo': 'OFFLINE_DOC',
  'loaiGiayTo': 'CCCD',
  'soGiayTo': 'OFFLINE_ID',
  'matTruocUrl': '/api/giay-to/anh/offline-front.jpg',
  'matSauUrl': '/api/giay-to/anh/offline-back.jpg',
  'trangThaiXacMinh': status,
  'ghiChu': status == 'TU_CHOI' ? 'Ảnh không rõ thông tin' : null,
};

// Price, calendar and cancellation tests explicitly assume an approved customer.
// The real HTTP identity policy is exercised in rental_identity_gate_test.dart.
class ApprovedRentalIdentityRepository extends IdentityVerificationRepository {
  @override
  Future<RentalIdentityCheck> checkRentalIdentity() async =>
      const RentalIdentityCheck(RentalIdentityStatus.eligible);
}
