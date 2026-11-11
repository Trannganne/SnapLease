# SNAPLEASE MOBILE – HƯỚNG DẪN CÀI ĐẶT VÀ SỬ DỤNG

**Dự án:** SnapLease – Hệ thống quản lý và đặt thuê thiết bị máy ảnh trực tuyến  
**Thành phần:** Ứng dụng khách hàng `rentcam` (Flutter/Dart)  
**Nền tảng trong tài liệu:** Windows 10/11 và Android (máy ảo hoặc điện thoại thật)

> **Dành cho hội đồng và người tiếp nhận mã nguồn.** Tài liệu hướng dẫn từ lúc nhận thư mục dự án đến khi mở được ứng dụng và kiểm tra các chức năng. Không cần cài SQL Server trên máy chạy Flutter **nếu** đã được cấp một Backend API đang hoạt động và có thể truy cập. Mọi địa chỉ dịch vụ và tài khoản thử nghiệm phải do nhóm xác nhận trước khi bàn giao.

## 1. Đọc nhanh: cần chuẩn bị những gì?

Để chạy và dùng được **các chức năng trực tuyến** của SnapLease, cần đủ những điều kiện sau:

| Thành phần | Bắt buộc? | Ghi chú |
|---|---|---|
| Toàn bộ mã nguồn `rentcam/` | Có | Không chỉ nhận file README hay một vài file Dart. |
| Flutter SDK, Android SDK và công cụ build Android | Có | Máy tính cần hoàn thành kiểm tra bằng `flutter doctor`. |
| Máy ảo Android hoặc điện thoại Android | Có | Dùng một trong hai cách. |
| Backend API đang hoạt động, kèm `BASE_URL` có thể truy cập | Có, để dùng dữ liệu thực | Flutter gọi API; **không** kết nối trực tiếp SQL Server. |
| Internet hoặc kết nối mạng phù hợp | Có, để gọi Backend trực tuyến | Với một số địa chỉ Tailscale, người nhận còn cần được cấp quyền truy cập mạng. |
| Mapbox **public** access token (`pk...`) | Chỉ khi cần chức năng bản đồ | Có thể chạy với `MAPBOX_ENABLED=false` để kiểm tra các chức năng khác. |
| Cấu hình Firebase Android tương ứng | Khi dự án yêu cầu Firebase/FCM | Cần cho thông báo đẩy; tệp cấu hình phải đúng ứng dụng/dự án Firebase. |
| Tài khoản khách hàng thử nghiệm | Khi kiểm tra luồng đăng nhập/thuê | Nhận từ nhóm phát triển, không công khai mật khẩu trong README. |

**Quan trọng:** Tài liệu này không thể tự cung cấp quyền truy cập Backend, tài khoản thử nghiệm, token Mapbox hoặc cấu hình Firebase. Nếu thiếu các thông tin đó, hãy liên hệ nhóm trước khi đánh giá những chức năng phụ thuộc dịch vụ ngoài.

## 2. Cài đặt môi trường trên Windows

### 2.1. Cài các công cụ

1. Cài **Flutter SDK** và thêm thư mục `flutter\bin` vào biến môi trường `PATH`. Hướng dẫn chính thức: https://docs.flutter.dev/get-started/install/windows/mobile.
2. Cài **Android Studio**, trong đó có **Android SDK**, **Android SDK Platform-Tools**, **Android SDK Command-line Tools** và một **Android Emulator** nếu dùng máy ảo.
3. Dùng **JDK 17** theo môi trường phát triển của nhóm. Khi Gradle yêu cầu phiên bản khác, kiểm tra cấu hình Android của mã nguồn nhận được trước khi đổi JDK.
4. Cài **VS Code** hoặc dùng **Android Studio** để mở dự án. Cài Git nếu nhận mã nguồn qua repository.

Theo README được bàn giao, dự án yêu cầu **Dart `>=3.7.0 <4.0.0`**. Flutter đi kèm Dart SDK, vì vậy cần chọn bản Flutter cung cấp Dart đáp ứng điều kiện trong `pubspec.yaml`; không tự ý nâng cấp toàn bộ dependencies khi chưa cần thiết.

