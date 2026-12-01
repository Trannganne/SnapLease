using System.Text.Json;
using Microsoft.AspNetCore.Mvc;
using RentalCamera.Models;
using RentalCamera.Services;
using RentalCamera.ViewModels;

namespace RentalCamera.Controllers;

/// <summary>
/// Dashboard: số liệu lấy từ API báo cáo và API thiết bị/lịch thuê của Backend (không đọc CSDL).
/// Doanh thu theo định nghĩa của Backend: hợp đồng hoàn thành (tiền thuê + phí gia hạn + phí phạt).
/// </summary>
public class HomeController : BaseController
{
    private sealed class ThietBiDong
    {
        public string MaThietBi { get; set; } = "";
        public string MaCuaHang { get; set; } = "";
        public string TrangThai { get; set; } = "";
    }

    private sealed class LichThueDong
    {
        public string MaHopDong { get; set; } = "";
        public string MaCuaHang { get; set; } = "";
        public DateTime ThoiGianBanGiao { get; set; }
        public DateTime ThoiGianTraDuKien { get; set; }
        public string TrangThai { get; set; } = "";
    }

    private sealed class DoanhThuDong
    {
        public int Nam { get; set; }
        public int Thang { get; set; }
        public decimal TongTien { get; set; }
    }

    private sealed class HopDongDong
    {
        public string MaHopDong { get; set; } = "";
        public string MaKhachThue { get; set; } = "";
        public string MaCuaHang { get; set; } = "";
        public DateTime NgayTaoHopDong { get; set; }
        public DateTime? NgayKy { get; set; }
        public string TrangThai { get; set; } = "";
        public DateTime ThoiGianBanGiao { get; set; }
        public DateTime ThoiGianTraDuKien { get; set; }
        public decimal TongTien { get; set; }
        public string? TenKhachHang { get; set; }

        public HopDong ToEntity() => new()
        {
            MaHopDong = MaHopDong, MaKhachThue = MaKhachThue, MaCuaHang = MaCuaHang, NgayKy = NgayKy, TrangThai = TrangThai,
            ThoiGianBanGiao = ThoiGianBanGiao, ThoiGianTraDuKien = ThoiGianTraDuKien, TongTien = TongTien,
            KhachThue = new KhachThue { MaKhachThue = MaKhachThue, HoTen = TenKhachHang }
        };
    }

    private sealed class KiemTraNhanDong
    {
        public string MaHopDong { get; set; } = "";
    }

