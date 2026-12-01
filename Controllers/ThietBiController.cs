using System.Net.Http.Json;
using System.Text.Json;
using Microsoft.AspNetCore.Mvc;
using RentalCamera.Models;
using RentalCamera.Services;
using RentalCamera.ViewModels;

namespace RentalCamera.Controllers;

/// <summary>
/// PHÂN QUYỀN THIẾT BỊ (mọi dữ liệu đọc và ghi qua API Backend)
/// - Xem danh sách / thông tin thiết bị: ADMIN mọi chi nhánh; NHÂN VIÊN chi nhánh mình (API /api/thiet-bi tự giới hạn).
/// - Sửa thiết bị (serial, tình trạng, trạng thái): ADMIN mọi chi nhánh; nhân viên CHỈ thiết bị chi nhánh mình.
/// - Thêm thiết bị: CHỈ ADMIN. Backend không có API xóa thiết bị hay chuyển chi nhánh.
/// - Giá thuê, tiền cọc (thuộc DÒNG MÁY): CHỈ ADMIN (PUT /api/dong-may/{id}/gia).
/// - Thêm / xóa ảnh dòng máy: CHỈ ADMIN (/api/dong-may/{id}/anh).
/// </summary>
public class ThietBiController : BaseController
{
    private static readonly string[] TrangThaiHopLe =
        { "SAN_SANG", "DU_PHONG", "DANG_GIU", "DANG_THUE", "BAO_TRI", "HONG", "NGUNG_KINH_DOANH" };

    // Hai trạng thái này do quy trình hợp đồng tự đặt (phân bổ máy / bàn giao), không chọn tay.
    private static readonly string[] TrangThaiDoHopDong = { "DANG_GIU", "DANG_THUE" };

    private readonly IHttpClientFactory _clients;
    private readonly IWebHostEnvironment _environment;

    public ThietBiController(IHttpClientFactory clients, IWebHostEnvironment environment)
    {
        _clients = clients;
        _environment = environment;
    }

    protected override string[] GetAllowedRoles() => new[] { "ADMIN", "NHAN_VIEN" };

    private Task<List<ApiDto.ThietBiApi>> DocThietBiAsync(string query = "") =>
        Api.GetAsync<List<ApiDto.ThietBiApi>>("api/thiet-bi" + (query == "" ? "" : "?" + query));

    private async Task<ApiDto.ThietBiApi?> TimThietBiAsync(string id) =>
        await Api.TimAsync<ApiDto.ThietBiApi>($"api/thiet-bi/{Uri.EscapeDataString(id)}");

