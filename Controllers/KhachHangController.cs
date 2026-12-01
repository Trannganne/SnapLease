using System.Net;
using Microsoft.AspNetCore.Mvc;
using RentalCamera.Models;
using RentalCamera.Services;

namespace RentalCamera.Controllers;

/// <summary>
/// Khách hàng: mọi dữ liệu đọc và ghi qua API (/api/khach-hang, /api/giay-to, /api/tai-khoan).
/// Backend tự giới hạn nhân viên trong khách đã có hợp đồng tại chi nhánh mình.
/// </summary>
public class KhachHangController : BaseController
{
    private const string TienToAnhGiayTo = "/api/giay-to/anh/";

    private sealed class GiayToChoDuyetApi
    {
        public string MaGiayTo { get; set; } = "";
        public string MaKhachThue { get; set; } = "";
        public string? HoTen { get; set; }
    }

    public async Task<IActionResult> Index(string? q, bool choDuyet = false, bool khongDen = false, int trang = 1)
    {
        try
        {
            var choDuyetDs = await Api.GetAsync<List<GiayToChoDuyetApi>>("api/giay-to/cho-xac-minh");
            var khachChoDuyet = choDuyetDs.Select(x => x.MaKhachThue).Distinct().ToList();
            ViewBag.SoKhachChoDuyet = khachChoDuyet.Count;
            ViewBag.ChoDuyet = choDuyet;
            ViewBag.KhongDen = khongDen;
            // Số lần không đến theo khách: cộng từ danh sách hợp đồng (Backend trả số lần theo từng hợp đồng)
            var soLanKhongDen = await DemKhongDenTheoKhachAsync();
            ViewBag.SoLanKhongDen = soLanKhongDen;
            ViewBag.SoKhachKhongDen = soLanKhongDen.Count;

            List<KhachThue> danhSach;
            if (choDuyet)
            {
                // Khách có giấy tờ chờ duyệt: lấy hồ sơ từng khách (thường ít người)
                danhSach = new();
                foreach (var g in choDuyetDs.GroupBy(x => x.MaKhachThue))
                {
                    var ct = await Api.TimAsync<ApiDto.ChiTietKhachHangApi>($"api/khach-hang/{Uri.EscapeDataString(g.Key)}")
                        .ContinueWith(t => t.IsCompletedSuccessfully ? t.Result : null);
                    danhSach.Add(ct?.HoSo ?? new KhachThue { MaKhachThue = g.Key, HoTen = g.First().HoTen });
                }
                if (!string.IsNullOrWhiteSpace(q))
                    danhSach = danhSach.Where(k => (k.HoTen ?? "").Contains(q, StringComparison.OrdinalIgnoreCase) ||
                        k.SoDienThoai.Contains(q) || (k.Email ?? "").Contains(q, StringComparison.OrdinalIgnoreCase)).ToList();
                TaoPhanTrang(1, danhSach.Count, Math.Max(1, danhSach.Count));
            }
            else if (khongDen)
            {
                // Khách từng không đến nhận máy, người nhiều lần nhất lên đầu
                danhSach = new();
                foreach (var (ma, _) in soLanKhongDen.OrderByDescending(x => x.Value))
                {
                    var ct = await Api.TimAsync<ApiDto.ChiTietKhachHangApi>($"api/khach-hang/{Uri.EscapeDataString(ma)}")
                        .ContinueWith(t => t.IsCompletedSuccessfully ? t.Result : null);
                    if (ct != null) danhSach.Add(ct.HoSo);
                }
                if (!string.IsNullOrWhiteSpace(q))
                    danhSach = danhSach.Where(k => (k.HoTen ?? "").Contains(q, StringComparison.OrdinalIgnoreCase) ||
                        k.SoDienThoai.Contains(q) || (k.Email ?? "").Contains(q, StringComparison.OrdinalIgnoreCase)).ToList();
                TaoPhanTrang(1, danhSach.Count, Math.Max(1, danhSach.Count));
            }
            else
            {
                var url = $"api/khach-hang?kichThuocTrang=20&trang={Math.Max(1, trang)}";
                if (!string.IsNullOrWhiteSpace(q)) url += "&tuKhoa=" + Uri.EscapeDataString(q.Trim());
                var page = await Api.GetAsync<BackendApi.TrangDuLieu<ApiDto.KhachHangDongApi>>(url);
                TaoPhanTrang(page.Trang, page.TongSo);
                danhSach = page.DuLieu.Select(x => x.ToEntity()).ToList();
            }

            ViewBag.KhachChoDuyet = khachChoDuyet;
            return View(danhSach);
        }
        catch (ApiException ex) { return LoiApi(ex); }
    }

