using Microsoft.AspNetCore.Mvc;
using Microsoft.EntityFrameworkCore;
using RentalCamera.Data;
namespace RentalCamera.Controllers;
using System.Net.Http.Headers;
using System.Net.Http.Json;
public class NhanVienController : BaseController {
    protected override string[] GetAllowedRoles()
{
    return new[] { "ADMIN" };
} private readonly RentalCameraDbContext db;
private readonly IHttpClientFactory _clients;

public NhanVienController(
    RentalCameraDbContext db,
    IHttpClientFactory clients)
{
    this.db = db;
    _clients = clients;
}
public async Task<IActionResult> Index(string? chiNhanh, string? q)
{
    var query = db.NhanVien.AsNoTracking().AsQueryable();

    if (!string.IsNullOrWhiteSpace(chiNhanh))
        query = query.Where(x => x.MaCuaHang == chiNhanh);

    if (!string.IsNullOrWhiteSpace(q))
        query = query.Where(x =>
            x.HoTen.Contains(q) ||
            x.MaNhanVien.Contains(q) ||
            (x.Email != null && x.Email.Contains(q)) ||
            x.SoDienThoai.Contains(q));

    ViewBag.Branches = await db.CuaHang
        .AsNoTracking()
        .OrderBy(x => x.TenCuaHang)
        .ToListAsync();

    var assigned = await db.NhanVien
        .AsNoTracking()
        .Select(x => x.MaTaiKhoan)
        .ToListAsync();

    ViewBag.Accounts = await db.TaiKhoan
        .AsNoTracking()
        .Where(x =>
            !assigned.Contains(x.MaTaiKhoan) &&
            (x.VaiTro == "NHAN_VIEN" || x.VaiTro == "ADMIN"))
        .OrderBy(x => x.TenDangNhap)
        .ToListAsync();

    ViewBag.ChiNhanh = chiNhanh;
    ViewBag.Q = q;

    return View(await query
        .OrderBy(x => x.HoTen)
        .ToListAsync());
}
 [HttpGet] public async Task<IActionResult> Create(){await LoadCreateOptions();return View();}
 private async Task LoadCreateOptions(){
   ViewBag.Branches=await db.CuaHang.AsNoTracking().OrderBy(x=>x.TenCuaHang).ToListAsync();
   var assigned=await db.NhanVien.AsNoTracking().Select(x=>x.MaTaiKhoan).ToListAsync();
   ViewBag.Accounts=await db.TaiKhoan.AsNoTracking().Where(x=>!assigned.Contains(x.MaTaiKhoan) && (x.VaiTro=="NHAN_VIEN" || x.VaiTro=="ADMIN")).OrderBy(x=>x.TenDangNhap).ToListAsync();
 }
[HttpPost]
[ValidateAntiForgeryToken]
public async Task<IActionResult> Create(
    string tenDangNhap,
    string matKhau,
    string maCuaHang,
    string hoTen,
    string soDienThoai,
    string chucVu,
    string? email,
    string? diaChi)
{
    var token = HttpContext.Session.GetString("AccessToken");

    if (string.IsNullOrWhiteSpace(token))
    {
        TempData["Error"] = "Phiên đăng nhập đã hết hạn. Vui lòng đăng nhập lại.";
        return RedirectToAction("Login", "Auth");
    }

    if (string.IsNullOrWhiteSpace(tenDangNhap) ||
        string.IsNullOrWhiteSpace(matKhau) ||
        string.IsNullOrWhiteSpace(maCuaHang) ||
        string.IsNullOrWhiteSpace(hoTen) ||
        string.IsNullOrWhiteSpace(soDienThoai) ||
        string.IsNullOrWhiteSpace(chucVu))
    {
        return await HienLaiFormTao("Vui lòng nhập đầy đủ các trường bắt buộc.");
    }
    if (!SoDienThoaiHopLe(soDienThoai))
        return await HienLaiFormTao("Số điện thoại không hợp lệ (8 đến 15 chữ số).");
    if (!EmailHopLe(email))
        return await HienLaiFormTao("Email không đúng định dạng.");

    var request = new
    {
        TenDangNhap = tenDangNhap.Trim(),
        MatKhau = matKhau,
        MaCuaHang = maCuaHang.Trim(),
        HoTen = hoTen.Trim(),
        DiaChi = string.IsNullOrWhiteSpace(diaChi) ? null : diaChi.Trim(),
        SoDienThoai = soDienThoai.Trim(),
        ChucVu = chucVu.Trim(),
        Email = string.IsNullOrWhiteSpace(email) ? null : email.Trim()
    };

    try
    {
        using var client = _clients.CreateClient("RentalCameraApi");

        client.DefaultRequestHeaders.Authorization =
            new AuthenticationHeaderValue("Bearer", token);

        using var response = await client.PostAsJsonAsync(
            "api/nhan-vien",
            request);

        if (response.IsSuccessStatusCode)
        {
            TempData["Ok"] = "Đã tạo nhân viên và tài khoản đăng nhập thành công.";
            return RedirectToAction(nameof(Index));
        }

        var error = await response.Content.ReadAsStringAsync();

        if (response.StatusCode == System.Net.HttpStatusCode.Unauthorized)
        {
            TempData["Error"] = "Phiên đăng nhập không hợp lệ. Vui lòng đăng nhập lại.";
            return RedirectToAction("Login", "Auth");
        }

        if (response.StatusCode == System.Net.HttpStatusCode.Forbidden)
            return await HienLaiFormTao("Tài khoản của bạn không có quyền tạo nhân viên.");

        // Backend hiện chưa có route POST /api/nhan-vien
        if (response.StatusCode == System.Net.HttpStatusCode.NotFound)
            return await HienLaiFormTao("Hệ thống chưa hỗ trợ tạo nhân viên từ trang này. Thông tin chưa được lưu.");

        // Không đưa nguyên phản hồi API lên giao diện để tránh lộ thông tin nội bộ.
        return await HienLaiFormTao("Không thể tạo nhân viên. Vui lòng kiểm tra thông tin rồi thử lại.");
    }
    catch (HttpRequestException)
    {
        return await HienLaiFormTao("Không kết nối được hệ thống. Thông tin chưa được lưu, vui lòng thử lại sau.");
    }
}

private async Task<IActionResult> HienLaiFormTao(string loi)
{
    TempData["Error"] = loi;
    await LoadCreateOptions();
    return View("Create");
}
 public async Task<IActionResult> Details(string id)
{
    var n = await db.NhanVien
        .AsNoTracking()
        .FirstOrDefaultAsync(x => x.MaNhanVien == id);

    if (n == null)
        return NotFound();

    ViewBag.Branch = await db.CuaHang
        .AsNoTracking()
        .FirstOrDefaultAsync(x => x.MaCuaHang == n.MaCuaHang);

    // Danh sách chi nhánh cho popup chỉnh sửa
    ViewBag.Branches = await db.CuaHang
        .AsNoTracking()
        .OrderBy(x => x.TenCuaHang)
        .ToListAsync();

    // Lịch sử hợp đồng của nhân viên
    ViewBag.Contracts = await db.HopDong
        .AsNoTracking()
        .Where(x => x.MaNhanVien == id)
        .OrderByDescending(x => x.NgayKy)
        .Take(30)
        .ToListAsync();

    return View(n);
}
 [HttpGet] public async Task<IActionResult> Edit(string id){var n=await db.NhanVien.FindAsync(id);if(n==null)return NotFound();ViewBag.Branches=await db.CuaHang.AsNoTracking().OrderBy(x=>x.TenCuaHang).ToListAsync();return View(n);}
 [HttpPost,ValidateAntiForgeryToken] public async Task<IActionResult> Edit(string id,string hoTen,string soDienThoai,string? email,string? diaChi,string chucVu,string maCuaHang,string trangThai){var n=await db.NhanVien.FindAsync(id);if(n==null)return NotFound();
 // Gán trước để khi lỗi người dùng không phải nhập lại; chỉ lưu khi đã hợp lệ
 n.HoTen=hoTen?.Trim()??"";n.SoDienThoai=soDienThoai?.Trim()??"";n.Email=string.IsNullOrWhiteSpace(email)?null:email.Trim();n.DiaChi=diaChi;n.ChucVu=chucVu;n.MaCuaHang=maCuaHang;n.TrangThai=trangThai;
 string? loi=string.IsNullOrWhiteSpace(n.HoTen)?"Vui lòng nhập họ tên.":!SoDienThoaiHopLe(n.SoDienThoai)?"Số điện thoại không hợp lệ (8 đến 15 chữ số).":!EmailHopLe(n.Email)?"Email không đúng định dạng.":!await db.CuaHang.AnyAsync(x=>x.MaCuaHang==maCuaHang)?"Vui lòng chọn chi nhánh hợp lệ.":trangThai is not ("HOAT_DONG" or "NGHI_VIEC")?"Trạng thái nhân viên không hợp lệ.":null;
 if(loi!=null){TempData["Error"]=loi;ViewBag.Branches=await db.CuaHang.AsNoTracking().OrderBy(x=>x.TenCuaHang).ToListAsync();return View(n);}
 await db.SaveChangesAsync();TempData["Ok"]="Đã cập nhật nhân viên.";return RedirectToAction("Details",new{id});}
 [HttpPost,ValidateAntiForgeryToken] public async Task<IActionResult> Delete(string id){var n=await db.NhanVien.FindAsync(id);if(n==null)return NotFound();if(await db.HopDong.AnyAsync(x=>x.MaNhanVien==id)){TempData["Error"]="Nhân viên đã có hợp đồng, không thể xóa. Hãy chỉnh sửa trạng thái thành ngừng hoạt động.";return RedirectToAction("Details",new{id});}db.NhanVien.Remove(n);try{await db.SaveChangesAsync();TempData["Ok"]="Đã xóa nhân viên.";return RedirectToAction("Index");}catch(DbUpdateException){TempData["Error"]="Không thể xóa vì nhân viên đang được tham chiếu bởi dữ liệu khác.";return RedirectToAction("Details",new{id});}}

}
