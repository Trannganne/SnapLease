# Đăng nhập Google trên Android

## Phạm vi và luồng

- Nút có sẵn trên màn hình đăng nhập được nối vào `LoginBloc` và `AuthRepository`.
- Google credential chỉ dùng để đăng nhập Firebase Authentication của app mặc định đã khởi tạo trong `main.dart`. Chỉ **Firebase ID token** từ `FirebaseAuth` user được gửi đến `POST /api/auth/google`.
- Request đầu tiên luôn là `{"idToken":"<firebase-id-token>","soDienThoai":null}`. Chỉ HTTP 400 với `PHONE_REQUIRED_FOR_GOOGLE_SIGNUP` mở form số điện thoại. Người dùng phải xác nhận số gồm 9–15 chữ số trước mỗi request tiếp theo; HTTP 409 `PHONE_ALREADY_USED` giữ số đã nhập và cho sửa.
- Hủy chọn tài khoản hoặc hủy form không tạo phiên SnapLease. Không tự retry POST khi lỗi mạng, timeout, HTTP 503 hay lỗi khác.
- Phiên Google/Firebase được đăng xuất trước khi chọn tài khoản và trong `finally` ngay sau khi lấy Firebase ID token, kể cả khi hủy/lỗi. Không dùng đăng nhập im lặng hoặc listener Firebase để tạo phiên SnapLease. Firebase ID token chỉ nằm trong bộ nhớ repository khi chờ xác nhận số, được xóa khi kết thúc/hủy/đóng trang. Không lưu token này trong `TokenStorage`.
- Chỉ `accessToken` của backend đi qua luồng lưu phiên/ghi nhớ đăng nhập, router và FCM hiện có. Các điều kiện hồ sơ, eKYC và quyền truy cập giữ nguyên.

## Dependency

Máy triển khai đang có Flutter 3.38.6 / Dart 3.10.7. Bổ sung đúng `firebase_auth: 7.0.0` (phù hợp `firebase_core: 5.0.0`) và `google_sign_in: 7.2.0`. Lockfile chỉ thêm hai package cùng dependency bắc cầu, không nâng các package hiện có.

## Cấu hình đã đọc và phần cần đồng đội xác nhận

| Mục | Kết quả kiểm tra local / việc cần làm |
| --- | --- |
| Firebase app | `main.dart` đã gọi `Firebase.initializeApp()`; tái sử dụng app này. |
| Firebase project | `android/app/google-services.json` hiện thuộc `snaplease-b1256`. Nhờ đồng đội xác nhận `FIREBASE_PROJECT_ID` và Firebase Admin ở backend dùng đúng project này. Chưa xác minh backend đang chạy. |
| Android package | Gradle `applicationId`/`namespace` và JSON đều là `vn.rentcam.rentcam`. |
| Gradle | Đã áp dụng Google Services plugin; minSdk ít nhất 24. Không thay Gradle, manifest hoặc cấu hình Android. |
| Google provider | Không thể xác nhận từ file local. Nhờ người quản lý Firebase bật Google trong Authentication → Sign-in method của đúng project. |
| SHA-1 debug | Chưa xác minh đã đăng ký. Cần SHA-1 của **khóa debug trên chính máy sẽ chạy Flutter** cho package trên; không lấy SHA của máy đồng đội hay khóa release để thay thế. |
| OAuth / JSON | JSON hiện có danh sách `oauth_client` trống. Nhờ đồng đội đăng ký đúng SHA-1, cấu hình Google provider/OAuth rồi tải lại `google-services.json` cho Android app này. Cần cấu hình OAuth Android đúng package/SHA và Web OAuth client (`client_type: 3`) để plugin lấy `default_web_client_id`. Chưa thay JSON hoặc đoán client ID. |
| Backend | Đồng đội xác nhận tại `https://desktop-6vepq83.tail395f37.ts.net` đã triển khai `POST /api/auth/google`, bật `GOOGLE_LOGIN_ENABLED=true` và `GOOGLE_LOGIN_LIVE_API_APPROVED=true`, cấu hình Firebase Admin riêng trên server. Không đưa Admin JSON vào mobile. |

Đọc SHA-1 trên máy chạy Flutter (chỉ đọc chứng chỉ, không tạo hoặc thay khóa):

