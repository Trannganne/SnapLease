using System.Collections.Concurrent;
using RentalCamera.Models;

namespace RentalCamera.Services;

/// <summary>
/// Dữ liệu API Backend trả về, đổi sang các lớp Models sẵn có để giữ nguyên giao diện.
/// Tên trường theo JSON camelCase của Backend (đọc không phân biệt hoa thường).
/// </summary>
public static class ApiDto
{
    // ---------- Nhân viên: GET /api/nhan-vien, /api/nhan-vien/{id} (chỉ Admin) ----------
    public sealed class NhanVienApi
    {
        public string MaNhanVien { get; set; } = "";
        public string MaTaiKhoan { get; set; } = "";
        public string TenDangNhap { get; set; } = "";
        public string TrangThaiTaiKhoan { get; set; } = "";
        public string MaCuaHang { get; set; } = "";
        public string TenCuaHang { get; set; } = "";
        public string HoTen { get; set; } = "";
        public string? DiaChi { get; set; }
        public string SoDienThoai { get; set; } = "";
        public string ChucVu { get; set; } = "";
        public string? Email { get; set; }
        public string TrangThaiNhanVien { get; set; } = "";
        public DateTime NgayTaoTaiKhoan { get; set; }

        public NhanVien ToEntity() => new()
        {
            MaNhanVien = MaNhanVien, MaTaiKhoan = MaTaiKhoan, MaCuaHang = MaCuaHang, HoTen = HoTen,
            DiaChi = DiaChi, SoDienThoai = SoDienThoai, ChucVu = ChucVu, Email = Email, TrangThai = TrangThaiNhanVien
        };

        public TaiKhoan ToTaiKhoan() => new()
        {
            MaTaiKhoan = MaTaiKhoan, TenDangNhap = TenDangNhap, TrangThai = TrangThaiTaiKhoan,
            VaiTro = "NHAN_VIEN", NgayTao = NgayTaoTaiKhoan
        };
    }

    // ---------- Chi nhánh: GET /api/cua-hang (công khai), /api/cua-hang/quan-ly (Staff) ----------
    public sealed class CuaHangApi
    {
        public string MaCuaHang { get; set; } = "";
        public string TenCuaHang { get; set; } = "";
        public string? DiaChi { get; set; }
        public string? SoDienThoai { get; set; }
        public string? Email { get; set; }
        public string? MoTa { get; set; }
        public string? TrangThai { get; set; }

        public CuaHang ToEntity() => new()
        {
            MaCuaHang = MaCuaHang, TenCuaHang = TenCuaHang, DiaChi = DiaChi ?? "", SoDienThoai = SoDienThoai ?? "",
            Email = Email, MoTa = MoTa, TrangThai = TrangThai ?? "HOAT_DONG"
        };
    }

    // ---------- Khách hàng: GET /api/khach-hang, /api/khach-hang/{id}, /api/khach-hang/{id}/hop-dong ----------
    public sealed class KhachHangDongApi
    {
        public string MaKhachThue { get; set; } = "";
        public string? HoTen { get; set; }
        public string SoDienThoai { get; set; } = "";
        public string? Email { get; set; }
        public string? CCCD { get; set; }
        public bool DaXacNhanThongTin { get; set; }
        public string MaTaiKhoan { get; set; } = "";
        public string TenDangNhap { get; set; } = "";
        public string TrangThai { get; set; } = "";
        public int SoHopDong { get; set; }

        public KhachThue ToEntity() => new()
        {
            MaKhachThue = MaKhachThue, HoTen = HoTen, SoDienThoai = SoDienThoai, Email = Email, CCCD = CCCD,
            MaTaiKhoan = MaTaiKhoan, DaXacNhanThongTin = DaXacNhanThongTin
        };
    }

    public sealed class TaiKhoanApi
    {
        public string MaTaiKhoan { get; set; } = "";
        public string TenDangNhap { get; set; } = "";
        public string TrangThai { get; set; } = "";
        public DateTime NgayTao { get; set; }
    }

    public sealed class ChiTietKhachHangApi
    {
        public KhachThue HoSo { get; set; } = new();
        public TaiKhoanApi TaiKhoan { get; set; } = new();
        public List<GiayToTuyThan> GiayTo { get; set; } = new();
    }

