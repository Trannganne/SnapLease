using System.Net;
using System.Net.Http.Headers;
using System.Net.Http.Json;
using System.Text.Json;
using Microsoft.AspNetCore.Mvc;
using Microsoft.EntityFrameworkCore;
using RentalCamera.Data;
using RentalCamera.Models;

namespace RentalCamera.Controllers;

public class KhachHangController : BaseController
{
    private const string TienToAnhGiayTo = "/api/giay-to/anh/";

    private readonly RentalCameraDbContext _db;
    private readonly IHttpClientFactory _clients;

    public KhachHangController(RentalCameraDbContext db, IHttpClientFactory clients)
    {
        _db = db;
        _clients = clients;
    }

    /// <summary>
    /// Khách "thuộc" chi nhánh = khách đã có hợp đồng tại chi nhánh đó
    /// hoặc đang có giỏ/giữ chỗ thiết bị của chi nhánh đó.
    /// </summary>
    private IQueryable<KhachThue> KhachTrongPhamVi()
    {
        var query = _db.KhachThue.AsNoTracking();
        if (IsAdmin) return query;

        var store = MaCuaHangNhanVien;
        return query.Where(k =>
            _db.HopDong.Any(h => h.MaKhachThue == k.MaKhachThue && h.MaCuaHang == store) ||
            _db.GioHang.Any(g => g.MaKhachThue == k.MaKhachThue &&
                _db.ChiTietGioHang.Any(c => c.MaGioHang == g.MaGioHang && c.MaCuaHang == store)));
    }

    public async Task<IActionResult> Index(string? q, bool choDuyet = false, int trang = 1)
    {
        var query = KhachTrongPhamVi();
        if (!string.IsNullOrWhiteSpace(q))
            query = query.Where(k => (k.HoTen != null && k.HoTen.Contains(q)) || k.SoDienThoai.Contains(q) ||
                (k.Email != null && k.Email.Contains(q)));

        var coGiayToChoDuyet = _db.GiayToTuyThan.AsNoTracking().Where(g => g.TrangThaiXacMinh == "CHO_XAC_MINH");
        if (choDuyet) query = query.Where(k => coGiayToChoDuyet.Any(g => g.MaKhachThue == k.MaKhachThue));

        var phanTrang = TaoPhanTrang(trang, await query.CountAsync());
        var danhSach = await query.OrderBy(k => k.HoTen).ThenBy(k => k.MaKhachThue)
            .Skip(phanTrang.BoQua).Take(phanTrang.KichThuoc).ToListAsync();

        var maKhach = danhSach.Select(k => k.MaKhachThue).ToList();
        ViewBag.KhachChoDuyet = await coGiayToChoDuyet.Where(g => maKhach.Contains(g.MaKhachThue))
            .Select(g => g.MaKhachThue).Distinct().ToListAsync();
        ViewBag.ChoDuyet = choDuyet;
        ViewBag.SoKhachChoDuyet = await KhachTrongPhamVi()
            .CountAsync(k => coGiayToChoDuyet.Any(g => g.MaKhachThue == k.MaKhachThue));
        return View(danhSach);
    }

    public async Task<IActionResult> Details(string id)
    {
        var customer = await KhachTrongPhamVi().FirstOrDefaultAsync(x => x.MaKhachThue == id);
        if (customer == null)
            return IsAdmin ? NotFound() : KhongCoQuyen("Khách hàng này không thuộc chi nhánh của bạn.");

        var contracts = _db.HopDong.AsNoTracking().Where(x => x.MaKhachThue == id);
        // Nhân viên chỉ thấy các hợp đồng của khách tại chi nhánh mình
        if (!IsAdmin) contracts = contracts.Where(x => x.MaCuaHang == MaCuaHangNhanVien);

        ViewBag.Contracts = await contracts.OrderByDescending(x => x.NgayKy).ToListAsync();
        ViewBag.GiayTo = await _db.GiayToTuyThan.AsNoTracking().Where(x => x.MaKhachThue == id)
            .OrderByDescending(x => x.TrangThaiXacMinh == "CHO_XAC_MINH").ThenByDescending(x => x.NgayTaiLen).ToListAsync();
        ViewBag.TrangThaiTaiKhoan = await _db.TaiKhoan.AsNoTracking().Where(x => x.MaTaiKhoan == customer.MaTaiKhoan)
            .Select(x => x.TrangThai).FirstOrDefaultAsync();
        // Lịch sử khóa/mở chỉ Admin xem được (API yêu cầu quyền Admin)
        ViewBag.LichSuKhoa = IsAdmin ? await DocLichSuKhoa(customer.MaTaiKhoan) : null;
        return View(customer);
    }

