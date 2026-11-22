using System.Net.Http.Headers;
using System.Net.Http.Json;
using Microsoft.AspNetCore.Mvc;
using Microsoft.EntityFrameworkCore;
using RentalCamera.Data;
using RentalCamera.Models;
using RentalCamera.Services;
using RentalCamera.ViewModels;

namespace RentalCamera.Controllers;

/// <summary>
/// PHÂN QUYỀN THIẾT BỊ
/// - Xem danh sách / thông tin thiết bị: ADMIN và NHÂN VIÊN (để biết thiết bị đang nằm ở chi nhánh nào).
/// - Lịch thuê và lịch sử bảo trì của thiết bị: ADMIN mọi chi nhánh; nhân viên CHỈ dữ liệu chi nhánh mình.
/// - Sửa thiết bị (serial, tình trạng, trạng thái): ADMIN mọi chi nhánh; nhân viên CHỈ thiết bị chi nhánh mình.
/// - Thêm / xóa thiết bị: CHỈ ADMIN.
/// - Giá thuê, tiền cọc, giảm giá (thuộc DÒNG MÁY, dùng chung mọi chi nhánh) và chuyển chi nhánh: CHỈ ADMIN
///   (Backend: PUT /api/dong-may/{id}/gia cũng chỉ cho Admin).
/// - Thêm / xóa ảnh dòng máy (dùng chung mọi chi nhánh): CHỈ ADMIN.
/// </summary>
public class ThietBiController : BaseController
{
    private static readonly string[] TrangThaiHopLe =
        { "SAN_SANG", "DU_PHONG", "DANG_GIU", "DANG_THUE", "BAO_TRI", "HONG", "NGUNG_KINH_DOANH" };

    // Hai trạng thái này do quy trình hợp đồng tự đặt (phân bổ máy / bàn giao), không chọn tay.
    private static readonly string[] TrangThaiDoHopDong = { "DANG_GIU", "DANG_THUE" };

    private readonly RentalCameraDbContext _db;
    private readonly IHttpClientFactory _clients;
    private readonly IWebHostEnvironment _environment;

    public ThietBiController(RentalCameraDbContext db, IHttpClientFactory clients, IWebHostEnvironment environment)
    {
        _db = db;
        _clients = clients;
        _environment = environment;
    }

    protected override string[] GetAllowedRoles() => new[] { "ADMIN", "NHAN_VIEN" };

    public async Task<IActionResult> Index(string? q, string? status, string? category, string? brand, string? modelId,
        decimal? giaTu, decimal? giaDen, string? chiNhanh, string? mode, int trang = 1)
    {
        var x = _db.ThietBi.Include(t => t.DongMay)!.ThenInclude(d => d!.ThuongHieu).Include(t => t.CuaHang).AsQueryable();
        if (!string.IsNullOrWhiteSpace(chiNhanh)) x = x.Where(t => t.MaCuaHang == chiNhanh);
        if (!string.IsNullOrWhiteSpace(modelId)) x = x.Where(t => t.MaDongMay == modelId);
        if (!string.IsNullOrWhiteSpace(category)) x = x.Where(t => t.DongMay!.MaDanhMuc == category);
        if (!string.IsNullOrWhiteSpace(brand)) x = x.Where(t => t.DongMay!.MaThuongHieu == brand);
        if (!string.IsNullOrWhiteSpace(q)) x = x.Where(t => t.MaThietBi.Contains(q) || t.DongMay!.TenDongMay.Contains(q) || t.SoSerial.Contains(q));
        if (!string.IsNullOrWhiteSpace(status)) x = x.Where(t => t.TrangThai == status);
        if (giaTu.HasValue) x = x.Where(t => t.DongMay!.GiaThueNgay >= giaTu.Value);
        if (giaDen.HasValue) x = x.Where(t => t.DongMay!.GiaThueNgay <= giaDen.Value);
        ViewBag.GiaTu = giaTu; ViewBag.GiaDen = giaDen;
        ViewBag.ChiNhanhLoc = chiNhanh;
        // Nhân viên cũng lọc được mọi chi nhánh để biết thiết bị đang nằm ở đâu (chỉ xem)
        ViewBag.DanhSachChiNhanh = await _db.CuaHang.AsNoTracking().OrderBy(c => c.TenCuaHang).ToListAsync();

        // Tab thiết bị vật lý có thể rất dài nên phân trang; tab dòng máy cần đủ dữ liệu để gộp nhóm
        if (mode == "physical")
        {
            var phanTrang = TaoPhanTrang(trang, await x.CountAsync());
            x = x.OrderBy(t => t.DongMay!.TenDongMay).ThenBy(t => t.MaThietBi)
                .Skip(phanTrang.BoQua).Take(phanTrang.KichThuoc);
        }

        var items = await x.ToListAsync();
        var imgs = (await _db.AnhThietBi.Where(a => a.LaAnhDaiDien).ToListAsync())
            .GroupBy(a => a.MaDongMay).ToDictionary(g => g.Key, g => g.First().DuongDanAnh);
        return View(new DeviceVM
        {
            Items = items,
            DanhMuc = await _db.DanhMuc.ToListAsync(),
            ThuongHieu = await _db.ThuongHieu.ToListAsync(),
            Anh = imgs
        });
    }

