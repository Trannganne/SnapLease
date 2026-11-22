using System.Net.Http.Json;
using System.Text.Json;
using Microsoft.AspNetCore.Mvc;
using Microsoft.EntityFrameworkCore;
using RentalCamera.Data;
using RentalCamera.ViewModels;

namespace RentalCamera.Controllers;

public class LichThueController : BaseController
{
    // Dùng khi không lấy được giá trị từ Backend (Rental:BufferMinutes mặc định của Schema33)
    private const int BufferMacDinhPhut = 120;
    private const int SoNgayKiemTraToiDa = 90;

    private readonly RentalCameraDbContext _db;
    private readonly IHttpClientFactory _clients;

    public LichThueController(RentalCameraDbContext db, IHttpClientFactory clients)
    {
        _db = db;
        _clients = clients;
    }

    public async Task<IActionResult> Index(
        DateTime? tuNgay,
        DateTime? denNgay,
        string? q,
        string? chiNhanh,
        int trang = 1)
    {
        // Khoảng thời gian cần kiểm tra
        var fromDate = tuNgay ?? DateTime.Today;
        var toDate = denNgay ?? DateTime.Today.AddDays(3);

        // Ngày kết thúc phải sau ngày bắt đầu
        if (toDate <= fromDate)
        {
            if (tuNgay.HasValue && denNgay.HasValue)
                TempData["Error"] = "Thời gian kết thúc phải sau thời gian bắt đầu. Hệ thống đang kiểm tra 1 ngày kể từ thời gian bắt đầu.";
            toDate = fromDate.AddDays(1);
        }

        // PHÂN QUYỀN: Admin xem mọi chi nhánh, nhân viên chỉ xem lịch của chi nhánh mình
        var store = MaCuaHangNhanVien;
        // Admin có thể xem riêng một chi nhánh (mở từ trang Chi nhánh); nhân viên luôn bị khóa vào chi nhánh của mình
        var xemTatCa = IsAdmin && string.IsNullOrWhiteSpace(chiNhanh);
        if (IsAdmin && !xemTatCa) store = chiNhanh!.Trim();
        ViewBag.ChiNhanh = IsAdmin && !xemTatCa ? store : null;
        ViewBag.TenChiNhanh = ViewBag.ChiNhanh == null ? null
            : await _db.CuaHang.AsNoTracking().Where(x => x.MaCuaHang == store).Select(x => x.TenCuaHang).FirstOrDefaultAsync();

        // Danh sách hợp đồng gần đây
        var contracts = await _db.HopDong
            .Include(x => x.KhachThue)
            .Where(x => xemTatCa || x.MaCuaHang == store)
            .Where(x =>
                x.ThoiGianTraDuKien >= fromDate.Date.AddDays(-7) &&
                x.ThoiGianBanGiao < fromDate.Date.AddDays(14))
            .OrderBy(x => x.ThoiGianBanGiao)
            .ToListAsync();

        // Danh sách thiết bị
        var devices = _db.ThietBi
            .Include(x => x.DongMay)
            .Where(x => x.TrangThai != "DU_PHONG")
            .Where(x => xemTatCa || x.MaCuaHang == store)
            .AsQueryable();

        // Tìm kiếm
        if (!string.IsNullOrWhiteSpace(q))
        {
            devices = devices.Where(x =>
                x.MaThietBi.Contains(q) ||
                x.SoSerial.Contains(q) ||
                (x.DongMay != null &&
                 x.DongMay.TenDongMay.Contains(q))
            );
        }

        var phanTrang = TaoPhanTrang(trang, await devices.CountAsync());
        var list = await devices
            .OrderBy(x => x.MaThietBi)
            .Skip(phanTrang.BoQua)
            .Take(phanTrang.KichThuoc)
            .ToListAsync();

        // Số máy còn trống theo dòng máy: Backend đã trừ giữ chỗ và hợp đồng chưa phân bổ máy
        var pairs = list.Select(x => (x.MaCuaHang, x.MaDongMay)).Distinct().ToList();
        var (conTrong, bufferPhut, canhBao) = await LayConTrong(pairs, fromDate, toDate);

        // Serial đã bị hợp đồng chiếm trong khoảng cần kiểm tra (tính cả thời gian đệm giữa 2 lượt thuê)
        var now = DateTime.Now;
        var fromWithBuffer = fromDate.AddMinutes(-bufferPhut);
        var toWithBuffer = toDate.AddMinutes(bufferPhut);
        var busy = await (
            from ct in _db.ChiTietHopDong
            join hd in _db.HopDong
                on ct.MaHopDong equals hd.MaHopDong
            where hd.TrangThai != "DA_HUY"
                  && hd.TrangThai != "HOAN_THANH"   // hợp đồng đã xong không còn chiếm máy
                  && ct.NgayNhanThucTe == null      // máy đã nhận lại thì coi như trống
                  && (xemTatCa || hd.MaCuaHang == store)
                  && hd.ThoiGianBanGiao < toWithBuffer
                  && (hd.ThoiGianTraDuKien > fromWithBuffer
                      // Quá hạn chưa trả: máy vẫn ở chỗ khách, chưa biết khi nào về
                      || (hd.TrangThai == "DANG_THUE" && hd.ThoiGianTraDuKien < now))
            select ct.MaThietBi
        )
        .Distinct()
        .ToListAsync();

        ViewBag.MayDenHan = await RentalCamera.Services.BaoTriDinhKy.MayDenHanAsync(_db,
            HttpContext.RequestServices.GetRequiredService<IWebHostEnvironment>().ContentRootPath,
            list.Select(x => x.MaThietBi).ToList());

        var viewModel = new AvailabilityVM
        {
            TuNgay = fromDate,
            DenNgay = toDate,
            Q = q,
            HopDong = contracts,
            ThietBi = list,
            MaThietBiBan = busy.ToHashSet(),
            ConTrong = conTrong,
            BufferPhut = bufferPhut,
            CanhBao = canhBao
        };

        return View(viewModel);
    }

