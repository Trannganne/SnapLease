using Microsoft.AspNetCore.Mvc;
using RentalCamera.Models;
using RentalCamera.Services;

namespace RentalCamera.Controllers;

/// <summary>Quản lý nhân viên (chỉ Admin). Mọi dữ liệu đọc và ghi qua API /api/nhan-vien và /api/tai-khoan.</summary>
public class NhanVienController : BaseController
{
    protected override string[] GetAllowedRoles() => new[] { "ADMIN" };

    private async Task<List<ApiDto.NhanVienApi>> DocDanhSachAsync(string? chiNhanh, string? q)
    {
        var ketQua = new List<ApiDto.NhanVienApi>();
        for (var trang = 1; trang <= 20; trang++)
        {
            var url = $"api/nhan-vien?kichThuocTrang=100&trang={trang}";
            if (!string.IsNullOrWhiteSpace(chiNhanh)) url += "&maCuaHang=" + Uri.EscapeDataString(chiNhanh);
            if (!string.IsNullOrWhiteSpace(q)) url += "&q=" + Uri.EscapeDataString(q.Trim());
            var page = await Api.GetAsync<BackendApi.TrangDuLieu<ApiDto.NhanVienApi>>(url);
            ketQua.AddRange(page.DuLieu);
            if (ketQua.Count >= page.TongSo || page.DuLieu.Count == 0) break;
        }
        return ketQua;
    }

    public async Task<IActionResult> Index(string? chiNhanh, string? q)
    {
        try
        {
            var ds = await DocDanhSachAsync(chiNhanh, q);
            ViewBag.Branches = await LayChiNhanhAsync();
            ViewBag.Accounts = new List<TaiKhoan>(); // Tạo nhân viên luôn tạo tài khoản mới qua API
            ViewBag.ChiNhanh = chiNhanh;
            ViewBag.Q = q;
            return View(ds.Select(x => x.ToEntity()).ToList());
        }
        catch (ApiException ex) { return LoiApi(ex); }
    }

    [HttpGet]
    public async Task<IActionResult> Create()
    {
        try { await LoadCreateOptions(); return View(); }
        catch (ApiException ex) { return LoiApi(ex); }
    }

    private async Task LoadCreateOptions()
    {
        ViewBag.Branches = (await LayChiNhanhAsync()).Where(x => x.TrangThai == "HOAT_DONG").ToList();
        ViewBag.Accounts = new List<TaiKhoan>();
    }

    [HttpPost, ValidateAntiForgeryToken]
    public async Task<IActionResult> Create(string tenDangNhap, string matKhau, string maCuaHang, string hoTen,
        string soDienThoai, string chucVu, string? email, string? diaChi)
    {
        if (string.IsNullOrWhiteSpace(tenDangNhap) || string.IsNullOrWhiteSpace(matKhau) ||
            string.IsNullOrWhiteSpace(maCuaHang) || string.IsNullOrWhiteSpace(hoTen) ||
            string.IsNullOrWhiteSpace(soDienThoai) || string.IsNullOrWhiteSpace(chucVu))
            return await HienLaiFormTao("Vui lòng nhập đầy đủ các trường bắt buộc.");
        if (!SoDienThoaiHopLe(soDienThoai))
            return await HienLaiFormTao("Số điện thoại không hợp lệ (8 đến 15 chữ số).");
        if (!EmailHopLe(email))
            return await HienLaiFormTao("Email không đúng định dạng.");

        var (ok, loi, _) = await Api.GuiAsync(HttpMethod.Post, "api/nhan-vien", new
        {
            TenDangNhap = tenDangNhap.Trim(),
            MatKhau = matKhau,
            MaCuaHang = maCuaHang.Trim(),
            HoTen = hoTen.Trim(),
            DiaChi = string.IsNullOrWhiteSpace(diaChi) ? null : diaChi.Trim(),
            SoDienThoai = soDienThoai.Trim(),
            ChucVu = chucVu.Trim(),
            Email = string.IsNullOrWhiteSpace(email) ? null : email.Trim()
        });
        if (!ok) return await HienLaiFormTao(loi);
        TempData["Ok"] = "Đã tạo nhân viên và tài khoản đăng nhập thành công.";
        return RedirectToAction(nameof(Index));
    }