    /// <summary>Chi tiết một dòng máy: thông tin, giá, ảnh và các thiết bị của dòng máy này (chỉ xem).</summary>
    public async Task<IActionResult> DongMay(string id)
    {
        var dong = await _db.DongMay.AsNoTracking().Include(x => x.DanhMuc).Include(x => x.ThuongHieu)
            .FirstOrDefaultAsync(x => x.MaDongMay == id);
        if (dong == null) return NotFound();
        ViewBag.Anh = await _db.AnhThietBi.AsNoTracking().Where(x => x.MaDongMay == id)
            .OrderByDescending(x => x.LaAnhDaiDien).ThenBy(x => x.ThuTuHienThi).ToListAsync();
        ViewBag.ThietBi = await _db.ThietBi.AsNoTracking().Include(x => x.CuaHang).Where(x => x.MaDongMay == id)
            .OrderBy(x => x.MaCuaHang).ThenBy(x => x.MaThietBi).ToListAsync();
        ViewBag.GiamGia = await DocGiamGia(id);
        return View(dong);
    }

    private async Task<GiamGiaHienThi?> DocGiamGia(string maDongMay)
    {
        using var api = _clients.CreateClient("RentalCameraApi");
        return await GiamGiaDongMay.DocAsync(api, maDongMay, HttpContext.RequestAborted);
    }

    public async Task<IActionResult> Details(string id)
    {
        var x = await _db.ThietBi.Include(t => t.DongMay)!.ThenInclude(d => d!.ThuongHieu).Include(t => t.CuaHang)
            .FirstOrDefaultAsync(t => t.MaThietBi == id);
        if (x == null) return NotFound();

        var thuocChiNhanhMinh = DuocThaoTacChiNhanh(x.MaCuaHang);
        ViewBag.CanEdit = thuocChiNhanhMinh;
        ViewBag.CanManage = IsAdmin;
        ViewBag.GiamGia = await DocGiamGia(x.MaDongMay);
        ViewBag.Anh = await _db.AnhThietBi.Where(a => a.MaDongMay == x.MaDongMay)
            .OrderByDescending(a => a.LaAnhDaiDien).ThenBy(a => a.ThuTuHienThi)
            .Select(a => a.DuongDanAnh).ToListAsync();

        // Thiết bị chi nhánh khác: nhân viên chỉ xem thông tin máy, không xem hợp đồng / phí phạt của chi nhánh đó
        if (!thuocChiNhanhMinh)
        {
            ViewBag.Lich = new List<HopDong>();
            ViewBag.LichSuBaoTri = new List<LichSuBaoTriVM>();
            return View(x);
        }

        var store = MaCuaHangNhanVien;
        ViewBag.Lich = await (from ct in _db.ChiTietHopDong
                              join hd in _db.HopDong on ct.MaHopDong equals hd.MaHopDong
                              where ct.MaThietBi == id && hd.TrangThai != "DA_HUY" &&
                                    (IsAdmin || hd.MaCuaHang == store)
                              orderby hd.ThoiGianBanGiao descending
                              select hd).Take(8).ToListAsync();
        ViewBag.LichSuBaoTri = await LayLichSuBaoTri(id);
        ViewBag.SoLanThueTuBaoTri = (await BaoTriDinhKy.DemSoLanThueAsync(_db, _environment.ContentRootPath, new[] { id }))
            .GetValueOrDefault(id);
        return View(x);
    }

