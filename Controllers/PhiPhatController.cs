using System.Net.Http.Headers;
using System.Net.Http.Json;
using System.Text.Json;
using Microsoft.AspNetCore.Mvc;
using RentalCamera.Models;
using RentalCamera.Services;
namespace RentalCamera.Controllers;
public class PhiPhatController : BaseController
{

    private readonly IHttpClientFactory clients;
    public PhiPhatController(IHttpClientFactory clients) { this.clients=clients; }
    private HttpClient ApiClient() { var client=clients.CreateClient("RentalCameraApi"); client.DefaultRequestHeaders.Authorization=new AuthenticationHeaderValue("Bearer",HttpContext.Session.GetString("AccessToken")); return client; }
    private static async Task<string> Error(HttpResponseMessage response) {
        var body=await response.Content.ReadAsStringAsync();
        try { using var json=JsonDocument.Parse(body); if(json.RootElement.TryGetProperty("loi",out var message))return message.GetString()??body; }
        catch(JsonException) {} return response.StatusCode==System.Net.HttpStatusCode.Forbidden?"Bạn không có quyền thực hiện thao tác này.":"Hệ thống chưa xử lý được yêu cầu. Vui lòng thử lại sau.";
    }
    private sealed class PhieuApi { public string MaPhieuPhat {get;set;}=""; public string MaHopDong {get;set;}=""; public string MaThietBi {get;set;}=""; public string MaChiTietHopDong {get;set;}=""; public string LoaiViPham {get;set;}=""; public decimal SoTien {get;set;} public string? MoTa {get;set;} public DateTime NgayLap {get;set;} public string TrangThai {get;set;}=""; }
    private sealed class HopDongDongApi { public string MaHopDong {get;set;}=""; public string TrangThai {get;set;}=""; }
    private sealed class ChiTietApi { public string MaChiTietHopDong {get;set;}=""; public string MaThietBi {get;set;}=""; public decimal DonGia {get;set;} public string? TinhTrangLucGiao {get;set;} public DateTime? NgayGiaoThucTe {get;set;} public string? TinhTrangLucNhan {get;set;} public DateTime? NgayNhanThucTe {get;set;} public bool CoHuHong {get;set;} }
    private sealed class HopDongChiTietApi { public string MaHopDong {get;set;}=""; public string MaCuaHang {get;set;}=""; public string TrangThai {get;set;}=""; public List<ChiTietApi> ChiTiet {get;set;}=new(); public JsonElement? QuyetToan {get;set;} }

    private async Task<List<HopDongDongApi>> DocHopDongAsync() {
        var ds=new List<HopDongDongApi>();
        for(var trang=1;trang<=50;trang++){
            var page=await base.Api.GetAsync<BackendApi.TrangDuLieu<HopDongDongApi>>($"api/admin/hop-dong?trang={trang}&kichThuocTrang=100");
            ds.AddRange(page.DuLieu); if(ds.Count>=page.TongSo||page.DuLieu.Count==0)break;
        }
        return ds;
    }

