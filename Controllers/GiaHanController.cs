using System.Collections.Concurrent;
using System.Net.Http.Headers;
using System.Net.Http.Json;
using System.Text.Json;
using Microsoft.AspNetCore.Mvc;
using RentalCamera.Models;
using RentalCamera.Services;
namespace RentalCamera.Controllers;

/// <summary>Gia hạn hợp đồng: duyệt yêu cầu và xem phụ lục (nội dung, điều khoản, tệp PDF khách đã ký). Mọi dữ liệu lấy qua API.</summary>
public class GiaHanController : BaseController {

    private readonly IHttpClientFactory clients;
    public GiaHanController(IHttpClientFactory clients) {this.clients=clients;}
    private HttpClient Api(){var client=clients.CreateClient("RentalCameraApi");client.DefaultRequestHeaders.Authorization=new AuthenticationHeaderValue("Bearer",HttpContext.Session.GetString("AccessToken"));return client;}
    private static readonly JsonSerializerOptions JsonOptions=new(JsonSerializerDefaults.Web);
    private static async Task<string> Error(HttpResponseMessage response){var body=await response.Content.ReadAsStringAsync();try{using var json=JsonDocument.Parse(body);if(json.RootElement.TryGetProperty("loi",out var message))return message.GetString()??body;}catch(JsonException){}return response.StatusCode==System.Net.HttpStatusCode.Forbidden?"Bạn không có quyền thực hiện thao tác này.":"Hệ thống chưa xử lý được yêu cầu. Vui lòng thử lại sau.";}

    /// <summary>Tab "cho-duyet": yêu cầu chờ duyệt. Tab "phu-luc": mọi phụ lục của các hợp đồng đã từng ở trạng thái thuê (chỉ hợp đồng đang thuê mới gia hạn được).</summary>
    public async Task<IActionResult> Index(string? tab, string? trangThai){
        ViewBag.Tab=tab=="phu-luc"?"phu-luc":"cho-duyet";
        ViewBag.TrangThai=trangThai;
        if(ViewBag.Tab=="cho-duyet"){
            using var api=Api();using var response=await api.GetAsync("api/gia-han/cho-duyet");
            if(!response.IsSuccessStatusCode){TempData["Error"]=await Error(response);return View(new List<PhuLuc>());}
            var rows=await response.Content.ReadFromJsonAsync<List<PhuLuc>>(JsonOptions)??new();
            return View(rows.OrderBy(x=>x.HanXuLyUtc??DateTime.MaxValue).ToList());
        }
        try{
            var hopDong=(await ApiDto.DocHopDongAsync(base.Api))
                .Where(x=>x.TrangThai is "DANG_THUE" or "CHO_HOAN_TRA" or "HOAN_THANH").ToList();
            ViewBag.KhachHang=hopDong.ToDictionary(x=>x.MaHopDong,x=>string.IsNullOrWhiteSpace(x.TenKhachHang)?x.MaKhachThue:x.TenKhachHang!);
            var tatCa=new ConcurrentBag<PhuLuc>();
            await Parallel.ForEachAsync(hopDong,new ParallelOptions{MaxDegreeOfParallelism=6,CancellationToken=HttpContext.RequestAborted},async(h,_)=>{
                try{foreach(var p in await base.Api.GetAsync<List<PhuLuc>>($"api/hop-dong/{Uri.EscapeDataString(h.MaHopDong)}/phu-luc"))tatCa.Add(p);}
                catch(ApiException){}
            });
            var ds=tatCa.Where(x=>string.IsNullOrWhiteSpace(trangThai)||x.TrangThai==trangThai).OrderByDescending(x=>x.NgayLap).ToList();
            ViewBag.CacTrangThai=tatCa.Select(x=>x.TrangThai).Distinct().OrderBy(x=>x).ToList();
            return View(ds);
        }
        catch(ApiException ex){return LoiApi(ex);}
    }

    /// <summary>GET API trả về null khi không tìm thấy hoặc không có quyền.</summary>
    private async Task<T?> Api<T>(string path) where T : class { try { return await base.Api.TimAsync<T>(path); } catch (ApiException) { return null; } }

    public async Task<IActionResult> Details(string id){
        using var api=Api();using var response=await api.GetAsync($"api/gia-han/{Uri.EscapeDataString(id)}");
        if(response.StatusCode==System.Net.HttpStatusCode.NotFound)return NotFound();
        if(!response.IsSuccessStatusCode){TempData["Error"]=await Error(response);return RedirectToAction(nameof(Index));}
        var x=await response.Content.ReadFromJsonAsync<PhuLuc>(JsonOptions);if(x==null)return NotFound();
        var hd=await Api<ApiDto.HopDongChiTietGonApi>($"api/hop-dong/{Uri.EscapeDataString(x.MaHopDong)}");if(hd==null)return NotFound();
        ViewBag.HopDong=hd.ToEntity();
        var devices=new List<ThietBi>();
        foreach(var c in hd.ChiTiet){var tb=await Api<ApiDto.ThietBiApi>($"api/thiet-bi/{Uri.EscapeDataString(c.MaThietBi)}");devices.Add(tb?.ToEntity()??new ThietBi{MaThietBi=c.MaThietBi,SoSerial=c.SoSerial??""});}
        ViewBag.Devices=devices;ViewBag.Conflicts=new List<string>();
        // Nội dung phụ lục Backend chốt lúc khách gửi yêu cầu (số ngày, điều khoản, cách thanh toán)
        ViewBag.NoiDung=NoiDungPhuLuc.Doc(x.NoiDungJson);
        // Các phụ lục khác của cùng hợp đồng
        ViewBag.LichSu=(await Api<List<PhuLuc>>($"api/hop-dong/{Uri.EscapeDataString(x.MaHopDong)}/phu-luc")??new())
            .Where(p=>p.MaPhuLuc!=x.MaPhuLuc).OrderByDescending(p=>p.NgayLap).ToList();
        return View(x);
    }

