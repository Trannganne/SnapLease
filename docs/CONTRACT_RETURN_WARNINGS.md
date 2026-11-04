# Cảnh báo hạn trả thiết bị — Flutter Schema33 trial

Ngày: 02/11/2026. Phạm vi: Flutter trial; backend33-updated chỉ đọc source.

## Kết quả

- Card hợp đồng và trang chi tiết có cảnh báo riêng, giữ nguyên trạng thái nghiệp vụ backend.
- Chỉ nhắc trả khi trạng thái là `DANG_THUE` và còn thiết bị đã bàn giao chưa có `ngayNhanThucTe`.
- Trong khoảng từ 24 giờ trước hạn đến đúng hạn: `Sắp đến hạn trả`. Chỉ sau thời điểm hạn trả mới là `Quá hạn trả`.
- Hiển thị giờ/phút/ngày trả theo giờ Việt Nam và hướng dẫn mang thiết bị đến chi nhánh để nhân viên xác nhận nhận trả.
- Ưu tiên không cảnh báo khi `CHO_HOAN_TRA`, `HOAN_THANH`, `DA_HUY`, chưa bàn giao hoặc mọi thiết bị đã được ghi nhận nhận trả. Trả một phần vẫn cảnh báo cho nghĩa vụ còn lại.
- Giữ quyền gia hạn do backend cấp; không bật yêu cầu mới khi backend cấm, đã qua mốc trước hạn 24 giờ, đã nhận trả hoặc đang có yêu cầu chờ xử lý/ký. Vẫn xem được phụ lục/kết quả gia hạn.
- Cảnh báo tự chuyển mốc khi màn hình đang mở; dữ liệu mới sau refresh, quay lại màn hình, app resume và luồng push cập nhật tiếp tục đi qua các loader hiện có.
- Khi bắt đầu đổi phiên đăng nhập, danh sách/chi tiết xóa dữ liệu cũ và bỏ kết quả đọc trễ từ phiên trước. Không lưu hoặc tạo thông báo nhắc trả trên máy.

## Nguyên nhân trước đây

Card ánh xạ `DANG_THUE` thành badge `Đang thuê`, chưa có lớp cảnh báo thời hạn. Không thể đổi trạng thái hợp đồng chỉ vì ngày đã qua: nhận trả và quyết toán vẫn do backend xác nhận.

DTO đã có `thoiHanTraHieuLuc` nhưng Flutter chưa dùng trường đó. Mô hình trước đây chỉ tính lại từ lịch gốc/phụ lục. Chi tiết thông báo còn coi `CHO_HOAN_TRA` là sắp/quá hạn và tự dựng giờ trả 18:00 nếu thiếu dữ liệu. Các hành vi này đã được sửa trong phạm vi hiển thị.

## API và dữ liệu đã đối chiếu

| API | Dữ liệu/quy tắc sử dụng |
| --- | --- |
| `GET /api/hop-dong/cua-toi` | Danh sách theo khách hàng được xác thực; lịch gốc, trạng thái, chi nhánh. |
| `GET /api/hop-dong/{id}` | `thoiHanTraHieuLuc`, `thoiGianServer`, `coTheYeuCauGiaHan`, `chiTiet[].ngayGiaoThucTe`, `chiTiet[].ngayNhanThucTe`, `phuLuc`, `tienTraTre`, `quyetToan`. Danh sách tái sử dụng detail để có thông tin này; trạng thái detail mới hơn được ưu tiên. |
| `GET /api/hop-dong/{id}/du-kien-gia-han`; `POST /api/hop-dong/{id}/yeu-cau-gia-han`; `/api/gia-han/{id}` | Chỉ đối chiếu source. `CHO_XAC_NHAN` và `CHO_KY` chưa kéo dài hạn. Backend công nhận `DA_HIEU_LUC` và trạng thái legacy `DA_XAC_NHAN`. Không thêm request ghi dữ liệu. |
| `GET /api/hop-dong/{id}/ban-giao`; `POST /api/hop-dong/{id}/ban-giao`; `POST /api/hop-dong/{id}/nhan-lai` | Đối chiếu quyền nhân viên và bằng chứng bàn giao/nhận trả. Nhận đủ chuyển sang `CHO_HOAN_TRA`; không có nút khách tự xác nhận trả. |
| `GET /api/thong-bao`; `GET /api/thong-bao/{id}` | Tiếp tục dùng danh sách/chi tiết theo tài khoản và target hợp đồng đã có. Các event `RETURN_DUE_24H`, `RETURN_DUE_2H`, `RETURN_OVERDUE` hiển thị bằng hệ thống hiện có; chi tiết đối chiếu trạng thái/hạn hiện tại. |
| `GET /api/hop-dong/{id}/tien-tra-tre`; `GET /api/hop-dong/{id}/quyet-toan` | Phân biệt dự kiến với `DA_CHOT`. Chỉ hiển thị số tiền `nghiaVu[].soTien` loại `TRA_TRE` trong quyết toán đã chốt và hợp lệ; chưa chốt chỉ cảnh báo có thể phát sinh phí. Không tự tính phí hoặc tạo thanh toán. |