    public async Task<IActionResult> Index(string? q, string? status, string? category, string? brand, string? modelId,
        decimal? giaTu, decimal? giaDen, string? chiNhanh, string? mode, int trang = 1)
    {
        try
        {
            var rows = await DocThietBiAsync(string.IsNullOrWhiteSpace(chiNhanh) ? "" : "maCuaHang=" + Uri.EscapeDataString(chiNhanh));
            IEnumerable<ApiDto.ThietBiApi> x = rows;
            if (!string.IsNullOrWhiteSpace(modelId)) x = x.Where(t => t.MaDongMay == modelId);
            if (!string.IsNullOrWhiteSpace(category)) x = x.Where(t => t.MaDanhMuc == category);
            if (!string.IsNullOrWhiteSpace(brand)) x = x.Where(t => t.MaThuongHieu == brand);
            if (!string.IsNullOrWhiteSpace(q)) x = x.Where(t => t.MaThietBi.Contains(q, StringComparison.OrdinalIgnoreCase) ||
                t.TenDongMay.Contains(q, StringComparison.OrdinalIgnoreCase) || t.SoSerial.Contains(q, StringComparison.OrdinalIgnoreCase));
            if (!string.IsNullOrWhiteSpace(status)) x = x.Where(t => t.TrangThai == status);
            if (giaTu.HasValue) x = x.Where(t => t.GiaThueNgay >= giaTu.Value);
            if (giaDen.HasValue) x = x.Where(t => t.GiaThueNgay <= giaDen.Value);
            ViewBag.GiaTu = giaTu; ViewBag.GiaDen = giaDen;
            ViewBag.ChiNhanhLoc = chiNhanh;
            ViewBag.DanhSachChiNhanh = await LayChiNhanhAsync();

            var list = x.ToList();
            // Tab thiết bị vật lý có thể rất dài nên phân trang; tab dòng máy cần đủ dữ liệu để gộp nhóm
            if (mode == "physical")
            {
                var phanTrang = TaoPhanTrang(trang, list.Count);
                list = list.OrderBy(t => t.TenDongMay).ThenBy(t => t.MaThietBi)
                    .Skip(phanTrang.BoQua).Take(phanTrang.KichThuoc).ToList();
            }

            return View(new DeviceVM
            {
                Items = list.Select(t => t.ToEntity()).ToList(),
                DanhMuc = await Api.GetAsync<List<DanhMuc>>("api/danh-muc"),
                ThuongHieu = await Api.GetAsync<List<ThuongHieu>>("api/thuong-hieu"),
                Anh = rows.Where(t => t.AnhDaiDien != null).GroupBy(t => t.MaDongMay).ToDictionary(g => g.Key, g => RentalCamera.Controllers.SnapLeaseController.DuongDanHienThiAnh(g.First().AnhDaiDien!))
            });
        }
        catch (ApiException ex) { return LoiApi(ex); }
    }

    private sealed class DongMayChiTietApi
    {
        public string MaDongMay { get; set; } = "";
        public string TenDongMay { get; set; } = "";
        public string? MoTa { get; set; }
        public decimal GiaThueNgay { get; set; }
        public decimal TienCoc { get; set; }
        public decimal PhanTramGiamGiaCauHinh { get; set; }
        public string MaDanhMuc { get; set; } = "";
        public string? TenDanhMuc { get; set; }
        public string MaThuongHieu { get; set; } = "";
        public string? TenThuongHieu { get; set; }
        public List<ApiDto.AnhApi> Anh { get; set; } = new();
    }

    /// <summary>Chi tiết một dòng máy: thông tin, giá, ảnh và các thiết bị của dòng máy này (chỉ xem).</summary>
    public async Task<IActionResult> DongMay(string id)
    {
        try
        {
            var d = await Api.TimAsync<DongMayChiTietApi>($"api/dong-may/{Uri.EscapeDataString(id)}");
            if (d == null) return NotFound();
            var dong = new DongMay
            {
                MaDongMay = d.MaDongMay, TenDongMay = d.TenDongMay, MoTa = d.MoTa, GiaThueNgay = d.GiaThueNgay, TienCoc = d.TienCoc,
                PhanTramGiamGia = d.PhanTramGiamGiaCauHinh, MaDanhMuc = d.MaDanhMuc, MaThuongHieu = d.MaThuongHieu,
                DanhMuc = new DanhMuc { MaDanhMuc = d.MaDanhMuc, TenDanhMuc = d.TenDanhMuc ?? d.MaDanhMuc },
                ThuongHieu = new ThuongHieu { MaThuongHieu = d.MaThuongHieu, TenThuongHieu = d.TenThuongHieu ?? d.MaThuongHieu }
            };
            ViewBag.Anh = d.Anh.OrderByDescending(a => a.LaAnhDaiDien).ThenBy(a => a.ThuTuHienThi)
                .Select(a => new AnhThietBi { MaAnh = a.MaAnh, MaDongMay = id, DuongDanAnh = RentalCamera.Controllers.SnapLeaseController.DuongDanHienThiAnh(a.DuongDanAnh), LaAnhDaiDien = a.LaAnhDaiDien, ThuTuHienThi = a.ThuTuHienThi })
                .ToList();
            ViewBag.ThietBi = (await DocThietBiAsync("maDongMay=" + Uri.EscapeDataString(id)))
                .OrderBy(x => x.MaCuaHang).ThenBy(x => x.MaThietBi).Select(x => x.ToEntity()).ToList();
            ViewBag.GiamGia = await DocGiamGia(id);
            return View(dong);
        }
        catch (ApiException ex) { return LoiApi(ex); }
    }