    public async Task<IActionResult> Index(int? nam)
    {
        var now = DateTime.Now;
        const int minYear = 2000;
        var reportYear = nam is >= minYear && nam <= now.Year ? nam.Value : now.Year;
        var vm = new DashboardVM { NamBaoCao = reportYear };

        try
        {
            var store = IsAdmin ? null : MaCuaHangNhanVien;
            var storeQuery = store == null ? "" : "maCuaHang=" + Uri.EscapeDataString(store);

            // Thiết bị: số lượng theo trạng thái (Backend tự giới hạn chi nhánh của nhân viên)
            var devices = await Api.GetAsync<List<ThietBiDong>>("api/thiet-bi");
            vm.TrangThai = devices.GroupBy(x => x.TrangThai).ToDictionary(g => g.Key, g => g.Count());
            vm.DangThue = devices.Count(x => x.TrangThai == "DANG_THUE");
            vm.TongThietBi = devices.Count(x => x.TrangThai != "DU_PHONG");

            // Doanh thu: API theo từng chi nhánh, Admin cộng các chi nhánh
            var stores = store != null ? new List<string> { store } : (await LayChiNhanhAsync()).Select(x => x.MaCuaHang).ToList();
            var revenue = new List<DoanhThuDong>();
            var tu = new DateTime(Math.Min(reportYear, now.Year), 1, 1);
            var den = new DateTime(reportYear, 12, 31);
            var dauThang = new DateTime(now.Year, now.Month, 1);
            foreach (var s in stores)
            {
                var url = $"api/bao-cao/doanh-thu?maCuaHang={Uri.EscapeDataString(s)}&tuNgay={tu:yyyy-MM-dd}&denNgay={den:yyyy-MM-dd}";
                revenue.AddRange((await Api.GetAsync<BackendApi.CoDuLieu<DoanhThuDong>>(url)).DuLieu);
                if (reportYear != now.Year)
                {
                    var urlThang = $"api/bao-cao/doanh-thu?maCuaHang={Uri.EscapeDataString(s)}&tuNgay={dauThang:yyyy-MM-dd}&denNgay={now:yyyy-MM-dd}";
                    vm.DoanhThuThang += (await Api.GetAsync<BackendApi.CoDuLieu<DoanhThuDong>>(urlThang)).DuLieu.Sum(x => x.TongTien);
                }
            }
            var theoThang = revenue.Where(x => x.Nam == reportYear).GroupBy(x => x.Thang).ToDictionary(g => g.Key, g => g.Sum(x => x.TongTien));
            vm.DoanhThuTheoThang = Enumerable.Range(1, 12).Select(m => theoThang.GetValueOrDefault(m)).ToList();
            if (reportYear == now.Year) vm.DoanhThuThang = theoThang.GetValueOrDefault(now.Month);

            // Dòng máy được thuê nhiều (báo cáo hiệu suất dòng máy, từ đầu năm 2000 đến nay)
            var hieuSuat = await Api.GetAsync<JsonElement>($"api/bao-cao/hieu-suat-dong-may?tuNgay={minYear}-01-01&{storeQuery}");
            vm.PhoBien = DocBang(hieuSuat)
                .GroupBy(r => Chu(r, "Tên dòng máy"))
                .Select(g => (g.Key, g.Sum(r => So(r, "Số lượt thuê"))))
                .OrderByDescending(x => x.Item2).Take(5).ToList();

            // Hợp đồng: danh sách cho Admin / nhân viên (Backend sắp mới nhất trước)
            var hopDong = new List<HopDongDong>();
            for (var trang = 1; trang <= 50; trang++)
            {
                var page = await Api.GetAsync<BackendApi.TrangDuLieu<HopDongDong>>($"api/admin/hop-dong?trang={trang}&kichThuocTrang=100&{storeQuery}");
                hopDong.AddRange(page.DuLieu);
                if (hopDong.Count >= page.TongSo || page.DuLieu.Count == 0) break;
            }
            vm.DonGanDay = hopDong.OrderByDescending(x => x.NgayKy ?? x.NgayTaoHopDong).Take(5).Select(x => x.ToEntity()).ToList();
            vm.DonHomNay = hopDong.Count(x => (x.NgayKy ?? x.NgayTaoHopDong).Date == now.Date);
            // Lịch nhận / trả: mọi hợp đồng chưa kết thúc (kể cả chưa phân bổ máy)
            var lich = hopDong.Where(x => x.TrangThai is not ("DA_HUY" or "HOAN_THANH")).Select(x => x.ToEntity()).ToList();
            vm.LichHomNay = lich.Where(x => x.ThoiGianBanGiao.Date == now.Date).OrderBy(x => x.ThoiGianBanGiao).Take(5).ToList();
            vm.LichSapToi = lich.Where(x => x.ThoiGianBanGiao >= now || x.ThoiGianTraDuKien >= now)
                .OrderBy(x => x.ThoiGianBanGiao >= now ? x.ThoiGianBanGiao : x.ThoiGianTraDuKien).Take(5).ToList();

            // Việc cần xử lý
            vm.ViecCanXuLy["coc"] = hopDong.Count(x => x.TrangThai == "CHO_KY");
            vm.ViecCanXuLy["phanbo"] = hopDong.Count(x => x.TrangThai == "DA_KY");
            vm.ViecCanXuLy["quahan"] = (await Api.GetAsync<BackendApi.TrangDuLieu<JsonElement>>(
                $"api/bao-cao/hop-dong-tre-han?tuNgay={minYear}-01-01&kichThuocTrang=1&{storeQuery}")).TongSo;
            vm.ViecCanXuLy["bangiao"] = hopDong.Count(x => x.TrangThai == "CHO_BAN_GIAO");
            vm.ViecCanXuLy["khongden"] = (await Api.GetAsync<List<KiemTraNhanDong>>("api/hop-dong/can-kiem-tra-nhan")).Count;

            // Tiền cọc đang giữ
            var coc = await Api.GetAsync<JsonElement>($"api/bao-cao/tien-coc-dang-giu?tuNgay={minYear}-01-01&{storeQuery}");
            ViewBag.TienCocDangGiu = coc.TryGetProperty("tongTienCocDangGiu", out var tong) && tong.TryGetDecimal(out var v) ? v : 0m;
            ViewBag.TienCocGhiChu = "Tiền cọc đã nhận trừ tiền cọc đã hoàn, theo báo cáo của hệ thống.";
            return View(vm);
        }
        catch (ApiException ex) { return LoiApi(ex); }
    }

    /// <summary>Bảng báo cáo vận hành: duLieu là danh sách đối tượng {tên cột: giá trị}.</summary>
    private static IEnumerable<JsonElement> DocBang(JsonElement root) =>
        root.ValueKind == JsonValueKind.Object && root.TryGetProperty("duLieu", out var d) && d.ValueKind == JsonValueKind.Array
            ? d.EnumerateArray().ToList() : Enumerable.Empty<JsonElement>();

    private static string Chu(JsonElement row, string cot) =>
        row.ValueKind == JsonValueKind.Object && row.TryGetProperty(cot, out var v) ? v.ToString() : "";

    private static int So(JsonElement row, string cot) =>
        row.ValueKind == JsonValueKind.Object && row.TryGetProperty(cot, out var v) &&
        (v.ValueKind == JsonValueKind.Number ? v.TryGetInt32(out var n) : int.TryParse(v.ToString(), out n)) ? n : 0;
}
