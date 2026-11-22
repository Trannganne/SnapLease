using Microsoft.AspNetCore.Mvc;
using Microsoft.EntityFrameworkCore;
using RentalCamera.Data;
using RentalCamera.Services;
using RentalCamera.ViewModels;

namespace RentalCamera.Controllers;

public class HomeController : BaseController
{
    private readonly RentalCameraDbContext _db;
    public HomeController(RentalCameraDbContext db) => _db = db;

    public async Task<IActionResult> Index(int? nam)
    {
        var now = DateTime.Now;

// Cho phép chọn từ năm 2000 đến năm hiện tại
const int minYear = 2000;
int maxYear = now.Year;

var reportYear = nam.HasValue
    && nam.Value >= minYear
    && nam.Value <= maxYear
        ? nam.Value
        : maxYear;

var start = new DateTime(now.Year, now.Month, 1);
var end = start.AddMonths(1);

        // PHÂN QUYỀN: nhân viên chỉ thấy số liệu chi nhánh của mình
        var store = MaCuaHangNhanVien;
        var thietBi = IsAdmin ? _db.ThietBi : _db.ThietBi.Where(x => x.MaCuaHang == store);
        var hopDong = IsAdmin ? _db.HopDong : _db.HopDong.Where(x => x.MaCuaHang == store);
        var thanhToan = IsAdmin ? _db.ThanhToan
            : _db.ThanhToan.Where(t => _db.HopDong.Any(h => h.MaHopDong == t.MaHopDong && h.MaCuaHang == store));
        var chiTietHopDong = IsAdmin ? _db.ChiTietHopDong
            : _db.ChiTietHopDong.Where(c => _db.HopDong.Any(h => h.MaHopDong == c.MaHopDong && h.MaCuaHang == store));

        var doanhThu = await DoanhThuService.LayAsync(_db, IsAdmin ? null : store);

        var vm = new DashboardVM
        {
            NamBaoCao = reportYear,
            DangThue = await thietBi.CountAsync(x => x.TrangThai == "DANG_THUE"),
            TongThietBi = await thietBi.CountAsync(x => x.TrangThai != "DU_PHONG"),
            DonHomNay = await hopDong.CountAsync(x => x.NgayKy >= now.Date && x.NgayKy < now.Date.AddDays(1)),
            DoanhThuThang = doanhThu.Where(x => x.ThoiGian >= start && x.ThoiGian < end).Sum(x => x.SoTien)
        };

        vm.TrangThai = await thietBi
            .GroupBy(x => x.TrangThai)
            .ToDictionaryAsync(g => g.Key, g => g.Count());

        var popularRows = await (
            from ct in chiTietHopDong
            join tb in thietBi on ct.MaThietBi equals tb.MaThietBi
            join dm in _db.DongMay on tb.MaDongMay equals dm.MaDongMay
            group ct by dm.TenDongMay into g
            orderby g.Count() descending
            select new { Ten = g.Key, Luot = g.Count() }
        ).Take(5).ToListAsync();
        vm.PhoBien = popularRows.Select(x => (x.Ten, x.Luot)).ToList();

        vm.LichHomNay = await hopDong
            .Include(x => x.KhachThue)
            .Where(x => x.TrangThai != "DA_HUY" && x.ThoiGianBanGiao.Date == now.Date)
            .OrderBy(x => x.ThoiGianBanGiao)
            .Take(5)
            .ToListAsync();

        vm.DonGanDay = await hopDong.AsNoTracking().Include(x => x.KhachThue)
            .OrderByDescending(x => x.NgayKy).Take(5).ToListAsync();
        vm.LichSapToi = await hopDong.AsNoTracking().Include(x => x.KhachThue)
            .Where(x => x.TrangThai != "DA_HUY" && x.TrangThai != "HOAN_THANH" &&
                   (x.ThoiGianBanGiao >= now || x.ThoiGianTraDuKien >= now))
            .OrderBy(x => x.ThoiGianBanGiao >= now ? x.ThoiGianBanGiao : x.ThoiGianTraDuKien)
            .Take(5).ToListAsync();
        var contractStates = await hopDong.AsNoTracking()
            .GroupBy(x => x.TrangThai).Select(g => new { Status = g.Key, Count = g.Count() }).ToListAsync();
        var statusCounts = contractStates.ToDictionary(x => x.Status, x => x.Count);
        int CountStatus(params string[] codes) => codes.Sum(code => statusCounts.GetValueOrDefault(code));
        vm.ViecCanXuLy["coc"] = CountStatus("CHO_KY");
        vm.ViecCanXuLy["phanbo"] = CountStatus("DA_KY"); // đã ký, chờ phân bổ máy (API PUT /thiet-bi yêu cầu DA_KY)
        vm.ViecCanXuLy["bangiao"] = CountStatus("CHO_BAN_GIAO");
        vm.ViecCanXuLy["quahan"] = await hopDong.AsNoTracking()
            .CountAsync(x => x.TrangThai == "DANG_THUE" && x.ThoiGianTraDuKien < now);
        var monthly = doanhThu.Where(x => x.ThoiGian.Year == reportYear)
            .GroupBy(x => x.ThoiGian.Month)
            .ToDictionary(g => g.Key, g => g.Sum(x => x.SoTien));
        vm.DoanhThuTheoThang = Enumerable.Range(1, 12)
            .Select(month => monthly.GetValueOrDefault(month)).ToList();
        var cashFlows=await thanhToan.AsNoTracking()
          .Where(x=>((x.LoaiThanhToan=="TIEN_COC" && x.TrangThai=="THANH_CONG") || (x.LoaiThanhToan=="HOAN_COC" && x.TrangThai=="DA_HOAN")))
          .GroupBy(x=>new {x.MaHopDong,x.LoaiThanhToan})
          .Select(g=>new {g.Key.MaHopDong,g.Key.LoaiThanhToan,Total=g.Sum(x=>x.SoTien)}).ToListAsync();
        ViewBag.TienCocDangGiu=cashFlows.GroupBy(x=>x.MaHopDong)
          .Sum(g=>Math.Max(0,g.Where(x=>x.LoaiThanhToan=="TIEN_COC").Sum(x=>x.Total)-g.Where(x=>x.LoaiThanhToan=="HOAN_COC").Sum(x=>x.Total)));
        ViewBag.TienCocGhiChu="Tiền cọc đã nhận trừ tiền cọc đã hoàn (DA_HOAN).";
        return View(vm);
    }
}
