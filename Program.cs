using System.Globalization;
using Microsoft.AspNetCore.Diagnostics;

// Số tiền hiển thị 1.000.000 như phía JavaScript. Dấu thập phân vẫn là "." để các ô nhập số và dữ liệu gửi lên không đổi.
var vanHoa = (CultureInfo)CultureInfo.GetCultureInfo("en-US").Clone();
vanHoa.NumberFormat.NumberGroupSeparator = ".";
vanHoa.NumberFormat.CurrencyGroupSeparator = ".";
CultureInfo.DefaultThreadCurrentCulture = vanHoa;
CultureInfo.DefaultThreadCurrentUICulture = vanHoa;

var builder = WebApplication.CreateBuilder(args);

// MVC. Các controller tự kiểm tra và báo lỗi tiếng Việt, nên tắt câu "The ... field is required" mặc định.
builder.Services.AddControllersWithViews(options =>
    options.SuppressImplicitRequiredAttributeForNonNullableReferenceTypes = true);

// API
builder.Services.AddHttpClient(
    "RentalCameraApi",
    client =>
    {
        client.BaseAddress = new Uri(
            builder.Configuration["ApiSettings:BaseUrl"]
            ?? "http://127.0.0.1:5003/"
        );
        // Backend mở qua ngrok bản miễn phí: thiếu header này ngrok trả trang cảnh báo thay vì gọi API.
        // Với địa chỉ khác (Tailscale, localhost) header bị bỏ qua, không ảnh hưởng.
        client.DefaultRequestHeaders.Add("ngrok-skip-browser-warning", "1");
    }
);

// Lớp gọi API dùng chung: web lấy và ghi dữ liệu qua API Backend bằng token người đăng nhập
builder.Services.AddHttpContextAccessor();
builder.Services.AddScoped<RentalCamera.Services.BackendApi>();
// Thông báo tức thời: nối hub SignalR của Backend thay cho trình duyệt rồi đẩy xuống trang qua Server-Sent Events
builder.Services.AddSingleton<RentalCamera.Services.ThongBaoTucThoi>();

// Session
builder.Services.AddSession(options =>
{
    options.IdleTimeout = TimeSpan.FromHours(2);
    options.Cookie.HttpOnly = true;
    options.Cookie.IsEssential = true;
});

var app = builder.Build();

// Xử lý lỗi
if (!app.Environment.IsDevelopment())
{
    app.UseExceptionHandler("/Loi/500");
    app.UseHsts();
}

// Trang lỗi chỉ dành cho người dùng mở trang; yêu cầu nền và tệp tĩnh giữ nguyên mã lỗi cho JavaScript xử lý
app.UseStatusCodePagesWithReExecute("/Loi/{0}");
app.Use((context, next) =>
{
    var dest = context.Request.Headers["Sec-Fetch-Dest"].ToString();
    if (dest is "empty" or "image" or "script" or "style" or "font")
    {
        var feature = context.Features.Get<IStatusCodePagesFeature>();
        if (feature != null) feature.Enabled = false;
    }
    return next();
});

// HTTPS
app.UseHttpsRedirection();

// QUAN TRỌNG:
// Cho phép sử dụng CSS, JavaScript, hình ảnh trong wwwroot
app.UseStaticFiles();

// Routing
app.UseRouting();

// Session
app.UseSession();

// Trang gốc và /Auth mở đăng nhập; các trang khác thiếu action thì vào Index (vd. /ThietBi)
app.MapControllerRoute(name: "goc", pattern: "", defaults: new { controller = "Auth", action = "Login" });
app.MapControllerRoute(name: "auth", pattern: "Auth/{action=Login}/{id?}", defaults: new { controller = "Auth" });
app.MapControllerRoute(
    name: "default",
    pattern: "{controller}/{action=Index}/{id?}"
);

app.Run();