    /// <summary>
    /// Ghép lịch sử bảo trì / hư hỏng của 1 thiết bị từ dữ liệu sẵn có (không cần bảng mới):
    /// 1) Kết quả kiểm tra khi nhận lại có vấn đề (hư hỏng, thiếu phụ kiện, ngoại lệ mất máy...)
    /// 2) Phiếu phạt HU_HONG / THIEU_PHU_KIEN gắn với thiết bị
    /// 3) Ảnh biên bản loại HU_HONG gắn vào từng lần kiểm tra
    /// </summary>
    private async Task<List<LichSuBaoTriVM>> LayLichSuBaoTri(string maThietBi)
    {
        // Thiết bị từng chuyển chi nhánh: nhân viên không thấy hợp đồng / phí phạt phát sinh ở chi nhánh cũ
        var store = MaCuaHangNhanVien;
        var kiemTra = await (from ct in _db.ChiTietHopDong.AsNoTracking()
                             join hd in _db.HopDong.AsNoTracking() on ct.MaHopDong equals hd.MaHopDong
                             where ct.MaThietBi == maThietBi && (IsAdmin || hd.MaCuaHang == store) &&
                                   (ct.CoHuHong || ct.KetQuaKiemTra == "CO_VAN_DE" ||
                                    ct.ThieuPhuKien == true || ct.LoaiNgoaiLeNhanTra != null)
                             select new
                             {
                                 ct.MaChiTietHopDong, hd.MaHopDong, ct.NgayNhanThucTe, hd.ThoiGianTraDuKien,
                                 ct.CoHuHong, ct.ThieuPhuKien, ct.KetQuaKiemTra, ct.TinhTrangLucNhan,
                                 ct.TinhTrangPhuKien, ct.LoaiNgoaiLeNhanTra, ct.LyDoNgoaiLeNhanTra
                             }).ToListAsync();

        var detailIds = kiemTra.Select(k => k.MaChiTietHopDong).ToList();
        var anhHuHong = (await _db.AnhBienBan.AsNoTracking()
                .Where(a => detailIds.Contains(a.MaChiTietHopDong) && a.Loai == "HU_HONG")
                .OrderBy(a => a.ThoiGianChup)
                .Select(a => new { a.MaChiTietHopDong, a.DuongDanAnh }).ToListAsync())
            .GroupBy(a => a.MaChiTietHopDong)
            .ToDictionary(g => g.Key, g => g.Select(a => a.DuongDanAnh).ToList());

        var result = kiemTra.Select(k =>
        {
            var tieuDe = k.LoaiNgoaiLeNhanTra switch
            {
                "BAO_MAT" => "Ngoại lệ nhận trả: báo mất thiết bị",
                "THIEU_THIET_BI" => "Ngoại lệ nhận trả: thiếu thiết bị",
                _ when k.CoHuHong && k.ThieuPhuKien == true => "Phát hiện hư hỏng và thiếu phụ kiện khi nhận lại",
                _ when k.CoHuHong => "Phát hiện hư hỏng khi nhận lại",
                _ when k.ThieuPhuKien == true => "Thiếu phụ kiện khi nhận lại",
                _ => "Kiểm tra nhận lại có vấn đề"
            };
            var moTa = string.Join(" · ", new[] { k.TinhTrangLucNhan, k.TinhTrangPhuKien, k.LyDoNgoaiLeNhanTra }
                .Where(s => !string.IsNullOrWhiteSpace(s)));
            return new LichSuBaoTriVM
            {
                ThoiGian = k.NgayNhanThucTe ?? k.ThoiGianTraDuKien,
                Loai = "KIEM_TRA",
                TieuDe = tieuDe,
                MoTa = string.IsNullOrWhiteSpace(moTa) ? null : moTa,
                MaHopDong = k.MaHopDong,
                Anh = anhHuHong.GetValueOrDefault(k.MaChiTietHopDong) ?? new List<string>()
            };
        }).ToList();

        var phieuPhat = await (from p in _db.PhieuPhat.AsNoTracking()
                               join ct in _db.ChiTietHopDong.AsNoTracking() on p.MaChiTietHopDong equals ct.MaChiTietHopDong
                               join hd in _db.HopDong.AsNoTracking() on ct.MaHopDong equals hd.MaHopDong
                               where ct.MaThietBi == maThietBi && (IsAdmin || hd.MaCuaHang == store) &&
                                     (p.LoaiViPham == "HU_HONG" || p.LoaiViPham == "THIEU_PHU_KIEN")
                               select new LichSuBaoTriVM
                               {
                                   ThoiGian = p.NgayLap,
                                   Loai = "PHIEU_PHAT",
                                   TieuDe = p.LoaiViPham == "HU_HONG" ? "Phiếu bồi thường hư hỏng" : "Phiếu bồi thường thiếu phụ kiện",
                                   MoTa = p.MoTa,
                                   MaHopDong = ct.MaHopDong,
                                   SoTien = p.SoTien,
                                   TrangThai = p.TrangThai
                               }).ToListAsync();

        result.AddRange(phieuPhat);

        // Ảnh chụp khi báo hỏng ở trang Bảo trì, gộp các ảnh của cùng một lần gửi
        var anhBaoHong = AnhBaoTriStore.DanhSach(_environment.ContentRootPath, maThietBi);
        result.AddRange(anhBaoHong.GroupBy(a => a.ThoiGian?.ToString("yyyyMMddHHmm")).Select(g => new LichSuBaoTriVM
        {
            ThoiGian = g.First().ThoiGian,
            Loai = "BAO_HONG",
            TieuDe = "Báo hỏng thiết bị kèm ảnh",
            Anh = g.Select(a => Url.Action("Anh", "BaoTri", new { id = maThietBi, ten = a.Ten })!).ToList()
        }));

        // Từng lần đổi trạng thái bảo trì được web ghi lại
        result.AddRange(BaoTriDinhKy.Doc(_environment.ContentRootPath, maThietBi)
            .Where(s => s.TuTrangThai is "BAO_TRI" or "HONG" || s.DenTrangThai is "BAO_TRI" or "HONG" or "NGUNG_KINH_DOANH")
            .Select(s => new LichSuBaoTriVM
            {
                ThoiGian = s.ThoiGian,
                Loai = "BAO_TRI",
                TieuDe = s.TuDong ? $"Tự động chuyển bảo trì sau {BaoTriDinhKy.SoLanThueToiDa} lần cho thuê"
                    : s.TuTrangThai is "BAO_TRI" or "HONG" && s.DenTrangThai is "SAN_SANG" or "DU_PHONG" ? "Hoàn tất bảo trì"
                    : s.DenTrangThai == "HONG" ? "Báo hỏng thiết bị"
                    : s.DenTrangThai == "NGUNG_KINH_DOANH" ? "Ngừng sử dụng thiết bị"
                    : "Bắt đầu bảo trì",
                MoTa = string.Join(" · ", new[] { NhanHienThi.Ma(s.TuTrangThai) + " → " + NhanHienThi.Ma(s.DenTrangThai), NhanHienThi.Ma(s.TinhTrang), s.NguoiThucHien }
                    .Where(t => !string.IsNullOrWhiteSpace(t) && t != "—"))
            }));

        return result.OrderByDescending(r => r.ThoiGian).ToList();
    }