    /// <summary>Phiếu phạt qua API (Backend giới hạn nhân viên theo chi nhánh).</summary>
    public async Task<IActionResult> Index() {
        try {
            var phieu=await base.Api.GetAsync<List<PhieuApi>>("api/phieu-phat");
            // Đã có biên bản nhận trả ~ hợp đồng đã nhận lại máy (API phiếu phạt không trả mã biên bản)
            var trangThai=(await DocHopDongAsync()).ToDictionary(x=>x.MaHopDong,x=>x.TrangThai);
            var data=phieu.OrderByDescending(x=>x.NgayLap).Select(x=>new PenaltyRowVM {
                Phieu=new PhieuPhat{MaPhieuPhat=x.MaPhieuPhat,MaChiTietHopDong=x.MaChiTietHopDong,LoaiViPham=x.LoaiViPham,SoTien=x.SoTien,MoTa=x.MoTa??"",NgayLap=x.NgayLap,TrangThai=x.TrangThai},
                MaHopDong=x.MaHopDong,MaThietBi=x.MaThietBi,
                DaCoBienBan=trangThai.GetValueOrDefault(x.MaHopDong) is "CHO_HOAN_TRA" or "HOAN_THANH" }).ToList();
            return View(data);
        } catch(ApiException ex) { return LoiApi(ex); }
    }
    /// <summary>Máy đã bàn giao của hợp đồng đang thuê / chờ hoàn trả và chưa chốt quyết toán (đọc qua API).</summary>
    private async Task<List<(ChiTietHopDong Ct,string MaCuaHang)>> DocChiTietDuocLapPhieuAsync() {
        var ketQua=new List<(ChiTietHopDong,string)>();
        foreach(var h in (await DocHopDongAsync()).Where(x=>x.TrangThai is "DANG_THUE" or "CHO_HOAN_TRA")) {
            var d=await base.Api.TimAsync<HopDongChiTietApi>($"api/hop-dong/{Uri.EscapeDataString(h.MaHopDong)}");
            if(d==null)continue;
            var daChot=d.QuyetToan is { ValueKind: JsonValueKind.Object } q && q.TryGetProperty("trangThaiQuyetToan",out var tt) && tt.GetString()=="DA_CHOT";
            if(daChot)continue;
            ketQua.AddRange(d.ChiTiet.Where(c=>c.NgayGiaoThucTe!=null).Select(c=>(new ChiTietHopDong{MaChiTietHopDong=c.MaChiTietHopDong,MaHopDong=d.MaHopDong,MaThietBi=c.MaThietBi,DonGia=c.DonGia,TinhTrangLucGiao=c.TinhTrangLucGiao,NgayGiaoThucTe=c.NgayGiaoThucTe,TinhTrangLucNhan=c.TinhTrangLucNhan,NgayNhanThucTe=c.NgayNhanThucTe,CoHuHong=c.CoHuHong},d.MaCuaHang)));
        }
        return ketQua;
    }
    private async Task NapChiTietHopDong() {
        ViewBag.ChiTiet=(await DocChiTietDuocLapPhieuAsync()).Select(x=>x.Ct).OrderByDescending(x=>x.NgayGiaoThucTe).Take(100).ToList();
    }
    private async Task<IActionResult> HienLaiForm(PhieuPhat input,string loi) { TempData["Error"]=loi; ModelState.Clear(); await NapChiTietHopDong(); return View(input); }
    [HttpGet] public async Task<IActionResult> Create() {
        await NapChiTietHopDong();
        return View(new PhieuPhat { TrangThai="CHO_XAC_NHAN" });
    }
    [HttpPost,ValidateAntiForgeryToken,RequestSizeLimit(60_000_000)] public async Task<IActionResult> Create(PhieuPhat input,List<IFormFile>? anh) {
        if(string.IsNullOrWhiteSpace(input.MaChiTietHopDong)) return await HienLaiForm(input,"Vui lòng chọn chi tiết hợp đồng / thiết bị.");
        // PHÂN QUYỀN: nhân viên chỉ lập phiếu cho hợp đồng của chi nhánh mình
        List<(ChiTietHopDong Ct,string MaCuaHang)> duocLap;
        try { duocLap=await DocChiTietDuocLapPhieuAsync(); } catch(ApiException ex) { return LoiApi(ex); }
        var chon=duocLap.FirstOrDefault(x=>x.Ct.MaChiTietHopDong==input.MaChiTietHopDong);
        if(chon.Ct==null) return await HienLaiForm(input,"Thiết bị này không còn lập được phiếu phạt (chưa bàn giao, đã chốt quyết toán hoặc thuộc chi nhánh khác).");
        if(!DuocThaoTacChiNhanh(chon.MaCuaHang))return KhongCoQuyen("Hợp đồng này thuộc chi nhánh khác.");
        // Không nhận loại "Khác" (làm hợp đồng không chốt được quyết toán) và "Trả trễ" (hệ thống tự tính)
        if(input.LoaiViPham is not ("HU_HONG" or "THIEU_PHU_KIEN")) return await HienLaiForm(input,"Vui lòng chọn loại vi phạm.");
        if(input.SoTien<0||input.SoTien!=Math.Round(input.SoTien,2)) return await HienLaiForm(input,"Số tiền phạt không được âm và có tối đa 2 chữ số thập phân.");
        // Mô tả không bắt buộc; backend cần nội dung nên bỏ trống thì ghi theo loại vi phạm
        if(string.IsNullOrWhiteSpace(input.MoTa)) input.MoTa=input.LoaiViPham=="HU_HONG"?"Hư hỏng":"Thiếu phụ kiện";
        if(input.MoTa.Length>500) return await HienLaiForm(input,"Mô tả vi phạm tối đa 500 ký tự.");
        // 0 đ là kết luận miễn bồi thường, chỉ có ý nghĩa với máy đã kiểm tra và ghi nhận đúng lỗi đó
        if(input.SoTien==0){
            // API chưa trả cờ thiếu phụ kiện: với lỗi đó để Backend tự kiểm tra
            var daGhiNhan=input.LoaiViPham!="HU_HONG"||chon.Ct.CoHuHong;
            if(!daGhiNhan) return await HienLaiForm(input,"Số tiền phải lớn hơn 0. Chỉ nhập 0 đ để miễn bồi thường cho máy đã kiểm tra và ghi nhận đúng lỗi này.");
        }
        var images=input.LoaiViPham=="HU_HONG"?(anh??new()):new List<IFormFile>();
        if(images.Count>SoAnhToiDa) return await HienLaiForm(input,$"Chỉ được chọn tối đa {SoAnhToiDa} ảnh.");
        foreach(var image in images)
            if(image.Length is <=0 or >AnhBaoTriStore.KichThuocToiDa||await AnhBaoTriStore.NhanDangAsync(image)==null)
                return await HienLaiForm(input,$"Ảnh {image.FileName} không hợp lệ. Chỉ nhận JPG, PNG, WEBP tối đa 5 MB.");

        using var api=ApiClient(); var response=await api.PostAsJsonAsync("api/phieu-phat",new { input.MaChiTietHopDong,input.LoaiViPham,input.SoTien,input.MoTa });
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
        // Backend chặn phiếu của chi nhánh khác (403) hoặc không tồn tại (404)
        using var api=ApiClient(); using var request=new HttpRequestMessage(HttpMethod.Put,$"api/phieu-phat/{Uri.EscapeDataString(id)}/{(status=="DA_XAC_NHAN"?"xac-nhan":"huy")}");
        using var response=await api.SendAsync(request);
        TempData[response.IsSuccessStatusCode?"Ok":"Error"]=response.IsSuccessStatusCode?"Đã xử lý phiếu phạt.":await Error(response);
        return RedirectToAction(nameof(Index));
    }
}
public class PenaltyRowVM { public PhieuPhat Phieu {get;set;}=new(); public string MaHopDong {get;set;}=""; public string MaThietBi {get;set;}=""; public bool DaCoBienBan {get;set;} }
