using System.Globalization;
using System.Net.Http.Headers;
using System.Text.Json;
using Microsoft.AspNetCore.Mvc;
using RentalCamera.Services;
using RentalCamera.ViewModels;

namespace RentalCamera.Controllers;

public class BaoCaoController : BaseController
{
    private readonly IHttpClientFactory _clients;

    public BaoCaoController(IHttpClientFactory clients) => _clients = clients;

    /// <summary>Các báo cáo chi tiết lấy từ API /api/bao-cao. Ba loại đầu xuất được Excel/PDF.</summary>
    public static readonly (string Ma, string Ten, string DuongDan, bool XuatFile)[] LoaiChiTiet =
    {
        ("HIEU_SUAT_DONG_MAY", "Hiệu suất dòng máy", "hieu-suat-dong-may", true),
        ("TY_LE_SU_DUNG", "Tỷ lệ sử dụng thiết bị", "ty-le-su-dung-thiet-bi", true),
        ("TIEN_COC_PHAT", "Tiền cọc và phiếu phạt", "tien-coc-va-phieu-phat", true),
        ("TIEN_COC_DANG_GIU", "Tiền cọc đang giữ", "tien-coc-dang-giu", false),
        ("HOP_DONG_TRE_HAN", "Hợp đồng trễ hạn", "hop-dong-tre-han", false)
    };

    // Hai báo cáo cuối API trả tên trường dạng mã: đổi sang nhãn tiếng Việt
    private static readonly Dictionary<string, string> NhanCot = new(StringComparer.OrdinalIgnoreCase)
    {
        ["maHopDong"] = "Mã hợp đồng", ["maKhachThue"] = "Mã khách", ["hoTen"] = "Họ tên", ["soDienThoai"] = "Số điện thoại",
        ["maCuaHang"] = "Mã cửa hàng", ["trangThai"] = "Trạng thái", ["tienCocDaThu"] = "Tiền cọc đã thu",
        ["tienCocDaHoan"] = "Tiền cọc đã hoàn", ["tienCocDangGiu"] = "Tiền cọc đang giữ", ["lanThuGanNhat"] = "Lần thu gần nhất",
        ["hanTra"] = "Hạn trả", ["soGioTre"] = "Số giờ trễ", ["soNgayTre"] = "Số ngày trễ", ["tongTien"] = "Tổng tiền thuê",
        ["tongTienCoc"] = "Tổng tiền cọc"
    };

    public sealed record BangBaoCao(string Ten, bool XuatFile, List<string> Cot, List<List<string>> Dong, string? GhiChu, string? Loi);