    private async Task<IActionResult> HienLaiFormTao(string loi)
    {
        TempData["Error"] = loi;
        try { await LoadCreateOptions(); }
        catch (ApiException ex) { return LoiApi(ex); }
        return View("Create");
    }

    public async Task<IActionResult> Details(string id)
    {
        try
        {
            var nv = await Api.TimAsync<ApiDto.NhanVienApi>($"api/nhan-vien/{Uri.EscapeDataString(id)}");
            if (nv == null) return NotFound();
            var branches = await LayChiNhanhAsync();
            ViewBag.Branch = branches.FirstOrDefault(x => x.MaCuaHang == nv.MaCuaHang)
                             ?? new CuaHang { MaCuaHang = nv.MaCuaHang, TenCuaHang = nv.TenCuaHang };
            ViewBag.Branches = branches;
            ViewBag.TaiKhoan = nv.ToTaiKhoan();
            ViewBag.LaChinhMinh = nv.MaTaiKhoan == HttpContext.Session.GetString("AccountId");
            // Hợp đồng do nhân viên phụ trách (30 hợp đồng gần nhất), lọc từ API danh sách hợp đồng
            ViewBag.Contracts = (await ApiDto.DocHopDongAsync(Api, nv.MaCuaHang))
                .Where(x => x.MaNhanVien == nv.MaNhanVien)
                .OrderByDescending(x => x.NgayKy ?? x.NgayTaoHopDong).Take(30)
                .Select(x => x.ToEntity()).ToList();
            return View(nv.ToEntity());
        }
        catch (ApiException ex) { return LoiApi(ex); }
    }

    [HttpGet]
    public async Task<IActionResult> Edit(string id)
    {
        try
        {
            var nv = await Api.TimAsync<ApiDto.NhanVienApi>($"api/nhan-vien/{Uri.EscapeDataString(id)}");
            if (nv == null) return NotFound();
            ViewBag.Branches = await LayChiNhanhAsync();
            return View(nv.ToEntity());
        }
        catch (ApiException ex) { return LoiApi(ex); }
    }

    [HttpPost, ValidateAntiForgeryToken]
    public async Task<IActionResult> Edit(string id, string hoTen, string soDienThoai, string? email, string? diaChi,
        string chucVu, string maCuaHang, string trangThai)
    {
        ApiDto.NhanVienApi? nv;
        try { nv = await Api.TimAsync<ApiDto.NhanVienApi>($"api/nhan-vien/{Uri.EscapeDataString(id)}"); }
        catch (ApiException ex) { return LoiApi(ex); }
        if (nv == null) return NotFound();

        string? loi = string.IsNullOrWhiteSpace(hoTen) ? "Vui lòng nhập họ tên."
            : !SoDienThoaiHopLe(soDienThoai) ? "Số điện thoại không hợp lệ (8 đến 15 chữ số)."
            : !EmailHopLe(email) ? "Email không đúng định dạng."
            : string.IsNullOrWhiteSpace(maCuaHang) ? "Vui lòng chọn chi nhánh hợp lệ."
            : trangThai is not ("HOAT_DONG" or "NGHI_VIEC") ? "Trạng thái nhân viên không hợp lệ."
            : null;
        if (loi != null) { TempData["Error"] = loi; return RedirectToAction(nameof(Details), new { id }); }

        // Thông tin nhân viên: PUT /api/nhan-vien/{id} (Backend kiểm tra trùng số điện thoại, email, chi nhánh hoạt động)
        var (ok, loiApi, _) = await Api.GuiAsync(HttpMethod.Put, $"api/nhan-vien/{Uri.EscapeDataString(id)}", new
        {
            TenDangNhap = nv.TenDangNhap,
            MaCuaHang = maCuaHang.Trim(),
            HoTen = hoTen.Trim(),
            DiaChi = string.IsNullOrWhiteSpace(diaChi) ? null : diaChi.Trim(),
            SoDienThoai = soDienThoai.Trim(),
            ChucVu = chucVu?.Trim() ?? "",
            Email = string.IsNullOrWhiteSpace(email) ? null : email.Trim()
        });
        if (!ok) { TempData["Error"] = loiApi; return RedirectToAction(nameof(Details), new { id }); }

        // Trạng thái làm việc: nghỉ việc thì Backend khóa luôn tài khoản đăng nhập, đi làm lại thì mở khóa
        if (nv.TrangThaiNhanVien != trangThai)
        {
            (ok, loiApi, _) = await Api.GuiAsync(HttpMethod.Put, $"api/nhan-vien/{Uri.EscapeDataString(id)}/trang-thai",
                new { TrangThai = trangThai });
            if (!ok) { TempData["Error"] = "Đã lưu thông tin nhưng chưa đổi được trạng thái: " + loiApi; return RedirectToAction(nameof(Details), new { id }); }
        }

        TempData["Ok"] = "Đã cập nhật nhân viên.";
        return RedirectToAction(nameof(Details), new { id });
    }

