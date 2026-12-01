using System.Net;
using Microsoft.AspNetCore.Mvc;
using RentalCamera.Models;
using RentalCamera.Services;

namespace RentalCamera.Controllers;

public class CaiDatController : BaseController
{
    /// <summary>
    /// Hồ sơ tài khoản đang đăng nhập. Admin đọc hồ sơ nhân viên qua /api/nhan-vien/{id};
    /// Backend chưa có API cho nhân viên tự xem hồ sơ nên nhân viên chỉ thấy mã và chi nhánh.
    /// </summary>
    public async Task<IActionResult> Index()
    {
        var maNv = MaNhanVienDangNhap;
        if (string.IsNullOrWhiteSpace(maNv)) return View((NhanVien?)null);
        if (IsAdmin)
        {
            try
            {
                var nv = await Api.TimAsync<ApiDto.NhanVienApi>($"api/nhan-vien/{Uri.EscapeDataString(maNv)}");
                if (nv != null) return View(nv.ToEntity());
            }
            catch (ApiException ex) when (ex.HetPhien) { return LoiApi(ex); }
            catch (ApiException) { }
        }
        ViewBag.HoSoRutGon = true;
        return View(new NhanVien { MaNhanVien = maNv, MaCuaHang = MaCuaHangNhanVien ?? "", TrangThai = "HOAT_DONG" });
    }

    /// <summary>
    /// Người đang đăng nhập (Admin hoặc nhân viên) tự đổi mật khẩu, phải nhập đúng mật khẩu hiện tại.
    /// Đổi xong Backend vô hiệu phiên cũ, nên web đăng xuất và yêu cầu đăng nhập lại bằng mật khẩu mới.
    /// </summary>
    [HttpPost, ValidateAntiForgeryToken]
    public async Task<IActionResult> DoiMatKhau(string? matKhauCu, string? matKhauMoi, string? xacNhanMatKhau)
    {
        if (string.IsNullOrEmpty(matKhauCu) || string.IsNullOrEmpty(matKhauMoi) || string.IsNullOrEmpty(xacNhanMatKhau))
            return Loi("Vui lòng nhập đủ mật khẩu hiện tại, mật khẩu mới và xác nhận.");
        if (matKhauMoi != xacNhanMatKhau)
            return Loi("Mật khẩu xác nhận không khớp với mật khẩu mới.");
        if (matKhauMoi == matKhauCu)
            return Loi("Mật khẩu mới phải khác mật khẩu hiện tại.");
        if (!MatKhauHopLe(matKhauMoi))
            return Loi(QuyTacMatKhau);

        var (ok, loi, status) = await Api.GuiAsync(HttpMethod.Put, "api/auth/doi-mat-khau",
            new { MatKhauCu = matKhauCu, MatKhauMoi = matKhauMoi });
        if (ok)
        {
            HttpContext.Session.Clear();
            TempData["Ok"] = "Đã đổi mật khẩu. Vui lòng đăng nhập lại bằng mật khẩu mới.";
            return RedirectToAction("Login", "Auth");
        }
        if (status == HttpStatusCode.Unauthorized)
        {
            HttpContext.Session.Clear();
            TempData["Error"] = "Phiên đăng nhập đã hết hạn. Vui lòng đăng nhập lại rồi đổi mật khẩu.";
            return RedirectToAction("Login", "Auth");
        }
        if (status == HttpStatusCode.NotFound)
            return Loi("Hệ thống đang kết nối chưa hỗ trợ đổi mật khẩu. Mật khẩu chưa được thay đổi.");
        return Loi(loi);
    }

    /// <summary>Giống PasswordPolicy của Backend để báo lỗi ngay, không cần gửi đi.</summary>
    public const string QuyTacMatKhau =
        "Mật khẩu phải có 8–128 ký tự, gồm chữ hoa, chữ thường, chữ số và ký tự đặc biệt.";

    private static bool MatKhauHopLe(string p) =>
        p.Length is >= 8 and <= 128 &&
        p.Any(char.IsUpper) && p.Any(char.IsLower) && p.Any(char.IsDigit) &&
        p.Any(c => !char.IsLetterOrDigit(c) && !char.IsWhiteSpace(c));

    private IActionResult Loi(string thongBao)
    {
        TempData["Error"] = thongBao;
        return Redirect(Url.Action(nameof(Index))! + "#doi-mat-khau");
    }
}