    [HttpGet]
    public async Task<IActionResult> Create()
    {
        if (!IsAdmin) return KhongCoQuyen("Chỉ quản trị viên được thêm thiết bị.");

        ViewBag.DongMay = await _db.DongMay.OrderBy(x => x.TenDongMay).ToListAsync();
        ViewBag.CuaHang = await ChiNhanhDuocChon(chiHoatDong: true);
        return View(new ThietBi
        {
            // Tình trạng để trống: người thêm phải tự chọn trong danh sách
            NgayNhap = DateTime.Today, TinhTrang = "", TrangThai = "SAN_SANG"
        });
    }

    [HttpPost, ValidateAntiForgeryToken]
    public async Task<IActionResult> Create(ThietBi x, IFormFile? anh)
    {
        if (!IsAdmin) return KhongCoQuyen("Chỉ quản trị viên được thêm thiết bị.");

        if (await _db.ThietBi.AnyAsync(t => t.MaThietBi == x.MaThietBi))
            ModelState.AddModelError("MaThietBi", "Mã thiết bị đã tồn tại.");
        if (await _db.ThietBi.AnyAsync(t => t.SoSerial == x.SoSerial))
            ModelState.AddModelError("SoSerial", "Serial đã tồn tại.");
        if (!await _db.CuaHang.AnyAsync(c => c.MaCuaHang == x.MaCuaHang))
            ModelState.AddModelError("MaCuaHang", "Chi nhánh không hợp lệ.");
        if (string.IsNullOrWhiteSpace(x.TinhTrang))
            ModelState.AddModelError("TinhTrang", "Vui lòng chọn tình trạng thiết bị.");
        if (!TrangThaiHopLe.Contains(x.TrangThai) || TrangThaiDoHopDong.Contains(x.TrangThai))
            ModelState.AddModelError("TrangThai", "Thiết bị mới chỉ được ở trạng thái Sẵn sàng, Dự phòng, Bảo trì, Hỏng hoặc Ngừng kinh doanh.");

        if (!ModelState.IsValid)
        {
            ViewBag.DongMay = await _db.DongMay.OrderBy(d => d.TenDongMay).ToListAsync();
            ViewBag.CuaHang = await ChiNhanhDuocChon(chiHoatDong: false);
            return View(x);
        }

        _db.ThietBi.Add(x);
        await _db.SaveChangesAsync();
        if (anh != null)
        {
            var error = await SaveModelImage(x.MaDongMay, anh);
            if (error != null) TempData["Error"] = error;
        }
        TempData["Ok"] = "Đã thêm thiết bị mới.";
        return RedirectToAction("Index");
    }

