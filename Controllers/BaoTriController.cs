using System.Net.Http.Headers;
using System.Net.Http.Json;
using System.Text.Json;
using Microsoft.AspNetCore.Mvc;
using Microsoft.EntityFrameworkCore;
using RentalCamera.Data;
using RentalCamera.Services;

namespace RentalCamera.Controllers;

public class BaoTriController : BaseController
{
    private const int SoAnhToiDa = 10;

    private readonly RentalCameraDbContext _db;
    private readonly IHttpClientFactory _clients;
    private readonly IWebHostEnvironment _environment;

    public BaoTriController(RentalCameraDbContext db, IHttpClientFactory clients, IWebHostEnvironment environment)
    {
        _db = db;
        _clients = clients;
        _environment = environment;
    }

    public async Task<IActionResult> Index()
    {
        // PHÂN QUYỀN: nhân viên chỉ thấy thiết bị của chi nhánh mình
        var devices = _db.ThietBi.AsNoTracking().Include(x => x.DongMay).AsQueryable();
        if (!IsAdmin)
        {
            var store = MaCuaHangNhanVien;
            devices = devices.Where(x => x.MaCuaHang == store);
        }

        var allDevices = await devices.OrderBy(x => x.MaThietBi).ToListAsync();
        ViewBag.AllDevices = allDevices;

        // Máy đủ số lần cho thuê nhưng chưa ở trạng thái bảo trì (ví dụ trả máy trước khi có quy tắc này)
        var counts = await BaoTriDinhKy.DemSoLanThueAsync(_db, _environment.ContentRootPath,
            allDevices.Select(x => x.MaThietBi).ToList());
        ViewBag.SoLanThue = counts;
        ViewBag.DenHan = allDevices
            .Where(x => x.TrangThai is "SAN_SANG" or "DU_PHONG" &&
                        counts.GetValueOrDefault(x.MaThietBi) >= BaoTriDinhKy.SoLanThueToiDa)
            .ToList();

        // Lịch sử phiếu bảo trì (API đã giới hạn theo chi nhánh của nhân viên)
        using (var client = _clients.CreateClient("RentalCameraApi"))
        {
            client.DefaultRequestHeaders.Authorization = new AuthenticationHeaderValue("Bearer", HttpContext.Session.GetString("AccessToken"));
            ViewBag.PhieuBaoTri = (await DocPhieuAsync(client, ""))?.Take(50).ToList();
        }

        return View(await devices.Where(x => x.TrangThai == "BAO_TRI" || x.TrangThai == "HONG").ToListAsync());
    }