    public sealed record LichSuKhoaTaiKhoan(string TrangThaiCu, string TrangThaiMoi, string? LyDo, string NguoiThaoTac, DateTime ThoiGian);

    private async Task<List<LichSuKhoaTaiKhoan>?> DocLichSuKhoa(string maTaiKhoan)
    {
        try
        {
            using var client = TaoClient();
            using var response = await client.GetAsync($"api/tai-khoan/{Uri.EscapeDataString(maTaiKhoan)}/lich-su-trang-thai");
            if (!response.IsSuccessStatusCode) return null;
            return await response.Content.ReadFromJsonAsync<List<LichSuKhoaTaiKhoan>>();
        }
        catch (Exception ex) when (ex is HttpRequestException or System.Text.Json.JsonException or TaskCanceledException)
        {
            return null;
        }
    }

    /// <summary>Khóa / mở tài khoản khách qua API PUT /api/tai-khoan/{id}/trang-thai (chỉ Admin).</summary>
    [HttpPost, ValidateAntiForgeryToken]
    public async Task<IActionResult> DoiTrangThaiTaiKhoan(string id, string trangThai, string? lyDo)
    {
        if (!IsAdmin) return KhongCoQuyen("Chỉ quản trị viên được khóa hoặc mở tài khoản khách hàng.");
        var customer = await _db.KhachThue.AsNoTracking().FirstOrDefaultAsync(x => x.MaKhachThue == id);
        if (customer == null) return NotFound();
        var quayLai = RedirectToAction(nameof(Details), new { id });
        if (trangThai is not ("HOAT_DONG" or "TAM_KHOA"))
        {
            TempData["Error"] = "Trạng thái tài khoản không hợp lệ.";
            return quayLai;
        }
        if (trangThai == "TAM_KHOA" && string.IsNullOrWhiteSpace(lyDo))
        {
            TempData["Error"] = "Vui lòng chọn lý do khóa tài khoản.";
            return quayLai;
        }
        try
        {
            using var client = TaoClient();
            using var response = await client.PutAsJsonAsync($"api/tai-khoan/{Uri.EscapeDataString(customer.MaTaiKhoan)}/trang-thai",
                new { TrangThai = trangThai, LyDo = string.IsNullOrWhiteSpace(lyDo) ? null : lyDo.Trim() });
            if (response.IsSuccessStatusCode)
                TempData["Ok"] = trangThai == "TAM_KHOA"
                    ? "Đã khóa tài khoản. Khách bị đăng xuất và không đăng nhập được cho đến khi mở lại."
                    : "Đã mở khóa tài khoản khách hàng.";
            else
                TempData["Error"] = await DocLoi(response);
        }
        catch (HttpRequestException)
        {
            TempData["Error"] = "Không kết nối được hệ thống. Trạng thái tài khoản chưa thay đổi.";
        }
        return quayLai;
    }