    private async Task<GiamGiaHienThi?> DocGiamGia(string maDongMay)
    {
        using var api = _clients.CreateClient("RentalCameraApi");
        return await GiamGiaDongMay.DocAsync(api, maDongMay, HttpContext.RequestAborted);
    }

    private sealed class LichSuThueApi
    {
        public string MaHopDong { get; set; } = "";
        public string MaKhachThue { get; set; } = "";
        public string TrangThai { get; set; } = "";
        public DateTime ThoiGianBanGiao { get; set; }
        public DateTime ThoiGianTraDuKien { get; set; }
        public DateTime? NgayGiaoThucTe { get; set; }
        public DateTime? NgayNhanThucTe { get; set; }
        public string? TinhTrangLucNhan { get; set; }
        public bool CoHuHong { get; set; }
    }

    public async Task<IActionResult> Details(string id)
    {
        try
        {
            var api = await TimThietBiAsync(id);
            if (api == null) return NotFound();
            var x = api.ToEntity();

            ViewBag.CanEdit = DuocThaoTacChiNhanh(x.MaCuaHang);
            ViewBag.CanManage = IsAdmin;
            ViewBag.GiamGia = await DocGiamGia(x.MaDongMay);
            ViewBag.Anh = (api.Anh ?? new()).OrderByDescending(a => a.LaAnhDaiDien).ThenBy(a => a.ThuTuHienThi)
                .Select(a => RentalCamera.Controllers.SnapLeaseController.DuongDanHienThiAnh(a.DuongDanAnh)).ToList();

            // Lịch sử thuê của thiết bị (API chỉ cho Admin hoặc nhân viên đúng chi nhánh)
            var lichSu = await Api.GetAsync<List<LichSuThueApi>>($"api/thiet-bi/{Uri.EscapeDataString(id)}/lich-su");
            ViewBag.Lich = lichSu.Where(h => h.TrangThai != "DA_HUY").OrderByDescending(h => h.ThoiGianBanGiao).Take(8)
                .Select(h => new HopDong
                {
                    MaHopDong = h.MaHopDong, MaKhachThue = h.MaKhachThue, TrangThai = h.TrangThai,
                    ThoiGianBanGiao = h.ThoiGianBanGiao, ThoiGianTraDuKien = h.ThoiGianTraDuKien, MaCuaHang = x.MaCuaHang
                }).ToList();
            var phieu = await Api.GetAsync<List<ApiDto.PhieuBaoTriApi>>($"api/bao-tri?maThietBi={Uri.EscapeDataString(id)}");
            var huHong = await Api.GetAsync<List<ApiDto.HuHongApi>>($"api/thiet-bi/{Uri.EscapeDataString(id)}/hu-hong");
            var phieuPhat = (await Api.GetAsync<List<PhieuPhatThietBiApi>>("api/phieu-phat")).Where(p => p.MaThietBi == id).ToList();
            ViewBag.LichSuBaoTri = LayLichSuBaoTri(lichSu, phieu, huHong, phieuPhat);
            var moc = BaoTriDinhKy.MocBaoTriGanNhat(id, phieu);
            ViewBag.SoLanThueTuBaoTri = lichSu.Count(h => h.NgayNhanThucTe != null && h.TrangThai != "DA_HUY" && (moc == null || h.NgayNhanThucTe > moc));
            return View(x);
        }
        catch (ApiException ex) { return LoiApi(ex); }
    }

