using Microsoft.AspNetCore.Mvc;
using Microsoft.EntityFrameworkCore;
using RentalCamera.Data;
using RentalCamera.ViewModels;

namespace RentalCamera.Controllers;

public class DonThueController : BaseController
{
    private readonly RentalCameraDbContext _db;
    public DonThueController(RentalCameraDbContext db) => _db = db;

    public async Task<IActionResult> Index(string? chiNhanh, string? trangThai, DateTime? tuNgay, DateTime? denNgay,
        string? maHopDong, bool quaHan = false, string? giuCho = null)
    {
        // PHÂN QUYỀN: nhân viên luôn bị khóa vào chi nhánh của mình, bỏ qua tham số chiNhanh trên URL.
        if (!IsAdmin) chiNhanh = MaCuaHangNhanVien;

        // Khoảng ngày ngược thì báo rõ thay vì trả danh sách trống không lý do
        if (tuNgay.HasValue && denNgay.HasValue && denNgay.Value.Date < tuNgay.Value.Date)
        {
            TempData["Error"] = "Từ ngày phải trước hoặc bằng đến ngày. Bộ lọc ngày chưa được áp dụng.";
            tuNgay = null;
            denNgay = null;
        }

        var contracts = _db.HopDong.TagWith("DonThue.Index.HopDong").AsNoTracking().Include(x => x.KhachThue).AsQueryable();
        var carts = _db.GioHang.TagWith("DonThue.Index.GioHang").AsNoTracking().Include(x => x.KhachThue).AsQueryable();

        if (!string.IsNullOrWhiteSpace(chiNhanh))
        {
            contracts = contracts.Where(x => x.MaCuaHang == chiNhanh);
            carts = carts.Where(x => _db.ChiTietGioHang.Any(ct => ct.MaGioHang == x.MaGioHang && ct.MaCuaHang == chiNhanh));
        }
        if (!string.IsNullOrWhiteSpace(trangThai))
        {
            contracts = contracts.Where(x => x.TrangThai == trangThai);
            carts = carts.Where(x => x.TrangThai == trangThai);
        }
        if (tuNgay.HasValue)
        {
            var start = tuNgay.Value.Date;
            contracts = contracts.Where(x => x.ThoiGianBanGiao >= start);
            carts = carts.Where(x => x.NgayTao >= start);
        }
        if (denNgay.HasValue)
        {
            var finish = denNgay.Value.Date.AddDays(1);
            contracts = contracts.Where(x => x.ThoiGianBanGiao < finish);
            carts = carts.Where(x => x.NgayTao < finish);
        }
        if (!string.IsNullOrWhiteSpace(maHopDong)) contracts = contracts.Where(x => x.MaHopDong.Contains(maHopDong.Trim()));
        if (quaHan)
        {
            // Lấy giờ của web trước: DateTime.Now viết trong truy vấn sẽ thành giờ SQL Server (container chạy UTC, lệch 7 giờ)
            var now = DateTime.Now;
            contracts = contracts.Where(x => x.TrangThai == "DANG_THUE" && x.ThoiGianTraDuKien < now);
        }
        if (!string.IsNullOrWhiteSpace(giuCho))
        {
            // GiuCho.HetHanLuc lưu theo giờ UTC; job hết hạn có thể đang tắt nên phải so cả thời gian
            var utcNow = DateTime.UtcNow;
            if (giuCho == "CON_HAN")
                carts = carts.Where(x => _db.GiuCho.Any(g => g.MaGioHang == x.MaGioHang &&
                    g.TrangThai == "DANG_GIU" && g.HetHanLuc > utcNow));
            else if (giuCho == "HET_HAN")
                carts = carts.Where(x => _db.GiuCho.Any(g => g.MaGioHang == x.MaGioHang &&
                    (g.TrangThai == "HET_HAN" || (g.TrangThai == "DANG_GIU" && g.HetHanLuc <= utcNow))));
            else carts = carts.Where(x => x.TrangThai == giuCho);
        }

        ViewBag.MaHopDong = maHopDong; ViewBag.QuaHan = quaHan; ViewBag.GiuCho = giuCho;

        // Dropdown chi nhánh: admin thấy tất cả, nhân viên chỉ thấy chi nhánh của mình
        var branchQuery = _db.CuaHang.TagWith("DonThue.Index.CuaHang").AsNoTracking();
        if (!IsAdmin) branchQuery = branchQuery.Where(x => x.MaCuaHang == MaCuaHangNhanVien);
        ViewBag.ChiNhanh = await branchQuery.OrderBy(x => x.TenCuaHang).ToListAsync();

        ViewBag.ChiNhanhDaChon = chiNhanh;
        ViewBag.TrangThaiDaChon = trangThai;
        ViewBag.TuNgay = tuNgay?.ToString("yyyy-MM-dd");
        ViewBag.DenNgay = denNgay?.ToString("yyyy-MM-dd");

        var danhSachGioHang = await carts.OrderByDescending(x => x.NgayTao).ToListAsync();
        var cartIds = danhSachGioHang.Select(x => x.MaGioHang).ToList();
        var cartBranches = await _db.ChiTietGioHang.AsNoTracking()
            .Where(x => cartIds.Contains(x.MaGioHang))
            .Select(x => new { x.MaGioHang, x.MaCuaHang }).ToListAsync();
        var branchByCart = cartBranches.GroupBy(x => x.MaGioHang).ToDictionary(g => g.Key, g => g.First().MaCuaHang);
        var holds = await _db.GiuCho.AsNoTracking()
            .Where(x => cartIds.Contains(x.MaGioHang))
            .Select(x => new { x.MaGioHang, x.NgayTao, x.HetHanLuc }).ToListAsync();
        var latestHoldByCart = holds.GroupBy(x => x.MaGioHang)
            .ToDictionary(g => g.Key, g => g.OrderByDescending(x => x.NgayTao).First());
        foreach (var cart in danhSachGioHang)
        {
            cart.MaCuaHang = branchByCart.TryGetValue(cart.MaGioHang, out var branch) ? branch : "";
            if (latestHoldByCart.TryGetValue(cart.MaGioHang, out var hold))
            {
                // GioHang.NgayTao được Backend ghi lúc giờ UTC, lúc giờ địa phương; GiuCho luôn là UTC nên đáng tin hơn
                cart.NgayTao = UtcSangGioDiaPhuong(hold.NgayTao);
                cart.HetHanGiuCho = UtcSangGioDiaPhuong(hold.HetHanLuc);
            }
        }

        var danhSachHopDong = await contracts.OrderByDescending(x => x.NgayKy).ToListAsync();

        // Cọc chờ xác nhận trong phạm vi chi nhánh, không phụ thuộc bộ lọc của danh sách hợp đồng
        var storeFilter = IsAdmin ? chiNhanh : MaCuaHangNhanVien;
        ViewBag.CocChoXacNhan = await (from payment in _db.ThanhToan.AsNoTracking()
                                       join contract in _db.HopDong.AsNoTracking() on payment.MaHopDong equals contract.MaHopDong
                                       join customer in _db.KhachThue.AsNoTracking() on contract.MaKhachThue equals customer.MaKhachThue
                                       where payment.LoaiThanhToan == "TIEN_COC" && payment.TrangThai == "CHO_THANH_TOAN"
                                             && (string.IsNullOrEmpty(storeFilter) || contract.MaCuaHang == storeFilter)
                                       orderby contract.MaHopDong
                                       select new CocChoXacNhanVM { MaHopDong = contract.MaHopDong, KhachHang = customer.HoTen ?? customer.MaKhachThue, PhuongThuc = payment.PhuongThuc, SoTien = payment.SoTien })
                                      .ToListAsync();

        // Quá giờ hẹn hơn 2 giờ mà chưa bàn giao: cần kiểm tra khách không đến. Hợp đồng chưa giao máy không có NgayGiaoThucTe
        var moc = DateTime.Now.AddHours(-2);
        ViewBag.KhachChuaNhan = await _db.HopDong.AsNoTracking()
            .Where(x => (x.TrangThai == "DA_KY" || x.TrangThai == "CHO_BAN_GIAO") && x.ThoiGianBanGiao <= moc &&
                        (string.IsNullOrEmpty(storeFilter) || x.MaCuaHang == storeFilter) &&
                        !_db.ChiTietHopDong.Any(c => c.MaHopDong == x.MaHopDong && c.NgayGiaoThucTe != null))
            .OrderBy(x => x.ThoiGianBanGiao).Select(x => x.MaHopDong).ToListAsync();

        // Nhân viên phụ trách: chỉ có sau khi hợp đồng được phân bổ máy
        var staffIds = danhSachHopDong.Where(x => x.MaNhanVien != null).Select(x => x.MaNhanVien!).Distinct().ToList();
        ViewBag.TenNhanVien = await _db.NhanVien.AsNoTracking()
            .Where(x => staffIds.Contains(x.MaNhanVien))
            .ToDictionaryAsync(x => x.MaNhanVien, x => x.HoTen);

        return View(new OrderVM { GioHang = danhSachGioHang, HopDong = danhSachHopDong });
    }

