using System.Net.Http.Headers;
using System.Net.Http.Json;
using System.Text.Json;
using Microsoft.AspNetCore.Mvc;
using Microsoft.EntityFrameworkCore;
using RentalCamera.Data;
using RentalCamera.Services;

namespace RentalCamera.Controllers;

// Cổng gọi API Backend cho các thao tác trong trang chi tiết hợp đồng (không có trang riêng).
public class SnapLeaseController : BaseController
{
    protected override string[] GetAllowedRoles()
{
    return new[] { "ADMIN", "NHAN_VIEN" };
}
    private readonly IHttpClientFactory _factory;
    private readonly RentalCameraDbContext _db;
    private readonly IWebHostEnvironment _environment;
    private readonly ILogger<SnapLeaseController> _logger;
    public SnapLeaseController(IHttpClientFactory factory, RentalCameraDbContext db, IWebHostEnvironment environment, ILogger<SnapLeaseController> logger)
    {
        _factory = factory;
        _db = db;
        _environment = environment;
        _logger = logger;
    }
    private HttpClient Client()
    {
        var c = _factory.CreateClient("RentalCameraApi");
        var token = HttpContext.Session.GetString("AccessToken");
        if (!string.IsNullOrWhiteSpace(token)) c.DefaultRequestHeaders.Authorization = new AuthenticationHeaderValue("Bearer", token);
        return c;
    }
    [HttpGet]
    public async Task<IActionResult> Fetch(string path)
    {
        if (string.IsNullOrEmpty(HttpContext.Session.GetString("AccessToken"))) return Unauthorized(new {loi="Phiên đăng nhập đã hết hạn."});
        if (!Allowed(path, false)) return BadRequest(new {loi="Đường dẫn API không hợp lệ"});
        try { using var response = await Client().GetAsync(path); return new ContentResult { Content = await response.Content.ReadAsStringAsync(), ContentType = "application/json; charset=utf-8", StatusCode = (int)response.StatusCode }; }
        catch (HttpRequestException) { return StatusCode(503, new {loi="Không kết nối được SnapLease API"}); }
    }
    [HttpPost]
    [ValidateAntiForgeryToken]
    public async Task<IActionResult> Send(string path, string method, string payload)
    {
        if (string.IsNullOrEmpty(HttpContext.Session.GetString("AccessToken"))) return Unauthorized(new {loi="Phiên đăng nhập đã hết hạn."});
        if (!Allowed(path, true) || method is not ("POST" or "PUT")) return BadRequest(new {loi="Yêu cầu không hợp lệ"});
        try
        {
            using var doc = JsonDocument.Parse(payload);
            var parts = path.Split('/');

            // Quy tắc 3 lần thuê: không cho phân bổ máy đã đến hạn bảo trì
            if (parts.Length == 4 && parts[3] == "thiet-bi" && parts[1] == "hop-dong")
            {
                var dangChon = doc.RootElement.ValueKind == JsonValueKind.Object &&
                               doc.RootElement.TryGetProperty("maThietBi", out var danhSach) && danhSach.ValueKind == JsonValueKind.Array
                    ? danhSach.EnumerateArray().Select(x => x.GetString() ?? "").ToList()
                    : new List<string>();
                var denHan = await BaoTriDinhKy.MayDenHanAsync(_db, _environment.ContentRootPath, dangChon);
                if (denHan.Count > 0)
                    return Conflict(new { loi = $"{string.Join(", ", denHan)} đã đủ {BaoTriDinhKy.SoLanThueToiDa} lần cho thuê, cần bảo trì trước khi cho thuê tiếp." });
            }

            // Khách chọn thanh toán tại cửa hàng thì nhân viên không được hủy hợp đồng
            if (parts.Length == 4 && parts[1] == "hop-dong" && parts[3] == "huy-truc-tiep" &&
                await _db.ThanhToan.AsNoTracking().AnyAsync(x => x.MaHopDong == parts[2] && x.PhuongThuc == "TIEN_MAT" &&
                    (x.LoaiThanhToan == "TIEN_COC" || x.LoaiThanhToan == "TIEN_THUE") && x.TrangThai != "THAT_BAI"))
                return Conflict(new { loi = "Khách chọn thanh toán tại cửa hàng nên hợp đồng không được hủy." });

            using var req = new HttpRequestMessage(method == "PUT" ? HttpMethod.Put : HttpMethod.Post, path);
            req.Content = JsonContent.Create(doc.RootElement);
            using var response = await Client().SendAsync(req);

            // Kiểm tra xong Backend trả máy đạt về Sẵn sàng; máy đủ số lần thuê thì chuyển tiếp sang Bảo trì
            if (response.IsSuccessStatusCode && parts.Length == 5 && parts[1] == "hop-dong" && parts[3] == "nhan-lai" && parts[4] == "kiem-tra")
                await ChuyenMayDenHanSangBaoTri(parts[2]);

            return new ContentResult { Content = await response.Content.ReadAsStringAsync(), ContentType = "application/json; charset=utf-8", StatusCode = (int)response.StatusCode };
        }
        catch (JsonException) { return BadRequest(new {loi="JSON không hợp lệ"}); }
        catch (HttpRequestException) { return StatusCode(503, new {loi="Không kết nối được SnapLease API"}); }
    }
    [HttpPost]
    [ValidateAntiForgeryToken]
    [RequestSizeLimit(12_000_000)]
    public async Task<IActionResult> UploadBienBan(string detailId, string loai, IFormFile anh, string? moTa)
    {
        if (string.IsNullOrWhiteSpace(detailId) || !System.Text.RegularExpressions.Regex.IsMatch(detailId, @"^[A-Za-z0-9_-]{1,100}$"))
            return BadRequest(new { loi = "Mã chi tiết không hợp lệ." });
        if (loai is not ("BAN_GIAO" or "NHAN_LAI" or "HU_HONG")) return BadRequest(new { loi = "Loại ảnh không hợp lệ." });
        if (anh is null || anh.Length == 0 || anh.Length > 10_000_000 || anh.ContentType is not ("image/jpeg" or "image/png" or "image/webp"))
            return BadRequest(new { loi = "Chỉ nhận ảnh JPG, PNG, WEBP không quá 10 MB." });
        // Kiểm tra nội dung thật của file, không chỉ tin đuôi file và loại file trình duyệt gửi lên
        if (await RentalCamera.Services.AnhBaoTriStore.NhanDangAsync(anh) == null)
            return BadRequest(new { loi = "File không phải ảnh JPG, PNG hoặc WEBP hợp lệ." });
        try
        {
            await using var stream = anh.OpenReadStream();
            using var form = new MultipartFormDataContent();
            form.Add(new StringContent(loai), "loai");
            form.Add(new StringContent(moTa ?? ""), "moTa");
            using var content = new StreamContent(stream);
            content.Headers.ContentType = new System.Net.Http.Headers.MediaTypeHeaderValue(anh.ContentType);
            form.Add(content, "anh", Path.GetFileName(anh.FileName));
            using var response = await Client().PostAsync("api/chi-tiet-hop-dong/" + detailId + "/anh-bien-ban", form);
            return new ContentResult { Content = await response.Content.ReadAsStringAsync(), ContentType = "application/json; charset=utf-8", StatusCode = (int)response.StatusCode };
        }
        catch (HttpRequestException) { return StatusCode(503, new { loi = "Không kết nối được SnapLease API." }); }
    }

