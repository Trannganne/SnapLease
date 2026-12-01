using Microsoft.AspNetCore.Mvc;
using RentalCamera.Services;

namespace RentalCamera.Controllers;

/// <summary>Nhật ký thao tác hệ thống do Backend ghi tự động; đọc qua GET /api/he-thong/nhat-ky (chỉ Admin).</summary>
public class NhatKyController : BaseController
{
    protected override string[] GetAllowedRoles() => new[] { "ADMIN" };

    public sealed class NhatKyApi
    {
        public string MaNhatKy { get; set; } = "";
        public string? MaTaiKhoan { get; set; }
        public string? VaiTro { get; set; }
        public string HanhDong { get; set; } = "";
        public string DuongDan { get; set; } = "";
        public string? DoiTuong { get; set; }
        public string? MaDoiTuong { get; set; }
        public string? MaCuaHang { get; set; }
        public int TrangThaiHttp { get; set; }
        public DateTime ThoiGian { get; set; }
    }

    public async Task<IActionResult> Index(string? hanhDong, DateTime? tuNgay, DateTime? denNgay, int trang = 1)
    {
        var url = $"api/he-thong/nhat-ky?trang={Math.Max(1, trang)}&kichThuocTrang=50";
        if (hanhDong is "POST" or "PUT" or "PATCH" or "DELETE") url += "&hanhDong=" + hanhDong;
        if (tuNgay.HasValue) url += $"&tuNgay={tuNgay:yyyy-MM-dd}";
        if (denNgay.HasValue) url += $"&denNgay={denNgay:yyyy-MM-dd}";
        try
        {
            var page = await Api.GetAsync<BackendApi.TrangDuLieu<NhatKyApi>>(url);
            TaoPhanTrang(page.Trang, page.TongSo, 50);
            ViewBag.HanhDong = hanhDong;
            ViewBag.TuNgay = tuNgay?.ToString("yyyy-MM-dd");
            ViewBag.DenNgay = denNgay?.ToString("yyyy-MM-dd");
            return View(page.DuLieu);
        }
        catch (ApiException ex) { return LoiApi(ex); }
    }
}
