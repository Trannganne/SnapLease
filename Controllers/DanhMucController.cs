using System.Net.Http.Headers;
using System.Net.Http.Json;
using System.Text.Json;
using Microsoft.AspNetCore.Mvc;
using RentalCamera.Services;
using RentalCamera.ViewModels;

namespace RentalCamera.Controllers;

/// <summary>Danh mục, thương hiệu, dòng máy và kiểm duyệt đánh giá. Backend chỉ cho Admin; mọi thay đổi đi qua API.</summary>
public class DanhMucController : BaseController
{
    private readonly IHttpClientFactory _clients;

    public DanhMucController(IHttpClientFactory clients)
    {
        _clients = clients;
    }

    protected override string[] GetAllowedRoles() => new[] { "ADMIN" };

    public async Task<IActionResult> Index(string? tab)
    {
        ViewBag.Tab = tab is "danh-muc" or "thuong-hieu" or "danh-gia" ? tab : "dong-may";
        try
        {
            var soThietBi = (await Api.GetAsync<List<ApiDto.ThietBiApi>>("api/thiet-bi"))
                .GroupBy(x => x.MaDongMay).ToDictionary(g => g.Key, g => g.Count());
            var danhMuc = await Api.GetAsync<List<RentalCamera.Models.DanhMuc>>("api/danh-muc");
            var thuongHieu = await Api.GetAsync<List<RentalCamera.Models.ThuongHieu>>("api/thuong-hieu");

            // Dòng máy: API công khai có phân trang; giá trị giảm giá lấy theo cấu hình (không phải mức đang áp dụng)
            var dongMay = new List<RentalCamera.Models.DongMay>();
            for (var trang = 1; trang <= 50; trang++)
            {
                var page = await Api.GetAsync<BackendApi.TrangDuLieu<DongMayApi>>($"api/dong-may?trang={trang}&kichThuocTrang=100");
                dongMay.AddRange(page.DuLieu.Select(x => x.ToEntity()));
                if (dongMay.Count >= page.TongSo || page.DuLieu.Count == 0) break;
            }

            // Đánh giá cho kiểm duyệt (100 đánh giá mới nhất)
            var danhGiaApi = (await ApiDto.DocDanhGiaAsync(Api)).OrderByDescending(r => r.NgayDanhGia).Take(100).ToList();
            var thietBiDanhGia = await ApiDto.ThietBiDuocDanhGiaAsync(Api, danhGiaApi);
            var danhGia = danhGiaApi
                .Select(r => new DanhGiaHangVM
                {
                    Ma = r.MaDanhGia, KhachHang = string.IsNullOrWhiteSpace(r.TenKhachHang) ? r.MaKhachThue : r.TenKhachHang!,
                    MaHopDong = r.MaHopDong, MaThietBi = thietBiDanhGia.TryGetValue(r.MaDanhGia, out var tb) ? $"{tb.TenDongMay} · {tb.SoSerial}" : null, SoSao = r.SoSao, NhanXet = r.NhanXet, Ngay = r.NgayDanhGia,
                    TrangThai = r.TrangThaiKiemDuyet, GhiChu = r.GhiChuKiemDuyet
                }).ToList();
            ViewBag.PhanHoi = PhanHoiDanhGiaStore.TuApi(danhGiaApi);
            using var api = _clients.CreateClient("RentalCameraApi");
            var giamGia = await GiamGiaDongMay.DocTatCaAsync(api, HttpContext.RequestAborted);
            return View(new DanhMucVM
            {
                GiamGia = giamGia ?? new(),
                HoTroGiamTheoThoiGian = giamGia != null,
                DanhMuc = danhMuc.OrderBy(x => x.TenDanhMuc).ToList(),
                ThuongHieu = thuongHieu.OrderBy(x => x.TenThuongHieu).ToList(),
                DongMay = dongMay.OrderBy(x => x.TenDongMay).ToList(),
                SoThietBi = soThietBi,
                DanhGia = danhGia
            });
        }
        catch (ApiException ex) { return LoiApi(ex); }
    }

    [HttpPost, ValidateAntiForgeryToken]
    public async Task<IActionResult> LuuDanhMuc(string? id, string tenDanhMuc, string? moTa, string? trangThai)
    {
        if (string.IsNullOrWhiteSpace(tenDanhMuc)) return Xong("danh-muc", "Vui lòng nhập tên danh mục.", false);
        object body = string.IsNullOrWhiteSpace(id)
            ? new { TenDanhMuc = tenDanhMuc.Trim(), MoTa = moTa }
            : new { TenDanhMuc = tenDanhMuc.Trim(), MoTa = moTa, TrangThai = trangThai };
        return await Gui(id, "api/danh-muc", body, "danh-muc", "danh mục");
    }

    [HttpPost, ValidateAntiForgeryToken]
    public async Task<IActionResult> LuuThuongHieu(string? id, string tenThuongHieu, string? quocGia)
    {
        if (string.IsNullOrWhiteSpace(tenThuongHieu)) return Xong("thuong-hieu", "Vui lòng nhập tên thương hiệu.", false);
        return await Gui(id, "api/thuong-hieu", new { TenThuongHieu = tenThuongHieu.Trim(), QuocGia = quocGia }, "thuong-hieu", "thương hiệu");
    }