    private sealed class HopDongKhongDenApi
    {
        public string MaKhachThue { get; set; } = "";
        public int SoLanKhongDen { get; set; }
    }

    /// <summary>Số lần không đến của từng khách trong phạm vi người xem (Admin mọi chi nhánh).</summary>
    private async Task<Dictionary<string, int>> DemKhongDenTheoKhachAsync()
    {
        var rows = new List<HopDongKhongDenApi>();
        for (var trang = 1; trang <= 50; trang++)
        {
            var page = await Api.GetAsync<BackendApi.TrangDuLieu<HopDongKhongDenApi>>($"api/admin/hop-dong?trang={trang}&kichThuocTrang=100");
            rows.AddRange(page.DuLieu);
            if (rows.Count >= page.TongSo || page.DuLieu.Count == 0) break;
        }
        return rows.Where(x => x.SoLanKhongDen > 0).GroupBy(x => x.MaKhachThue)
            .ToDictionary(g => g.Key, g => g.Sum(x => x.SoLanKhongDen));
    }

    public sealed record LanKhongDen(string MaHopDong, string MaCuaHang, DateTime GioHen, decimal TienCocBiGiu, decimal TienThueHoan);

    private async Task<List<HopDong>> DocHopDongAsync(string id)
    {
        var ketQua = new List<HopDong>();
        for (var trang = 1; trang <= 20; trang++)
        {
            var page = await Api.GetAsync<BackendApi.TrangDuLieu<ApiDto.HopDongTomTatApi>>(
                $"api/khach-hang/{Uri.EscapeDataString(id)}/hop-dong?kichThuocTrang=100&trang={trang}");
            ketQua.AddRange(page.DuLieu.Select(x => x.ToEntity(id)));
            if (ketQua.Count >= page.TongSo || page.DuLieu.Count == 0) break;
        }
        return ketQua;
    }

    /// <summary>Các lần không đến (tính lỗi cho khách) trong số hợp đồng đã hủy, đọc hồ sơ hủy qua API.</summary>
    private async Task<List<LanKhongDen>> DocKhongDenAsync(IEnumerable<HopDong> hopDong)
    {
        var ketQua = new List<LanKhongDen>();
        foreach (var h in hopDong.Where(x => x.TrangThai == "DA_HUY"))
        {
            try
            {
                var huy = await Api.GetAsync<ApiDto.HuyTruocBanGiaoApi>($"api/hop-dong/{Uri.EscapeDataString(h.MaHopDong)}/huy-truoc-ban-giao");
                var d = huy.DoiSoatHuy;
                if (d is { LoaiHuy: "KHONG_DEN", CanCuNgoaiLeHuy: null })
                    ketQua.Add(new LanKhongDen(h.MaHopDong, h.MaCuaHang, h.ThoiGianBanGiao, d.TienKhauTruHuy, d.TienThuePhaiHoanKhiHuy));
            }
            catch (ApiException) { /* hồ sơ hủy chưa đọc được thì bỏ qua hợp đồng đó */ }
        }
        return ketQua.OrderByDescending(x => x.GioHen).ToList();
    }

