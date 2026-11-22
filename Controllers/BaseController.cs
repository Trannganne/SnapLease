using Microsoft.AspNetCore.Mvc;
using Microsoft.AspNetCore.Mvc.Filters;
using Microsoft.EntityFrameworkCore;
using System.Text.RegularExpressions;
using RentalCamera.Data;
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

        // Xác định chi nhánh của nhân viên (đọc mỗi request để admin đổi chi nhánh là có hiệu lực ngay)
        var accountId = HttpContext.Session.GetString("AccountId");
        var db = HttpContext.RequestServices.GetRequiredService<RentalCameraDbContext>();

        // Tài khoản bị khóa (Admin hoặc Nhân viên) mất quyền ngay, không chờ hết phiên đăng nhập
        var accountActive = !string.IsNullOrWhiteSpace(accountId) &&
            await db.TaiKhoan.AsNoTracking()
                .AnyAsync(x => x.MaTaiKhoan == accountId && x.TrangThai == "HOAT_DONG");
        if (!accountActive)
        {
            HttpContext.Session.Clear();
            context.Result = KhongCoQuyen("Tài khoản đã bị khóa hoặc không còn hiệu lực.");
            return;
        }

        var staff = string.IsNullOrWhiteSpace(accountId)
            ? null
            : await db.NhanVien.AsNoTracking()
                .Where(x => x.MaTaiKhoan == accountId && x.TrangThai == "HOAT_DONG")
                .Select(x => new { x.MaNhanVien, x.MaCuaHang })
                .FirstOrDefaultAsync();

        MaNhanVienDangNhap = staff?.MaNhanVien;

        if (!IsAdmin)
        {
            if (staff is null)
            {
                // Nhân viên nghỉ việc / chưa gắn hồ sơ: không cho vào trang quản trị
                HttpContext.Session.Clear();
                context.Result = KhongCoQuyen(
                    "Tài khoản nhân viên chưa được gắn chi nhánh hoặc đã nghỉ việc.");
                return;
            }
            MaCuaHangNhanVien = staff.MaCuaHang;
        }

        ViewBag.User = user;
        ViewBag.Role = role;
        ViewBag.IsAdmin = IsAdmin;
        ViewBag.MaCuaHangNhanVien = MaCuaHangNhanVien;

        await next();
    }

    protected virtual string[] GetAllowedRoles() => new[] { "ADMIN", "NHAN_VIEN" };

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
