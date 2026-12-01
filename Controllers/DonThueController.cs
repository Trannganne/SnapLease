using System.Text.Json;
using Microsoft.AspNetCore.Mvc;
using RentalCamera.Models;
using RentalCamera.Services;
using RentalCamera.ViewModels;

namespace RentalCamera.Controllers;

/// <summary>
/// Đơn thuê: mọi dữ liệu đọc qua API Backend (/api/admin/hop-dong, /api/admin/giu-cho, /api/hop-dong/{id}...).
/// Backend tự giới hạn nhân viên trong chi nhánh của mình.
/// </summary>
public class DonThueController : BaseController
{
    // ---------- Dữ liệu API ----------
    private sealed class HopDongDongApi
    {
        public string MaHopDong { get; set; } = "";
        public string MaGiuCho { get; set; } = "";
        public string MaKhachThue { get; set; } = "";
        public string MaCuaHang { get; set; } = "";
        public string? MaNhanVien { get; set; }
        public DateTime NgayTaoHopDong { get; set; }
        public DateTime? NgayKy { get; set; }
        public string TrangThai { get; set; } = "";
        public DateTime ThoiGianBanGiao { get; set; }
        public DateTime ThoiGianTraDuKien { get; set; }
        public decimal TongTien { get; set; }
        public decimal TongTienCoc { get; set; }
        public bool DaXacNhanBanGiao { get; set; }
        public string? TenKhachHang { get; set; }
        public int SoLanKhongDen { get; set; }

        public HopDong ToEntity() => new()
        {
            MaHopDong = MaHopDong, MaGiuCho = MaGiuCho, MaKhachThue = MaKhachThue, MaCuaHang = MaCuaHang, MaNhanVien = MaNhanVien,
            NgayKy = NgayKy, TrangThai = TrangThai, ThoiGianBanGiao = ThoiGianBanGiao, ThoiGianTraDuKien = ThoiGianTraDuKien,
            TongTien = TongTien, TongTienCoc = TongTienCoc, DaXacNhanBanGiao = DaXacNhanBanGiao,
            KhachThue = new KhachThue { MaKhachThue = MaKhachThue, HoTen = string.IsNullOrWhiteSpace(TenKhachHang) ? null : TenKhachHang }
        };
    }

    private sealed class GiuChoChiTietApi
    {
        public string MaChiTietGiuCho { get; set; } = "";
        public string MaDongMay { get; set; } = "";
        public int SoLuong { get; set; }
        public DateTime NgayBatDau { get; set; }
        public DateTime NgayKetThuc { get; set; }
    }

    private sealed class GiuChoApi
    {
        public string MaGiuCho { get; set; } = "";
        public string MaGioHang { get; set; } = "";
        public string MaKhachThue { get; set; } = "";
        public string MaCuaHang { get; set; } = "";
        public DateTime NgayTao { get; set; }
        public DateTime HetHanLuc { get; set; }
        public string TrangThai { get; set; } = "";
        public string? TenKhachHang { get; set; }
        public List<GiuChoChiTietApi> ChiTiet { get; set; } = new();

        public GioHang ToGioHang() => new()
        {
            MaGioHang = MaGioHang, MaKhachThue = MaKhachThue, MaCuaHang = MaCuaHang,
            // Giờ giữ chỗ lưu UTC: đổi sang giờ địa phương để hiển thị
            NgayTao = UtcSangGioDiaPhuong(NgayTao), HetHanGiuCho = UtcSangGioDiaPhuong(HetHanLuc),
            TrangThai = TrangThai == "DA_CHUYEN_HOP_DONG" ? "DA_CHUYEN_HOP_DONG" : "DANG_CHON",
            KhachThue = new KhachThue { MaKhachThue = MaKhachThue, HoTen = string.IsNullOrWhiteSpace(TenKhachHang) ? null : TenKhachHang }
        };
    }

    private async Task<List<T>> DocHetAsync<T>(string url)
    {
        var ketQua = new List<T>();
        for (var trang = 1; trang <= 50; trang++)
        {
            var page = await Api.GetAsync<BackendApi.TrangDuLieu<T>>($"{url}{(url.Contains('?') ? "&" : "?")}kichThuocTrang=100&trang={trang}");
            ketQua.AddRange(page.DuLieu);
            if (ketQua.Count >= page.TongSo || page.DuLieu.Count == 0) break;
        }
        return ketQua;
    }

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

