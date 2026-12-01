using System.Text.Json;
using Microsoft.AspNetCore.Mvc;
using RentalCamera.Services;

namespace RentalCamera.Controllers;

/// <summary>
/// Chat khách hàng – cửa hàng, dữ liệu hoàn toàn qua API /api/tin-nhan của Backend:
/// - Nhân viên chỉ thấy và trả lời khách thuộc chi nhánh mình (có hợp đồng hoặc giữ chỗ tại chi nhánh).
/// - Admin thấy và trả lời khách ở mọi chi nhánh; tin của Admin không gắn chi nhánh.
/// Mở từ nút chat trên thanh đầu trang (không có mục ở cột menu bên trái).
/// </summary>
public class TinNhanController : BaseController
{
    public async Task<IActionResult> Index(string? khach)
    {
        try
        {
            ViewBag.ChiNhanh = (await LayChiNhanhAsync()).ToDictionary(x => x.MaCuaHang, x => x.TenCuaHang);
            // Tên người trả lời: chỉ Admin đọc được danh sách nhân viên
            ViewBag.NhanVien = IsAdmin
                ? (await Api.GetAsync<BackendApi.TrangDuLieu<ApiDto.NhanVienApi>>("api/nhan-vien?kichThuocTrang=100")).DuLieu
                    .GroupBy(x => x.MaTaiKhoan).ToDictionary(g => g.Key, g => g.First().HoTen)
                : new Dictionary<string, string>();
        }
        catch (ApiException ex) { return LoiApi(ex); }
        ViewBag.KhachChon = khach;
        ViewBag.MaTaiKhoan = HttpContext.Session.GetString("AccountId");
        return View();
    }

    private ContentResult Json((int Status, string Json) r) =>
        new() { Content = r.Json, ContentType = "application/json; charset=utf-8", StatusCode = r.Status };

    /// <summary>Danh sách hội thoại: GET /api/tin-nhan/hoi-thoai.</summary>
    [HttpGet]
    public async Task<IActionResult> HoiThoai(string? q, string? maCuaHang)
    {
        var loc = new List<string>();
        if (!string.IsNullOrWhiteSpace(q)) loc.Add("q=" + Uri.EscapeDataString(q.Trim()));
        // Lọc chi nhánh chỉ dành cho Admin (nhân viên luôn bị Backend giới hạn trong chi nhánh mình)
        if (IsAdmin && !string.IsNullOrWhiteSpace(maCuaHang)) loc.Add("maCuaHang=" + Uri.EscapeDataString(maCuaHang.Trim()));
        return Json(await Api.ChuyenTiepAsync(HttpMethod.Get, "api/tin-nhan/hoi-thoai" + (loc.Count > 0 ? "?" + string.Join("&", loc) : "")));
    }

    /// <summary>50 tin gần nhất (hoặc trước một mốc): GET /api/tin-nhan/khach/{id}.</summary>
    [HttpGet]
    public async Task<IActionResult> Khach(string id, DateTime? truoc) =>
        Json(await Api.ChuyenTiepAsync(HttpMethod.Get,
            $"api/tin-nhan/khach/{Uri.EscapeDataString(id)}" + (truoc.HasValue ? "?truoc=" + Uri.EscapeDataString(truoc.Value.ToUniversalTime().ToString("o")) : "")));

    public sealed record GuiTinNhanRequest(string? NoiDung);

    /// <summary>Gửi tin: POST /api/tin-nhan/khach/{id}. Backend kiểm tra độ dài và chặn thông tin nhạy cảm.</summary>
    [HttpPost, ValidateAntiForgeryToken]
    public async Task<IActionResult> Gui(string id, [FromBody] GuiTinNhanRequest request) =>
        Json(await Api.ChuyenTiepAsync(HttpMethod.Post, $"api/tin-nhan/khach/{Uri.EscapeDataString(id)}", new { NoiDung = request.NoiDung ?? "" }));

    /// <summary>Đánh dấu tin của khách đã đọc: PUT /api/tin-nhan/khach/{id}/da-doc.</summary>
    [HttpPost, ValidateAntiForgeryToken]
    public async Task<IActionResult> DaDoc(string id) =>
        Json(await Api.ChuyenTiepAsync(HttpMethod.Put, $"api/tin-nhan/khach/{Uri.EscapeDataString(id)}/da-doc"));

    /// <summary>Tổng số tin khách gửi chưa đọc, cho số trên nút chat ở thanh đầu trang.</summary>
    [HttpGet]
    public async Task<IActionResult> SoChuaDoc()
    {
        var r = await Api.ChuyenTiepAsync(HttpMethod.Get, "api/tin-nhan/hoi-thoai");
        if (r.Status != 200) return StatusCode(r.Status);
        using var doc = JsonDocument.Parse(r.Json);
        var tong = doc.RootElement.ValueKind == JsonValueKind.Array
            ? doc.RootElement.EnumerateArray().Sum(x => x.TryGetProperty("soChuaDoc", out var s) && s.TryGetInt32(out var n) ? n : 0)
            : 0;
        return new JsonResult(new { soChuaDoc = tong });
    }
}