    /// <summary>
    /// Lịch sử bảo trì / hư hỏng, lấy hoàn toàn từ API: lần nhận lại có hư hỏng (/api/thiet-bi/{id}/lich-su),
    /// phiếu bảo trì (/api/bao-tri) và hư hỏng đã ghi nhận (/api/thiet-bi/{id}/hu-hong).
    /// </summary>
    private sealed class PhieuPhatThietBiApi { public string MaThietBi { get; set; } = ""; public string MaHopDong { get; set; } = ""; public string LoaiViPham { get; set; } = ""; public decimal SoTien { get; set; } public string? MoTa { get; set; } public DateTime NgayLap { get; set; } public string TrangThai { get; set; } = ""; }

    private static List<LichSuBaoTriVM> LayLichSuBaoTri(List<LichSuThueApi> lichSu, List<ApiDto.PhieuBaoTriApi> phieu, List<ApiDto.HuHongApi> huHong, List<PhieuPhatThietBiApi> phieuPhat)
    {
        var result = lichSu.Where(k => k.CoHuHong).Select(k => new LichSuBaoTriVM
        {
            ThoiGian = k.NgayNhanThucTe ?? k.ThoiGianTraDuKien,
            Loai = "KIEM_TRA",
            TieuDe = "Phát hiện hư hỏng khi nhận lại",
            MoTa = string.IsNullOrWhiteSpace(k.TinhTrangLucNhan) ? null : k.TinhTrangLucNhan,
            MaHopDong = k.MaHopDong,
            Anh = new List<string>()
        }).ToList();

        result.AddRange(phieu.Select(p => new LichSuBaoTriVM
        {
            ThoiGian = GiamGiaDongMay.GioVietNam(p.ThoiGianHoanTat ?? p.ThoiGianTao),
            Loai = "BAO_TRI",
            TieuDe = p.TrangThai switch
            {
                "HOAN_TAT" => "Hoàn tất bảo trì",
                "HUY" => "Hủy phiếu bảo trì",
                "DANG_XU_LY" => "Đang bảo trì",
                _ => "Bắt đầu bảo trì"
            },
            MoTa = string.Join(" · ", new[] { p.MoTaLoi, p.GhiChu, p.ChiPhiThucTe is > 0 ? $"Chi phí {p.ChiPhiThucTe:N0} đ" : null }
                .Where(s => !string.IsNullOrWhiteSpace(s))),
            TrangThai = p.TrangThai
        }));

        result.AddRange(huHong.Select(h => new LichSuBaoTriVM
        {
            ThoiGian = GiamGiaDongMay.GioVietNam(h.ThoiGianGhiNhan),
            Loai = "BAO_HONG",
            TieuDe = "Báo hỏng thiết bị (" + (h.MucDo switch { "NHE" => "nhẹ", "NANG" => "nặng", _ => "trung bình" }) + ")",
            MoTa = string.Join(" · ", new[] { h.MoTa, h.TinhTrangSauSuaChua, h.ChiPhiSuaChua > 0 ? $"Chi phí sửa {h.ChiPhiSuaChua:N0} đ" : null }
                .Where(s => !string.IsNullOrWhiteSpace(s))),
            TrangThai = h.TrangThai,
            Anh = new List<string>()
        }));

        // Phiếu bồi thường hư hỏng / thiếu phụ kiện gắn với thiết bị (/api/phieu-phat)
        result.AddRange(phieuPhat.Where(p => p.LoaiViPham is "HU_HONG" or "THIEU_PHU_KIEN").Select(p => new LichSuBaoTriVM
        {
            ThoiGian = p.NgayLap,
            Loai = "PHIEU_PHAT",
            TieuDe = p.LoaiViPham == "HU_HONG" ? "Phiếu bồi thường hư hỏng" : "Phiếu bồi thường thiếu phụ kiện",
            MoTa = p.MoTa,
            MaHopDong = p.MaHopDong,
            SoTien = p.SoTien,
            TrangThai = p.TrangThai
        }));

        return result.OrderByDescending(r => r.ThoiGian).ToList();
    }