### 2.2. Kiểm tra công cụ

Mở **Windows PowerShell** (hoặc Terminal trong Android Studio) và chạy:

```powershell
flutter --version
flutter doctor -v
flutter doctor --android-licenses
```

Ở bước chấp nhận giấy phép Android, làm theo hướng dẫn và nhập `y` khi được hỏi. Xử lý các lỗi **Android toolchain** hoặc **Android Studio** được `flutter doctor` báo trước khi tiếp tục. Lỗi công cụ cho các nền tảng không sử dụng (chẳng hạn iOS trên Windows) không nhất thiết ngăn chạy Android.

> Nếu PowerShell báo `flutter is not recognized`, hãy kiểm tra lại `PATH`, đóng rồi mở Terminal mới và chạy lại `flutter --version`.

## 3. Nhận và mở đúng mã nguồn Flutter

Nhóm cần bàn giao **nguyên thư mục Flutter** `rentcam`, ví dụ:

```text
rentcam/
├── android/
├── assets/
├── lib/
│   └── main.dart
├── test/
├── pubspec.yaml
├── pubspec.lock
└── README.md
```

Đây là cấu trúc minh họa, không phải danh sách đầy đủ. Giữ lại các tệp cấu hình đi kèm dự án (đặc biệt cấu hình Android/Firebase nếu ứng dụng cần). Không cần đóng gói thư mục `build/`, `.dart_tool/` hay file APK để **chạy từ mã nguồn**.

**Lưu ý về GitHub:** Repository https://github.com/Trannganne/SnapLease với nhánh `feature/backend-schema33-handoff` là nguồn **Backend Schema33**, không được mặc định xem là nơi chứa ứng dụng Flutter `rentcam`. Nếu nhận mã nguồn bằng Git, hãy dùng **đúng repository hoặc gói ZIP Flutter mà nhóm cung cấp**.

Giải nén/mở thư mục mã nguồn tại vị trí bạn muốn, ví dụ `D:\SnapLease\rentcam`, rồi chạy:

```powershell
cd "D:\SnapLease\rentcam"
flutter pub get
```

Phải chạy lệnh trong **thư mục có `pubspec.yaml`**. Nếu thư mục thực tế khác, thay đường dẫn cho phù hợp. Không bắt buộc đặt đúng đường dẫn máy phát triển của nhóm (`D:\KhoaLuan\schema30-trial\rentcam`).

Để kiểm tra tĩnh mã nguồn (khuyến nghị, không thay thế kiểm thử khi chạy):

```powershell
flutter analyze
```

Nếu báo lỗi, đọc nội dung lỗi thực tế trước khi tự nâng cấp SDK hoặc dependencies.

## 4. Cấu hình Backend API – điều kiện quan trọng nhất

SnapLease Mobile kết nối đến **Backend ASP.NET Core qua REST API**. Ứng dụng **không** truy cập trực tiếp cơ sở dữ liệu SQL Server.

Backend được chỉ định bằng tham số `--dart-define=BASE_URL=...` khi chạy Flutter. Ví dụ **địa chỉ thử nghiệm đã được nhóm sử dụng**:

```text
https://desktop-6vepq83.tail395f37.ts.net
```

**Đây là địa chỉ ví dụ từ môi trường phát triển, không được bảo đảm sẽ luôn hoạt động hoặc cho phép người bên ngoài truy cập.** Nếu người nhận không truy cập được, cần được cung cấp địa chỉ mới hoặc quyền mạng phù hợp; đổi Flutter SDK hay chạy lại `flutter pub get` sẽ không giải quyết lỗi Backend không truy cập được.

### 4.1. Kiểm tra từ máy tính

Mở trình duyệt và thử truy cập một trong các địa chỉ **nếu Backend có cung cấp**:

- `https://desktop-6vepq83.tail395f37.ts.net/api/health`
- `https://desktop-6vepq83.tail395f37.ts.net/swagger`