    public sealed class HopDongTomTatApi
    {
        public string MaHopDong { get; set; } = "";
        public string MaCuaHang { get; set; } = "";
        public DateTime NgayTaoHopDong { get; set; }
        public DateTime? NgayKy { get; set; }
        public string TrangThai { get; set; } = "";
        public DateTime ThoiGianBanGiao { get; set; }
        public DateTime ThoiGianTraDuKien { get; set; }
        public decimal TongTien { get; set; }
        public decimal TongTienCoc { get; set; }

        public HopDong ToEntity(string maKhachThue) => new()
        {
            MaHopDong = MaHopDong, MaCuaHang = MaCuaHang, MaKhachThue = maKhachThue,
            NgayKy = NgayKy, TrangThai = TrangThai, ThoiGianBanGiao = ThoiGianBanGiao,
            ThoiGianTraDuKien = ThoiGianTraDuKien, TongTien = TongTien, TongTienCoc = TongTienCoc
        };
    }

    // ---------- Lịch thuê theo thiết bị đã phân bổ: GET /api/lich-thue ----------
    public sealed class LichThueApi
    {
        public string MaHopDong { get; set; } = "";
        public string MaCuaHang { get; set; } = "";
        public string MaThietBi { get; set; } = "";
        public DateTime ThoiGianBanGiao { get; set; }
        public DateTime ThoiGianTraDuKien { get; set; }
        public string TrangThai { get; set; } = "";
        /// <summary>Giờ nhận lại thực tế (biên bản nhận trả); null nếu chưa nhận lại.</summary>
        public DateTime? ThoiGianNhanThucTe { get; set; }
    }

    // ---------- Phiếu bảo trì: GET /api/bao-tri ----------
    public sealed class PhieuBaoTriApi
    {
        public string MaPhieuBaoTri { get; set; } = "";
        public string MaThietBi { get; set; } = "";
        public string MaCuaHang { get; set; } = "";
        public string MoTaLoi { get; set; } = "";
        public string TrangThai { get; set; } = "";
        public decimal? ChiPhiThucTe { get; set; }
        public string? GhiChu { get; set; }
        public DateTime ThoiGianTao { get; set; }
        public DateTime? ThoiGianHoanTat { get; set; }
    }

    // ---------- Hư hỏng thiết bị: GET /api/thiet-bi/{id}/hu-hong ----------
    public sealed class HuHongApi
    {
        public string MaHuHong { get; set; } = "";
        public string? MaPhieuBaoTri { get; set; }
        public string MoTa { get; set; } = "";
        public string MucDo { get; set; } = "";
        public decimal ChiPhiSuaChua { get; set; }
        public string TrangThai { get; set; } = "";
        public string? TinhTrangSauSuaChua { get; set; }
        public DateTime ThoiGianGhiNhan { get; set; }
    }

    // ---------- Thiết bị: GET /api/thiet-bi, /api/thiet-bi/{id} ----------
    public sealed class AnhApi
    {
        public string MaAnh { get; set; } = "";
        public string DuongDanAnh { get; set; } = "";
        public bool LaAnhDaiDien { get; set; }
        public int ThuTuHienThi { get; set; }
    }

    public sealed class ThietBiApi
    {
        public string MaThietBi { get; set; } = "";
        public string MaDongMay { get; set; } = "";
        public string TenDongMay { get; set; } = "";
        public string MaCuaHang { get; set; } = "";
        public string? TenCuaHang { get; set; }
        public string SoSerial { get; set; } = "";
        public string TinhTrang { get; set; } = "";
        public string TrangThai { get; set; } = "";
        public DateTime? NgayNhap { get; set; }
        public string? MoTa { get; set; }
        public string MaDanhMuc { get; set; } = "";
        public string? TenDanhMuc { get; set; }
        public string MaThuongHieu { get; set; } = "";
        public string? TenThuongHieu { get; set; }
        public decimal GiaThueNgay { get; set; }
        public decimal TienCoc { get; set; }
        public decimal PhanTramGiamGia { get; set; }
        public DateTime? TGBatDau { get; set; }
        public DateTime? TGKetThuc { get; set; }
        public string? AnhDaiDien { get; set; }
        public List<AnhApi>? Anh { get; set; }
        public string? RowVersion { get; set; }