    /// <summary>
    /// Ảnh CCCD lấy từ API bằng quyền của người đang đăng nhập. Admin xem mọi khách;
    /// nhân viên chỉ xem khách thuộc chi nhánh mình. Không lưu đệm vì đây là dữ liệu nhạy cảm.
    /// </summary>
    [HttpGet]
    public async Task<IActionResult> AnhGiayTo(string id, bool matSau = false)
    {
        var giayTo = await _db.GiayToTuyThan.AsNoTracking().FirstOrDefaultAsync(x => x.MaGiayTo == id);
        if (giayTo == null) return NotFound();
        if (!await KhachTrongPhamVi().AnyAsync(x => x.MaKhachThue == giayTo.MaKhachThue)) return StatusCode(403);

        var url = matSau ? giayTo.MatSauUrl : giayTo.MatTruocUrl;
        if (url == null || !url.StartsWith(TienToAnhGiayTo, StringComparison.Ordinal)) return NotFound();
        var tenTep = url[TienToAnhGiayTo.Length..];
        if (!System.Text.RegularExpressions.Regex.IsMatch(tenTep, @"^[A-Za-z0-9._-]{1,120}$") || tenTep.Contains("..")) return NotFound();

        try
        {
            using var client = TaoClient();
            using var response = await client.GetAsync("api/giay-to/anh/" + tenTep);
            if (!response.IsSuccessStatusCode) return StatusCode((int)response.StatusCode);
            var type = response.Content.Headers.ContentType?.MediaType;
            if (type is not ("image/jpeg" or "image/png" or "image/webp")) return NotFound();
            Response.Headers.CacheControl = "no-store";
            return File(await response.Content.ReadAsByteArrayAsync(), type);
        }
        catch (HttpRequestException) { return StatusCode(503); }
    }

    /// <summary>Duyệt hoặc từ chối giấy tờ qua API; Backend kiểm tra lại quyền theo chi nhánh.</summary>
    [HttpPost, ValidateAntiForgeryToken]
    public async Task<IActionResult> XacMinhGiayTo(string id, string ketQua, string? ghiChu)
    {
        var giayTo = await _db.GiayToTuyThan.AsNoTracking().FirstOrDefaultAsync(x => x.MaGiayTo == id);
        if (giayTo == null) return NotFound();
        if (!await KhachTrongPhamVi().AnyAsync(x => x.MaKhachThue == giayTo.MaKhachThue))
            return KhongCoQuyen("Khách hàng này không thuộc chi nhánh của bạn.");

        var quayLai = RedirectToAction(nameof(Details), new { id = giayTo.MaKhachThue });
        if (ketQua is not ("HOP_LE" or "TU_CHOI"))
        {
            TempData["Error"] = "Kết quả xác minh không hợp lệ.";
            return quayLai;
        }
        if (ketQua == "TU_CHOI" && string.IsNullOrWhiteSpace(ghiChu))
        {
            TempData["Error"] = "Vui lòng chọn lý do từ chối để khách biết cần sửa gì.";
            return quayLai;
        }
        // Ô lý do chỉ dành cho từ chối: duyệt thì không lưu lý do đang chọn
        if (ketQua == "HOP_LE") ghiChu = null;

        try
        {
            using var client = TaoClient();
            using var response = await client.PutAsJsonAsync($"api/giay-to/{Uri.EscapeDataString(id)}/xac-minh",
                new { KetQua = ketQua, GhiChu = ghiChu?.Trim() });
            if (response.IsSuccessStatusCode)
                TempData["Ok"] = ketQua == "HOP_LE" ? "Đã duyệt giấy tờ của khách." : "Đã từ chối giấy tờ và báo cho khách.";
            else
                TempData["Error"] = await DocLoi(response);
        }
        catch (HttpRequestException)
        {
            TempData["Error"] = "Không kết nối được hệ thống. Vui lòng thử lại sau.";
        }
        return quayLai;
    }

    private HttpClient TaoClient()
    {
        var client = _clients.CreateClient("RentalCameraApi");
        client.DefaultRequestHeaders.Authorization = new AuthenticationHeaderValue("Bearer", HttpContext.Session.GetString("AccessToken"));
        return client;
    }

    private static async Task<string> DocLoi(HttpResponseMessage response)
    {
        if (response.StatusCode == HttpStatusCode.Forbidden) return "Bạn không có quyền xử lý giấy tờ của khách này.";
        try
        {
            using var json = JsonDocument.Parse(await response.Content.ReadAsStringAsync());
            if (json.RootElement.TryGetProperty("loi", out var loi)) return loi.GetString() ?? "Hệ thống chưa xử lý được yêu cầu.";
        }
        catch (JsonException) { }
        return "Hệ thống chưa xử lý được yêu cầu. Vui lòng thử lại sau.";
    }
}