    private static DateTime UtcSangGioDiaPhuong(DateTime utc) =>
        DateTime.SpecifyKind(utc, DateTimeKind.Utc).ToLocalTime();

    public async Task<IActionResult> GiuChoDetails(string id)
    {
        var cart = await _db.GioHang.AsNoTracking().Include(x => x.KhachThue).FirstOrDefaultAsync(x => x.MaGioHang == id);
        if (cart == null) return NotFound();

        var maCuaHang = await _db.ChiTietGioHang.AsNoTracking().Where(x => x.MaGioHang == id).Select(x => x.MaCuaHang).FirstOrDefaultAsync();
        // PHÂN QUYỀN: nhân viên chỉ xem giỏ/giữ chỗ thuộc chi nhánh mình
        if (!DuocThaoTacChiNhanh(maCuaHang)) return KhongCoQuyen("Giữ chỗ này thuộc chi nhánh khác.");

        ViewBag.Items = await _db.ChiTietGioHang.AsNoTracking().Include(x => x.DongMay).Where(x => x.MaGioHang == id).ToListAsync();
        cart.MaCuaHang = maCuaHang ?? "";
        var holdCreatedUtc = await _db.GiuCho.AsNoTracking().Where(x => x.MaGioHang == id)
            .OrderByDescending(x => x.NgayTao).Select(x => (DateTime?)x.NgayTao).FirstOrDefaultAsync();
        if (holdCreatedUtc.HasValue) cart.NgayTao = UtcSangGioDiaPhuong(holdCreatedUtc.Value);
        ViewBag.Branch = await _db.CuaHang.AsNoTracking().FirstOrDefaultAsync(x => x.MaCuaHang == maCuaHang);
        return View(cart);
    }