        public ThietBi ToEntity() => new()
        {
            MaThietBi = MaThietBi, MaDongMay = MaDongMay, MaCuaHang = MaCuaHang, SoSerial = SoSerial,
            TinhTrang = TinhTrang, TrangThai = TrangThai, NgayNhap = NgayNhap,
            DongMay = new DongMay
            {
                MaDongMay = MaDongMay, TenDongMay = TenDongMay, MaDanhMuc = MaDanhMuc, MaThuongHieu = MaThuongHieu,
                MoTa = MoTa, GiaThueNgay = GiaThueNgay, TienCoc = TienCoc, PhanTramGiamGia = PhanTramGiamGia,
                DanhMuc = new DanhMuc { MaDanhMuc = MaDanhMuc, TenDanhMuc = TenDanhMuc ?? MaDanhMuc },
                ThuongHieu = new ThuongHieu { MaThuongHieu = MaThuongHieu, TenThuongHieu = TenThuongHieu ?? MaThuongHieu }
            },
            CuaHang = new CuaHang { MaCuaHang = MaCuaHang, TenCuaHang = TenCuaHang ?? MaCuaHang }
        };
    }

    // ---------- Danh sách hợp đồng cho Admin / nhân viên: GET /api/admin/hop-dong ----------
    public sealed class HopDongAdminApi
    {
        public string MaHopDong { get; set; } = "";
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
        public string? TenKhachHang { get; set; }

        public HopDong ToEntity() => new()
        {
            MaHopDong = MaHopDong, MaKhachThue = MaKhachThue, MaCuaHang = MaCuaHang, MaNhanVien = MaNhanVien,
            NgayKy = NgayKy, TrangThai = TrangThai, ThoiGianBanGiao = ThoiGianBanGiao, ThoiGianTraDuKien = ThoiGianTraDuKien,
            TongTien = TongTien, TongTienCoc = TongTienCoc,
            KhachThue = new KhachThue { MaKhachThue = MaKhachThue, HoTen = string.IsNullOrWhiteSpace(TenKhachHang) ? null : TenKhachHang }
        };
    }

    /// <summary>Toàn bộ hợp đồng trong phạm vi người xem (Backend giới hạn nhân viên theo chi nhánh).</summary>
    public static async Task<List<HopDongAdminApi>> DocHopDongAsync(BackendApi api, string? maCuaHang = null)
    {
        var ketQua = new List<HopDongAdminApi>();
        var loc = string.IsNullOrWhiteSpace(maCuaHang) ? "" : "&maCuaHang=" + Uri.EscapeDataString(maCuaHang);
        for (var trang = 1; trang <= 50; trang++)
        {
            var page = await api.GetAsync<BackendApi.TrangDuLieu<HopDongAdminApi>>($"api/admin/hop-dong?trang={trang}&kichThuocTrang=100{loc}");
            ketQua.AddRange(page.DuLieu);
            if (ketQua.Count >= page.TongSo || page.DuLieu.Count == 0) break;
        }
        return ketQua;
    }

    // ---------- Chi tiết hợp đồng rút gọn: GET /api/hop-dong/{id} ----------
    public sealed class ThietBiTrongHopDongApi
    {
        public string MaChiTietHopDong { get; set; } = "";
        public string MaThietBi { get; set; } = "";
        public string? SoSerial { get; set; }
    }

    public sealed class HopDongChiTietGonApi
    {
        public string MaHopDong { get; set; } = "";
        public string MaKhachThue { get; set; } = "";
        public string MaCuaHang { get; set; } = "";
        public DateTime? NgayKy { get; set; }
        public DateTime ThoiGianBanGiao { get; set; }
        public DateTime ThoiGianTraDuKien { get; set; }
        public decimal TongTien { get; set; }
        public decimal TongTienCoc { get; set; }
        public string TrangThai { get; set; } = "";
        public KhachThue? KhachThue { get; set; }
        public List<ThietBiTrongHopDongApi> ChiTiet { get; set; } = new();

        public HopDong ToEntity() => new()
        {
            MaHopDong = MaHopDong, MaKhachThue = MaKhachThue, MaCuaHang = MaCuaHang, NgayKy = NgayKy,
            ThoiGianBanGiao = ThoiGianBanGiao, ThoiGianTraDuKien = ThoiGianTraDuKien, TongTien = TongTien,
            TongTienCoc = TongTienCoc, TrangThai = TrangThai, KhachThue = KhachThue
        };
    }