Có thể dùng PowerShell:

```powershell
$baseUrl = 'https://desktop-6vepq83.tail395f37.ts.net'
Invoke-WebRequest -Uri "$baseUrl/api/health" -UseBasicParsing -TimeoutSec 15
```

Trạng thái thành công phụ thuộc endpoint có tồn tại hay không. Nếu `/api/health` trả 404 nhưng Backend có endpoint khác hoạt động, cần đối chiếu tài liệu Backend thay vì kết luận hệ thống sập. Nếu bị timeout, lỗi TLS, lỗi DNS hoặc không có quyền truy cập Tailscale, hãy trao đổi với người phụ trách Backend.

### 4.2. Chọn đúng URL theo cách kết nối

| Môi trường | `BASE_URL` ví dụ | Điều kiện |
|---|---|---|
| Backend HTTPS qua mạng | `https://<ten-mien-backend>` | Thiết bị Android truy cập được địa chỉ đó. |
| Android Emulator gọi Backend local trên máy tính | `http://10.0.2.2:5003` | Backend phục vụ ở cổng 5003 trên máy tính host. |
| Điện thoại Android qua USB + ADB reverse | `http://127.0.0.1:5003` | Đã chạy `adb reverse tcp:5003 tcp:5003` và Backend ở cổng 5003. |

Các địa chỉ `localhost`/`127.0.0.1` bên trong **Android Emulator** chỉ chính máy ảo, **không phải** máy tính Windows. Vì thế khi gọi Backend local từ Android Emulator thông thường phải dùng `10.0.2.2`.

Địa chỉ HTTP không mã hóa còn phụ thuộc cấu hình **Android cleartext traffic** của dự án. Nếu bị Android chặn, ưu tiên Backend HTTPS hoặc cấu hình mạng phù hợp; không tùy tiện tắt bảo vệ mạng.

## 5. Chạy nhanh trên Android Emulator (khuyến nghị khi chấm/bảo vệ)

### Bước 1 – Tạo hoặc mở máy ảo

Trong Android Studio, chọn **Tools → Device Manager**, tạo máy ảo Android (nếu chưa có) và bấm **Start**. Máy ảo có thể cần tải system image lần đầu. Nếu muốn thử thông báo FCM, ưu tiên system image hỗ trợ **Google Play services**.

Kiểm tra máy ảo đã được Flutter nhận diện:

```powershell
flutter devices
```

Ví dụ ID thiết bị là `emulator-5554`. Nếu ID khác, dùng ID thực tế được liệt kê.

### Bước 2 – Mở PowerShell tại thư mục Flutter

```powershell
cd "D:\SnapLease\rentcam"
```

### Bước 3 – Chạy ứng dụng (chưa bật Mapbox)

Sao chép và chạy các lệnh sau **trong cùng một cửa sổ PowerShell**:

```powershell
$baseUrl = 'https://desktop-6vepq83.tail395f37.ts.net'
$deviceId = 'emulator-5554'

flutter run -d $deviceId -t lib/main.dart --dart-define="BASE_URL=$baseUrl" --dart-define=MAPBOX_ENABLED=false
```

Thay `$baseUrl` bằng Backend được cấp nếu khác ví dụ; thay `$deviceId` bằng mã trong `flutter devices` nếu cần. Nếu Backend không truy cập được, ứng dụng có thể mở nhưng các màn hình lấy dữ liệu trực tuyến sẽ không sử dụng được.

**Kết quả mong đợi:** Flutter biên dịch bản debug, cài đặt ứng dụng SnapLease và mở ứng dụng trên máy ảo. Lần build đầu có thể lâu hơn vì Gradle cần thiết lập môi trường.

## 6. Bật và sử dụng Mapbox (tùy chọn)

Một số màn hình bản đồ/địa điểm dùng Mapbox. Người nhận cần **Mapbox Public Access Token**, thường bắt đầu bằng `pk.`. **Không** sử dụng secret token `sk.` trong Flutter hoặc trong `--dart-define`.