    public async Task<IActionResult> Details(string id)
    {
        try
        {
            var ct = await Api.TimAsync<ApiDto.ChiTietKhachHangApi>($"api/khach-hang/{Uri.EscapeDataString(id)}");
            if (ct == null) return NotFound();
            var customer = ct.HoSo;

            var contracts = (await DocHopDongAsync(id)).OrderByDescending(x => x.NgayKy).ToList();
            ViewBag.Contracts = contracts;
            ViewBag.GiayTo = ct.GiayTo.OrderByDescending(x => x.TrangThaiXacMinh == "CHO_XAC_MINH")
                .ThenByDescending(x => x.NgayTaiLen).ToList();
            ViewBag.TrangThaiTaiKhoan = ct.TaiKhoan.TrangThai;
            // Lịch sử khóa/mở chỉ Admin xem được (API yêu cầu quyền Admin)
            var lichSuKhoa = IsAdmin ? await DocLichSuKhoa(ct.TaiKhoan.MaTaiKhoan) : null;
            ViewBag.LichSuKhoa = lichSuKhoa;

            // Nhân viên chỉ thấy hợp đồng tại chi nhánh mình nên số lần không đến chỉ tính trong phạm vi đó
            var khongDen = await DocKhongDenAsync(contracts);
            ViewBag.KhongDen = khongDen;
            ViewBag.HopDongKhongDen = khongDen.Select(x => x.MaHopDong).ToHashSet();
            // Hạn tạm khóa đọc từ lý do khóa trong lịch sử trạng thái tài khoản (Backend)
            ViewBag.TamKhoa = KhachKhongDen.TuLichSu(id, lichSuKhoa?.Select(x => (x.TrangThaiMoi, x.LyDo, x.NguoiThaoTac, x.ThoiGian)));
            return View(customer);
        }
        catch (ApiException ex) when (ex.Status == HttpStatusCode.Forbidden)
        {
            return KhongCoQuyen("Khách hàng này không thuộc chi nhánh của bạn.");
        }
        catch (ApiException ex) { return LoiApi(ex); }
    }

    public sealed record LichSuKhoaTaiKhoan(string TrangThaiCu, string TrangThaiMoi, string? LyDo, string NguoiThaoTac, DateTime ThoiGian);

    private async Task<List<LichSuKhoaTaiKhoan>?> DocLichSuKhoa(string maTaiKhoan)
    {
        try { return await Api.GetAsync<List<LichSuKhoaTaiKhoan>>($"api/tai-khoan/{Uri.EscapeDataString(maTaiKhoan)}/lich-su-trang-thai"); }
        catch (ApiException) { return null; }
    }

    /// <summary>
    /// Tạm khóa khách vì không đến nhận máy nhiều lần. Backend chỉ có khóa cả tài khoản (không có hạn),
    /// nên web khóa qua API rồi lưu hạn để Admin xem xét mở lại khi hết hạn.
    /// </summary>
    [HttpPost, ValidateAntiForgeryToken]
    public async Task<IActionResult> TamKhoaKhongDen(string id, int soNgay)
    {
        if (!IsAdmin) return KhongCoQuyen("Chỉ quản trị viên được tạm khóa khách hàng.");
        var quayLai = Redirect(Url.Action(nameof(Details), new { id }) + "#khong-den");
        if (!KhachKhongDen.SoNgayKhoa.Contains(soNgay))
        {
            TempData["Error"] = "Số ngày tạm khóa không hợp lệ.";
            return quayLai;
        }

        ApiDto.ChiTietKhachHangApi? ct;
        int soLan;
        try
        {
            ct = await Api.TimAsync<ApiDto.ChiTietKhachHangApi>($"api/khach-hang/{Uri.EscapeDataString(id)}");
            if (ct == null) return NotFound();
            soLan = (await DocKhongDenAsync(await DocHopDongAsync(id))).Count;
        }
        catch (ApiException ex) { return LoiApi(ex); }

        if (soLan < KhachKhongDen.NguongRuiRoCao)
        {
            TempData["Error"] = $"Khách mới không đến {soLan} lần, chưa đến mức cần tạm khóa.";
            return quayLai;
        }

        var khoaDen = DateTime.Now.Date.AddDays(soNgay);
        var lyDo = $"Không đến nhận máy {soLan} lần. Tạm khóa {soNgay} ngày, xem xét mở lại từ {khoaDen:dd/MM/yyyy}.";
        var (ok, loi, _) = await Api.GuiAsync(HttpMethod.Put,
            $"api/tai-khoan/{Uri.EscapeDataString(ct.TaiKhoan.MaTaiKhoan)}/trang-thai", new { TrangThai = "TAM_KHOA", LyDo = lyDo });
        if (!ok)
        {
            TempData["Error"] = loi;
            return quayLai;
        }

        TempData["Ok"] = $"Đã tạm khóa khách đến {khoaDen:dd/MM/yyyy}. Khách không đăng nhập và đặt thuê được cho đến khi Admin mở lại.";
        return quayLai;
    }