    /// <summary>Gọi GET api/lich-trong cho từng cặp chi nhánh + dòng máy; lỗi thì để null và trả cảnh báo.</summary>
    private async Task<(Dictionary<string, int?> ConTrong, int BufferPhut, string? CanhBao)> LayConTrong(
        List<(string MaCuaHang, string MaDongMay)> pairs, DateTime fromDate, DateTime toDate)
    {
        var result = pairs.ToDictionary(p => $"{p.MaCuaHang}|{p.MaDongMay}", _ => (int?)null);
        if (pairs.Count == 0) return (result, BufferMacDinhPhut, null);

        if (toDate - fromDate > TimeSpan.FromDays(SoNgayKiemTraToiDa))
            return (result, BufferMacDinhPhut, $"Chỉ kiểm tra số máy còn trống tối đa {SoNgayKiemTraToiDa} ngày; hãy thu hẹp khoảng thời gian.");

        var buffer = BufferMacDinhPhut;
        var failed = false;
        using var client = _clients.CreateClient("RentalCameraApi");
        foreach (var (maCuaHang, maDongMay) in pairs)
        {
            var url = "api/lich-trong?maCuaHang=" + Uri.EscapeDataString(maCuaHang) +
                      "&maDongMay=" + Uri.EscapeDataString(maDongMay) +
                      "&ngayBatDau=" + Uri.EscapeDataString(fromDate.ToString("yyyy-MM-ddTHH:mm:ss")) +
                      "&ngayKetThuc=" + Uri.EscapeDataString(toDate.ToString("yyyy-MM-ddTHH:mm:ss"));
            try
            {
                using var response = await client.GetAsync(url);
                if (!response.IsSuccessStatusCode) { failed = true; continue; }

                var data = await response.Content.ReadFromJsonAsync<JsonElement>();
                result[$"{maCuaHang}|{maDongMay}"] = data.GetProperty("soLuongConTrong").GetInt32();
                buffer = data.GetProperty("bufferPhut").GetInt32();
            }
            catch (Exception ex) when (ex is HttpRequestException or TaskCanceledException or JsonException or KeyNotFoundException)
            {
                failed = true;
            }
        }
        return (result, buffer, failed
            ? "Không lấy được số máy còn trống; các dòng \"Chưa xác minh\" cần kiểm tra lại."
            : null);
    }
}
