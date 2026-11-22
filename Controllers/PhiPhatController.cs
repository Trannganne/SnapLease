using System.Net.Http.Headers;
using System.Net.Http.Json;
using System.Text.Json;
using Microsoft.AspNetCore.Mvc;
using Microsoft.EntityFrameworkCore;
using RentalCamera.Data;
using RentalCamera.Models;
using RentalCamera.Services;
namespace RentalCamera.Controllers;
public class PhiPhatController : BaseController
{
    private readonly RentalCameraDbContext db;
    private readonly IHttpClientFactory clients;
    public PhiPhatController(RentalCameraDbContext db, IHttpClientFactory clients) { this.db=db; this.clients=clients; }
    private HttpClient Api() { var client=clients.CreateClient("RentalCameraApi"); client.DefaultRequestHeaders.Authorization=new AuthenticationHeaderValue("Bearer",HttpContext.Session.GetString("AccessToken")); return client; }
    private static async Task<string> Error(HttpResponseMessage response) {
        var body=await response.Content.ReadAsStringAsync();
        try { using var json=JsonDocument.Parse(body); if(json.RootElement.TryGetProperty("loi",out var message))return message.GetString()??body; }
        catch(JsonException) {} return response.StatusCode==System.Net.HttpStatusCode.Forbidden?"Bạn không có quyền thực hiện thao tác này.":"Hệ thống chưa xử lý được yêu cầu. Vui lòng thử lại sau.";
    }
    public async Task<IActionResult> Index() {
        var query=from penalty in db.PhieuPhat.AsNoTracking() join detail in db.ChiTietHopDong on penalty.MaChiTietHopDong equals detail.MaChiTietHopDong join contract in db.HopDong on detail.MaHopDong equals contract.MaHopDong select new { penalty, detail, contract };
        // PHÂN QUYỀN: nhân viên chỉ thấy phí phạt của hợp đồng thuộc chi nhánh mình
        if(!IsAdmin){var store=MaCuaHangNhanVien;query=query.Where(x=>x.contract.MaCuaHang==store);}
        var data=await query.OrderByDescending(x=>x.penalty.NgayLap).Select(x=>new PenaltyRowVM { Phieu=x.penalty,MaHopDong=x.contract.MaHopDong,MaThietBi=x.detail.MaThietBi,DaCoBienBan=x.detail.MaBienBanNhanTra!=null }).ToListAsync();
        return View(data);
    }
    private async Task NapChiTietHopDong() {
        // PHÂN QUYỀN: chỉ liệt kê chi tiết hợp đồng thuộc chi nhánh nhân viên (Backend cũng chặn khi POST)
        // Chỉ máy đã bàn giao của hợp đồng chưa chốt quyết toán mới còn lập được phiếu phạt
        var details=db.ChiTietHopDong.AsNoTracking().Where(c=>c.NgayGiaoThucTe!=null&&c.LoaiNgoaiLeNhanTra==null
            &&!db.QuyetToanHopDong.Any(q=>q.MaHopDong==c.MaHopDong)
            &&db.HopDong.Any(h=>h.MaHopDong==c.MaHopDong&&(h.TrangThai=="DANG_THUE"||h.TrangThai=="CHO_HOAN_TRA")));
        if(!IsAdmin){var store=MaCuaHangNhanVien;details=details.Where(c=>db.HopDong.Any(h=>h.MaHopDong==c.MaHopDong&&h.MaCuaHang==store));}
        ViewBag.ChiTiet=await details.OrderByDescending(x=>x.NgayGiaoThucTe).Take(100).ToListAsync();
    }
    private async Task<IActionResult> HienLaiForm(PhieuPhat input,string loi) { TempData["Error"]=loi; ModelState.Clear(); await NapChiTietHopDong(); return View(input); }
    [HttpGet] public async Task<IActionResult> Create() {
        await NapChiTietHopDong();
        return View(new PhieuPhat { TrangThai="CHO_XAC_NHAN" });
    }
    [HttpPost,ValidateAntiForgeryToken,RequestSizeLimit(60_000_000)] public async Task<IActionResult> Create(PhieuPhat input,List<IFormFile>? anh) {
        if(string.IsNullOrWhiteSpace(input.MaChiTietHopDong)) return await HienLaiForm(input,"Vui lòng chọn chi tiết hợp đồng / thiết bị.");
        // PHÂN QUYỀN: nhân viên chỉ lập phiếu cho hợp đồng của chi nhánh mình
        var chiNhanhHopDong=await(from c in db.ChiTietHopDong.AsNoTracking() join h in db.HopDong.AsNoTracking() on c.MaHopDong equals h.MaHopDong where c.MaChiTietHopDong==input.MaChiTietHopDong select h.MaCuaHang).FirstOrDefaultAsync();
        if(chiNhanhHopDong!=null&&!DuocThaoTacChiNhanh(chiNhanhHopDong))return KhongCoQuyen("Hợp đồng này thuộc chi nhánh khác.");
        // Không nhận loại "Khác" (làm hợp đồng không chốt được quyết toán) và "Trả trễ" (hệ thống tự tính)
        if(input.LoaiViPham is not ("HU_HONG" or "THIEU_PHU_KIEN")) return await HienLaiForm(input,"Vui lòng chọn loại vi phạm.");
        if(input.SoTien<0||input.SoTien!=Math.Round(input.SoTien,2)) return await HienLaiForm(input,"Số tiền phạt không được âm và có tối đa 2 chữ số thập phân.");
        // Mô tả không bắt buộc; backend cần nội dung nên bỏ trống thì ghi theo loại vi phạm
        if(string.IsNullOrWhiteSpace(input.MoTa)) input.MoTa=input.LoaiViPham=="HU_HONG"?"Hư hỏng":"Thiếu phụ kiện";
        if(input.MoTa.Length>500) return await HienLaiForm(input,"Mô tả vi phạm tối đa 500 ký tự.");
        // 0 đ là kết luận miễn bồi thường, chỉ có ý nghĩa với máy đã kiểm tra và ghi nhận đúng lỗi đó
        if(input.SoTien==0){
            var detail=await db.ChiTietHopDong.AsNoTracking().FirstOrDefaultAsync(x=>x.MaChiTietHopDong==input.MaChiTietHopDong);
            var daGhiNhan=detail!=null&&(input.LoaiViPham=="HU_HONG"?detail.CoHuHong:detail.ThieuPhuKien==true);
            if(!daGhiNhan) return await HienLaiForm(input,"Số tiền phải lớn hơn 0. Chỉ nhập 0 đ để miễn bồi thường cho máy đã kiểm tra và ghi nhận đúng lỗi này.");
        }
        var images=input.LoaiViPham=="HU_HONG"?(anh??new()):new List<IFormFile>();
        if(images.Count>SoAnhToiDa) return await HienLaiForm(input,$"Chỉ được chọn tối đa {SoAnhToiDa} ảnh.");
        foreach(var image in images)
            if(image.Length is <=0 or >AnhBaoTriStore.KichThuocToiDa||await AnhBaoTriStore.NhanDangAsync(image)==null)
                return await HienLaiForm(input,$"Ảnh {image.FileName} không hợp lệ. Chỉ nhận JPG, PNG, WEBP tối đa 5 MB.");

        using var api=Api(); var response=await api.PostAsJsonAsync("api/phieu-phat",new { input.MaChiTietHopDong,input.LoaiViPham,input.SoTien,input.MoTa });
        if(!response.IsSuccessStatusCode) return await HienLaiForm(input,await Error(response));

        // Phiếu đã lưu; ảnh lỗi thì báo để nhân viên tải lại ở tab Hoàn trả của hợp đồng, không lập lại phiếu
        var failed=0;
        foreach(var image in images) if(!await TaiAnhMinhChung(api,input,image)) failed++;
        if(failed>0) TempData["Error"]=$"Đã lập phiếu phạt nhưng {failed}/{images.Count} ảnh chưa lưu được. Vui lòng tải lại ảnh ở tab Hoàn trả của hợp đồng.";
        else TempData["Ok"]=images.Count>0?$"Đã lập phiếu phạt và lưu {images.Count} ảnh minh chứng.":"Đã lập phiếu phạt.";
        return RedirectToAction(nameof(Index));
    }
    private const int SoAnhToiDa=10;
    private static async Task<bool> TaiAnhMinhChung(HttpClient api,PhieuPhat input,IFormFile image) {
        try {
            await using var stream=image.OpenReadStream();
            using var form=new MultipartFormDataContent();
            form.Add(new StringContent("HU_HONG"),"loai");
            form.Add(new StringContent("Ảnh minh chứng phiếu phạt"),"moTa");
            using var content=new StreamContent(stream);
            content.Headers.ContentType=new MediaTypeHeaderValue(image.ContentType);
            form.Add(content,"anh",Path.GetFileName(image.FileName));
            using var response=await api.PostAsync($"api/chi-tiet-hop-dong/{Uri.EscapeDataString(input.MaChiTietHopDong)}/anh-bien-ban",form);
            return response.IsSuccessStatusCode;
        }
        catch(HttpRequestException) { return false; }
    }
    [HttpPost,ValidateAntiForgeryToken] public async Task<IActionResult> SetStatus(string id,string status) {
        if(string.IsNullOrWhiteSpace(id)||status is not ("DA_XAC_NHAN" or "HUY"))return BadRequest();
        // PHÂN QUYỀN: nhân viên chỉ xử lý phiếu phạt của chi nhánh mình (Backend cũng chặn)
        var chiNhanhPhieu=await(from p in db.PhieuPhat.AsNoTracking() join c in db.ChiTietHopDong.AsNoTracking() on p.MaChiTietHopDong equals c.MaChiTietHopDong join h in db.HopDong.AsNoTracking() on c.MaHopDong equals h.MaHopDong where p.MaPhieuPhat==id select h.MaCuaHang).FirstOrDefaultAsync();
        if(chiNhanhPhieu==null)return NotFound();
        if(!DuocThaoTacChiNhanh(chiNhanhPhieu))return KhongCoQuyen("Phiếu phạt này thuộc chi nhánh khác.");
        using var api=Api(); using var request=new HttpRequestMessage(HttpMethod.Put,$"api/phieu-phat/{Uri.EscapeDataString(id)}/{(status=="DA_XAC_NHAN"?"xac-nhan":"huy")}");
        using var response=await api.SendAsync(request);
        TempData[response.IsSuccessStatusCode?"Ok":"Error"]=response.IsSuccessStatusCode?"Đã xử lý phiếu phạt.":await Error(response);
        return RedirectToAction(nameof(Index));
    }
}
public class PenaltyRowVM { public PhieuPhat Phieu {get;set;}=new(); public string MaHopDong {get;set;}=""; public string MaThietBi {get;set;}=""; public bool DaCoBienBan {get;set;} }