    private sealed class DongMayDongApi
    {
        public string MaDongMay { get; set; } = "";
        public string TenDongMay { get; set; } = "";
    }

    private async Task<List<DongMay>> DocDongMayAsync()
    {
        var ds = new List<DongMay>();
        for (var trang = 1; trang <= 50; trang++)
        {
            var page = await Api.GetAsync<BackendApi.TrangDuLieu<DongMayDongApi>>($"api/dong-may?trang={trang}&kichThuocTrang=100");
            ds.AddRange(page.DuLieu.Select(x => new DongMay { MaDongMay = x.MaDongMay, TenDongMay = x.TenDongMay }));
            if (ds.Count >= page.TongSo || page.DuLieu.Count == 0) break;
        }
        return ds.OrderBy(x => x.TenDongMay).ToList();
    }

    [HttpGet]
    public async Task<IActionResult> Create()
    {
        if (!IsAdmin) return KhongCoQuyen("Chỉ quản trị viên được thêm thiết bị.");
        try
        {
            ViewBag.DongMay = await DocDongMayAsync();
            ViewBag.CuaHang = await ChiNhanhDuocChon(chiHoatDong: true);
        }
        catch (ApiException ex) { return LoiApi(ex); }
        // Tình trạng để trống: người thêm phải tự chọn trong danh sách
        return View(new ThietBi { NgayNhap = DateTime.Today, TinhTrang = "", TrangThai = "SAN_SANG" });
    }

    /// <summary>Mã thiết bị do Backend tự sinh; Backend kiểm tra trùng serial, chi nhánh và dòng máy.</summary>
    [HttpPost, ValidateAntiForgeryToken]
    public async Task<IActionResult> Create(ThietBi x, IFormFile? anh)
    {
        if (!IsAdmin) return KhongCoQuyen("Chỉ quản trị viên được thêm thiết bị.");
        ModelState.Remove("MaThietBi");
        if (string.IsNullOrWhiteSpace(x.TinhTrang))
            ModelState.AddModelError("TinhTrang", "Vui lòng chọn tình trạng thiết bị.");
        if (!TrangThaiHopLe.Contains(x.TrangThai) || TrangThaiDoHopDong.Contains(x.TrangThai))
            ModelState.AddModelError("TrangThai", "Thiết bị mới chỉ được ở trạng thái Sẵn sàng, Dự phòng, Bảo trì, Hỏng hoặc Ngừng kinh doanh.");

        if (ModelState.IsValid)
        {
            var (ok, loi, _) = await Api.GuiAsync(HttpMethod.Post, "api/thiet-bi", new
            {
                MaDongMay = x.MaDongMay, MaCuaHang = x.MaCuaHang, SoSerial = x.SoSerial?.Trim() ?? "",
                TinhTrang = x.TinhTrang.Trim(), TrangThai = x.TrangThai,
                NgayNhap = x.NgayNhap.HasValue ? DateOnly.FromDateTime(x.NgayNhap.Value) : (DateOnly?)null
            });
            if (ok)
            {
                if (anh != null)
                {
                    var error = await SaveModelImage(x.MaDongMay, anh);
                    if (error != null) TempData["Error"] = error;
                }
                TempData["Ok"] = "Đã thêm thiết bị mới.";
                return RedirectToAction("Index");
            }
            ModelState.AddModelError("", loi);
        }

        try
        {
            ViewBag.DongMay = await DocDongMayAsync();
            ViewBag.CuaHang = await ChiNhanhDuocChon(chiHoatDong: false);
        }
        catch (ApiException ex) { return LoiApi(ex); }
        return View(x);
    }