    public async Task<IActionResult> Details(string id)
    {
        var h = await _db.HopDong.Include(x => x.KhachThue).FirstOrDefaultAsync(x => x.MaHopDong == id);
        if (h == null) return NotFound();
        // PHÂN QUYỀN: nhân viên chỉ mở hợp đồng thuộc chi nhánh mình (giống Backend CanAccessContractAsync)
        if (!DuocThaoTacChiNhanh(h.MaCuaHang)) return KhongCoQuyen("Hợp đồng này thuộc chi nhánh khác.");

        var ids = await _db.ChiTietHopDong.Where(x => x.MaHopDong == id).Select(x => x.MaChiTietHopDong).ToListAsync();
        ViewBag.PhiPhat = await _db.PhieuPhat.Where(x => ids.Contains(x.MaChiTietHopDong)).OrderByDescending(x => x.NgayLap).ToListAsync();
        var ct = await _db.ChiTietHopDong.Where(x => x.MaHopDong == id).ToListAsync();
        ViewBag.ChiTiet = ct;
        var tbIds = ct.Select(x => x.MaThietBi).ToList();
        ViewBag.ThietBi = await _db.ThietBi.Include(x => x.DongMay).ThenInclude(x => x!.DanhMuc).Where(x => tbIds.Contains(x.MaThietBi)).ToListAsync();
        ViewBag.ThanhToan = await _db.ThanhToan.Where(x => x.MaHopDong == id).ToListAsync();
        // Số máy cần phân bổ theo đúng nguồn Backend kiểm tra (chi tiết giữ chỗ của hợp đồng)
        var dongCanPhanBo = await (from line in _db.ChiTietGiuCho.AsNoTracking()
                                   join model in _db.DongMay.AsNoTracking() on line.MaDongMay equals model.MaDongMay
                                   join cart in _db.ChiTietGioHang.AsNoTracking() on line.MaChiTietGioHang equals cart.MaChiTietGioHang into carts
                                   from cart in carts.DefaultIfEmpty()
                                   where line.MaGiuCho == h.MaGiuCho
                                   select new { line.MaDongMay, model.TenDongMay, line.SoLuong, model.GiaThueNgay, ThanhTien = cart == null ? 0m : cart.ThanhTien })
                                  .ToListAsync();
        var maDongCan = dongCanPhanBo.Select(x => x.MaDongMay).Distinct().ToList();
        var anhDaiDien = await _db.AnhThietBi.AsNoTracking()
            .Where(x => x.LaAnhDaiDien && maDongCan.Contains(x.MaDongMay))
            .ToListAsync();
        var soNgayThue = Math.Max(1, (int)Math.Ceiling((h.ThoiGianTraDuKien - h.ThoiGianBanGiao).TotalDays));
        // Đơn giá theo số tiền đã chốt trên hợp đồng; thiếu dòng giỏ hàng thì dùng giá niêm yết của dòng máy
        ViewBag.CanPhanBo = dongCanPhanBo
            .GroupBy(x => new { x.MaDongMay, x.TenDongMay, x.GiaThueNgay })
            .Select(g =>
            {
                var soLuong = g.Sum(x => x.SoLuong);
                var thanhTien = g.Sum(x => x.ThanhTien);
                return new PhanBoDongMayVM
                {
                    MaDongMay = g.Key.MaDongMay,
                    TenDongMay = g.Key.TenDongMay,
                    SoLuong = soLuong,
                    DonGiaNgay = thanhTien > 0 && soLuong > 0 ? thanhTien / soLuong / soNgayThue : g.Key.GiaThueNgay,
                    Anh = anhDaiDien.FirstOrDefault(a => a.MaDongMay == g.Key.MaDongMay)?.DuongDanAnh
                };
            })
            .ToList();
        ViewBag.TenCuaHang = await _db.CuaHang.AsNoTracking().Where(x => x.MaCuaHang == h.MaCuaHang).Select(x => x.TenCuaHang).FirstOrDefaultAsync();
        ViewBag.AnhBienBan = await _db.AnhBienBan.AsNoTracking()
            .Where(x => ids.Contains(x.MaChiTietHopDong)).OrderBy(x => x.ThoiGianChup).ToListAsync();
        ViewBag.BienBanNhanTra = await _db.BienBanNhanTra.AsNoTracking().FirstOrDefaultAsync(x => x.MaHopDong == id);
        ViewBag.DaChotQuyetToan = await _db.QuyetToanHopDong.AsNoTracking().AnyAsync(x => x.MaHopDong == id);
        // Máy đủ số lần cho thuê: không đưa vào danh sách phân bổ
        var mayChiNhanh = await _db.ThietBi.AsNoTracking().Where(x => x.MaCuaHang == h.MaCuaHang).Select(x => x.MaThietBi).ToListAsync();
        ViewBag.MayDenHanBaoTri = (await RentalCamera.Services.BaoTriDinhKy.MayDenHanAsync(_db,
            HttpContext.RequestServices.GetRequiredService<IWebHostEnvironment>().ContentRootPath, mayChiNhanh)).ToList();
        // Tiền khách trả dư qua VNPAY chưa lập khoản hoàn
        var maThanhToan = await _db.ThanhToan.AsNoTracking().Where(x => x.MaHopDong == id).Select(x => x.MaThanhToan).ToListAsync();
        var traDu = await _db.YeuCauThanhToanVnpay.AsNoTracking()
            .Where(x => maThanhToan.Contains(x.MaThanhToan) && x.LaThuThua && x.TrangThai == "THANH_CONG")
            .SumAsync(x => (decimal?)x.SoTien) ?? 0;
        var daLapHoan = await _db.ThanhToan.AsNoTracking()
            .Where(x => x.MaHopDong == id && x.LoaiThanhToan == "HOAN_THU_THUA" && (x.TrangThai == "CHO_THANH_TOAN" || x.TrangThai == "DA_HOAN" || x.TrangThai == "THANH_CONG"))
            .SumAsync(x => (decimal?)x.SoTien) ?? 0;
        ViewBag.ThuThuaChuaHoan = Math.Max(0, traDu - daLapHoan);
        // Backend chỉ chuyển phụ lục quá hạn sang "hết hạn" khi có lời gọi GET hợp đồng; web đọc DB nên phải gọi trước
        var nowUtc = DateTime.UtcNow;
        var coPhuLucQuaHan = await _db.PhuLuc.AsNoTracking().AnyAsync(x => x.MaHopDong == id &&
            (x.TrangThai == "CHO_XAC_NHAN" && x.HanXuLyUtc <= nowUtc || x.TrangThai == "CHO_KY" && x.HanKyUtc <= nowUtc));
        if (coPhuLucQuaHan)
        {
            try
            {
                using var client = HttpContext.RequestServices.GetRequiredService<IHttpClientFactory>().CreateClient("RentalCameraApi");
                client.DefaultRequestHeaders.Authorization = new System.Net.Http.Headers.AuthenticationHeaderValue("Bearer", HttpContext.Session.GetString("AccessToken"));
                using var _ = await client.GetAsync($"api/hop-dong/{Uri.EscapeDataString(id)}");
            }
            catch (HttpRequestException)
            {
                // Không gọi được API thì vẫn mở trang; lần mở sau sẽ thử lại
            }
        }
        ViewBag.PhuLuc = await _db.PhuLuc.AsNoTracking().Where(x => x.MaHopDong == id).OrderByDescending(x => x.NgayLap).ToListAsync();
        ViewBag.NhanVienPhuTrach = h.MaNhanVien == null ? null
            : await _db.NhanVien.AsNoTracking().Where(x => x.MaNhanVien == h.MaNhanVien).Select(x => x.HoTen).FirstOrDefaultAsync();
        return View(h);
    }
}