    public async Task<IActionResult> Index(string ky = "thang", string? loai = null, DateTime? tuNgay = null,
        DateTime? denNgay = null, string? maCuaHang = null)
    {
        // PHÂN QUYỀN: nhân viên chỉ xem báo cáo chi nhánh của mình (Backend cũng tự giới hạn)
        var store = MaCuaHangNhanVien;
        var now = DateTime.Today;
        var theoTuan = ky == "tuan";
        var currentStart = theoTuan ? now.AddDays(-(((int)now.DayOfWeek + 6) % 7)) : new DateTime(now.Year, now.Month, 1);
        var previousStart = theoTuan ? currentStart.AddDays(-7) : currentStart.AddMonths(-1);
        var currentEnd = theoTuan ? currentStart.AddDays(7) : currentStart.AddMonths(1);

        List<RentalCamera.Models.CuaHang> chiNhanh;
        List<ThietBiDong> thietBi;
        var doanhThu = new List<DoanhThuDong>();
        var donThue = new List<DonThueDong>();
        decimal hienTai = 0, truoc = 0;
        try
        {
            chiNhanh = await LayChiNhanhAsync();
            thietBi = await Api.GetAsync<List<ThietBiDong>>("api/thiet-bi");
            // Báo cáo doanh thu và đơn thuê của Backend tính theo từng chi nhánh: Admin cộng các chi nhánh
            foreach (var s in IsAdmin ? chiNhanh.Select(x => x.MaCuaHang) : new[] { store! })
            {
                var ma = Uri.EscapeDataString(s);
                doanhThu.AddRange((await Api.GetAsync<BackendApi.CoDuLieu<DoanhThuDong>>(
                    $"api/bao-cao/doanh-thu?maCuaHang={ma}&tuNgay=2000-01-01&denNgay={now:yyyy-MM-dd}")).DuLieu);
                donThue.AddRange((await Api.GetAsync<BackendApi.CoDuLieu<DonThueDong>>(
                    $"api/bao-cao/don-thue?maCuaHang={ma}&tuNgay=2000-01-01&denNgay={now:yyyy-MM-dd}")).DuLieu);
                hienTai += (await Api.GetAsync<BackendApi.CoDuLieu<DoanhThuDong>>(
                    $"api/bao-cao/doanh-thu?maCuaHang={ma}&tuNgay={currentStart:yyyy-MM-dd}&denNgay={currentEnd.AddDays(-1):yyyy-MM-dd}")).DuLieu.Sum(x => x.TongTien);
                truoc += (await Api.GetAsync<BackendApi.CoDuLieu<DoanhThuDong>>(
                    $"api/bao-cao/doanh-thu?maCuaHang={ma}&tuNgay={previousStart:yyyy-MM-dd}&denNgay={currentStart.AddDays(-1):yyyy-MM-dd}")).DuLieu.Sum(x => x.TongTien);
            }
        }
        catch (ApiException ex) { return LoiApi(ex); }

        var dev = thietBi.Count(x => x.TrangThai != "DU_PHONG");
        var rent = thietBi.Count(x => x.TrangThai is "DANG_THUE" or "DANG_GIU");

        ViewBag.Ky = theoTuan ? "tuan" : "thang";
        ViewBag.DoanhThuHienTai = hienTai;
        ViewBag.DoanhThuTruoc = truoc;
        ViewBag.KyHienTai = $"{currentStart:dd/MM/yyyy} - {currentEnd.AddDays(-1):dd/MM/yyyy}";
        ViewBag.KyTruoc = $"{previousStart:dd/MM/yyyy} - {currentStart.AddDays(-1):dd/MM/yyyy}";

        // Báo cáo chi tiết theo khoảng ngày (mặc định 1 tháng gần nhất)
        var den = (denNgay ?? now).Date;
        var tu = (tuNgay ?? den.AddMonths(-1)).Date;
        var loaiChon = LoaiChiTiet.Any(x => x.Ma == loai) ? loai! : LoaiChiTiet[0].Ma;
        var cuaHangChon = IsAdmin ? (string.IsNullOrWhiteSpace(maCuaHang) ? null : maCuaHang.Trim()) : store;
        ViewBag.LoaiChiTiet = loaiChon;
        ViewBag.TuNgay = tu;
        ViewBag.DenNgay = den;
        ViewBag.MaCuaHang = cuaHangChon;
        ViewBag.ChiNhanh = IsAdmin ? chiNhanh : null;
        ViewBag.BangBaoCao = await DocBaoCaoAsync(loaiChon, tu, den, cuaHangChon);

        return View(new ReportVM
        {
            DoanhThu = doanhThu.Sum(x => x.TongTien),
            DonThanhCong = donThue.Where(x => x.TrangThai != "DA_HUY").Sum(x => x.SoLuong),
            TongThietBi = dev,
            TyLeLapDay = dev == 0 ? 0 : (decimal)rent / dev * 100,
            DoanhThuTheoLoai = doanhThu.GroupBy(x => x.LoaiThanhToan).ToDictionary(g => g.Key, g => g.Sum(x => x.TongTien)),
            TinhTrangThietBi = thietBi.GroupBy(x => x.TrangThai).ToDictionary(g => g.Key, g => g.Count()),
            DonTheoTrangThai = donThue.GroupBy(x => x.TrangThai).ToDictionary(g => g.Key, g => g.Sum(x => x.SoLuong))
        });
    }

    private sealed class ThietBiDong { public string TrangThai { get; set; } = ""; }
    private sealed class DoanhThuDong { public int Nam { get; set; } public int Thang { get; set; } public string LoaiThanhToan { get; set; } = ""; public decimal TongTien { get; set; } }
    private sealed class DonThueDong { public string TrangThai { get; set; } = ""; public int SoLuong { get; set; } }

    /// <summary>Tải file Excel/PDF của báo cáo qua API /api/bao-cao/xuat.</summary>
    public async Task<IActionResult> Xuat(string loai, string dinhDang, DateTime? tuNgay, DateTime? denNgay, string? maCuaHang)
    {
        var info = LoaiChiTiet.FirstOrDefault(x => x.Ma == loai);
        if (info.Ma == null || !info.XuatFile || dinhDang is not ("EXCEL" or "PDF"))
        {
            TempData["Error"] = "Loại báo cáo hoặc định dạng không hợp lệ.";
            return RedirectToAction(nameof(Index));
        }
        var cuaHang = IsAdmin ? maCuaHang : MaCuaHangNhanVien;
        var query = TaoQuery(tuNgay ?? DateTime.Today.AddMonths(-1), denNgay ?? DateTime.Today, cuaHang)
                    + $"&loai={loai}&dinhDang={dinhDang}";
        try
        {
            using var client = TaoClient();
            using var response = await client.GetAsync("api/bao-cao/xuat?" + query);
            if (!response.IsSuccessStatusCode)
            {
                TempData["Error"] = "Không xuất được báo cáo. Vui lòng thử lại.";
                return RedirectToAction(nameof(Index), new { loai, tuNgay, denNgay, maCuaHang });
            }
            var bytes = await response.Content.ReadAsByteArrayAsync();
            var ten = response.Content.Headers.ContentDisposition?.FileNameStar
                      ?? response.Content.Headers.ContentDisposition?.FileName?.Trim('"')
                      ?? $"{loai}.{(dinhDang == "PDF" ? "pdf" : "xls")}";
            return File(bytes, response.Content.Headers.ContentType?.MediaType ?? "application/octet-stream", ten);
        }
        catch (HttpRequestException)
        {
            TempData["Error"] = "Không kết nối được hệ thống.";
            return RedirectToAction(nameof(Index), new { loai, tuNgay, denNgay, maCuaHang });
        }
    }

