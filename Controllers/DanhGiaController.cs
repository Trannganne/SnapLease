using Microsoft.AspNetCore.Mvc;
using Microsoft.EntityFrameworkCore;
using RentalCamera.Data;
using RentalCamera.Models;
using RentalCamera.Services;

namespace RentalCamera.Controllers;

/// <summary>
/// Cửa hàng trả lời đánh giá của khách. Admin trả lời mọi đánh giá, nhân viên chỉ đánh giá của chi nhánh mình.
/// Không có trang riêng: form nằm ở tab Đánh giá của Danh mục và của Chi tiết chi nhánh.
/// </summary>
public class DanhGiaController : BaseController
{
    private readonly RentalCameraDbContext _db;
    private readonly IWebHostEnvironment _env;

    public DanhGiaController(RentalCameraDbContext db, IWebHostEnvironment env)
    {
        _db = db;
        _env = env;
    }

    [HttpPost, ValidateAntiForgeryToken]
    public async Task<IActionResult> TraLoi(string id, string? noiDung, string? returnUrl)
    {
        var danhGia = await TimDanhGia(id);
        if (danhGia is null) return Ve(returnUrl, "Không tìm thấy đánh giá.", false);
        if (!DuocThaoTacChiNhanh(danhGia.MaCuaHang)) return KhongCoQuyen("Bạn chỉ được trả lời đánh giá của chi nhánh mình.");

        var text = noiDung?.Trim() ?? "";
        if (text.Length == 0) return Ve(returnUrl, "Vui lòng nhập nội dung trả lời.", false);
        if (text.Length > PhanHoiDanhGiaStore.DoDaiToiDa)
            return Ve(returnUrl, $"Nội dung trả lời không được vượt quá {PhanHoiDanhGiaStore.DoDaiToiDa} ký tự.", false);

        var accountId = HttpContext.Session.GetString("AccountId") ?? "";
        var nguoiTraLoi = MaNhanVienDangNhap is null
            ? "Quản trị viên"
            : await _db.NhanVien.AsNoTracking().Where(x => x.MaNhanVien == MaNhanVienDangNhap).Select(x => x.HoTen).FirstOrDefaultAsync() ?? "Nhân viên";

        PhanHoiDanhGia phanHoi;
        bool lanDau;
        try
        {
            (phanHoi, lanDau) = PhanHoiDanhGiaStore.Luu(_env.ContentRootPath, danhGia.MaDanhGia, text, nguoiTraLoi, accountId);
        }
        catch (IOException)
        {
            return Ve(returnUrl, "Không lưu được câu trả lời. Vui lòng thử lại.", false);
        }

        await GuiThongBaoChoKhach(danhGia, phanHoi, lanDau);
        return Ve(returnUrl, lanDau ? "Đã trả lời đánh giá và gửi thông báo cho khách." : "Đã cập nhật câu trả lời.", true);
    }

    [HttpPost, ValidateAntiForgeryToken]
    public async Task<IActionResult> XoaTraLoi(string id, string? returnUrl)
    {
        var danhGia = await TimDanhGia(id);
        if (danhGia is null) return Ve(returnUrl, "Không tìm thấy đánh giá.", false);
        if (!DuocThaoTacChiNhanh(danhGia.MaCuaHang)) return KhongCoQuyen("Bạn chỉ được thao tác đánh giá của chi nhánh mình.");
        return PhanHoiDanhGiaStore.Xoa(_env.ContentRootPath, danhGia.MaDanhGia)
            ? Ve(returnUrl, "Đã xóa câu trả lời.", true)
            : Ve(returnUrl, "Đánh giá này chưa có câu trả lời.", false);
    }

    private sealed record ThongTinDanhGia(string MaDanhGia, string MaCuaHang, string TenCuaHang, string MaTaiKhoanKhach, string TenDongMay, string MaHopDong);

    private Task<ThongTinDanhGia?> TimDanhGia(string id) =>
        (from dg in _db.DanhGia.AsNoTracking()
         join ct in _db.ChiTietHopDong.AsNoTracking() on dg.MaChiTietHopDong equals ct.MaChiTietHopDong
         join hd in _db.HopDong.AsNoTracking() on ct.MaHopDong equals hd.MaHopDong
         join ch in _db.CuaHang.AsNoTracking() on hd.MaCuaHang equals ch.MaCuaHang
         join kh in _db.KhachThue.AsNoTracking() on dg.MaKhachThue equals kh.MaKhachThue
         join tb in _db.ThietBi.AsNoTracking() on ct.MaThietBi equals tb.MaThietBi
         join dm in _db.DongMay.AsNoTracking() on tb.MaDongMay equals dm.MaDongMay
         where dg.MaDanhGia == id
         select new ThongTinDanhGia(dg.MaDanhGia, hd.MaCuaHang, ch.TenCuaHang, kh.MaTaiKhoan, dm.TenDongMay, hd.MaHopDong))
        .FirstOrDefaultAsync();

    /// <summary>
    /// Khách chỉ xem được câu trả lời qua thông báo trong ứng dụng, vì API đánh giá không trả về câu trả lời.
    /// Mỗi lần trả lời hoặc sửa tạo một thông báo riêng (EventKey có mốc thời gian).
    /// </summary>
    private async Task GuiThongBaoChoKhach(ThongTinDanhGia dg, PhanHoiDanhGia ph, bool lanDau)
    {
        var moc = (ph.SuaLuc ?? ph.TraLoiLuc).ToString("yyyyMMddHHmmssfff");
        var noiDung = ph.NoiDung.Length > 300 ? ph.NoiDung[..300] + "…" : ph.NoiDung;
        _db.ThongBao.Add(new ThongBao
        {
            MaThongBao = "TB" + Guid.NewGuid().ToString("N")[..18].ToUpperInvariant(),
            MaTaiKhoan = dg.MaTaiKhoanKhach,
            Loai = "DANH_GIA",
            TieuDe = lanDau ? $"{dg.TenCuaHang} đã trả lời đánh giá của bạn" : $"{dg.TenCuaHang} đã cập nhật câu trả lời",
            NoiDung = $"Về {dg.TenDongMay} (hợp đồng {dg.MaHopDong}): {noiDung}",
            ThoiGianGui = DateTime.Now,
            DaDoc = false,
            EventKey = $"web:REVIEW_REPLIED:{dg.MaDanhGia}:{moc}",
            EventCode = "REVIEW_REPLIED",
            TargetType = "DANH_GIA",
            TargetId = dg.MaDanhGia
        });
        try { await _db.SaveChangesAsync(); }
        catch (DbUpdateException)
        {
            // Câu trả lời đã lưu; chỉ thiếu thông báo cho khách
            TempData["Error"] = "Đã lưu câu trả lời nhưng chưa gửi được thông báo cho khách.";
        }
    }

    private IActionResult Ve(string? returnUrl, string thongBao, bool ok)
    {
        TempData[ok ? "Ok" : "Error"] = thongBao;
        if (!string.IsNullOrWhiteSpace(returnUrl) && Url.IsLocalUrl(returnUrl)) return LocalRedirect(returnUrl);
        return RedirectToAction("Index", "Home");
    }
}