    [HttpPost, ValidateAntiForgeryToken]
    [RequestSizeLimit(60_000_000)]
    public async Task<IActionResult> SetStatus(string id, string status, string? tinhTrang, List<IFormFile>? anh)
    {
        if (status is not ("BAO_TRI" or "HONG" or "SAN_SANG" or "DU_PHONG" or "NGUNG_KINH_DOANH"))
        {
            TempData["Error"] = "Trạng thái không hợp lệ.";
            return RedirectToAction(nameof(Index));
        }

        var device = await _db.ThietBi.AsNoTracking().FirstOrDefaultAsync(x => x.MaThietBi == id);
        if (device == null) return NotFound();
        if (!DuocThaoTacChiNhanh(device.MaCuaHang))
            return KhongCoQuyen("Thiết bị này thuộc chi nhánh khác.");

        // Báo hỏng phải có ảnh làm bằng chứng; kiểm tra hết trước khi đổi trạng thái
        var images = status == "HONG" ? (anh ?? new()) : new List<IFormFile>();
        if (status == "HONG" && images.Count == 0)
        {
            TempData["Error"] = "Vui lòng tải ít nhất một ảnh tình trạng khi báo hỏng.";
            return RedirectToAction(nameof(Index));
        }
        if (images.Count > SoAnhToiDa)
        {
            TempData["Error"] = $"Chỉ được tải tối đa {SoAnhToiDa} ảnh mỗi lần.";
            return RedirectToAction(nameof(Index));
        }
        var valid = new List<(IFormFile File, string Extension)>();
        foreach (var image in images)
        {
            var extension = image.Length is > 0 and <= AnhBaoTriStore.KichThuocToiDa ? await AnhBaoTriStore.NhanDangAsync(image) : null;
            if (extension == null)
            {
                TempData["Error"] = $"Ảnh {image.FileName} không hợp lệ. Chỉ nhận JPG, PNG, WEBP tối đa 5 MB.";
                return RedirectToAction(nameof(Index));
            }
            valid.Add((image, extension));
        }

        // Gọi API Backend thay vì sửa DB trực tiếp: API đã có sẵn kiểm tra
        // "thiết bị đang thuê chưa nhận lại" / "đang giữ cho hợp đồng chờ bàn giao".
        var token = HttpContext.Session.GetString("AccessToken");
        if (string.IsNullOrWhiteSpace(token)) return RedirectToAction("Login", "Auth");
        try
        {
            using var client = _clients.CreateClient("RentalCameraApi");
            client.DefaultRequestHeaders.Authorization = new AuthenticationHeaderValue("Bearer", token);
            var tinhTrangGui = string.IsNullOrWhiteSpace(tinhTrang) ? null : tinhTrang.Trim();

            // Phiếu bảo trì lưu ở DB qua API /api/bao-tri:
            //  - đưa máy vào bảo trì  -> tạo phiếu (API tự chuyển máy sang BAO_TRI)
            //  - máy đang bảo trì chuyển sang Sẵn sàng / Hỏng / Ngừng kinh doanh -> hoàn tất phiếu đang mở
            //  - các trường hợp còn lại đổi trạng thái như cũ
            var phieuMo = device.TrangThai == "BAO_TRI" ? await PhieuDangMoAsync(client, id) : null;
            HttpResponseMessage response;
            if (status == "BAO_TRI" && device.TrangThai != "BAO_TRI")
            {
                response = await client.PostAsJsonAsync("api/bao-tri", new
                {
                    MaThietBi = id,
                    MoTaLoi = NhanHienThi.Ma(tinhTrangGui ?? device.TinhTrang) is { Length: > 0 } moTa ? moTa : "Bảo trì thiết bị",
                    ChiPhiDuKien = (decimal?)null,
                    GhiChu = (string?)null
                });
                // Phiếu không lưu tình trạng máy: cập nhật thêm tình trạng (máy đã ở BAO_TRI)
                if (response.IsSuccessStatusCode && tinhTrangGui != null)
                {
                    using var capNhat = await client.PutAsJsonAsync($"api/thiet-bi/{Uri.EscapeDataString(id)}/trang-thai",
                        new { TrangThai = "BAO_TRI", TinhTrang = tinhTrangGui });
                }
            }
            else if (phieuMo != null && status is "SAN_SANG" or "HONG" or "NGUNG_KINH_DOANH" or "DU_PHONG")
            {
                // API chỉ cho hoàn tất sang Sẵn sàng/Hỏng/Ngừng: chuyển dự phòng thì hoàn tất về Sẵn sàng rồi đổi tiếp
                response = await client.PutAsJsonAsync($"api/bao-tri/{Uri.EscapeDataString(phieuMo)}/hoan-tat", new
                {
                    ChiPhiThucTe = 0m,
                    TrangThaiThietBi = status == "DU_PHONG" ? "SAN_SANG" : status,
                    TinhTrangThietBi = tinhTrangGui,
                    GhiChu = (string?)null
                });
                if (response.IsSuccessStatusCode && status == "DU_PHONG")
                {
                    response.Dispose();
                    response = await client.PutAsJsonAsync($"api/thiet-bi/{Uri.EscapeDataString(id)}/trang-thai",
                        new { TrangThai = "DU_PHONG", TinhTrang = tinhTrangGui });
                }
            }
            else
            {
                response = await client.PutAsJsonAsync(
                    $"api/thiet-bi/{Uri.EscapeDataString(id)}/trang-thai",
                    new { TrangThai = status, TinhTrang = tinhTrangGui });
            }
            using var phanHoi = response;

            if (response.IsSuccessStatusCode)
            {
                if (device.TrangThai != status)
                    BaoTriDinhKy.Ghi(_environment.ContentRootPath, device.MaThietBi, device.TrangThai, status,
                        string.IsNullOrWhiteSpace(tinhTrang) ? device.TinhTrang : tinhTrang.Trim(), HttpContext.Session.GetString("User"));
                foreach (var (file, extension) in valid)
                    await AnhBaoTriStore.LuuAsync(_environment.ContentRootPath, device.MaThietBi, file, extension);
                TempData["Ok"] = valid.Count > 0
                    ? $"Đã cập nhật tình trạng bảo trì và lưu {valid.Count} ảnh."
                    : "Đã cập nhật tình trạng bảo trì.";
            }
            else TempData["Error"] = await ReadApiError(response);
        }
        catch (HttpRequestException)
        {
            TempData["Error"] = "Không kết nối được hệ thống. Vui lòng thử lại sau.";
        }
        return RedirectToAction(nameof(Index));
    }