    /// <summary>
    /// Xóa ảnh bàn giao tải sai. Backend không có API xóa nên web xóa dòng trong DB; tệp ảnh vẫn nằm trên kho lưu trữ.
    /// Ảnh là bằng chứng nên chỉ xóa được trước khi nhận trả.
    /// </summary>
    [HttpPost]
    [ValidateAntiForgeryToken]
    public async Task<IActionResult> XoaAnhBienBan(string ma)
    {
        var anh = await _db.AnhBienBan.FirstOrDefaultAsync(x => x.MaAnhBienBan == ma);
        if (anh == null) return NotFound(new { loi = "Ảnh không còn trên hệ thống." });

        var hopDong = await (from ct in _db.ChiTietHopDong.AsNoTracking()
                             join h in _db.HopDong.AsNoTracking() on ct.MaHopDong equals h.MaHopDong
                             where ct.MaChiTietHopDong == anh.MaChiTietHopDong
                             select new { h.MaHopDong, h.MaCuaHang, h.TrangThai })
                            .FirstOrDefaultAsync();
        if (hopDong == null) return NotFound(new { loi = "Không tìm thấy hợp đồng của ảnh này." });
        if (!DuocThaoTacChiNhanh(hopDong.MaCuaHang)) return StatusCode(403, new { loi = "Hợp đồng này thuộc chi nhánh khác." });
        if (!CoTheXoaAnh(anh.Loai, hopDong.TrangThai))
            return Conflict(new { loi = "Chỉ xóa được ảnh bàn giao khi hợp đồng chưa nhận trả." });

        _db.AnhBienBan.Remove(anh);
        await _db.SaveChangesAsync();
        _logger.LogInformation("{User} đã xóa ảnh biên bản {Ma} ({Url}) của hợp đồng {HopDong}.",
            HttpContext.Session.GetString("User"), anh.MaAnhBienBan, anh.DuongDanAnh, hopDong.MaHopDong);
        return Ok(new { ma = anh.MaAnhBienBan });
    }

