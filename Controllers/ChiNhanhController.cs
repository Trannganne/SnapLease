using System.Net.Http.Json;
using Microsoft.AspNetCore.Mvc;
using RentalCamera.Models;
using RentalCamera.Services;
using RentalCamera.ViewModels;

namespace RentalCamera.Controllers;

/// <summary>Chi nhánh: đọc và ghi qua API /api/cua-hang (thêm, sửa, khóa chỉ Admin).</summary>
public class ChiNhanhController : BaseController
{
    private sealed class CuaHangThongKeApi
    {
        public string MaCuaHang { get; set; } = "";
        public string TenCuaHang { get; set; } = "";
        public string? DiaChi { get; set; }
        public string? SoDienThoai { get; set; }
        public string? Email { get; set; }
        public string? MoTa { get; set; }
        public string? TrangThai { get; set; }
        public int SoNhanVien { get; set; }
        public int SoThietBi { get; set; }

        public CuaHang ToEntity() => new()
        {
            MaCuaHang = MaCuaHang, TenCuaHang = TenCuaHang, DiaChi = DiaChi ?? "", SoDienThoai = SoDienThoai ?? "",
            Email = Email, MoTa = MoTa, TrangThai = TrangThai ?? "HOAT_DONG"
        };
    }

    public async Task<IActionResult> Index(string? q)
    {
        try
        {
            var ds = IsAdmin
                ? await Api.GetAsync<List<CuaHangThongKeApi>>("api/cua-hang/quan-ly")
                : new List<CuaHangThongKeApi> { await Api.GetAsync<CuaHangThongKeApi>($"api/cua-hang/{Uri.EscapeDataString(MaCuaHangNhanVien!)}") };
            if (!string.IsNullOrWhiteSpace(q))
                ds = ds.Where(x => x.TenCuaHang.Contains(q, StringComparison.OrdinalIgnoreCase) ||
                                   x.MaCuaHang.Contains(q, StringComparison.OrdinalIgnoreCase) ||
                                   (x.DiaChi ?? "").Contains(q, StringComparison.OrdinalIgnoreCase)).ToList();
            ViewBag.DeviceCounts = ds.ToDictionary(x => x.MaCuaHang, x => x.SoThietBi);
            ViewBag.StaffCounts = ds.ToDictionary(x => x.MaCuaHang, x => x.SoNhanVien);
            ViewBag.Q = q;
            return View(ds.OrderBy(x => x.TenCuaHang).Select(x => x.ToEntity()).ToList());
        }
        catch (ApiException ex) { return LoiApi(ex); }
    }

    public async Task<IActionResult> Details(string id, string? q, string? status, string? dongMay, int trang = 1)
    {
        // Nhân viên chỉ xem chi nhánh của mình (API /api/thiet-bi luôn trả thiết bị chi nhánh của nhân viên)
        if (!DuocThaoTacChiNhanh(id)) return KhongCoQuyen("Chi nhánh này không phải chi nhánh của bạn.");
        try
        {
            var branch = await Api.TimAsync<CuaHangThongKeApi>($"api/cua-hang/{Uri.EscapeDataString(id)}");
            if (branch == null) return NotFound();

            var all = await Api.GetAsync<List<ApiDto.ThietBiApi>>($"api/thiet-bi?maCuaHang={Uri.EscapeDataString(id)}");
            IEnumerable<ApiDto.ThietBiApi> query = all;
            if (!string.IsNullOrWhiteSpace(q))
                query = query.Where(x => x.MaThietBi.Contains(q, StringComparison.OrdinalIgnoreCase) ||
                                         x.SoSerial.Contains(q, StringComparison.OrdinalIgnoreCase) ||
                                         x.TenDongMay.Contains(q, StringComparison.OrdinalIgnoreCase));
            if (!string.IsNullOrWhiteSpace(status)) query = query.Where(x => x.TrangThai == status);
            if (!string.IsNullOrWhiteSpace(dongMay)) query = query.Where(x => x.MaDongMay == dongMay);
            var filtered = query.OrderBy(x => x.MaThietBi).ToList();
            var phanTrang = TaoPhanTrang(trang, filtered.Count);
            ViewBag.Devices = filtered.Skip(phanTrang.BoQua).Take(phanTrang.KichThuoc).Select(x => x.ToEntity()).ToList();
            ViewBag.Models = all.GroupBy(x => x.MaDongMay).Select(g => g.First().ToEntity().DongMay!).OrderBy(x => x.TenDongMay).ToList();
            ViewBag.Images = all.Where(x => x.AnhDaiDien != null).GroupBy(x => x.MaDongMay).ToDictionary(g => g.Key, g => RentalCamera.Controllers.SnapLeaseController.DuongDanHienThiAnh(g.First().AnhDaiDien!));
            ViewBag.Q = q; ViewBag.Status = status; ViewBag.DongMay = dongMay;

            // Đánh giá của chi nhánh (chứa tên khách: Admin mọi chi nhánh, nhân viên chi nhánh mình)
            ViewBag.CanViewReviews = true;
            var reviewsApi = (await ApiDto.DocDanhGiaAsync(Api, id)).OrderByDescending(r => r.NgayDanhGia).ToList();
            var thietBiDanhGia = await ApiDto.ThietBiDuocDanhGiaAsync(Api, reviewsApi);
            var reviews = reviewsApi
                .Select(r => new BranchReviewVM
                {
                    MaDanhGia = r.MaDanhGia, HoTen = r.TenKhachHang ?? "",
                    TenDongMay = thietBiDanhGia.TryGetValue(r.MaDanhGia, out var tb) ? tb.TenDongMay : "",
                    SoSerial = thietBiDanhGia.TryGetValue(r.MaDanhGia, out var tb2) ? tb2.SoSerial : "",
                    SoSao = r.SoSao, NhanXet = r.NhanXet, NgayDanhGia = r.NgayDanhGia, TrangThaiKiemDuyet = r.TrangThaiKiemDuyet ?? ""
                }).ToList();
            ViewBag.Reviews = reviews;
            ViewBag.PhanHoi = PhanHoiDanhGiaStore.TuApi(reviewsApi);
            return View(branch.ToEntity());
        }
        catch (ApiException ex) { return LoiApi(ex); }
    }