    [HttpGet]
    public async Task<IActionResult> Edit(string id)
    {
        try
        {
            var api = await TimThietBiAsync(id);
            if (api == null) return NotFound();
            if (!DuocThaoTacChiNhanh(api.MaCuaHang))
                return KhongCoQuyen("Bạn chỉ được sửa thiết bị thuộc chi nhánh của mình.");
            ViewBag.CuaHang = await ChiNhanhDuocChon(chiHoatDong: false);
            ViewBag.GiamGia = await DocGiamGia(api.MaDongMay);
            ViewBag.Anh = (api.Anh ?? new()).OrderByDescending(a => a.LaAnhDaiDien).ThenBy(a => a.ThuTuHienThi).Select(a => RentalCamera.Controllers.SnapLeaseController.DuongDanHienThiAnh(a.DuongDanAnh)).ToList();
            return View(api.ToEntity());
        }
        catch (ApiException ex) { return LoiApi(ex); }
    }

    [HttpPost, ValidateAntiForgeryToken]
    public async Task<IActionResult> Edit(string id, string tinhTrang, string trangThai, decimal giaThueNgay, decimal tienCoc,
        string? soSerial, string? maCuaHang, IFormFile? anh)
    {
        ApiDto.ThietBiApi? api;
        try { api = await TimThietBiAsync(id); }
        catch (ApiException ex) { return LoiApi(ex); }
        if (api == null) return NotFound();
        if (!DuocThaoTacChiNhanh(api.MaCuaHang))
            return KhongCoQuyen("Bạn chỉ được sửa thiết bị thuộc chi nhánh của mình.");
        var x = api.ToEntity();

        // Nhân viên không được đổi chi nhánh của thiết bị
        if (!IsAdmin) maCuaHang = x.MaCuaHang;

        // Khi lỗi: hiện lại form với đúng dữ liệu vừa nhập (chưa lưu gì)
        async Task<IActionResult> HienLaiForm(string loi)
        {
            TempData["Error"] = loi;
            x.SoSerial = soSerial ?? "";
            x.TinhTrang = tinhTrang ?? "";
            if (TrangThaiHopLe.Contains(trangThai) && !TrangThaiDoHopDong.Contains(trangThai)) x.TrangThai = trangThai;
            if (IsAdmin && x.DongMay != null)
            {
                x.DongMay.GiaThueNgay = giaThueNgay;
                x.DongMay.TienCoc = tienCoc;
            }
            try
            {
                ViewBag.CuaHang = await ChiNhanhDuocChon(chiHoatDong: false);
                ViewBag.GiamGia = await DocGiamGia(x.MaDongMay);
            }
            catch (ApiException ex) { return LoiApi(ex); }
            ViewBag.Anh = (api.Anh ?? new()).OrderByDescending(a => a.LaAnhDaiDien).ThenBy(a => a.ThuTuHienThi).Select(a => RentalCamera.Controllers.SnapLeaseController.DuongDanHienThiAnh(a.DuongDanAnh)).ToList();
            return View(x);
        }

        if (IsAdmin && (giaThueNgay < 0 || tienCoc < 0))
            return await HienLaiForm("Giá thuê, tiền cọc phải từ 0 trở lên.");
        if (string.IsNullOrWhiteSpace(tinhTrang))
            return await HienLaiForm("Vui lòng nhập tình trạng thiết bị.");
        if (string.IsNullOrWhiteSpace(soSerial))
            return await HienLaiForm("Vui lòng nhập số serial.");
        if (!TrangThaiHopLe.Contains(trangThai))
            return await HienLaiForm("Trạng thái thiết bị không hợp lệ.");
        if (trangThai != x.TrangThai && TrangThaiDoHopDong.Contains(trangThai))
            return await HienLaiForm("Trạng thái Đang giữ / Đang thuê do quy trình hợp đồng tự cập nhật, không chọn tay.");

        // Đổi trạng thái qua API Backend (có kiểm tra hợp đồng đang thuê / chờ bàn giao)
        if (trangThai != x.TrangThai)
        {
            var (okTt, loiTt, _) = await Api.GuiAsync(HttpMethod.Put, $"api/thiet-bi/{Uri.EscapeDataString(id)}/trang-thai",
                new { TrangThai = trangThai, TinhTrang = tinhTrang.Trim() });
            if (!okTt) return await HienLaiForm(loiTt);
        }

        // Serial, tình trạng: PUT /api/thiet-bi/{id} (Backend kiểm tra trùng serial)
        var (ok, loiApi, _) = await Api.GuiAsync(HttpMethod.Put, $"api/thiet-bi/{Uri.EscapeDataString(id)}", new
        {
            SoSerial = soSerial.Trim(), TinhTrang = tinhTrang.Trim(),
            NgayNhap = x.NgayNhap.HasValue ? DateOnly.FromDateTime(x.NgayNhap.Value) : (DateOnly?)null
        });
        if (!ok) return await HienLaiForm(loiApi);

        // Giá thuộc DÒNG MÁY => áp dụng cho mọi thiết bị cùng dòng. Giữ nguyên phần giảm giá đã cài.
        if (IsAdmin && x.DongMay != null && (giaThueNgay != api.GiaThueNgay || tienCoc != api.TienCoc))
        {
            (ok, loiApi, _) = await Api.GuiAsync(HttpMethod.Put, $"api/dong-may/{Uri.EscapeDataString(x.MaDongMay)}/gia", new
            {
                GiaThueNgay = giaThueNgay, TienCoc = tienCoc, PhanTramGiamGia = api.PhanTramGiamGia,
                TGBatDau = api.TGBatDau, TGKetThuc = api.TGKetThuc
            });
            if (!ok) { TempData["Error"] = "Đã lưu thiết bị nhưng chưa cập nhật được giá: " + loiApi; return RedirectToAction("Details", new { id }); }
        }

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

    /// <summary>Xóa qua DELETE /api/thiet-bi/{id}; Backend chặn thiết bị đã phát sinh hợp đồng.</summary>
    [HttpPost, ValidateAntiForgeryToken]
    public async Task<IActionResult> Delete(string id)
    {
        if (!IsAdmin) return KhongCoQuyen("Chỉ quản trị viên được xóa thiết bị.");
        var (ok, loi, _) = await Api.GuiAsync(HttpMethod.Delete, $"api/thiet-bi/{Uri.EscapeDataString(id)}");
        if (!ok)
        {
            TempData["Error"] = loi;
            return RedirectToAction("Details", new { id });
        }
        TempData["Ok"] = "Đã xóa thiết bị.";
        return RedirectToAction("Index");
    }

    [HttpPost, ValidateAntiForgeryToken]
    public async Task<IActionResult> DeleteImage(string id, string imageUrl)
    {
        // Ảnh thuộc DÒNG MÁY (dùng chung mọi chi nhánh) => chỉ admin được xóa
        if (!IsAdmin) return KhongCoQuyen("Chỉ quản trị viên được xóa ảnh dòng máy.");

        ApiDto.ThietBiApi? device;
        try { device = await TimThietBiAsync(id); }
        catch (ApiException ex) { return LoiApi(ex); }
        if (device == null) return NotFound();

        // Trang hiển thị ảnh trial qua đường dẫn của web nên so cả hai dạng
        var image = device.Anh?.FirstOrDefault(a => a.DuongDanAnh == imageUrl || RentalCamera.Controllers.SnapLeaseController.DuongDanHienThiAnh(a.DuongDanAnh) == imageUrl);
        if (image == null)
        {
            TempData["Error"] = "Không tìm thấy ảnh cần xóa.";
            return RedirectToAction("Edit", new { id });
        }

        var (ok, loi, _) = await Api.GuiAsync(HttpMethod.Delete,
            $"api/dong-may/{Uri.EscapeDataString(device.MaDongMay)}/anh/{Uri.EscapeDataString(image.MaAnh)}");
        if (!ok)
        {
            TempData["Error"] = loi;
            return RedirectToAction("Edit", new { id });
        }

        // Chỉ xóa file nằm trong thư mục upload do web quản lý
        const string uploadPrefix = "/uploads/devices/";
        if (imageUrl.StartsWith(uploadPrefix, StringComparison.OrdinalIgnoreCase))
        {
            var physicalPath = Path.Combine(_environment.WebRootPath, "uploads", "devices", Path.GetFileName(imageUrl));
            if (System.IO.File.Exists(physicalPath))
            {
                try { System.IO.File.Delete(physicalPath); }
                catch (IOException) { }
                catch (UnauthorizedAccessException) { }
            }
        }

        TempData["Ok"] = image.LaAnhDaiDien
            ? "Đã xóa ảnh. Ảnh này là ảnh đại diện, hãy thêm ảnh mới để dòng máy có ảnh đại diện."
            : "Đã xóa ảnh thiết bị thành công.";
        return RedirectToAction("Edit", new { id });
    }

    // ===================== HÀM PHỤ =====================

    /// <summary>Danh sách chi nhánh cho dropdown: admin thấy tất cả, nhân viên chỉ chi nhánh mình.</summary>
    private async Task<List<CuaHang>> ChiNhanhDuocChon(bool chiHoatDong)
    {
        var ds = await LayChiNhanhAsync();
        if (IsAdmin && chiHoatDong) ds = ds.Where(c => c.TrangThai == "HOAT_DONG").ToList();
        return ds.OrderBy(c => c.TenCuaHang).ToList();
    }

    /// <summary>
    /// Tải ảnh dòng máy lên kho ảnh của Backend: POST /api/dong-may/{id}/anh-file (multipart, chỉ Admin).
    /// Ảnh được lưu ở Backend nên web và app đều xem được, web không giữ file nào.
    /// </summary>
    private async Task<string?> SaveModelImage(string modelId, IFormFile image)
    {
        var types = new[] { "image/jpeg", "image/png", "image/webp" };
        if (!types.Contains(image.ContentType) || image.Length == 0 || image.Length > 5 * 1024 * 1024)
            return "Ảnh phải là JPG/PNG/WebP và tối đa 5 MB.";

        List<ApiDto.AnhApi> hienCo;
        try
        {
            hienCo = (await Api.TimAsync<DongMayChiTietApi>($"api/dong-may/{Uri.EscapeDataString(modelId)}"))?.Anh ?? new();
        }
        catch (ApiException ex) { return ex.Message; }

        var laDaiDien = !hienCo.Any(a => a.LaAnhDaiDien);
        var url = $"api/dong-may/{Uri.EscapeDataString(modelId)}/anh-file?laAnhDaiDien={(laDaiDien ? "true" : "false")}&thuTuHienThi={hienCo.Count + 1}";
        try
        {
            using var client = HttpContext.RequestServices.GetRequiredService<IHttpClientFactory>().CreateClient("RentalCameraApi");
            client.DefaultRequestHeaders.Authorization = new System.Net.Http.Headers.AuthenticationHeaderValue("Bearer", HttpContext.Session.GetString("AccessToken"));
            await using var stream = image.OpenReadStream();
            using var form = new MultipartFormDataContent();
            using var content = new StreamContent(stream);
            content.Headers.ContentType = new System.Net.Http.Headers.MediaTypeHeaderValue(image.ContentType);
            form.Add(content, "anh", Path.GetFileName(image.FileName));
            using var response = await client.PostAsync(url, form);
            return response.IsSuccessStatusCode ? null : await BackendApi.DocLoiAsync(response);
        }
        catch (Exception ex) when (ex is HttpRequestException or TaskCanceledException)
        {
            return "Không kết nối được hệ thống. Ảnh chưa được tải lên.";
        }
    }
}