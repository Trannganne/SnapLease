using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.Mvc.Filters;
using System.Text.RegularExpressions;
using RentalCamera.Services;
using RentalCamera.ViewModels;

namespace RentalCamera.Controllers;

/// <summary>
/// Controller gốc: kiểm tra đăng nhập, vai trò và xác định chi nhánh của nhân viên.
/// - ADMIN: thấy mọi chi nhánh (MaCuaHangNhanVien = null).
/// - NHAN_VIEN: chỉ thao tác trong chi nhánh của mình (MaCuaHangNhanVien = mã chi nhánh).
/// Quy tắc giống Backend (ApiAccess.StaffScopeAsync): nhân viên phải có hồ sơ NhanVien
/// đang HOAT_DONG, nếu không sẽ bị chặn.
/// </summary>
public abstract class BaseController : Controller
{
    /// <summary>true nếu tài khoản đang đăng nhập là ADMIN.</summary>
    protected bool IsAdmin { get; private set; }

    /// <summary>Mã chi nhánh của nhân viên; null nếu là ADMIN.</summary>
    protected string? MaCuaHangNhanVien { get; private set; }

    /// <summary>Mã nhân viên đang đăng nhập (null nếu ADMIN không có hồ sơ nhân viên).</summary>
    protected string? MaNhanVienDangNhap { get; private set; }

    public override async Task OnActionExecutionAsync(
        ActionExecutingContext context, ActionExecutionDelegate next)
    {
        var user = HttpContext.Session.GetString("User");
        var role = HttpContext.Session.GetString("Role")?.Trim().ToUpperInvariant();

        // Chưa đăng nhập
        if (string.IsNullOrEmpty(user))
        {
            context.Result = YeuCauDangNhapLai(null);
            return;
        }

        // Token Backend hết hạn: mọi thao tác gọi API sẽ lỗi, nên yêu cầu đăng nhập lại ngay
        if (long.TryParse(HttpContext.Session.GetString("TokenExpiresAt"), out var expiresAt) &&
            DateTimeOffset.UtcNow.ToUnixTimeSeconds() >= expiresAt)
        {
            HttpContext.Session.Clear();
            context.Result = YeuCauDangNhapLai("Phiên đăng nhập đã hết hạn. Vui lòng đăng nhập lại.");
            return;
        }

        // Kiểm tra vai trò theo controller
        if (string.IsNullOrWhiteSpace(role) ||
            !GetAllowedRoles().Contains(role, StringComparer.OrdinalIgnoreCase))
        {
            context.Result = KhongCoQuyen("Bạn không có quyền truy cập chức năng này.");
            return;
        }

        IsAdmin = role == "ADMIN";

        // Kiểm tra lại tài khoản qua API /api/auth/me (không đọc CSDL). Backend từ chối token khi tài khoản
        // bị khóa, nhân viên nghỉ việc hoặc vừa đổi mật khẩu, nên người đó mất quyền ngay.
        // Kết quả được nhớ 60 giây để mỗi lần mở trang không phải gọi lại.
        var staff = await KiemTraPhienAsync();
        if (staff == null)
        {
            HttpContext.Session.Clear();
            context.Result = YeuCauDangNhapLai("Tài khoản đã bị khóa, đổi mật khẩu hoặc phiên đăng nhập hết hạn. Vui lòng đăng nhập lại.");
            return;
        }
        if (staff.Value.LoiKetNoi != null)
        {
            context.Result = LoiHeThong(staff.Value.LoiKetNoi);
            return;
        }

        MaNhanVienDangNhap = staff.Value.MaNhanVien;

        if (!IsAdmin)
        {
            if (string.IsNullOrWhiteSpace(staff.Value.MaCuaHang))
            {
                // Nhân viên nghỉ việc / chưa gắn hồ sơ: không cho vào trang quản trị
                HttpContext.Session.Clear();
                context.Result = KhongCoQuyen(
                    "Tài khoản nhân viên chưa được gắn chi nhánh hoặc đã nghỉ việc.");
                return;
            }
            MaCuaHangNhanVien = staff.Value.MaCuaHang;
        }

        ViewBag.User = user;
        ViewBag.Role = role;
        ViewBag.IsAdmin = IsAdmin;
        ViewBag.MaCuaHangNhanVien = MaCuaHangNhanVien;

        await next();
    }

    protected virtual string[] GetAllowedRoles() => new[] { "ADMIN", "NHAN_VIEN" };

    /// <summary>Lớp gọi API Backend bằng token của người đang đăng nhập.</summary>
    protected BackendApi Api => HttpContext.RequestServices.GetRequiredService<BackendApi>();

    private sealed record ThongTinToi(string? MaTaiKhoan, string? VaiTro, string? MaNhanVien, string? MaCuaHang);