    private HttpClient TaoClient()
    {
        var client = _clients.CreateClient("RentalCameraApi");
        client.DefaultRequestHeaders.Authorization = new AuthenticationHeaderValue("Bearer", HttpContext.Session.GetString("AccessToken"));
        return client;
    }

    private static string TaoQuery(DateTime tu, DateTime den, string? cuaHang) =>
        $"tuNgay={tu:yyyy-MM-dd}&denNgay={den:yyyy-MM-dd}"
        + (string.IsNullOrWhiteSpace(cuaHang) ? "" : "&maCuaHang=" + Uri.EscapeDataString(cuaHang));

    private async Task<BangBaoCao> DocBaoCaoAsync(string loai, DateTime tu, DateTime den, string? cuaHang)
    {
        var info = LoaiChiTiet.First(x => x.Ma == loai);
        if (den < tu) return new BangBaoCao(info.Ten, info.XuatFile, new(), new(), null, "Ngày kết thúc phải sau ngày bắt đầu.");
        try
        {
            using var client = TaoClient();
            var path = $"api/bao-cao/{info.DuongDan}?{TaoQuery(tu, den, cuaHang)}"
                       + (loai == "HOP_DONG_TRE_HAN" ? "&trang=1&kichThuocTrang=100" : "");
            using var response = await client.GetAsync(path);
            if (!response.IsSuccessStatusCode)
                return new BangBaoCao(info.Ten, info.XuatFile, new(), new(), null, "Không tải được báo cáo từ hệ thống.");
            using var json = JsonDocument.Parse(await response.Content.ReadAsStringAsync());
            var root = json.RootElement;
            var cot = new List<string>();
            var dong = new List<List<string>>();
            if (root.TryGetProperty("duLieu", out var duLieu) && duLieu.ValueKind == JsonValueKind.Array)
            {
                foreach (var row in duLieu.EnumerateArray())
                {
                    if (cot.Count == 0) cot = row.EnumerateObject().Select(p => NhanCot.GetValueOrDefault(p.Name, p.Name)).ToList();
                    dong.Add(row.EnumerateObject().Select(p => HienThiGiaTri(p.Name, p.Value)).ToList());
                }
            }
            string? ghiChu = null;
            if (root.TryGetProperty("tongTienCocDangGiu", out var tong))
                ghiChu = $"Tổng tiền cọc đang giữ: {tong.GetDecimal():N0} đ ({dong.Count} hợp đồng)";
            else if (root.TryGetProperty("tongSo", out var tongSo))
                ghiChu = $"Có {tongSo.GetInt32()} hợp đồng trễ hạn" + (tongSo.GetInt32() > dong.Count ? $", đang hiện {dong.Count} hợp đồng đầu." : ".");
            return new BangBaoCao(info.Ten, info.XuatFile, cot, dong, ghiChu, null);
        }
        catch (Exception ex) when (ex is HttpRequestException or JsonException or TaskCanceledException or InvalidOperationException)
        {
            return new BangBaoCao(info.Ten, info.XuatFile, new(), new(), null, "Không tải được báo cáo từ hệ thống.");
        }
    }

    private static string HienThiGiaTri(string ten, JsonElement v)
    {
        switch (v.ValueKind)
        {
            case JsonValueKind.Null: return "—";
            case JsonValueKind.Number:
                var so = v.GetDecimal();
                var laTien = ten.Contains("tien", StringComparison.OrdinalIgnoreCase) || ten.Contains("Tiền") || ten.Contains("Doanh thu");
                if (laTien) return so.ToString("N0", CultureInfo.GetCultureInfo("vi-VN")) + " đ";
                return so == decimal.Truncate(so) ? so.ToString("N0", CultureInfo.GetCultureInfo("vi-VN")) : so.ToString("0.##", CultureInfo.GetCultureInfo("vi-VN"));
            case JsonValueKind.String:
                var s = v.GetString() ?? "";
                if (ten is "trangThai") return NhanHienThi.Ma(s);
                if (DateTime.TryParse(s, CultureInfo.InvariantCulture, DateTimeStyles.None, out var d) && s.Length >= 19 && s[4] == '-')
                    return d.ToString("dd/MM/yyyy HH:mm");
                return s;
            default: return v.ToString();
        }
    }
}