    [HttpGet]
    public async Task<IActionResult> Edit(string id)
    {
        var x = await _db.ThietBi
            .Include(t => t.DongMay).ThenInclude(d => d!.ThuongHieu)
            .Include(t => t.CuaHang)
            .FirstOrDefaultAsync(t => t.MaThietBi == id);
        if (x == null) return NotFound();
        if (!DuocThaoTacChiNhanh(x.MaCuaHang))
            return KhongCoQuyen("Bạn chỉ được sửa thiết bị thuộc chi nhánh của mình.");

        // Admin: mọi chi nhánh; nhân viên: chỉ chi nhánh của mình (không đổi được)
        ViewBag.CuaHang = await ChiNhanhDuocChon(chiHoatDong: false);
        ViewBag.GiamGia = await DocGiamGia(x.MaDongMay);

        ViewBag.Anh = await _db.AnhThietBi
            .Where(a => a.MaDongMay == x.MaDongMay)
            .OrderByDescending(a => a.LaAnhDaiDien).ThenBy(a => a.ThuTuHienThi)
            .Select(a => a.DuongDanAnh).ToListAsync();
        return View(x);
    }

    [HttpPost, ValidateAntiForgeryToken]
    public async Task<IActionResult> Edit(string id, string tinhTrang, string trangThai, decimal giaThueNgay, decimal tienCoc,
        string? soSerial, string? maCuaHang, IFormFile? anh)
    {
        var x = await _db.ThietBi
            .Include(t => t.DongMay).ThenInclude(d => d!.ThuongHieu)
            .Include(t => t.CuaHang)
            .FirstOrDefaultAsync(t => t.MaThietBi == id);
        if (x == null) return NotFound();
        if (!DuocThaoTacChiNhanh(x.MaCuaHang))
            return KhongCoQuyen("Bạn chỉ được sửa thiết bị thuộc chi nhánh của mình.");

        // Nhân viên không được đổi chi nhánh của thiết bị
        if (!IsAdmin) maCuaHang = x.MaCuaHang;

        // Khi lỗi: hiện lại form với đúng dữ liệu vừa nhập. Giá trị chỉ gán trong bộ nhớ, không có SaveChanges nên không lưu.
        async Task<IActionResult> HienLaiForm(string loi)
        {
            TempData["Error"] = loi;
            x.SoSerial = soSerial ?? "";
            x.TinhTrang = tinhTrang ?? "";
            if (TrangThaiHopLe.Contains(trangThai) && !TrangThaiDoHopDong.Contains(trangThai)) x.TrangThai = trangThai;
            if (IsAdmin && x.DongMay != null)
            {
                if (!string.IsNullOrWhiteSpace(maCuaHang)) x.MaCuaHang = maCuaHang;
                x.DongMay.GiaThueNgay = giaThueNgay;
                x.DongMay.TienCoc = tienCoc;
            }
            ViewBag.CuaHang = await ChiNhanhDuocChon(chiHoatDong: false);
            ViewBag.GiamGia = await DocGiamGia(x.MaDongMay);
            ViewBag.Anh = await _db.AnhThietBi.AsNoTracking()
                .Where(a => a.MaDongMay == x.MaDongMay)
                .OrderByDescending(a => a.LaAnhDaiDien).ThenBy(a => a.ThuTuHienThi)
                .Select(a => a.DuongDanAnh).ToListAsync();
            return View(x);
        }

        if (IsAdmin && (giaThueNgay < 0 || tienCoc < 0))
            return await HienLaiForm("Giá thuê, tiền cọc phải từ 0 trở lên.");
        if (string.IsNullOrWhiteSpace(tinhTrang))
            return await HienLaiForm("Vui lòng nhập tình trạng thiết bị.");
        if (string.IsNullOrWhiteSpace(soSerial) || string.IsNullOrWhiteSpace(maCuaHang) ||
            !await _db.CuaHang.AnyAsync(c => c.MaCuaHang == maCuaHang))
            return await HienLaiForm("Vui lòng nhập số serial và chọn chi nhánh hợp lệ.");
        if (await _db.ThietBi.AnyAsync(t => t.MaThietBi != id && t.SoSerial == soSerial.Trim()))
            return await HienLaiForm("Số serial này đã được dùng cho thiết bị khác.");
        if (!TrangThaiHopLe.Contains(trangThai))
            return await HienLaiForm("Trạng thái thiết bị không hợp lệ.");
        if (trangThai != x.TrangThai && TrangThaiDoHopDong.Contains(trangThai))
            return await HienLaiForm("Trạng thái Đang giữ / Đang thuê do quy trình hợp đồng tự cập nhật, không chọn tay.");
        if (maCuaHang != x.MaCuaHang && TrangThaiDoHopDong.Contains(x.TrangThai))
            return await HienLaiForm("Thiết bị đang giữ/đang thuê, không thể chuyển chi nhánh.");

        // Đổi trạng thái qua API Backend (có kiểm tra hợp đồng đang thuê / chờ bàn giao)
        if (trangThai != x.TrangThai)
        {
            var apiError = await DoiTrangThaiQuaApi(id, trangThai, tinhTrang);
            if (apiError != null) return await HienLaiForm(apiError);
            BaoTriDinhKy.Ghi(_environment.ContentRootPath, id, x.TrangThai, trangThai, tinhTrang.Trim(), HttpContext.Session.GetString("User"));
        }

        // Các trường còn lại lưu bằng EF (KHÔNG gán x.TrangThai để không ghi đè kết quả API)
        x.SoSerial = soSerial.Trim();
        x.TinhTrang = tinhTrang.Trim();
        if (IsAdmin)
        {
            x.MaCuaHang = maCuaHang;
            if (x.DongMay != null)
            {
                // Giá thuộc DÒNG MÁY => thay đổi áp dụng cho mọi thiết bị cùng dòng ở mọi chi nhánh.
                // Giảm giá chỉ chỉnh ở Danh mục & dòng máy, không chỉnh từ trang thiết bị.
                x.DongMay.GiaThueNgay = giaThueNgay;
                x.DongMay.TienCoc = tienCoc;
            }
        }
        await _db.SaveChangesAsync();

        // Ảnh thuộc DÒNG MÁY (dùng chung mọi chi nhánh) => chỉ admin được thêm
        if (anh != null && IsAdmin)
        {
            var error = await SaveModelImage(x.MaDongMay, anh);
            if (error != null)
            {
                TempData["Error"] = error;
                return RedirectToAction("Edit", new { id });
            }
        }
        TempData["Ok"] = IsAdmin ? "Đã cập nhật thiết bị và giá thuê." : "Đã cập nhật thiết bị.";
        return RedirectToAction("Details", new { id });
    }