    public static bool CoTheXoaAnh(string loai, string trangThaiHopDong) =>
        loai == "BAN_GIAO" && trangThaiHopDong is "CHO_BAN_GIAO" or "DANG_THUE";

    /// <summary>Ảnh biên bản ở kho thử của Backend cần đăng nhập nên tải qua đây bằng quyền của người dùng hiện tại.</summary>
    [HttpGet]
    public async Task<IActionResult> AnhBienBan(string ten)
    {
        if (string.IsNullOrWhiteSpace(ten) || !System.Text.RegularExpressions.Regex.IsMatch(ten, @"^[A-Za-z0-9._-]{1,120}$") || ten.Contains(".."))
            return BadRequest();
        try
        {
            using var response = await Client().GetAsync("api/trial-media/" + ten);
            if (!response.IsSuccessStatusCode) return StatusCode((int)response.StatusCode);
            var type = response.Content.Headers.ContentType?.MediaType;
            if (type is not ("image/jpeg" or "image/png" or "image/webp")) return NotFound();
            return File(await response.Content.ReadAsByteArrayAsync(), type);
        }
        catch (HttpRequestException) { return StatusCode(503); }
    }

    private async Task ChuyenMayDenHanSangBaoTri(string maHopDong)
    {
        var mayTrongHopDong = await _db.ChiTietHopDong.AsNoTracking()
            .Where(x => x.MaHopDong == maHopDong).Select(x => x.MaThietBi).ToListAsync();
        var denHan = await BaoTriDinhKy.MayDenHanAsync(_db, _environment.ContentRootPath, mayTrongHopDong);
        var daChuyen = new List<string>();
        var khongChuyenDuoc = new List<string>();
        foreach (var ma in denHan)
        {
            var trangThai = await _db.ThietBi.AsNoTracking().Where(x => x.MaThietBi == ma).Select(x => x.TrangThai).FirstOrDefaultAsync();
            if (trangThai != "SAN_SANG") continue; // máy có vấn đề đã được Backend chuyển Bảo trì
            using var response = await Client().PutAsJsonAsync($"api/thiet-bi/{Uri.EscapeDataString(ma)}/trang-thai",
                new { TrangThai = "BAO_TRI", TinhTrang = BaoTriDinhKy.TinhTrangTuDong });
            if (response.IsSuccessStatusCode)
            {
                BaoTriDinhKy.Ghi(_environment.ContentRootPath, ma, "SAN_SANG", "BAO_TRI", BaoTriDinhKy.TinhTrangTuDong,
                    HttpContext.Session.GetString("User"), tuDong: true);
                daChuyen.Add(ma);
            }
            else khongChuyenDuoc.Add(ma);
        }
        if (daChuyen.Count > 0)
            TempData["Ok"] = $"{string.Join(", ", daChuyen)} đã đủ {BaoTriDinhKy.SoLanThueToiDa} lần cho thuê nên được chuyển sang Bảo trì.";
        if (khongChuyenDuoc.Count > 0)
            TempData["Error"] = $"Chưa chuyển được {string.Join(", ", khongChuyenDuoc)} sang Bảo trì. Vui lòng cập nhật ở trang Bảo trì.";
    }

