# SnapLease – Hướng dẫn chạy Web quản trị

Đây là trang web dành cho **Admin và nhân viên chi nhánh** của SnapLease (cửa hàng cho thuê máy ảnh). Bản này đã **cài sẵn kết nối tới server** của nhóm, nên bạn không cần cài cơ sở dữ liệu hay backend trên máy mình.

Làm lần lượt 4 bước dưới đây là chạy được.

---

## Bước 1. Cài 2 phần mềm (chỉ làm một lần)

**1) .NET SDK 8**

- Tải tại: https://dotnet.microsoft.com/download/dotnet/8.0
- Ở cột **SDK**, chọn bản **Windows – x64 Installer**, tải về rồi bấm cài như phần mềm bình thường.
- Lưu ý: phải chọn **SDK**, không chọn "Runtime".

**2) Tailscale**

- Tải tại: https://tailscale.com/download
- Cài xong, mở Tailscale và **đăng nhập**.
- **Quan trọng:** server của nhóm chỉ vào được qua Tailscale. Hãy nhắn người quản lý server **mời hoặc chia sẻ máy server** (`desktop-6vepq83`) cho tài khoản Tailscale của bạn. Chưa được chia sẻ thì web mở lên nhưng không đăng nhập được.

---

## Bước 2. Giải nén

- Bấm chuột phải vào file `SnapLease_MVC_server.zip` → **Extract All…** (Giải nén tất cả) → **Extract**.
- Mở thư mục vừa giải nén, vào thư mục **`SnapLease_MVC`**. Bạn sẽ thấy các file `CHAY-WEB.bat`, `CHAY-WEB-CO-LINK.bat`, `README.md`…

---

## Bước 3. Chạy web

- Kiểm tra biểu tượng **Tailscale** ở góc phải thanh Taskbar đang ở trạng thái **Connected**.
- **Bấm đúp vào file `CHAY-WEB.bat`.**
- Một cửa sổ màu đen hiện ra và tự kiểm tra 3 thứ: .NET, Tailscale, kết nối server. Thấy đủ 3 dòng `[OK]` là đạt.
- **Lần đầu chạy sẽ mất 1–2 phút** vì máy tự tải thư viện (cần có Internet). Các lần sau nhanh hơn.
- Khi chạy xong, trình duyệt **tự mở** trang http://localhost:5001.

> **Giữ cửa sổ đen đó mở** trong suốt lúc dùng web. Đóng cửa sổ đó là web tắt.

Nếu Windows hiện cảnh báo xanh "Windows protected your PC": bấm **More info** → **Run anyway**.

---

## Bước 4. Đăng nhập

Mở http://localhost:5001 (nếu trình duyệt chưa tự mở) và đăng nhập bằng tài khoản Admin hoặc nhân viên do nhóm cấp.

> Web đang dùng **dữ liệu thật của server nhóm**. Thao tác gì cũng được lưu thẳng lên server, nên cẩn thận khi tạo, sửa, xóa.

---

## Muốn người khác mở web bằng link

Dùng khi muốn gửi một đường link cho người khác (ví dụ thầy cô, bạn bè, điện thoại dùng 4G) mở web mà **họ không cần cài gì**.

1. **Bấm đúp vào `CHAY-WEB-CO-LINK.bat`** (thay cho `CHAY-WEB.bat`).
2. Cửa sổ đen sẽ in ra link dạng:

   ```
   https://ten-may-cua-ban.xxxx.ts.net
   ```

   Gửi link này cho người cần xem.
3. **Lần đầu bật link:**
   - Tailscale có thể in ra một đường dẫn `https://login.tailscale.com/...`. Copy đường dẫn đó, mở bằng trình duyệt, bấm **cho phép (Enable)**, rồi bấm đúp lại `CHAY-WEB-CO-LINK.bat`.
   - Link cần chờ khoảng **3–5 phút** mới mở được từ máy khác.

**Link chỉ hoạt động khi:** máy bạn đang bật, cửa sổ đen đang mở và Tailscale đang Connected.

**Tắt link khi xong việc:** bấm đúp vào **`TAT-LINK.bat`**.

> Ai có link cũng vào được trang đăng nhập. Đừng đăng link kèm tài khoản, mật khẩu ở nơi công khai.

---

## Gặp lỗi thì làm gì