    /// <summary>Tệp PDF phụ lục khách đã ký (Backend chỉ có sau khi khách cố định tệp).</summary>
    public async Task<IActionResult> TepPdf(string id){
        using var api=Api();
        using var response=await api.GetAsync($"api/gia-han/{Uri.EscapeDataString(id)}/tep-pdf",HttpCompletionOption.ResponseHeadersRead);
        if(response.StatusCode==System.Net.HttpStatusCode.NotFound){TempData["Error"]="Phụ lục này chưa có tệp PDF đã ký.";return RedirectToAction(nameof(Details),new{id});}
        if(!response.IsSuccessStatusCode){TempData["Error"]=await Error(response);return RedirectToAction(nameof(Details),new{id});}
        var bytes=await response.Content.ReadAsByteArrayAsync();
        Response.Headers.ContentDisposition=$"inline; filename=\"phu-luc-{id}.pdf\"";
        return File(bytes,"application/pdf");
    }

    /// <summary>Bản xem trước phụ lục dựng đúng mẫu PDF của app khách hàng (AppendixPdfService) cho phụ lục chưa có tệp đã ký.</summary>
    public async Task<IActionResult> XemPhuLuc(string id){
        var x=await Api<PhuLuc>($"api/gia-han/{Uri.EscapeDataString(id)}");
        if(x==null)return NotFound();
        ViewBag.NoiDung=NoiDungPhuLuc.Doc(x.NoiDungJson);
        return View(x);
    }

    [HttpPost,ValidateAntiForgeryToken]public async Task<IActionResult> Review(string id,string decision,string? reason){
        var ghiChu=reason?.Trim()??"";
        if(decision is not ("DUYET" or "TU_CHOI")){TempData["Error"]="Quyết định xử lý không hợp lệ.";return RedirectToAction(nameof(Details),new{id});}
        if(decision=="TU_CHOI"&&ghiChu.Length==0){TempData["Error"]="Vui lòng chọn lý do từ chối gia hạn.";return RedirectToAction(nameof(Details),new{id});}
        if(ghiChu.Length>500){TempData["Error"]="Ghi chú tối đa 500 ký tự.";return RedirectToAction(nameof(Details),new{id});}
        // Ô lý do chỉ dành cho từ chối; API luôn yêu cầu ghi chú nên duyệt thì dùng câu mặc định
        if(decision=="DUYET")ghiChu="Đã duyệt gia hạn";
        using var api=Api();using var request=new HttpRequestMessage(HttpMethod.Put,$"api/gia-han/{Uri.EscapeDataString(id)}/xu-ly"){Content=JsonContent.Create(new{QuyetDinh=decision,GhiChu=ghiChu})};using var response=await api.SendAsync(request);TempData[response.IsSuccessStatusCode?"Ok":"Error"]=response.IsSuccessStatusCode?(decision=="DUYET"?"Đã duyệt; đang chờ khách hàng ký phụ lục.":"Đã từ chối gia hạn."):await Error(response);return RedirectToAction(nameof(Details),new{id});}
}

/// <summary>Đọc NoiDungJson của phụ lục: số ngày gia hạn, điều khoản, cách thanh toán.</summary>
public sealed record NoiDungPhuLuc(int? SoNgay, List<string> DieuKhoan, string? ThanhToan, string? PhienBanHopDongGoc){
    public static NoiDungPhuLuc? Doc(string? json){
        if(string.IsNullOrWhiteSpace(json))return null;
        try{
            using var doc=JsonDocument.Parse(json);var r=doc.RootElement;
            string? Chuoi(string ten)=>r.TryGetProperty(ten,out var v)&&v.ValueKind==JsonValueKind.String?v.GetString():null;
            int? soNgay=r.TryGetProperty("soNgay",out var n)&&n.ValueKind==JsonValueKind.Number?n.GetInt32():null;
            var dieuKhoan=r.TryGetProperty("dieuKhoan",out var d)&&d.ValueKind==JsonValueKind.Array
                ?d.EnumerateArray().Where(e=>e.ValueKind==JsonValueKind.String).Select(e=>e.GetString()!).ToList():new List<string>();
            return new NoiDungPhuLuc(soNgay,dieuKhoan,Chuoi("thanhToan"),Chuoi("phienBanHopDongGoc"));
        }catch(JsonException){return null;}
    }
}