    /// <summary>Tệp PDF hợp đồng trên Backend cần đăng nhập nên tải qua đây; hiển thị ngay trên trình duyệt, không ép tải về.</summary>
    [HttpGet]
    public async Task<IActionResult> HopDongTep(string id)
    {
        if (string.IsNullOrWhiteSpace(id) || !System.Text.RegularExpressions.Regex.IsMatch(id, @"^[A-Za-z0-9_-]{1,100}$"))
            return NotFound();
        try
        {
            using var response = await Client().GetAsync("api/hop-dong/" + id + "/tep-pdf");
            // Backend trả 409 khi chưa có tệp hoặc tệp không khớp mã băm đã lưu
            if (response.StatusCode == System.Net.HttpStatusCode.Conflict) return NotFound();
            if (!response.IsSuccessStatusCode) return StatusCode((int)response.StatusCode);
            Response.Headers.ContentDisposition = "inline; filename=\"" + id + ".pdf\"";
            return File(await response.Content.ReadAsByteArrayAsync(), "application/pdf");
        }
        catch (HttpRequestException) { return StatusCode(503); }
    }

    /// <summary>Đường dẫn hiển thị của ảnh biên bản: ảnh kho thử đi qua web, ảnh lưu ngoài giữ nguyên.</summary>
    public static string DuongDanHienThiAnh(string url)
    {
        const string trialPrefix = "/api/trial-media/";
        return url.StartsWith(trialPrefix, StringComparison.OrdinalIgnoreCase)
            ? "/SnapLease/AnhBienBan?ten=" + Uri.EscapeDataString(url[trialPrefix.Length..])
            : url;
    }

    private static bool Allowed(string path, bool write)
    {
        if (!SafePath(path)) return false;
        var parts = path.Split('/');
        if (!write) return path == "api/thiet-bi" ||
            (parts.Length == 4 && parts[0] == "api" && parts[1] == "cua-hang" && parts[3] == "lich-lam-viec") ||
            (parts.Length == 3 && parts[0] == "api" && parts[1] == "hop-dong") ||
            (parts.Length == 4 && parts[0] == "api" && parts[1] == "hop-dong" && parts[3] is "thanh-toan" or "ban-giao" or "quyet-toan" or "xac-minh-khong-den" or "huy-truoc-ban-giao");
        return (parts.Length == 4 && parts[0] == "api" && parts[1] == "hop-dong" && parts[3] is "thiet-bi" or "ban-giao" or "nhan-lai" or "hoan-coc" or "huy-truc-tiep" or "doi-soat-huy" or "xac-nhan-khong-den" or "hoan-thu-thua") ||
            (parts.Length == 6 && parts[0] == "api" && parts[1] == "hop-dong" && parts[3] == "thiet-bi" && parts[5] == "thay-du-phong") ||
            (parts.Length == 5 && parts[0] == "api" && parts[1] == "hop-dong" && parts[3] == "quyet-toan" && parts[4] == "chot") ||
            (parts.Length == 5 && parts[0] == "api" && parts[1] == "hop-dong" && parts[3] == "nhan-lai" && parts[4] is "kiem-tra" or "ngoai-le" or "thoi-gian") ||
            path == "api/phieu-phat" ||
            (parts.Length == 4 && parts[0] == "api" && parts[1] == "phieu-phat" && parts[3] is "xac-nhan" or "huy") ||
            (parts.Length == 4 && parts[0] == "api" && parts[1] == "thiet-bi" && parts[3] == "trang-thai") ||
            (parts.Length == 4 && parts[0] == "api" && parts[1] == "thanh-toan" && parts[3] is "xac-nhan" or "xac-nhan-hoan" or "xac-nhan-hoan-huy") ||
            (parts.Length == 4 && parts[0] == "api" && parts[1] == "chi-tiet-hop-dong" && parts[3] == "anh-bien-ban");
    }
    private static bool SafePath(string s) => !string.IsNullOrWhiteSpace(s) && s.Length < 400 && !s.Contains(":") && !s.Contains("//") && !s.Contains("..") && !s.Contains('\\') && !s.Contains('?') && !s.Contains('#') && !s.Contains('%') && !s.StartsWith('/');
}