    /// <summary>null = phiên không còn hiệu lực; LoiKetNoi khác null = không gọi được Backend.</summary>
    private async Task<(string? MaNhanVien, string? MaCuaHang, string? LoiKetNoi)?> KiemTraPhienAsync()
    {
        var s = HttpContext.Session;
        if (long.TryParse(s.GetString("MeLuc"), out var luc) &&
            DateTimeOffset.UtcNow.ToUnixTimeSeconds() - luc < 60)
            return (s.GetString("MaNhanVien"), s.GetString("MaCuaHang"), null);
        try
        {
            var me = await Api.GetAsync<ThongTinToi>("api/auth/me");
            if (!string.Equals(me.VaiTro, s.GetString("Role"), StringComparison.OrdinalIgnoreCase)) return null;
            s.SetString("MaNhanVien", me.MaNhanVien ?? "");
            s.SetString("MaCuaHang", me.MaCuaHang ?? "");
            s.SetString("MeLuc", DateTimeOffset.UtcNow.ToUnixTimeSeconds().ToString());
            return (me.MaNhanVien, me.MaCuaHang, null);
        }
        catch (ApiException ex) when (ex.HetPhien || ex.Status == System.Net.HttpStatusCode.Forbidden)
        {
            return null;
        }
        catch (ApiException ex)
        {
            return (null, null, ex.Message);
        }
    }

    /// <summary>Danh sách chi nhánh qua API: Admin thấy mọi chi nhánh, nhân viên chỉ chi nhánh của mình.</summary>
    protected async Task<List<RentalCamera.Models.CuaHang>> LayChiNhanhAsync()
    {
        if (IsAdmin)
            return (await Api.GetAsync<List<ApiDto.CuaHangApi>>("api/cua-hang/quan-ly"))
                .Select(x => x.ToEntity()).ToList();
        if (string.IsNullOrWhiteSpace(MaCuaHangNhanVien)) return new();
        var mine = await Api.GetAsync<ApiDto.CuaHangApi>($"api/cua-hang/{Uri.EscapeDataString(MaCuaHangNhanVien)}");
        return new() { mine.ToEntity() };
    }

    /// <summary>Trang báo lỗi khi không gọi được Backend (máy chủ tắt, ngrok ngắt...).</summary>
    protected IActionResult LoiHeThong(string message)
    {
        if (Request.Headers["Sec-Fetch-Dest"] == "empty") return StatusCode(503, message);
        var view = View("~/Views/Shared/Loi.cshtml", new LoiVM(503, message));
        view.StatusCode = 503;
        return view;
    }

    /// <summary>Xử lý chung lỗi API khi mở trang: hết phiên thì về đăng nhập, còn lại hiện trang lỗi.</summary>
    protected IActionResult LoiApi(ApiException ex)
    {
        if (ex.HetPhien)
        {
            HttpContext.Session.Clear();
            return YeuCauDangNhapLai("Phiên đăng nhập đã hết hạn. Vui lòng đăng nhập lại.");
        }
        if (ex.Status == System.Net.HttpStatusCode.Forbidden) return KhongCoQuyen(ex.Message);
        if (ex.Status == System.Net.HttpStatusCode.NotFound) return NotFound();
        return LoiHeThong(ex.Message);
    }

    /// <summary>Trang thường chuyển về đăng nhập; yêu cầu nền (fetch) nhận 401 để JavaScript báo lỗi đúng.</summary>
    private IActionResult YeuCauDangNhapLai(string? message)
    {
        if (Request.Headers["Sec-Fetch-Dest"] == "empty")
            return Unauthorized(new { loi = message ?? "Phiên đăng nhập đã hết hạn. Vui lòng đăng nhập lại." });

        if (message != null) TempData["Error"] = message;
        return RedirectToAction("Login", "Auth");
    }

    /// <summary>Tính phân trang và đưa vào ViewBag cho partial _PhanTrang.</summary>
    protected PhanTrangVM TaoPhanTrang(int trang, int tong, int kichThuoc = 20)
    {
        var soTrang = Math.Max(1, (int)Math.Ceiling(tong / (double)kichThuoc));
        var vm = new PhanTrangVM { Trang = Math.Clamp(trang, 1, soTrang), KichThuoc = kichThuoc, Tong = tong, SoTrang = soTrang };
        ViewBag.PhanTrang = vm;
        return vm;
    }

    /// <summary>Email để trống được coi là hợp lệ (trường không bắt buộc).</summary>
    protected static bool EmailHopLe(string? email) =>
        string.IsNullOrWhiteSpace(email) ||
        Regex.IsMatch(email.Trim(), @"^[^@\s]+@[^@\s]+\.[^@\s]+$");

    protected static bool SoDienThoaiHopLe(string? soDienThoai) =>
        !string.IsNullOrWhiteSpace(soDienThoai) &&
        Regex.IsMatch(soDienThoai.Trim(), @"^\+?[0-9][0-9 .\-]{7,14}$");

    /// <summary>ADMIN được mọi chi nhánh; nhân viên chỉ được chi nhánh của mình.</summary>
    protected bool DuocThaoTacChiNhanh(string? maCuaHang) =>
        IsAdmin || (!string.IsNullOrEmpty(maCuaHang) && maCuaHang == MaCuaHangNhanVien);

    /// <summary>Trả 403 thống nhất cho các thao tác ngoài quyền.</summary>
    protected IActionResult KhongCoQuyen(string message = "Bạn không có quyền thực hiện thao tác này.")
    {
        // Yêu cầu nền nhận chữ để JavaScript báo lỗi; người dùng mở trang thì thấy trang lỗi đầy đủ
        if (Request.Headers["Sec-Fetch-Dest"] == "empty") return StatusCode(403, message);
        var view = View("~/Views/Shared/Loi.cshtml", new LoiVM(403, message));
        view.StatusCode = 403;
        return view;
    }
}