    [HttpPost, ValidateAntiForgeryToken]
    public async Task<IActionResult> Delete(string id)
    {
        if (!IsAdmin) return KhongCoQuyen("Chỉ quản trị viên được xóa thiết bị.");

        var x = await _db.ThietBi.FindAsync(id);
        if (x == null) return NotFound();

        var used = await _db.ChiTietHopDong.AnyAsync(c => c.MaThietBi == id);
        if (used)
        {
            TempData["Error"] = "Không thể xóa thiết bị đã phát sinh hợp đồng. Hãy chuyển trạng thái sang ngừng sử dụng/hỏng.";
            return RedirectToAction("Details", new { id });
        }
        _db.ThietBi.Remove(x);
        await _db.SaveChangesAsync();
        TempData["Ok"] = "Đã xóa thiết bị.";
        return RedirectToAction("Index");
    }

    [HttpPost, ValidateAntiForgeryToken]
    public async Task<IActionResult> DeleteImage(string id, string imageUrl)
    {
        // Ảnh thuộc DÒNG MÁY (dùng chung mọi chi nhánh) => chỉ admin được xóa
        if (!IsAdmin) return KhongCoQuyen("Chỉ quản trị viên được xóa ảnh dòng máy.");

        var device = await _db.ThietBi.AsNoTracking().FirstOrDefaultAsync(x => x.MaThietBi == id);
        if (device == null) return NotFound();

        var image = await _db.AnhThietBi.FirstOrDefaultAsync(x =>
            x.MaDongMay == device.MaDongMay && x.DuongDanAnh == imageUrl);
        if (image == null)
        {
            TempData["Error"] = "Không tìm thấy ảnh cần xóa.";
            return RedirectToAction("Edit", new { id });
        }

        var oldPath = image.DuongDanAnh;
        var wasCover = image.LaAnhDaiDien;
        _db.AnhThietBi.Remove(image);

        // Nếu xóa ảnh đại diện, chọn ảnh còn lại làm đại diện
        if (wasCover)
        {
            var nextImage = await _db.AnhThietBi
                .Where(x => x.MaDongMay == device.MaDongMay && x.MaAnh != image.MaAnh)
                .OrderBy(x => x.ThuTuHienThi)
                .FirstOrDefaultAsync();
            if (nextImage != null) nextImage.LaAnhDaiDien = true;
        }
        await _db.SaveChangesAsync();

        // Chỉ xóa file nằm trong thư mục upload được quản lý
        const string uploadPrefix = "/uploads/devices/";
        if (!string.IsNullOrWhiteSpace(oldPath) && oldPath.StartsWith(uploadPrefix, StringComparison.OrdinalIgnoreCase))
        {
            var physicalPath = Path.Combine(Directory.GetCurrentDirectory(), "wwwroot", "uploads", "devices",
                Path.GetFileName(oldPath));
            var stillUsed = await _db.AnhThietBi.AnyAsync(x => x.DuongDanAnh == oldPath);
            if (!stillUsed && System.IO.File.Exists(physicalPath))
            {
                try { System.IO.File.Delete(physicalPath); }
                catch (IOException) { }
                catch (UnauthorizedAccessException) { }
            }
        }

        TempData["Ok"] = "Đã xóa ảnh thiết bị thành công.";
        return RedirectToAction("Edit", new { id });
    }