    /// <summary>Xem ảnh báo hỏng: Admin mọi chi nhánh, nhân viên chỉ thiết bị chi nhánh mình.</summary>
    [HttpGet]
    public async Task<IActionResult> Anh(string id, string ten)
    {
        var device = await _db.ThietBi.AsNoTracking().FirstOrDefaultAsync(x => x.MaThietBi == id);
        if (device == null) return NotFound();
        if (!DuocThaoTacChiNhanh(device.MaCuaHang)) return KhongCoQuyen("Thiết bị này thuộc chi nhánh khác.");

        var path = AnhBaoTriStore.DuongDan(_environment.ContentRootPath, device.MaThietBi, ten ?? "");
        if (path == null) return NotFound();
        var type = Path.GetExtension(path) switch { ".png" => "image/png", ".webp" => "image/webp", _ => "image/jpeg" };
        return PhysicalFile(path, type);
    }

    public sealed record PhieuBaoTriVM(string MaPhieuBaoTri, string MaThietBi, string MaCuaHang, string MoTaLoi,
        string TrangThai, decimal? ChiPhiThucTe, DateTime ThoiGianTao, DateTime? ThoiGianHoanTat);

    private static readonly JsonSerializerOptions Json = new(JsonSerializerDefaults.Web);

    /// <summary>Mã phiếu bảo trì chưa kết thúc (MOI_TAO / DANG_XU_LY) của thiết bị; null nếu không có.</summary>
    private static async Task<string?> PhieuDangMoAsync(HttpClient client, string maThietBi)
    {
        var ds = await DocPhieuAsync(client, "maThietBi=" + Uri.EscapeDataString(maThietBi));
        return ds?.FirstOrDefault(x => x.TrangThai is "MOI_TAO" or "DANG_XU_LY")?.MaPhieuBaoTri;
    }

    private static async Task<List<PhieuBaoTriVM>?> DocPhieuAsync(HttpClient client, string query)
    {
        try
        {
            using var response = await client.GetAsync("api/bao-tri?" + query);
            if (!response.IsSuccessStatusCode) return null;
            return await response.Content.ReadFromJsonAsync<List<PhieuBaoTriVM>>(Json);
        }
        catch (Exception ex) when (ex is HttpRequestException or JsonException or TaskCanceledException)
        {
            return null;
        }
    }

    internal static async Task<string> ReadApiError(HttpResponseMessage response)
    {
        if (response.StatusCode == System.Net.HttpStatusCode.Forbidden) return "Bạn không có quyền với thiết bị này.";
        var body = await response.Content.ReadAsStringAsync();
        try
        {
            using var json = JsonDocument.Parse(body);
            if (json.RootElement.TryGetProperty("loi", out var message)) return message.GetString() ?? body;
        }
        catch (JsonException) { }
        return "Hệ thống chưa xử lý được yêu cầu. Vui lòng thử lại sau.";
    }
}