Hạn trả ưu tiên trường `thoiHanTraHieuLuc`. Nếu response legacy thiếu trường đó, dùng hạn gốc và giá trị lớn nhất từ phụ lục có hiệu lực theo đúng quy tắc backend. Yêu cầu chưa có hiệu lực không làm thay đổi hạn.

Source `RentalPolicy` quy định thời gian thuê không có offset là giờ Việt Nam lưu trong datetime2; giờ server là UTC. Flutter chuyển thời gian thuê sang instant UTC khi so sánh, giữ đúng instant khi response có `Z`/offset, và hiển thị hạn theo UTC+07:00. Không cộng 7 giờ vào lịch thuê để thay đổi khoảng thuê. Giờ server được cộng thời gian đã trôi qua từ lúc nhận response. Response legacy thiếu giờ server dùng đồng hồ thiết bị; độ chính xác khi đó phụ thuộc đồng hồ máy.

Cảnh báo quá hạn khác với quy tắc tính phí: việc đã qua hạn không đồng nghĩa đã có khoản phải trả được chốt. Không áp dụng công thức trả trễ từ Flutter.

## Thông báo tự động và giới hạn runtime

Backend có `ReturnReminderWorker` với mốc 24 giờ, 2 giờ và quá hạn theo ngày; có event key chống trùng theo hợp đồng/hạn/mốc, kiểm tra còn thiết bị, giờ phục vụ chi nhánh và tài khoản chủ hợp đồng. `NotificationDeliveryWorker` kiểm tra lại thông báo còn hiệu lực trước khi gửi.

Trong source `backend33-updated/RentalCamera.Api/Program.cs`, cả `ReturnReminderWorker` và `NotificationDeliveryWorker` đều được ghi chú không khởi chạy trong guarded preparation runtime; không có đăng ký hosted service tương ứng. Backend phụ trách cần phê duyệt việc đăng ký/vận hành worker, xác minh `Rental:BackgroundJobsEnabled`, giờ chi nhánh và cấu hình giao nhận FCM trong môi trường được phép. Không cần bổ sung field/API để triển khai cảnh báo màn hình này.

Chưa xác minh runtime worker/FCM đang chạy hoặc nhận push khi app đóng. Không đọc secrets, không đổi cấu hình, không gọi backend/database thật trong lượt này. Chưa chạy `flutter run`, không build APK. Hợp đồng `HD273FA2723DDE455985` chưa được đọc lại từ runtime; không kết luận trạng thái thực tế của nó chỉ từ ngày đang hiển thị.

## Kiểm thử

- `dart format`: PASS trên đúng các file Dart thay đổi.
- `flutter analyze --no-pub lib/features/contract lib/features/notification/presentation/models/notification_detail_view_data.dart test/contract_return_deadline_test.dart`: No issues found.
- `flutter test --no-pub --concurrency=1 test/contract_return_deadline_test.dart test/contract_renewal_test.dart test/contract_extension_display_test.dart test/contract_handover_test.dart test/contract_detail_layout_test.dart test/notification_feature_test.dart test/notification_detail_test.dart --reporter expanded`: 118 PASS, 0 FAIL; gồm 42 test mới và 76 regression có sẵn, toàn bộ dùng dữ liệu giả/mock.
- `git diff --check`: PASS.
- SHA256 các file chatbot, test Mapbox, ProductCard và devtools_options.yaml có sẵn không đổi so với đầu lượt.

## File thay đổi trong lượt này

Tạo:

- `lib/features/contract/domain/models/contract_return_deadline.dart`
- `lib/features/contract/presentation/bloc/contract_return_deadline_cubit.dart`
- `lib/features/contract/presentation/widgets/contract_return_warning.dart`
- `test/contract_return_deadline_test.dart`
- `docs/CONTRACT_RETURN_WARNINGS.md`

Sửa:

- `lib/features/contract/data/contract_detail_data.dart`
- `lib/features/contract/data/contract_list_repository.dart`
- `lib/features/contract/domain/models/contract_summary_model.dart`
- `lib/features/contract/presentation/bloc/contract_detail_cubit.dart`
- `lib/features/contract/presentation/list/bloc/contract_list_bloc.dart`
- `lib/features/contract/presentation/list/contract_list_page.dart`
- `lib/features/contract/presentation/contract_page.dart`
- `lib/features/contract/services/contract_pdf_service.dart` (mô hình ContractModel hiện nằm ở file này; không đổi quy trình tạo PDF)
- `lib/features/notification/presentation/models/notification_detail_view_data.dart`

Không thêm package hoặc route. Không sửa backend, Docker, database, seed, Schema33, Mapbox, chatbot, VNPay; không commit/push/stash/reset/clean.
