# Trang chủ và Khám phá SnapLease — Flutter trial

Ngày 05/11/2026. Chỉ sửa `schema30-trial/rentcam`. HEAD trước tác vụ là
`83c434c`, branch `feature/mobile-latest`, ahead remote-tracking 10 commit.
Không commit/push các thay đổi UI này.

## Trang chủ

- Giữ theme hiện có: primary light `#1D39C4`, dark `#3856E3`; không đổi AppTheme,
  logo, font family hay package. Nền, viền và màu nhấn lấy từ ColorScheme.
- Logo giữ tỷ lệ, tăng vùng hiển thị từ cao 32 lên 49dp. Có nút thông báo mở tab
  Thông báo và giỏ hàng mở route giỏ hàng hiện có; bỏ avatar tên hardcode/no-op.
- Dùng lại AccountCubit: ưu tiên `profile.hoTen`, rồi `username`; thiếu thông tin
  hiển thị “Chào mừng bạn”. Thay đổi phiên được Cubit hiện có xử lý, không cache
  thêm dữ liệu cá nhân trong Home.
- Carousel dùng đúng banner1.jpg, banner2.jpg, banner3.jpg có sẵn. PageView giữ
  nguyên ảnh bằng BoxFit.contain trong khung 16:9, không crop nội dung. Timer đổi
  ảnh mỗi 3 giây, vuốt tay cập nhật indicator và bắt đầu lại chu kỳ. Indicator
  cũng có thể nhấn. Nhấn banner mở Khám phá.
- Timer dừng khi app background, TickerMode ẩn tab/route hoặc accessibility yêu
  cầu điều hướng không tự động. Reduced motion dùng jump thay animation. Dispose
  giải phóng timer, observer và controller.
- Năm tiện ích dạng card icon bố cục 3–2. Card dùng Material/InkWell để có phản
  hồi nhấn; giao diện cuộn dọc, SafeArea và giữ trạng thái qua IndexedStack.
- Bỏ tìm kiếm, danh mục, thương hiệu và grid thiết bị khỏi Home. Không nạp danh
  sách hợp đồng/detail trên Home chỉ để trang trí; các hoạt động tải khi mở shortcut.

## Shortcut và dữ liệu thật

Thêm route chọn hoạt động `/rental-activity/:kind` và trang `/branches`. Không
thay các route thanh toán, OTP, ký, eKYC, hợp đồng, gia hạn hoặc quyết toán cũ.

| Tiện ích | Dữ liệu và điều kiện | Đích sau khi chọn |
| --- | --- | --- |
| Quyết toán | Hợp đồng của tôi ở CHO_HOAN_TRA/HOAN_THANH; không lấy tiền thuê ban đầu làm quyết toán | `/contract/{id}/settlement` hiện có |
| Gia hạn | Detail mới nhất và `returnDeadline.canRequestExtensionAt`: backend cho phép, còn hạn tối thiểu, đã bàn giao/còn thiết bị, chưa nhận trả hoặc có yêu cầu chờ | `/contract/{id}?action=renewal` hiện có |
| Lịch sử gia hạn | Mỗi dòng `phuLuc` có maPhuLuc, giữ trạng thái từ backend; không chỉ lấy phụ lục mới nhất | Route hợp đồng cũ với action=renewal và appendixId chính xác |
| Chi nhánh | CatalogRepository/BranchCubit và địa chỉ hiện có; dùng lại BranchMapCard khi MAPBOX_ENABLED bật | Trang danh sách chi nhánh, bản đồ/geocoding/marker cũ |
| Lịch sử bàn giao | Mỗi mốc ngayGiaoThucTe/ngayNhanThucTe của từng thiết bị, kèm serial có sẵn; không coi lịch dự kiến hoặc việc gán thiết bị là đã bàn giao | `/contract/tracking` hiện có với đúng hợp đồng |

RentalActivityRepository chỉ GET `/api/hop-dong/cua-toi`, rồi dùng
ContractRepository.getContractById và ContractDetailData hiện có. Backend source
đã xác nhận danh sách lọc theo CustomerId và yêu cầu role Customer. ID detail phải
khớp ID đã yêu cầu. Các lượt detail được giới hạn bốn request đồng thời.

Mở shortcut/trang chọn không POST/PUT, không tạo gia hạn, không xác nhận nghĩa vụ,
không thanh toán. Cubit xử lý loading/empty/error, refresh/resume và tải lại khi quay
về; đổi phiên xóa danh sách và bỏ kết quả cũ. Sau khi chọn, các thao tác nghiệp vụ
tiếp tục thuộc màn hình/Cubit/repository hiện có.

Lịch sử bàn giao phản ánh các mốc từng thiết bị mà detail API cung cấp, không tự
dựng thêm biên bản hoặc log đầy đủ các lần thay thiết bị. Bản đồ giữ nguyên cờ
MAPBOX_ENABLED và cấu hình token; khi không bật vẫn xem được danh sách/địa chỉ.

## Khám phá và card

- Một CustomScrollView chứa tìm kiếm, danh mục kéo ngang, thương hiệu, kết quả và
  grid. Bàn phím không ép một Column cố định gây overflow; mở bộ lọc bỏ focus.