    // ---------- Đánh giá cho kiểm duyệt: GET /api/admin/danh-gia ----------
    public sealed class DanhGiaApi
    {
        public string MaDanhGia { get; set; } = "";
        public string MaChiTietHopDong { get; set; } = "";
        public string MaKhachThue { get; set; } = "";
        public byte SoSao { get; set; }
        public string? NhanXet { get; set; }
        public DateTime NgayDanhGia { get; set; }
        public string? TrangThaiKiemDuyet { get; set; }
        public string? GhiChuKiemDuyet { get; set; }
        public string MaHopDong { get; set; } = "";
        public string MaCuaHang { get; set; } = "";
        public string? TenKhachHang { get; set; }
        public string? TraLoi { get; set; }
    }

    /// <summary>Đọc toàn bộ đánh giá trong phạm vi người xem (Backend giới hạn nhân viên theo chi nhánh).</summary>
    public static async Task<List<DanhGiaApi>> DocDanhGiaAsync(BackendApi api, string? maCuaHang = null)
    {
        var ketQua = new List<DanhGiaApi>();
        var loc = string.IsNullOrWhiteSpace(maCuaHang) ? "" : "&maCuaHang=" + Uri.EscapeDataString(maCuaHang);
        for (var trang = 1; trang <= 50; trang++)
        {
            var page = await api.GetAsync<BackendApi.TrangDuLieu<DanhGiaApi>>($"api/admin/danh-gia?trang={trang}&kichThuocTrang=100{loc}");
            ketQua.AddRange(page.DuLieu);
            if (ketQua.Count >= page.TongSo || page.DuLieu.Count == 0) break;
        }
        return ketQua;
    }

    private sealed class HopDongThietBiApi
    {
        public sealed class Dong { public string MaDongMay { get; set; } = ""; public string? TenDongMay { get; set; } }
        public sealed class Ct { public string MaChiTietHopDong { get; set; } = ""; public string MaThietBi { get; set; } = ""; public string MaDongMay { get; set; } = ""; public string? SoSerial { get; set; } }
        public List<Dong> DatTheoDongMay { get; set; } = new();
        public List<Ct> ChiTiet { get; set; } = new();
    }

    /// <summary>
    /// Thiết bị được đánh giá (mã máy, serial, tên dòng máy) theo mã đánh giá. API danh sách đánh giá chỉ trả
    /// mã chi tiết hợp đồng nên web đọc chi tiết các hợp đồng liên quan (GET /api/hop-dong/{id}), mỗi hợp đồng một lần.
    /// </summary>
    public static async Task<Dictionary<string, (string MaThietBi, string SoSerial, string TenDongMay)>> ThietBiDuocDanhGiaAsync(
        BackendApi api, IEnumerable<DanhGiaApi> danhGia)
    {
        var ds = danhGia.ToList();
        var hopDong = new ConcurrentDictionary<string, HopDongThietBiApi?>();
        using var gioiHan = new SemaphoreSlim(6);
        await Task.WhenAll(ds.Select(x => x.MaHopDong).Distinct().Select(async ma =>
        {
            await gioiHan.WaitAsync();
            try { hopDong[ma] = await api.TimAsync<HopDongThietBiApi>($"api/hop-dong/{Uri.EscapeDataString(ma)}"); }
            catch (ApiException) { hopDong[ma] = null; }
            finally { gioiHan.Release(); }
        }));

        var ketQua = new Dictionary<string, (string, string, string)>();
        foreach (var r in ds)
        {
            var h = hopDong.GetValueOrDefault(r.MaHopDong);
            var ct = h?.ChiTiet.FirstOrDefault(c => c.MaChiTietHopDong == r.MaChiTietHopDong);
            if (ct == null) continue;
            var ten = h!.DatTheoDongMay.FirstOrDefault(d => d.MaDongMay == ct.MaDongMay)?.TenDongMay ?? ct.MaDongMay;
            ketQua[r.MaDanhGia] = (ct.MaThietBi, ct.SoSerial ?? "", ten);
        }
        return ketQua;
    }

    // ---------- Hồ sơ hủy: GET /api/hop-dong/{id}/huy-truoc-ban-giao ----------
    public sealed class HuyTruocBanGiaoApi
    {
        public DoiSoatHuyHopDong? DoiSoatHuy { get; set; }
    }
}