    // ===================== HÀM PHỤ =====================

    /// <summary>Danh sách chi nhánh cho dropdown: admin thấy tất cả, nhân viên chỉ chi nhánh mình.</summary>
    private async Task<List<CuaHang>> ChiNhanhDuocChon(bool chiHoatDong)
    {
        var query = _db.CuaHang.AsNoTracking();
        if (!IsAdmin) query = query.Where(c => c.MaCuaHang == MaCuaHangNhanVien);
        else if (chiHoatDong) query = query.Where(c => c.TrangThai == "HOAT_DONG");
        return await query.OrderBy(c => c.TenCuaHang).ToListAsync();
    }

    /// <summary>Gọi PUT api/thiet-bi/{id}/trang-thai. Trả về null nếu thành công, ngược lại là thông báo lỗi.</summary>
    private async Task<string?> DoiTrangThaiQuaApi(string id, string trangThai, string? tinhTrang)
    {
        var token = HttpContext.Session.GetString("AccessToken");
        if (string.IsNullOrWhiteSpace(token)) return "Phiên đăng nhập đã hết hạn, vui lòng đăng nhập lại.";
        try
        {
            using var client = _clients.CreateClient("RentalCameraApi");
            client.DefaultRequestHeaders.Authorization = new AuthenticationHeaderValue("Bearer", token);
            using var response = await client.PutAsJsonAsync($"api/thiet-bi/{Uri.EscapeDataString(id)}/trang-thai",
                new { TrangThai = trangThai, TinhTrang = string.IsNullOrWhiteSpace(tinhTrang) ? null : tinhTrang.Trim() });
            return response.IsSuccessStatusCode ? null : await BaoTriController.ReadApiError(response);
        }
        catch (HttpRequestException)
        {
            return "Không kết nối được hệ thống để đổi trạng thái. Vui lòng thử lại sau.";
        }
    }

