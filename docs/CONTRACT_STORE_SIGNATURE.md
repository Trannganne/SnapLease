# Chữ ký cửa hàng trong PDF hợp đồng trial

Phạm vi được người dùng xác nhận ngày 04/11/2026: đại diện trong ảnh được ủy
quyền cho mọi chi nhánh SnapLease. Service chỉ dùng ảnh khi bên cho thuê là
`SNAPLEASE`; không suy ra quyền sử dụng từ tên hoặc mã chi nhánh của cửa hàng khác.
Nếu phạm vi ủy quyền thay đổi, phải cập nhật điều kiện chọn ảnh trước khi phát hành.

Ảnh PNG được sao chép nguyên bytes từ file người dùng cung cấp vào
`assets/signatures/snaplease_store_signature.png`, khai báo riêng trong
`pubspec.yaml`. Ảnh gốc không bị sửa. PNG trong assets có thể bị trích xuất từ APK;
chèn ảnh không ghi nhận một lần ký điện tử riêng của đại diện cửa hàng. Khi cần
kiểm soát việc cấp chữ ký trên từng hợp đồng, phương án phù hợp là quản lý/chèn ảnh
ở backend có kiểm tra quyền và lưu bằng chứng. Lần này không sửa backend.

`ContractPdfService.generateContractPdf` nạp ảnh trước khi tạo bytes PDF. Ảnh xuất
hiện một lần trong cột bên phải, dưới `ĐẠI DIỆN BÊN CHO THUÊ`, giữ tỷ lệ bằng
`BoxFit.contain`, giữ nguyên dữ liệu điểm ảnh và alpha. Hai cột có vùng ảnh riêng,
tên được xuống dòng trong chiều rộng cột. Chữ ký khách thuê chỉ lấy từ thao tác
vẽ hiện có; ảnh cửa hàng không thay thế chữ ký khách hay xác nhận OTP.

Luồng thực tế, kiểm tra từ source Flutter và backend33-updated:

1. `signature_page.dart` tạo/cache PDF cuối cùng gồm các ảnh chữ ký.
2. `DioContractSigningRepository` PUT nguyên bytes đến
   `/api/hop-dong/{id}/tep-pdf`, rồi POST `/api/hop-dong/{id}/yeu-cau-ky`.
3. Backend `ContractPdfService.SaveAsync` băm SHA-256 trên chính các chunk được
   ghi vào file; `ContractFlowEndpoints` lưu `maBamTepPdf`. Yêu cầu OTP chốt hash
   này cùng snapshot nội dung. Flutter không gửi một hash riêng để thay thế hash
   backend.
4. Khách nhập OTP; PUT `/api/hop-dong/{id}/ky` giữ nguyên. Backend so hash trong
   yêu cầu ký với hợp đồng và kiểm lại bytes file trước khi chuyển `DA_KY`.
5. Xem/tải lại bản ký dùng GET `/api/hop-dong/{id}/tep-pdf`; backend kiểm hash.
   Generator từ chối tạo lại hợp đồng đã ký. Không chèn thêm ảnh vào bản đã lưu.

Backend cho phép thay PDF khi còn `CHO_KY`; nếu thay sau khi xin OTP, backend từ
chối OTP cũ khi hash không còn khớp. Lần này không thay cache, retry, OTP, Cubit,
repository, trạng thái ký, phụ lục hay API contract. Đây là kiểm tra source và test
offline, không phải xác nhận runtime backend đang chạy đúng phiên bản source.

Kiểm tra liên quan:

```powershell
dart format lib/features/contract/services/contract_pdf_service.dart test/contract_store_signature_test.dart
flutter analyze --no-pub lib/features/contract/services/contract_pdf_service.dart test/contract_store_signature_test.dart
flutter test --no-pub --concurrency=1 test/contract_store_signature_test.dart test/contract_signing_repository_test.dart
```

Test mới đọc các object/stream của PDF thực, kiểm dữ liệu RGB/alpha, tỷ lệ, vị trí
ảnh, khoảng trống với chữ, tạo lại không nhân đôi, tải bản ký không tạo lại, và
bytes upload cùng thứ tự OTP bằng adapter offline. Các PDF với dữ liệu giả nằm
trong `build/contract_store_signature/` để xem thủ công. Không gọi API/OTP thật,
build APK, chạy app hoặc cài lên điện thoại.

Kết quả kiểm tra ngày 04/11/2026:

- Format hai file Dart: exit 0, không còn thay đổi định dạng.
- Analyze `--no-pub` hai file Dart: exit 0, không có vấn đề.
- Suite PDF mới: 14 ca PASS, exit 0. Kiểm cả điều khoản hiện tại và template cũ.
- Suite OTP/repository hiện có: 18 ca PASS trong lượt chạy chung ban đầu. Lượt
  chung đó exit 1 vì lỗi biên dịch ở test PDF mới; sau khi sửa chỉ chạy lại suite
  PDF, không chạy lại suite OTP đã PASS.
- Đã render trang chữ ký của PDF mẫu bằng Windows.Data.Pdf và xem trực quan:
  ảnh đúng cột bên phải, không đè chữ hoặc chữ ký khách. PNG render nằm tại
  `build/contract_store_signature/signature_page.png`; hình chữ nhật bên khách là
  fixture có alpha của test, không phải chữ ký khách thật.
- Chưa xác minh trên Samsung hoặc với API/OTP thật.

File thay đổi của tác vụ: `lib/features/contract/services/contract_pdf_service.dart`,
`pubspec.yaml`, PNG asset, `test/contract_store_signature_test.dart` và tài liệu này.
Không thêm package, widget Flutter, Bloc/Cubit hoặc route; thay đổi có sẵn trong
model hợp đồng được giữ nguyên.