```powershell
keytool -list -v -alias androiddebugkey -keystore "$env:USERPROFILE\.android\debug.keystore"
```

Nhập mật khẩu debug keystore khi được hỏi (mặc định Android là `android`). Nếu máy dùng khóa debug riêng, đọc đúng keystore được cấu hình. Không chia sẻ file keystore/private key.

Tài liệu cấu hình: [Firebase Google Authentication](https://firebase.google.com/docs/auth/flutter/federated-auth#google), [google_sign_in Android](https://pub.dev/packages/google_sign_in_android#integration).

Giới hạn SDK Android: một số lỗi cấu hình có thể được Credential Manager trả về như thao tác `canceled`; plugin không phân biệt được với người dùng hủy thật. Nếu chọn xong tài khoản nhưng quay về màn hình đăng nhập mà không có lỗi, kiểm tra package/SHA/OAuth theo checklist trên; không suy ra API hoặc DB có lỗi.

Hợp đồng backend được đối chiếu **chỉ đọc** tại commit `0c74f73`: `Docs/API_XAC_THUC.md` và `RentalCamera.Api/Auth/AuthEndpoints.cs` trên GitHub. Bản `backend33-updated` local hiện chưa có endpoint này; chưa suy ra trạng thái triển khai từ source.

## Chạy và kiểm tra

Kết quả đã chạy: **86/86 mock test đạt**, gồm 26 test Google và các hồi quy lưu phiên/router, FCM, khôi phục mật khẩu, liên hệ. `flutter analyze` trên source/test liên quan báo `No issues found`; `git diff --check` đạt. Widget test có mô phỏng màn hình 320 px và bàn phím; badge trong header dùng chung được cho xuống dòng khi thiếu chỗ.

Tại `D:\KhoaLuan\schema30-trial\rentcam`, sau khi hoàn tất cấu hình trên:

```powershell
flutter run --no-pub --dart-define=BASE_URL=https://desktop-6vepq83.tail395f37.ts.net
```

Nếu có nhiều thiết bị, thêm `-d <device-id>`. Không thay cơ chế `BASE_URL`, không yêu cầu ADB reverse/localhost. Không uninstall, clear data hoặc `flutter clean`.

Mock test (không liên hệ Firebase, Google, API thật hoặc DB chung):

```powershell
flutter test --no-pub test/google_login_test.dart test/remember_login_test.dart test/login_push_deadlock_test.dart test/password_recovery_test.dart test/contact_details_test.dart
flutter analyze --no-pub lib/features/auth/data lib/features/auth/login lib/features/auth/shared test/google_login_test.dart test/login_push_deadlock_test.dart
```

Người dùng tự kiểm tra trên Android: chọn/hủy tài khoản; đăng nhập tài khoản đã có; Google mới → hủy nhập số; số đã dùng → sửa và xác nhận; ghi nhớ đăng nhập; đăng xuất rồi chọn tài khoản khác; trạng thái hồ sơ/eKYC và FCM. Mock chỉ xác nhận cách gọi và xử lý trong app, không chứng minh đăng nhập provider thật, gửi push thật hay backend đã sẵn sàng.

Không thực hiện build APK/AAB, `flutter run`, API thật, tạo tài khoản DB chung, sửa Firebase Console/backend/DB/Docker, commit hoặc push trong lần tích hợp này.

## File thay đổi

- Mới: `lib/features/auth/data/google_auth_service.dart`, `test/google_login_test.dart`, `GOOGLE_LOGIN_ANDROID.md`.
- Sửa: `lib/features/auth/data/auth_repository.dart`; `lib/features/auth/login/bloc/login_bloc.dart`, `login_event.dart`, `login_state.dart`; `lib/features/auth/login/presentation/login_page.dart`; `lib/features/auth/shared/auth_validation.dart`, `widgets/auth_header_widget.dart`; `test/login_push_deadlock_test.dart`; `pubspec.yaml`, `pubspec.lock`.
- Tái sử dụng component/header/nút hiện có và thêm form số điện thoại ngay trong `LoginView`. Không tạo Bloc hoặc route mới. `ApiClient`, `TokenStorage`, router, FCM và điều kiện hồ sơ/eKYC được tái sử dụng.
- Thay đổi local có sẵn trong `android/app/src/main/AndroidManifest.xml` (nhãn SnapLease) được giữ nguyên, không thuộc bản tích hợp này.