    // ===== Chỉ ADMIN được thêm / sửa chi nhánh. Nhân viên chỉ xem (Index, Details). =====
    [HttpGet]
    public async Task<IActionResult> Edit(string id)
    {
        if (!IsAdmin) return KhongCoQuyen("Nhân viên không được sửa chi nhánh.");
        try
        {
            var x = await Api.TimAsync<CuaHangThongKeApi>($"api/cua-hang/{Uri.EscapeDataString(id)}");
            return x == null ? NotFound() : View(x.ToEntity());
        }
        catch (ApiException ex) { return LoiApi(ex); }
    }

    [HttpPost, ValidateAntiForgeryToken]
    public async Task<IActionResult> Edit(string id, string tenCuaHang, string diaChi, string soDienThoai, string? email, string? moTa, string trangThai)
    {
        if (!IsAdmin) return KhongCoQuyen("Nhân viên không được sửa chi nhánh.");
        CuaHangThongKeApi? cu;
        try { cu = await Api.TimAsync<CuaHangThongKeApi>($"api/cua-hang/{Uri.EscapeDataString(id)}"); }
        catch (ApiException ex) { return LoiApi(ex); }
        if (cu == null) return NotFound();

        // Giữ dữ liệu vừa nhập để khi lỗi người dùng không phải nhập lại
        var x = cu.ToEntity();
        x.TenCuaHang = tenCuaHang?.Trim() ?? ""; x.DiaChi = diaChi?.Trim() ?? ""; x.SoDienThoai = soDienThoai?.Trim() ?? "";
        x.Email = string.IsNullOrWhiteSpace(email) ? null : email.Trim(); x.MoTa = moTa; x.TrangThai = trangThai;
        string? loi = string.IsNullOrWhiteSpace(x.TenCuaHang) || string.IsNullOrWhiteSpace(x.DiaChi) ? "Vui lòng nhập tên và địa chỉ chi nhánh."
            : !SoDienThoaiHopLe(x.SoDienThoai) ? "Số điện thoại không hợp lệ (8 đến 15 chữ số)."
            : !EmailHopLe(x.Email) ? "Email không đúng định dạng."
            : trangThai is not ("HOAT_DONG" or "TAM_KHOA") ? "Trạng thái chi nhánh không hợp lệ." : null;
        if (loi != null) { TempData["Error"] = loi; return View(x); }

        var (ok, loiApi, _) = await Api.GuiAsync(HttpMethod.Put, $"api/cua-hang/{Uri.EscapeDataString(id)}",
            new { TenCuaHang = x.TenCuaHang, DiaChi = x.DiaChi, SoDienThoai = x.SoDienThoai, Email = x.Email, MoTa = x.MoTa });
        if (!ok) { TempData["Error"] = loiApi; return View(x); }
        if (cu.TrangThai != trangThai)
        {
            // Backend chặn tạm khóa khi chi nhánh còn nhân viên, thiết bị đang thuê hoặc hợp đồng chưa xong
            (ok, loiApi, _) = await Api.GuiAsync(HttpMethod.Put, $"api/cua-hang/{Uri.EscapeDataString(id)}/trang-thai", new { TrangThai = trangThai });
            if (!ok) { TempData["Error"] = "Đã lưu thông tin nhưng chưa đổi được trạng thái: " + loiApi; return RedirectToAction("Details", new { id }); }
        }
        TempData["Ok"] = "Đã cập nhật chi nhánh.";
        return RedirectToAction("Details", new { id });
    }

    [HttpGet]
    public IActionResult Create() => IsAdmin ? View(new CuaHang()) : KhongCoQuyen("Nhân viên không được thêm chi nhánh.");

    /// <summary>Mã chi nhánh do Backend tự sinh; chi nhánh mới luôn ở trạng thái hoạt động.</summary>
    [HttpPost, ValidateAntiForgeryToken]
    public async Task<IActionResult> Create(CuaHang input)
    {
        if (!IsAdmin) return KhongCoQuyen("Nhân viên không được thêm chi nhánh.");
        if (string.IsNullOrWhiteSpace(input.TenCuaHang) || string.IsNullOrWhiteSpace(input.DiaChi)) { ModelState.AddModelError("", "Cần tên và địa chỉ chi nhánh."); return View(input); }
        if (!SoDienThoaiHopLe(input.SoDienThoai)) { ModelState.AddModelError("", "Số điện thoại không hợp lệ (8 đến 15 chữ số)."); return View(input); }
        if (!EmailHopLe(input.Email)) { ModelState.AddModelError("", "Email không đúng định dạng."); return View(input); }

        var (ok, loi, _) = await Api.GuiAsync(HttpMethod.Post, "api/cua-hang", new
        {
            TenCuaHang = input.TenCuaHang.Trim(), DiaChi = input.DiaChi.Trim(), SoDienThoai = input.SoDienThoai.Trim(),
            Email = string.IsNullOrWhiteSpace(input.Email) ? null : input.Email.Trim(), MoTa = input.MoTa
        });
        if (!ok) { ModelState.AddModelError("", loi); return View(input); }
        TempData["Ok"] = "Đã thêm chi nhánh.";
        return RedirectToAction("Index");
    }
}