- Danh mục “Tất cả” và từng danh mục lấy từ CatalogRepository, selected theo
  ExploreState. Không lọc trên một trang dữ liệu cục bộ.
- Giữ các tiêu chí API hiện có: từ khóa, danh mục, thương hiệu và chi nhánh.
  ExploreCriteriaChanged phân biệt “không đổi” với “xóa bằng null”; đổi một bộ
  lọc không xóa bộ lọc khác. Đổi tiêu chí về page 1, reset load-more và bỏ phản hồi
  trễ. Retry giữ đúng tiêu chí; không thêm endpoint hay tham số tìm kiếm mới.
- Bottom sheet hiện có vẫn dùng lại, chỉ áp dụng sau khi người dùng xác nhận.
- ProductCard chia đều vùng ảnh/thông tin, ảnh contain không méo. Grid tính chiều
  cao ổn định theo chiều rộng và text scale; tên tối đa hai dòng ellipsis. Giá giữ
  chuỗi có sẵn, không tính lại tiền. Tên chi nhánh chỉ ánh xạ ID sang danh mục thật.
- Nhấn card/Chi tiết mở đúng ID; action chọn thuê nếu được sử dụng cũng dẫn đến
  chi tiết để dùng luồng chọn thuê hiện có, không giả lập thêm giỏ hàng thành công.

## Kiểm tra

- Dart format: đúng 22 file Dart thay đổi/thêm, không format toàn dự án.
- Flutter analyze --no-pub: 22 file liên quan, không có vấn đề.
- 40 test liên quan PASS qua các lượt chạy có chọn lọc:
  - explore_criteria_test: 3 ca (giữ/xóa filter, pagination/race, retry).
  - rental_activity_test: 14 ca (điều kiện, owned ID, lịch sử thật, đổi phiên,
    empty state và đích điều hướng bốn loại hoạt động).
  - home_explore_redesign_test: 21 ca (profile/fallback, 360/393/412dp, hai theme,
    3–2 shortcuts, carousel/drag/lifecycle/TickerMode/dispose, năm route, danh mục,
    tìm kiếm/filter, ảnh/card/text scale, keyboard, chi nhánh, MainLayout thật).
  - Chỉ hai ca Home/Explore trong snap_loading_integration_test, không chạy lại
    phần hợp đồng/thanh toán/thông báo không liên quan.
- Mọi API trong test dùng fake/adapter; adapter của MainLayout từ chối non-GET.
- PNG preview từ Flutter test dùng dữ liệu giả, Roboto và MaterialIcons trong SDK:
  `build/home_explore/home_with_navigation_393.png`,
  `build/home_explore/explore_with_navigation_393.png`,
  `build/home_explore/home_dark_393.png`. Đã xem trực quan để kiểm bố cục; test
  không chỉ dựa vào analyze. Capture đợi assets decode trước khi xuất ảnh.
- Chưa gọi API thật, build APK, flutter run hoặc cài ứng dụng lên Samsung.

## File thay đổi/thêm

Source:

- lib/app/router/app_router.dart
- lib/features/main/presentation/main_layout.dart
- lib/features/home/presentation/home_page.dart
- lib/features/home/presentation/widgets/home_header.dart
- lib/features/home/presentation/widgets/home_banner.dart
- lib/features/home/presentation/widgets/home_quick_actions.dart (mới)
- lib/features/home/presentation/widgets/home_search_bar.dart
- lib/features/home/presentation/widgets/category_list.dart
- lib/features/home/presentation/widgets/product_card.dart
- lib/features/home/domain/rental_activity.dart (mới)
- lib/features/home/data/rental_activity_repository.dart (mới)
- lib/features/home/bloc/rental_activity_cubit.dart (mới)
- lib/features/home/presentation/rental_activity_page.dart (mới)
- lib/features/branches/presentation/branch_directory_page.dart (mới)
- lib/features/explore/presentation/explore_page.dart
- lib/features/explore/bloc/explore_event.dart
- lib/features/explore/bloc/explore_bloc.dart

Test:

- test/helpers/home_explore_fakes.dart (mới)
- test/explore_criteria_test.dart (mới)
- test/rental_activity_test.dart (mới)
- test/home_explore_redesign_test.dart (mới)
- test/snap_loading_integration_test.dart (chỉ cập nhật kỳ vọng Home)

Không thêm package, không đổi assets/pubspec, không sửa backend, database, Docker,
VNPay, luồng thanh toán, eKYC/OCR/camera, PDF hoặc chữ ký. DevTools cá nhân giữ
nguyên. Các tệp cũ của HomeBloc/PopularProducts vẫn được giữ, không refactor/xóa rộng.

## Kiểm thử thủ công còn lại

Trên Samsung: xác nhận tên tài khoản thật, carousel/vuốt/quay lại app, keyboard và
thanh điều hướng hệ thống, đổi tab/Back/refresh, các tài khoản có và không có hợp
đồng đủ điều kiện. Mở từng lịch sử và đối chiếu mốc/serial/phụ lục với dữ liệu thật.
Kiểm thử bản đồ native, quyền vị trí, geocoding và mở chỉ đường khi cấu hình bật.
Test offline không xác nhận API/runtime, map native hoặc nghiệp vụ end-to-end.