        try
        {
            var storeQuery = string.IsNullOrWhiteSpace(chiNhanh) ? "" : "maCuaHang=" + Uri.EscapeDataString(chiNhanh);
            // Lấy toàn bộ hợp đồng trong phạm vi chi nhánh: bộ lọc ngày tính theo giờ hẹn bàn giao như trước
            var tatCa = await DocHetAsync<HopDongDongApi>("api/admin/hop-dong?" + storeQuery);
            IEnumerable<HopDongDongApi> contracts = tatCa;
            if (!string.IsNullOrWhiteSpace(trangThai)) contracts = contracts.Where(x => x.TrangThai == trangThai);
            if (tuNgay.HasValue) contracts = contracts.Where(x => x.ThoiGianBanGiao >= tuNgay.Value.Date);
            if (denNgay.HasValue) contracts = contracts.Where(x => x.ThoiGianBanGiao < denNgay.Value.Date.AddDays(1));
            if (!string.IsNullOrWhiteSpace(maHopDong)) contracts = contracts.Where(x => x.MaHopDong.Contains(maHopDong.Trim(), StringComparison.OrdinalIgnoreCase));
            if (quaHan)
            {
                var now = DateTime.Now;
                contracts = contracts.Where(x => x.TrangThai == "DANG_THUE" && x.ThoiGianTraDuKien < now);
            }
            var danhSachHopDong = contracts.OrderByDescending(x => x.NgayKy ?? x.NgayTaoHopDong).ToList();

            // Giữ chỗ (mỗi giỏ lấy lần giữ chỗ mới nhất)
            var holds = (await DocHetAsync<GiuChoApi>("api/admin/giu-cho?" + storeQuery))
                .GroupBy(x => x.MaGioHang).Select(g => g.OrderByDescending(x => x.NgayTao).First()).ToList();
            IEnumerable<GiuChoApi> carts = holds;
            if (!string.IsNullOrWhiteSpace(trangThai)) carts = carts.Where(x => x.ToGioHang().TrangThai == trangThai);
            if (tuNgay.HasValue) carts = carts.Where(x => UtcSangGioDiaPhuong(x.NgayTao) >= tuNgay.Value.Date);
            if (denNgay.HasValue) carts = carts.Where(x => UtcSangGioDiaPhuong(x.NgayTao) < denNgay.Value.Date.AddDays(1));
            if (!string.IsNullOrWhiteSpace(giuCho))
            {
                var utcNow = DateTime.UtcNow;
                carts = giuCho switch
                {
                    "CON_HAN" => carts.Where(x => x.TrangThai == "DANG_GIU" && x.HetHanLuc > utcNow),
                    "HET_HAN" => carts.Where(x => x.TrangThai == "HET_HAN" || (x.TrangThai == "DANG_GIU" && x.HetHanLuc <= utcNow)),
                    _ => carts.Where(x => x.ToGioHang().TrangThai == giuCho)
                };
            }
            var danhSachGioHang = carts.OrderByDescending(x => x.NgayTao).Select(x => x.ToGioHang()).ToList();

            ViewBag.MaHopDong = maHopDong; ViewBag.QuaHan = quaHan; ViewBag.GiuCho = giuCho;
            ViewBag.ChiNhanh = await LayChiNhanhAsync();
            ViewBag.ChiNhanhDaChon = chiNhanh;
            ViewBag.TrangThaiDaChon = trangThai;
            ViewBag.TuNgay = tuNgay?.ToString("yyyy-MM-dd");
            ViewBag.DenNgay = denNgay?.ToString("yyyy-MM-dd");

            // Tag đỏ khách không đến: Backend trả số lần theo từng hợp đồng, cộng lại theo khách
            ViewBag.HopDongKhongDen = tatCa.Where(x => x.SoLanKhongDen > 0).Select(x => x.MaHopDong).ToHashSet();
            ViewBag.SoLanKhongDen = tatCa.Where(x => x.SoLanKhongDen > 0).GroupBy(x => x.MaKhachThue)
                .ToDictionary(g => g.Key, g => g.Sum(x => x.SoLanKhongDen));

            // Cọc chờ xác nhận: đọc thanh toán của các hợp đồng chưa bàn giao
            var cocCho = new List<CocChoXacNhanVM>();
            foreach (var h in tatCa.Where(x => x.TrangThai is "CHO_KY" or "DA_KY" or "CHO_BAN_GIAO"))
            {
                var tts = await Api.GetAsync<List<ThanhToan>>($"api/hop-dong/{Uri.EscapeDataString(h.MaHopDong)}/thanh-toan");
                cocCho.AddRange(tts.Where(t => t.LoaiThanhToan == "TIEN_COC" && t.TrangThai == "CHO_THANH_TOAN")
                    .Select(t => new CocChoXacNhanVM { MaHopDong = h.MaHopDong, KhachHang = h.TenKhachHang ?? h.MaKhachThue, PhuongThuc = t.PhuongThuc, SoTien = t.SoTien }));
            }
            ViewBag.CocChoXacNhan = cocCho.OrderBy(x => x.MaHopDong).ToList();

            // Quá giờ hẹn hơn 2 giờ mà chưa bàn giao: hàng đợi kiểm tra khách không đến của Backend
            ViewBag.KhachChuaNhan = (await Api.GetAsync<List<HopDongDongApi>>("api/hop-dong/can-kiem-tra-nhan"))
                .Where(x => string.IsNullOrWhiteSpace(chiNhanh) || x.MaCuaHang == chiNhanh)
                .OrderBy(x => x.ThoiGianBanGiao).Select(x => x.MaHopDong).ToList();

            // Nhân viên phụ trách: chỉ Admin đọc được danh sách nhân viên
            ViewBag.TenNhanVien = IsAdmin
                ? (await Api.GetAsync<BackendApi.TrangDuLieu<ApiDto.NhanVienApi>>("api/nhan-vien?kichThuocTrang=100")).DuLieu
                    .ToDictionary(x => x.MaNhanVien, x => x.HoTen)
                : new Dictionary<string, string>();

            return View(new OrderVM { GioHang = danhSachGioHang, HopDong = danhSachHopDong.Select(x => x.ToEntity()).ToList() });
        }
        catch (ApiException ex) { return LoiApi(ex); }
    }

    private static DateTime UtcSangGioDiaPhuong(DateTime utc) =>
        DateTime.SpecifyKind(utc, DateTimeKind.Utc).ToLocalTime();

    public async Task<IActionResult> GiuChoDetails(string id)
    {
        try
        {
            var hold = (await DocHetAsync<GiuChoApi>("api/admin/giu-cho"))
                .Where(x => x.MaGioHang == id).OrderByDescending(x => x.NgayTao).FirstOrDefault();
            if (hold == null) return NotFound();
            // PHÂN QUYỀN: Backend đã chỉ trả giữ chỗ trong chi nhánh của nhân viên
            if (!DuocThaoTacChiNhanh(hold.MaCuaHang)) return KhongCoQuyen("Giữ chỗ này thuộc chi nhánh khác.");

            var items = new List<ChiTietGioHang>();
            foreach (var d in hold.ChiTiet)
            {
                var dong = await Api.TimAsync<ApiDto.ThietBiApi>($"api/dong-may/{Uri.EscapeDataString(d.MaDongMay)}");
                items.Add(new ChiTietGioHang
                {
                    MaChiTietGioHang = d.MaChiTietGiuCho, MaGioHang = id, MaCuaHang = hold.MaCuaHang, MaDongMay = d.MaDongMay,
                    SoLuong = d.SoLuong, NgayBatDau = d.NgayBatDau, NgayKetThuc = d.NgayKetThuc,
                    TienCoc = (dong?.TienCoc ?? 0) * d.SoLuong,
                    DongMay = new DongMay { MaDongMay = d.MaDongMay, TenDongMay = dong?.TenDongMay ?? d.MaDongMay }
                });
            }
            ViewBag.Items = items;
            ViewBag.Branch = (await LayChiNhanhAsync()).FirstOrDefault(x => x.MaCuaHang == hold.MaCuaHang);
            return View(hold.ToGioHang());
        }
        catch (ApiException ex) { return LoiApi(ex); }
    }

    // ---------- Chi tiết hợp đồng: GET /api/hop-dong/{id} ----------
    private sealed class DatTheoDongMayApi
    {
        public string MaDongMay { get; set; } = "";
        public string? TenDongMay { get; set; }
        public int SoLuong { get; set; }
        public decimal? ThanhTien { get; set; }
        public decimal? GiaGoc { get; set; }
        public decimal? DonGiaSauKhuyenMai { get; set; }
    }

    private sealed class ChiTietApi
    {
        public string MaChiTietHopDong { get; set; } = "";
        public string MaThietBi { get; set; } = "";
        public string MaDongMay { get; set; } = "";
        public string? SoSerial { get; set; }
        public decimal DonGia { get; set; }
        public string? TinhTrangLucGiao { get; set; }
        public DateTime? NgayGiaoThucTe { get; set; }
        public string? TinhTrangLucNhan { get; set; }
        public DateTime? NgayNhanThucTe { get; set; }
        public bool CoHuHong { get; set; }
    }

    private sealed class ChiTietHopDongApi
    {
        public string MaHopDong { get; set; } = "";
        public string MaGioHang { get; set; } = "";
        public string MaGiuCho { get; set; } = "";
        public string MaKhachThue { get; set; } = "";
        public string? MaNhanVien { get; set; }
        public string MaCuaHang { get; set; } = "";
        public DateTime? NgayKy { get; set; }
        public DateTime ThoiGianBanGiao { get; set; }
        public DateTime ThoiGianTraDuKien { get; set; }
        public decimal TongTien { get; set; }
        public decimal TongTienCoc { get; set; }
        public string? HinhThucKy { get; set; }
        public string TrangThai { get; set; } = "";
        public string? TepHopDongUrl { get; set; }
        public bool DaXacNhanBanGiao { get; set; }
        public KhachThue? KhachThue { get; set; }
        public ApiDto.CuaHangApi? ChiNhanh { get; set; }
        public List<DatTheoDongMayApi> DatTheoDongMay { get; set; } = new();
        public List<ChiTietApi> ChiTiet { get; set; } = new();
        public JsonElement? QuyetToan { get; set; }
        public List<ThanhToan> ThanhToan { get; set; } = new();
        public DoiSoatHuyHopDong? DoiSoatHuy { get; set; }
    }

    public async Task<IActionResult> Details(string id)
    {
        try
        {
            var d = await Api.TimAsync<ChiTietHopDongApi>($"api/hop-dong/{Uri.EscapeDataString(id)}");
            if (d == null) return NotFound();
            // PHÂN QUYỀN: Backend đã kiểm tra (CanAccessContractAsync); web kiểm lại cho chắc
            if (!DuocThaoTacChiNhanh(d.MaCuaHang)) return KhongCoQuyen("Hợp đồng này thuộc chi nhánh khác.");

            var h = new HopDong
            {
                MaHopDong = d.MaHopDong, MaGioHang = d.MaGioHang, MaGiuCho = d.MaGiuCho, MaKhachThue = d.MaKhachThue,
                MaNhanVien = d.MaNhanVien, MaCuaHang = d.MaCuaHang, NgayKy = d.NgayKy, ThoiGianBanGiao = d.ThoiGianBanGiao,
                ThoiGianTraDuKien = d.ThoiGianTraDuKien, TongTien = d.TongTien, TongTienCoc = d.TongTienCoc,
                HinhThucKy = d.HinhThucKy, TrangThai = d.TrangThai, TepHopDongUrl = d.TepHopDongUrl,
                DaXacNhanBanGiao = d.DaXacNhanBanGiao, KhachThue = d.KhachThue
            };

            var chiTiet = d.ChiTiet.Select(x => new ChiTietHopDong
            {
                MaChiTietHopDong = x.MaChiTietHopDong, MaHopDong = id, MaThietBi = x.MaThietBi, DonGia = x.DonGia,
                TinhTrangLucGiao = x.TinhTrangLucGiao, NgayGiaoThucTe = x.NgayGiaoThucTe,
                TinhTrangLucNhan = x.TinhTrangLucNhan, NgayNhanThucTe = x.NgayNhanThucTe, CoHuHong = x.CoHuHong
            }).ToList();
            ViewBag.ChiTiet = chiTiet;
            ViewBag.PhiPhat = (await Api.GetAsync<List<PhieuPhat>>($"api/phieu-phat?maHopDong={Uri.EscapeDataString(id)}"))
                .OrderByDescending(x => x.NgayLap).ToList();

            // Thiết bị đã phân bổ (thông tin dòng máy, danh mục lấy từ API thiết bị)
            var thietBi = new List<ThietBi>();
            foreach (var x in d.ChiTiet)
            {
                var tb = await Api.TimAsync<ApiDto.ThietBiApi>($"api/thiet-bi/{Uri.EscapeDataString(x.MaThietBi)}");
                thietBi.Add(tb?.ToEntity() ?? new ThietBi { MaThietBi = x.MaThietBi, MaDongMay = x.MaDongMay, SoSerial = x.SoSerial ?? "" });
            }
            ViewBag.ThietBi = thietBi;
            ViewBag.ThanhToan = d.ThanhToan;

            // Số máy cần phân bổ theo dòng máy đã đặt (Backend kiểm tra theo chi tiết giữ chỗ)
            var soNgayThue = Math.Max(1, (int)Math.Ceiling((h.ThoiGianTraDuKien - h.ThoiGianBanGiao).TotalDays));
            var canPhanBo = new List<PhanBoDongMayVM>();
            foreach (var g in d.DatTheoDongMay.GroupBy(x => x.MaDongMay))
            {
                var soLuong = g.Sum(x => x.SoLuong);
                var thanhTien = g.Sum(x => x.ThanhTien ?? 0);
                var dong = await Api.TimAsync<ApiDto.ThietBiApi>($"api/dong-may/{Uri.EscapeDataString(g.Key)}");
                canPhanBo.Add(new PhanBoDongMayVM
                {
                    MaDongMay = g.Key,
                    TenDongMay = g.First().TenDongMay ?? dong?.TenDongMay ?? g.Key,
                    SoLuong = soLuong,
                    DonGiaNgay = thanhTien > 0 && soLuong > 0 ? thanhTien / soLuong / soNgayThue : g.First().DonGiaSauKhuyenMai ?? dong?.GiaThueNgay ?? 0,
                    Anh = dong?.Anh?.FirstOrDefault(a => a.LaAnhDaiDien)?.DuongDanAnh is string u ? RentalCamera.Controllers.SnapLeaseController.DuongDanHienThiAnh(u) : null
                });
            }
            ViewBag.CanPhanBo = canPhanBo;
            ViewBag.TenCuaHang = d.ChiNhanh?.TenCuaHang;
            ViewBag.AnhBienBan = (await Api.GetAsync<List<AnhBienBan>>($"api/hop-dong/{Uri.EscapeDataString(id)}/anh-bien-ban"))
                .OrderBy(x => x.ThoiGianChup).ToList();
            // Biên bản nhận trả và kết quả kiểm tra từng máy: object nhanTra trong quyết toán của Backend
            ViewBag.BienBanNhanTra = await DocNhanTraAsync(id, chiTiet);
            ViewBag.DaChotQuyetToan = d.QuyetToan is { ValueKind: JsonValueKind.Object } qt &&
                qt.TryGetProperty("trangThaiQuyetToan", out var tt) && tt.GetString() == "DA_CHOT";

            // Máy đủ số lần cho thuê: không đưa vào danh sách phân bổ
            var (lich, phieuBaoTri) = await BaoTriDinhKy.DocAsync(Api, h.MaCuaHang);
            var mayChiNhanh = (await Api.GetAsync<List<ApiDto.ThietBiApi>>($"api/thiet-bi?maCuaHang={Uri.EscapeDataString(h.MaCuaHang)}"))
                .Select(x => x.MaThietBi).ToList();
            ViewBag.MayDenHanBaoTri = BaoTriDinhKy.MayDenHan(lich, phieuBaoTri, mayChiNhanh).ToList();

            // Backend không trả số tiền trả dư VNPAY trong API chi tiết nên web không hiện mục hoàn tiền thu thừa
            ViewBag.ThuThuaChuaHoan = 0m;
            ViewBag.PhuLuc = (await Api.GetAsync<List<PhuLuc>>($"api/hop-dong/{Uri.EscapeDataString(id)}/phu-luc"))
                .OrderByDescending(x => x.NgayLap).ToList();
            ViewBag.NhanVienPhuTrach = h.MaNhanVien == null ? null
                : IsAdmin ? (await Api.TimAsync<ApiDto.NhanVienApi>($"api/nhan-vien/{Uri.EscapeDataString(h.MaNhanVien)}"))?.HoTen ?? h.MaNhanVien
                : h.MaNhanVien == MaNhanVienDangNhap ? HttpContext.Session.GetString("User") : h.MaNhanVien;

            // Tag đỏ khách không đến và hồ sơ hủy
            ViewBag.DoiSoatHuy = h.TrangThai == "DA_HUY" ? d.DoiSoatHuy : null;
            ViewBag.LaKhongDen = d.DoiSoatHuy is { LoaiHuy: "KHONG_DEN", CanCuNgoaiLeHuy: null };
            ViewBag.SoLanKhongDen = await SoLanKhongDenAsync(h.MaKhachThue);
            return View(h);
        }
        catch (ApiException ex) { return LoiApi(ex); }
    }

    private sealed class NhanLaiChiTietApi
    {
        public string MaChiTietHopDong { get; set; } = "";
        public bool? ThieuPhuKien { get; set; }
        public string? TinhTrangPhuKien { get; set; }
        public string? KetQuaKiemTra { get; set; }
        public string? LoaiNgoaiLeNhanTra { get; set; }
        public string? LyDoNgoaiLeNhanTra { get; set; }
    }

    private sealed class NhanLaiApi
    {
        public BienBanNhanTra? Receipt { get; set; }
        public List<NhanLaiChiTietApi> ChiTiet { get; set; } = new();
    }

    /// <summary>
    /// Biên bản nhận trả qua GET /api/hop-dong/{id}/nhan-lai: giờ thực nhận, lý do ghi nhận muộn, lịch sử sửa giờ,
    /// lần kiểm tra và kết quả kiểm tra / ngoại lệ của từng máy. Chưa nhận lại máy thì API trả 404 (null).
    /// </summary>
    private async Task<BienBanNhanTra?> DocNhanTraAsync(string maHopDong, List<ChiTietHopDong> chiTiet)
    {
        var nl = await Api.TimAsync<NhanLaiApi>($"api/hop-dong/{Uri.EscapeDataString(maHopDong)}/nhan-lai");
        if (nl?.Receipt == null) return null;
        foreach (var x in nl.ChiTiet)
        {
            var ct = chiTiet.FirstOrDefault(c => c.MaChiTietHopDong == x.MaChiTietHopDong);
            if (ct == null) continue;
            ct.MaBienBanNhanTra = ct.NgayNhanThucTe != null ? nl.Receipt.Id : null;
            ct.ThieuPhuKien = x.ThieuPhuKien;
            ct.TinhTrangPhuKien = x.TinhTrangPhuKien;
            ct.KetQuaKiemTra = x.KetQuaKiemTra;
            ct.LoaiNgoaiLeNhanTra = x.LoaiNgoaiLeNhanTra;
            ct.LyDoNgoaiLeNhanTra = x.LyDoNgoaiLeNhanTra;
        }
        return nl.Receipt;
    }

    private sealed class SoLanKhongDenApi { public int SoLanKhongDen { get; set; } }

    private async Task<int> SoLanKhongDenAsync(string maKhachThue)
    {
        try { return (await Api.GetAsync<SoLanKhongDenApi>($"api/khach-hang/{Uri.EscapeDataString(maKhachThue)}/so-lan-khong-den")).SoLanKhongDen; }
        catch (ApiException ex) when (!ex.HetPhien) { return 0; }
    }
}