    private async Task<string?> SaveModelImage(string modelId, IFormFile image)
    {
        var types = new[] { "image/jpeg", "image/png", "image/webp" };
        if (!types.Contains(image.ContentType) || image.Length == 0 || image.Length > 5 * 1024 * 1024)
            return "Ảnh phải là JPG/PNG/WebP và tối đa 5 MB.";
        var ext = image.ContentType == "image/png" ? ".png" : image.ContentType == "image/webp" ? ".webp" : ".jpg";
        var folder = Path.Combine(Directory.GetCurrentDirectory(), "wwwroot", "uploads", "devices");
        Directory.CreateDirectory(folder);
        var name = Guid.NewGuid().ToString("N") + ext;
        var full = Path.Combine(folder, name);
        await using (var fs = System.IO.File.Create(full)) await image.CopyToAsync(fs);
        var has = await _db.AnhThietBi.AnyAsync(a => a.MaDongMay == modelId && a.LaAnhDaiDien);
        _db.AnhThietBi.Add(new AnhThietBi
        {
            MaAnh = "A" + Guid.NewGuid().ToString("N")[..19],
            MaDongMay = modelId,
            DuongDanAnh = "/uploads/devices/" + name,
            LaAnhDaiDien = !has,
            ThuTuHienThi = await _db.AnhThietBi.CountAsync(a => a.MaDongMay == modelId) + 1
        });
        await _db.SaveChangesAsync();
        return null;
    }
}