| Bạn thấy | Cách xử lý |
|---|---|
| `LỖI: Chưa cài .NET` hoặc `chưa có .NET SDK 8` | Làm lại Bước 1 phần .NET, nhớ chọn **SDK**. Cài xong bấm đúp lại file `.bat` |
| `LỖI: Chưa cài Tailscale` / `Tailscale chưa kết nối` | Mở Tailscale, đăng nhập, chờ hiện **Connected** rồi chạy lại |
| `LỖI: Không kết nối được CSDL server` | Bạn chưa được chia sẻ máy server, hoặc máy server đang tắt. Nhắn người quản lý server |
| Trang đăng nhập báo không kết nối được máy chủ | Như dòng trên |
| Đăng nhập báo thử quá nhiều lần | Chờ khoảng 1 phút rồi thử lại |
| Cửa sổ báo `address already in use` | Web đang chạy ở một cửa sổ khác. Đóng cửa sổ cũ rồi chạy lại |
| Link báo lỗi 502 | Cửa sổ đen đã bị đóng. Bấm đúp lại `CHAY-WEB-CO-LINK.bat` |
| Link không mở được sau khi vừa bật | Chờ thêm vài phút, link mới cần thời gian để có hiệu lực |
| Giao diện bị vỡ, thiếu màu | Nhấn `Ctrl + Shift + R` trên trình duyệt |

Các dòng chữ vàng `warning` hoặc `Failed to determine the https port` trong cửa sổ đen là **bình thường**, không cần làm gì.

---

## Dành cho người lập trình

### Các file chạy

| File | Tác dụng |
|---|---|
| `CHAY-WEB.bat` | Kiểm tra máy rồi chạy web ở http://localhost:5001 |
| `CHAY-WEB-CO-LINK.bat` | Như trên, kèm bật link Tailscale Funnel |
| `TAT-LINK.bat` | Tắt link (`tailscale funnel reset`) |
| `chay-web.ps1` | Script mà các file `.bat` gọi. Tham số: `-Link`, `-Port 5002` |

Chạy bằng lệnh thay vì bấm đúp, tại thư mục chứa `RentalCamera.csproj`:

```powershell
dotnet run --urls http://localhost:5001
```

### Cấu hình server

Nằm trong `appsettings.json`:

| Khóa | Giá trị |
|---|---|
| `ApiSettings:BaseUrl` | `https://desktop-6vepq83.tail395f37.ts.net/` |
| `ConnectionStrings:RentalCameraConnection` | SQL Server `100.117.159.33,14330`, CSDL `RentalCameraDb30_Test` |

Cả API và CSDL đều ở địa chỉ Tailscale `100.117.159.33`, nên máy chạy web bắt buộc phải ở trong mạng Tailscale có máy server.

### Cấu trúc thư mục

| Thư mục | Nội dung |
|---|---|
| `Controllers/` | Xử lý từng màn hình: hợp đồng (`DonThue`), lịch thuê, thiết bị, bảo trì, phí phạt, chi nhánh, nhân viên, khách hàng, báo cáo, thông báo… |
| `Services/` | Nghiệp vụ phía web: thông báo cho nhân viên, kiểm tra bàn giao, bảo trì định kỳ, doanh thu… |
| `Data/`, `Models/` | `DbContext` và các bảng CSDL |
| `ViewModels/` | Dữ liệu truyền sang giao diện |
| `Views/` | Giao diện Razor (`.cshtml`) |
| `wwwroot/` | CSS, JavaScript, hình ảnh |
| `App_Data/` | Dữ liệu web tự lưu, **không** nằm trong CSDL |

### Dữ liệu trong `App_Data`

Một số dữ liệu web tự lưu thành tệp trên máy, không nằm trên server: ảnh báo hỏng (`bao-tri/`), lịch sử bảo trì (`bao-tri-lich-su/`), phản hồi đánh giá (`phan-hoi-danh-gia/`), tin nhắn gửi khách (`tin-nhan-khach/`). Khi chuyển web sang máy khác hãy chép kèm thư mục này, mất thư mục là mất các dữ liệu trên.

### Bảo mật

`appsettings.json` chứa mật khẩu kết nối CSDL server. Chỉ gửi gói này cho thành viên trong nhóm, không đăng lên Git công khai hay nơi công cộng.