Nếu cần kiểm tra bản đồ, mở PowerShell cùng thư mục dự án:

```powershell
$baseUrl = 'https://desktop-6vepq83.tail395f37.ts.net'
$deviceId = 'emulator-5554'
$secureToken = Read-Host 'Nhap Mapbox public token (pk...)' -AsSecureString
$mapboxToken = [System.Net.NetworkCredential]::new('', $secureToken).Password

flutter run -d $deviceId -t lib/main.dart --dart-define="BASE_URL=$baseUrl" --dart-define=MAPBOX_ENABLED=true --dart-define="MAPBOX_ACCESS_TOKEN=$mapboxToken"
```

- Nhập **token thật được nhóm cấp**, không nhập nguyên chuỗi `<TOKEN>` hay `pk...` mẫu.
- Kiểm tra quyền sử dụng và giới hạn token nếu bản đồ vẫn trống.
- Token public được **đưa vào ứng dụng khi build**, không phải cơ chế bảo vệ secret. Không truyền mật khẩu, khóa riêng tư hoặc Firebase Admin credentials qua `--dart-define`.
- Nếu không có token, sử dụng lệnh mục 5 để chạy khi **tắt Mapbox**.

## 7. Chạy trên điện thoại Android thật

### 7.1. Chuẩn bị điện thoại

1. Mở **Cài đặt → Thông tin điện thoại → Thông tin phần mềm** (tên mục có thể khác theo hãng).
2. Nhấn khoảng **7 lần** vào **Số hiệu bản tạo (Build number)** để bật **Tùy chọn nhà phát triển**.
3. Bật **Gỡ lỗi USB (USB debugging)**.
4. Kết nối điện thoại và máy tính bằng cáp có hỗ trợ truyền dữ liệu.
5. Chấp nhận thông báo **Cho phép gỡ lỗi USB** trên điện thoại.

Kiểm tra trong PowerShell:

```powershell
adb devices
flutter devices
```

Thiết bị cần xuất hiện ở trạng thái `device`. Nếu `unauthorized`, mở khóa điện thoại và cấp quyền. Ví dụ nhóm từng dùng ID `R5GL66JBAEA`, **nhưng trên máy người nhận ID sẽ khác**.

### 7.2. Chạy với Backend HTTPS

```powershell
cd "D:\SnapLease\rentcam"
$baseUrl = 'https://desktop-6vepq83.tail395f37.ts.net'
$deviceId = 'THAY_BANG_ID_DIEN_THOAI_TRONG_FLUTTER_DEVICES'

flutter run -d $deviceId -t lib/main.dart --dart-define="BASE_URL=$baseUrl" --dart-define=MAPBOX_ENABLED=false
```

Nếu dùng Mapbox, áp dụng cách nhập token ở mục 6 với đúng `$deviceId` của điện thoại. **Không cần `adb reverse` khi điện thoại dùng Backend HTTPS từ xa.**

### 7.3. Chỉ khi Backend chạy local trên máy tính: dùng ADB reverse

Giả sử Backend đang chạy tại `http://127.0.0.1:5003` trên Windows:

```powershell
$deviceId = 'THAY_BANG_ID_DIEN_THOAI_TRONG_ADB_DEVICES'
adb -s $deviceId reverse tcp:5003 tcp:5003

flutter run -d $deviceId -t lib/main.dart --dart-define=BASE_URL=http://127.0.0.1:5003 --dart-define=MAPBOX_ENABLED=false
```

Cách này **không áp dụng cho Android Emulator** (Emulator dùng `10.0.2.2` để gọi host) và không có tác dụng nếu Backend tại cổng 5003 chưa chạy. Kết nối HTTP có thể cần cấu hình Android network security phù hợp như mục 4.

## 8. Firebase và thông báo đẩy

SnapLease có tích hợp **Firebase Cloud Messaging (FCM)**. Để kiểm tra chức năng nhận thông báo, cần:

1. Tệp cấu hình Firebase Android **đúng dự án và đúng application ID**; nếu mã nguồn yêu cầu `google-services.json`, đặt đúng vị trí cấu hình Android của dự án (thông thường là `android/app/google-services.json`).
2. Backend được cấu hình FCM hợp lệ; dịch vụ gửi thông báo/worker hoạt động.
3. Máy ảo/điện thoại có Internet và hỗ trợ các dịch vụ Google cần thiết.
4. Ứng dụng được cấp quyền thông báo theo phiên bản Android và tài khoản thử nghiệm đã đăng ký nhận thông báo hợp lệ.

Nếu không có cấu hình Firebase đúng, hãy đề nghị nhóm cấp cấu hình Android phù hợp. **Không** dùng Firebase Admin service account JSON ở ứng dụng di động. Việc app khởi động thành công **không chứng minh** thông báo đẩy đang hoạt động; cần thử một thông báo thực tế.

> Nếu dự án yêu cầu cấu hình Firebase ở thời điểm biên dịch, thiếu tệp cấu hình có thể làm build thất bại dù bạn chỉ muốn chạy màn hình cơ bản.

## 9. Hướng dẫn sử dụng và kiểm tra chức năng

Sau khi đã chạy được ứng dụng **và xác nhận Backend hoạt động**, dùng **tài khoản kiểm thử do nhóm cung cấp**. Lộ trình tham khảo:

| Bước | Thao tác trên Mobile | Kết quả cần kiểm tra |
|---|---|---|
| 1 | Mở **Trang chủ** và **Khám phá** | Hiển thị danh sách thiết bị từ Backend. |
| 2 | Tìm kiếm, lọc, mở **Chi tiết thiết bị** | Có thông tin dòng máy, hình ảnh, chi nhánh và giá tương ứng. |
| 3 | Mở **Chọn thời gian thuê** | Chọn ngày, giờ nhận/trả; ứng dụng kiểm tra khả dụng theo khoảng thời gian và chi nhánh. |
| 4 | Thêm thiết bị vào **Giỏ hàng** và tiếp tục | Hiển thị mặt hàng, thời gian thuê và tạm tính phù hợp. |
| 5 | Đăng nhập/đăng ký và hoàn thành xác minh theo yêu cầu | Tài khoản/giấy tờ được xử lý theo luồng được Backend hỗ trợ. |
| 6 | Xác nhận đặt thuê, xem và ký hợp đồng qua OTP | Theo dõi trạng thái hợp đồng, bước ký và thông báo kết quả. |
| 7 | Thực hiện thanh toán **trong môi trường thử nghiệm được chỉ định** | Kiểm tra kết quả thành công/thất bại/đang xử lý mà không phát sinh thanh toán ngoài ý muốn. |
| 8 | Xem **Đơn thuê/Hợp đồng của tôi** | Kiểm tra trạng thái, lịch sử và thông tin hợp đồng. |
| 9 | Kiểm tra chức năng **gia hạn/hủy/nhận thông báo/đánh giá** khi đủ điều kiện | Giao diện hiển thị đúng nghiệp vụ và quyền của tài khoản. |

Các nghiệp vụ **bàn giao, hoàn trả, phí phát sinh, quyết toán** có thể cần sự phối hợp của nhân viên trên **website quản trị**, vì đó không phải toàn bộ là thao tác của khách hàng trên Mobile. Chức năng chatbot AI, OTP, eKYC/OCR, thanh toán VNPay, push notification và bản đồ cũng phụ thuộc vào Backend và dịch vụ ngoài.

**Không sử dụng thẻ/ngân hàng thật, giấy tờ cá nhân thật hoặc sửa dữ liệu thuê chung chỉ để chạy thử**, trừ khi nhóm phụ trách môi trường đã hướng dẫn và cho phép.

## 10. Các lệnh thường dùng

Trong Terminal đang chạy `flutter run`:

```text
r   Hot Reload (nạp lại thay đổi giao diện/code hỗ trợ hot reload)
R   Hot Restart (khởi động lại trạng thái ứng dụng)
q   Dừng phiên flutter run
```