    /// <summary>Backend không cho xóa nhân viên (giữ lịch sử hợp đồng); dùng trạng thái nghỉ việc thay thế.</summary>
    [HttpPost, ValidateAntiForgeryToken]
    public IActionResult Delete(string id)
    {
        TempData["Error"] = "Hệ thống không xóa nhân viên để giữ lịch sử. Hãy chỉnh sửa trạng thái thành ngừng hoạt động.";
        return RedirectToAction(nameof(Details), new { id });
    }

    /// <summary>Admin khóa hoặc mở khóa tài khoản đăng nhập của nhân viên (qua API, có ghi lịch sử và lý do).</summary>
    [HttpPost, ValidateAntiForgeryToken]
    public async Task<IActionResult> TrangThaiTaiKhoan(string id, string trangThai, string? lyDo)
    {
        ApiDto.NhanVienApi? nv;
        try { nv = await Api.TimAsync<ApiDto.NhanVienApi>($"api/nhan-vien/{Uri.EscapeDataString(id)}"); }
        catch (ApiException ex) { return LoiApi(ex); }
        if (nv == null) return NotFound();

        if (trangThai is not ("HOAT_DONG" or "TAM_KHOA"))
        {
            TempData["Error"] = "Trạng thái tài khoản không hợp lệ.";
            return RedirectToAction(nameof(Details), new { id });
        }
        if (trangThai == "TAM_KHOA" && string.IsNullOrWhiteSpace(lyDo))
        {
            TempData["Error"] = "Vui lòng nhập lý do khóa tài khoản.";
            return RedirectToAction(nameof(Details), new { id });
        }
        if (lyDo?.Trim().Length > 500)
        {
            TempData["Error"] = "Lý do không được vượt quá 500 ký tự.";
            return RedirectToAction(nameof(Details), new { id });
        }

        var (ok, loi, _) = await Api.GuiAsync(HttpMethod.Put,
            $"api/tai-khoan/{Uri.EscapeDataString(nv.MaTaiKhoan)}/trang-thai",
            new { TrangThai = trangThai, LyDo = string.IsNullOrWhiteSpace(lyDo) ? null : lyDo.Trim() });

        if (ok)
            TempData["Ok"] = trangThai == "TAM_KHOA"
                ? "Đã khóa tài khoản. Nhân viên bị đăng xuất và không thể đăng nhập lại."
                : "Đã mở khóa tài khoản. Nhân viên có thể đăng nhập lại.";
        else
            TempData["Error"] = loi;

        return RedirectToAction(nameof(Details), new { id });
    }
}