    /// <summary>Khóa / mở tài khoản khách qua API PUT /api/tai-khoan/{id}/trang-thai (chỉ Admin).</summary>
    [HttpPost, ValidateAntiForgeryToken]
    public async Task<IActionResult> DoiTrangThaiTaiKhoan(string id, string trangThai, string? lyDo)
    {
        if (!IsAdmin) return KhongCoQuyen("Chỉ quản trị viên được khóa hoặc mở tài khoản khách hàng.");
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

        ApiDto.ChiTietKhachHangApi? ct;
        try { ct = await Api.TimAsync<ApiDto.ChiTietKhachHangApi>($"api/khach-hang/{Uri.EscapeDataString(id)}"); }
        catch (ApiException ex) { return LoiApi(ex); }
        if (ct == null) return NotFound();

        var (ok, loi, _) = await Api.GuiAsync(HttpMethod.Put, $"api/tai-khoan/{Uri.EscapeDataString(ct.TaiKhoan.MaTaiKhoan)}/trang-thai",
            new { TrangThai = trangThai, LyDo = string.IsNullOrWhiteSpace(lyDo) ? null : lyDo.Trim() });
        if (ok)
            TempData["Ok"] = trangThai == "TAM_KHOA"
                ? "Đã khóa tài khoản. Khách bị đăng xuất và không đăng nhập được cho đến khi mở lại."
                : "Đã mở khóa tài khoản khách hàng.";
        else
            TempData["Error"] = loi;
        return quayLai;
    }

    /// <summary>Tìm giấy tờ trong hồ sơ khách qua API (API đã kiểm tra quyền xem khách).</summary>
    private async Task<GiayToTuyThan?> TimGiayToAsync(string khach, string id)
    {
        var ct = await Api.TimAsync<ApiDto.ChiTietKhachHangApi>($"api/khach-hang/{Uri.EscapeDataString(khach)}");
        return ct?.GiayTo.FirstOrDefault(x => x.MaGiayTo == id);
    }

    /// <summary>Ảnh CCCD lấy từ API bằng quyền của người đang đăng nhập. Không lưu đệm vì đây là dữ liệu nhạy cảm.</summary>
    [HttpGet]
    public async Task<IActionResult> AnhGiayTo(string id, string khach, bool matSau = false)
    {
        GiayToTuyThan? giayTo;
        try { giayTo = await TimGiayToAsync(khach, id); }
        catch (ApiException ex) { return StatusCode((int?)ex.Status ?? 503); }
        if (giayTo == null) return NotFound();

        var url = matSau ? giayTo.MatSauUrl : giayTo.MatTruocUrl;
        if (url == null || !url.StartsWith(TienToAnhGiayTo, StringComparison.Ordinal)) return NotFound();
        var tenTep = url[TienToAnhGiayTo.Length..];
        if (!System.Text.RegularExpressions.Regex.IsMatch(tenTep, @"^[A-Za-z0-9._-]{1,120}$") || tenTep.Contains("..")) return NotFound();

        try
        {
            using var client = HttpContext.RequestServices.GetRequiredService<IHttpClientFactory>().CreateClient("RentalCameraApi");
            client.DefaultRequestHeaders.Authorization = new System.Net.Http.Headers.AuthenticationHeaderValue("Bearer", HttpContext.Session.GetString("AccessToken"));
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
    public async Task<IActionResult> XacMinhGiayTo(string id, string khach, string ketQua, string? ghiChu)
    {
        var quayLai = RedirectToAction(nameof(Details), new { id = khach });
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

        var (ok, loi, _) = await Api.GuiAsync(HttpMethod.Put, $"api/giay-to/{Uri.EscapeDataString(id)}/xac-minh",
            new { KetQua = ketQua, GhiChu = ghiChu?.Trim() });
        if (ok)
            TempData["Ok"] = ketQua == "HOP_LE" ? "Đã duyệt giấy tờ của khách." : "Đã từ chối giấy tờ và báo cho khách.";
        else
            TempData["Error"] = loi;
        return quayLai;
    }
}