Các lệnh dùng tại thư mục có `pubspec.yaml`:

```powershell
flutter devices            # Danh sách máy ảo/điện thoại
flutter doctor -v          # Kiểm tra công cụ
flutter pub get            # Tải dependencies theo pubspec
flutter analyze            # Phân tích tĩnh
flutter test               # Chạy bộ kiểm thử của dự án
```

**Không cần tạo APK để chạy thử từ mã nguồn.** `flutter run` là cách nên dùng khi trình diễn trên máy đã cài Flutter.

### Tùy chọn: tạo APK để cài riêng trên điện thoại

Nếu đã kiểm tra cấu hình build Release, Firebase và BASE_URL, có thể tạo APK:

```powershell
cd "D:\SnapLease\rentcam"
$baseUrl = 'https://desktop-6vepq83.tail395f37.ts.net'
flutter build apk --release --dart-define="BASE_URL=$baseUrl" --dart-define=MAPBOX_ENABLED=false
```

Khi build thành công, file thường ở `build/app/outputs/flutter-apk/app-release.apk`. Bản Release phải có cấu hình ký ứng dụng phù hợp cho mục đích phân phối. **APK không chứa Backend hoặc cơ sở dữ liệu**; người cài vẫn cần truy cập Backend và các dịch vụ tương ứng. Nếu cần Mapbox, dùng cấu hình Mapbox như mục 6 ngay khi build.

## 11. Xử lý sự cố thường gặp

| Triệu chứng | Cách kiểm tra trước tiên |
|---|---|
| `flutter` không được nhận diện | Kiểm tra Flutter SDK và `PATH`, mở lại PowerShell. |
| `flutter doctor` báo Android toolchain lỗi | Kiểm tra Android SDK/Command-line Tools, giấy phép Android, JDK. |
| `No devices found` | Khởi động máy ảo trong Device Manager; hoặc kiểm tra USB debugging bằng `adb devices`. |
| `unauthorized` trong `adb devices` | Mở khóa điện thoại và cho phép USB debugging. |
| `pubspec.yaml not found` | Đang đứng sai thư mục; `cd` vào thư mục `rentcam/`. |
| Lỗi tải package khi `flutter pub get` | Kiểm tra Internet/proxy; không tự chạy `flutter pub upgrade` để sửa mò. |
| Build lỗi Gradle/Java | Đọc lỗi cụ thể, đối chiếu JDK và Android SDK; không xóa cache hàng loạt khi chưa xác định nguyên nhân. |
| App mở nhưng không có danh sách thiết bị | Kiểm tra `BASE_URL`, trạng thái API, Internet và quyền truy cập Tailscale. |
| Backend HTTPS truy cập được trên PC nhưng không được trên điện thoại | Kiểm tra điện thoại có truy cập được host HTTPS hay không; quyền mạng trên PC không luôn đồng nghĩa quyền trên điện thoại. |
| Dùng localhost trên Emulator không kết nối | Thay địa chỉ Backend host bằng `10.0.2.2:<port>` nếu Backend chạy trên PC. |
| HTTP local bị Android chặn | Kiểm tra cấu hình cleartext/network security; ưu tiên HTTPS. |
| Mapbox trống | Kiểm tra `MAPBOX_ENABLED`, token public hợp lệ, quyền token và Internet. |
| Không nhận thông báo | Kiểm tra cấu hình Firebase, Google Play services, quyền thông báo, đăng ký thiết bị, Backend worker. |
| Đăng nhập không được | Kiểm tra tài khoản có thuộc DB đang kết nối, trạng thái tài khoản, `BASE_URL`; đăng nhập lại khi đổi môi trường. |
| Hợp đồng/giỏ hàng/khả dụng trả lỗi | Ghi nhận thao tác, endpoint, mã HTTP và phản hồi Backend; không mặc định lỗi thuộc Flutter. |

**Nếu cần hỗ trợ:** gửi ảnh lỗi và phần log **đã che token/mật khẩu/OTP/thông tin giấy tờ**; cho biết thiết bị đang dùng, URL Backend (không gồm thông tin xác thực) và bước tái hiện lỗi.