    [HttpPost, ValidateAntiForgeryToken]
    public async Task<IActionResult> LuuDongMay(string? id, string maDanhMuc, string maThuongHieu, string tenDongMay, string? moTa,
        decimal giaThueNgay, decimal tienCoc, decimal phanTramGiamGia, DateTime? tgBatDau, DateTime? tgKetThuc)
    {
        if (string.IsNullOrWhiteSpace(tenDongMay) || string.IsNullOrWhiteSpace(maDanhMuc) || string.IsNullOrWhiteSpace(maThuongHieu))
            return Xong("dong-may", "Vui lòng nhập tên dòng máy, chọn danh mục và thương hiệu.", false);
        if (giaThueNgay < 0 || tienCoc < 0 || phanTramGiamGia is < 0 or > 100)
            return Xong("dong-may", "Giá thuê, tiền cọc không được âm; giảm giá từ 0 đến 100%.", false);
        if (tgBatDau.HasValue != tgKetThuc.HasValue)
            return Xong("dong-may", "Vui lòng nhập cả thời gian bắt đầu và kết thúc giảm giá, hoặc để trống cả hai.", false);
        if (tgBatDau.HasValue)
        {
            if (tgKetThuc <= tgBatDau) return Xong("dong-may", "Thời gian kết thúc giảm giá phải sau thời gian bắt đầu.", false);
            if (phanTramGiamGia == 0) return Xong("dong-may", "Vui lòng nhập phần trăm giảm giá lớn hơn 0 khi đặt thời gian giảm.", false);
            // API cũ bỏ qua hai mốc thời gian và giảm liên tục, nên phải chặn trước khi gửi
            using var api = _clients.CreateClient("RentalCameraApi");
            if (await GiamGiaDongMay.DocTatCaAsync(api, HttpContext.RequestAborted) == null)
                return Xong("dong-may", "API đang kết nối chưa hỗ trợ giảm giá theo thời gian, nên chưa lưu thay đổi.", false);
        }
        // Luôn gửi hai mốc: API đặt lại null nếu thiếu, tức bỏ thời gian đã cài
        return await Gui(id, "api/dong-may", new
        {
            MaDanhMuc = maDanhMuc, MaThuongHieu = maThuongHieu, TenDongMay = tenDongMay.Trim(), MoTa = moTa,
            GiaThueNgay = giaThueNgay, TienCoc = tienCoc, PhanTramGiamGia = phanTramGiamGia,
            TGBatDau = tgBatDau.HasValue ? GiamGiaDongMay.GioUtc(tgBatDau.Value) : (DateTime?)null,
            TGKetThuc = tgKetThuc.HasValue ? GiamGiaDongMay.GioUtc(tgKetThuc.Value) : (DateTime?)null
        }, "dong-may", "dòng máy");
    }

    [HttpPost, ValidateAntiForgeryToken]
    public async Task<IActionResult> KiemDuyet(string id, string trangThai, string? ghiChu)
    {
        if (trangThai is not ("CONG_KHAI" or "AN")) return Xong("danh-gia", "Trạng thái kiểm duyệt không hợp lệ.", false);
        if (string.IsNullOrWhiteSpace(ghiChu)) return Xong("danh-gia", "Vui lòng chọn lý do ẩn hoặc khôi phục đánh giá.", false);
        return await Gui(id, "api/danh-gia", new { TrangThai = trangThai, GhiChu = ghiChu.Trim() }, "danh-gia", "kiểm duyệt", "/kiem-duyet");
    }

    private sealed class DongMayApi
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

        public RentalCamera.Models.DongMay ToEntity() => new()
        {
            MaDongMay = MaDongMay, TenDongMay = TenDongMay, MoTa = MoTa, GiaThueNgay = GiaThueNgay, TienCoc = TienCoc,
            PhanTramGiamGia = PhanTramGiamGiaCauHinh, MaDanhMuc = MaDanhMuc, MaThuongHieu = MaThuongHieu,
            DanhMuc = new RentalCamera.Models.DanhMuc { MaDanhMuc = MaDanhMuc, TenDanhMuc = TenDanhMuc ?? MaDanhMuc },
            ThuongHieu = new RentalCamera.Models.ThuongHieu { MaThuongHieu = MaThuongHieu, TenThuongHieu = TenThuongHieu ?? MaThuongHieu }
        };
    }

    /// <summary>Không có id thì tạo mới (POST), có id thì cập nhật (PUT).</summary>
    private async Task<IActionResult> Gui(string? id, string path, object body, string tab, string ten, string duoi = "")
    {
        try
        {
            using var client = _clients.CreateClient("RentalCameraApi");
            client.DefaultRequestHeaders.Authorization = new AuthenticationHeaderValue("Bearer", HttpContext.Session.GetString("AccessToken"));
            using var response = string.IsNullOrWhiteSpace(id)
                ? await client.PostAsJsonAsync(path, body)
                : await client.PutAsJsonAsync($"{path}/{Uri.EscapeDataString(id)}{duoi}", body);
            if (response.IsSuccessStatusCode) return Xong(tab, $"Đã lưu {ten}.", true);
            return Xong(tab, await Loi(response), false);
        }
        catch (HttpRequestException)
        {
            return Xong(tab, "Không kết nối được hệ thống. Vui lòng thử lại sau.", false);
        }
    }

    private IActionResult Xong(string tab, string thongBao, bool ok)
    {
        TempData[ok ? "Ok" : "Error"] = thongBao;
        return RedirectToAction(nameof(Index), new { tab });
    }

    private static async Task<string> Loi(HttpResponseMessage response)
    {
        if (response.StatusCode == System.Net.HttpStatusCode.Forbidden) return "Bạn không có quyền thực hiện thao tác này.";
        try
        {
            using var json = JsonDocument.Parse(await response.Content.ReadAsStringAsync());
            if (json.RootElement.TryGetProperty("loi", out var message)) return message.GetString() ?? "Thông tin chưa hợp lệ.";
        }
        catch (JsonException) { }
        return "Hệ thống chưa xử lý được yêu cầu. Vui lòng thử lại sau.";
    }
}