## 12. Lưu ý an toàn khi bàn giao

- Không đưa mật khẩu, OTP, Bearer token, khóa bí mật Mapbox hoặc Firebase Admin credentials vào README, Git hoặc ảnh chụp gửi công khai.
- Không sao chép dữ liệu CCCD, thanh toán hoặc thông tin cá nhân thật vào môi trường thử nghiệm không được phép.
- Không tự chạy migration/reset DB chung, xóa hợp đồng/hold hoặc triển khai lại Backend chỉ để kiểm tra Mobile.
- Nếu dùng Backend chung, các thao tác đặt thuê, thanh toán thử và quản lý hợp đồng có thể **ghi dữ liệu thật của môi trường đó**; cần tài khoản và phạm vi kiểm thử được cấp.
- Nếu đóng gói mã nguồn, kiểm tra không bỏ sót file mới chưa được Git theo dõi (`??`), đặc biệt file Dart, Kotlin, Android resource và test; đồng thời loại bỏ tệp chứa khóa bí mật.

## 13. Checklist trước khi bàn giao cho hội đồng

- [ ] Nhận được **toàn bộ** thư mục Flutter `rentcam/` cùng `pubspec.yaml`, `pubspec.lock` và các assets/config cần thiết.
- [ ] Máy tính cài Flutter, Android Studio/SDK; `flutter doctor` không còn lỗi cản trở Android.
- [ ] `flutter pub get` thành công.
- [ ] `flutter devices` nhận đúng máy ảo hoặc điện thoại.
- [ ] Được cấp **BASE_URL đang hoạt động** và đã thử truy cập từ **thiết bị Android**.
- [ ] Có tài khoản kiểm thử và chỉ dẫn phạm vi thao tác.
- [ ] Có Mapbox public token nếu sẽ trình diễn bản đồ.
- [ ] Có cấu hình Firebase Android đúng nếu mã nguồn yêu cầu/định trình diễn thông báo.
- [ ] `flutter run` cài đặt và mở SnapLease thành công.
- [ ] Trang Khám phá tải được dữ liệu; đăng nhập và các luồng cần trình diễn đã được thử trước.

## 14. Tài liệu Backend và hỗ trợ

Backend Schema33 được quản lý tại:

- Repository: https://github.com/Trannganne/SnapLease
- Nhánh nguồn: `feature/backend-schema33-handoff`
- Tài liệu tham khảo trong repository Backend:
  - `Docs/SCHEMA33_HANDOFF.md`
  - `Docs/SCHEMA33_API_CHANGES.md`
  - `Database/Schema33/README.md`

**Backend và Mobile là hai thành phần riêng.** Nhận source Backend không thay thế việc nhận source Flutter. Nếu không có URL Backend dùng được hoặc quyền truy cập cần thiết, người nhận có thể cài và build Mobile nhưng **không thể bảo đảm trải nghiệm đầy đủ chức năng đặt thuê, hợp đồng, thanh toán và thông báo**.

---

**Tóm tắt lệnh ngắn nhất để chạy trên máy ảo (khi đã cài SDK, đã nhận đầy đủ source và đã có Backend truy cập được):**

```powershell
cd "D:\SnapLease\rentcam"
flutter pub get
flutter devices
$baseUrl = 'https://desktop-6vepq83.tail395f37.ts.net' # Thay bằng URL Backend nhóm cấp nếu khác
flutter run -d emulator-5554 -t lib/main.dart --dart-define="BASE_URL=$baseUrl" --dart-define=MAPBOX_ENABLED=false
```

*Thay `D:\SnapLease\rentcam`, `emulator-5554` và `BASE_URL` theo máy/môi trường thực tế. Hướng dẫn này được biên soạn từ README do nhóm cung cấp; trước khi bàn giao chính thức, nhóm cần chạy thử nguyên bộ mã nguồn trên một máy khác để xác nhận cấu hình Android, Firebase và dịch vụ ngoài thực tế.*
