using System.Net.Http.Headers;
using System.Net.Http.Json;
using System.Text.Json;
using Microsoft.AspNetCore.Mvc;
using Microsoft.EntityFrameworkCore;
using RentalCamera.Data;
using RentalCamera.Models;
namespace RentalCamera.Controllers;
public class GiaHanController : BaseController {
    private readonly RentalCameraDbContext db;
    private readonly IHttpClientFactory clients;
    public GiaHanController(RentalCameraDbContext db,IHttpClientFactory clients) {this.db=db;this.clients=clients;}
    private HttpClient Api(){var client=clients.CreateClient("RentalCameraApi");client.DefaultRequestHeaders.Authorization=new AuthenticationHeaderValue("Bearer",HttpContext.Session.GetString("AccessToken"));return client;}
    private static readonly JsonSerializerOptions JsonOptions=new(JsonSerializerDefaults.Web);
    private static async Task<string> Error(HttpResponseMessage response){var body=await response.Content.ReadAsStringAsync();try{using var json=JsonDocument.Parse(body);if(json.RootElement.TryGetProperty("loi",out var message))return message.GetString()??body;}catch(JsonException){}return response.StatusCode==System.Net.HttpStatusCode.Forbidden?"Bạn không có quyền thực hiện thao tác này.":"Hệ thống chưa xử lý được yêu cầu. Vui lòng thử lại sau.";}
    public async Task<IActionResult> Index(){using var api=Api();using var response=await api.GetAsync("api/gia-han/cho-duyet");if(!response.IsSuccessStatusCode){TempData["Error"]=await Error(response);return View(new List<PhuLuc>());}var rows=await response.Content.ReadFromJsonAsync<List<PhuLuc>>(JsonOptions)??new();return View(rows);}
    public async Task<IActionResult> Details(string id){using var api=Api();using var response=await api.GetAsync($"api/gia-han/{Uri.EscapeDataString(id)}");if(response.StatusCode==System.Net.HttpStatusCode.NotFound)return NotFound();if(!response.IsSuccessStatusCode){TempData["Error"]=await Error(response);return RedirectToAction(nameof(Index));}var x=await response.Content.ReadFromJsonAsync<PhuLuc>(JsonOptions);if(x==null)return NotFound();var h=await db.HopDong.AsNoTracking().FirstOrDefaultAsync(z=>z.MaHopDong==x.MaHopDong);if(h==null)return NotFound();ViewBag.HopDong=h;var devices=await db.ChiTietHopDong.AsNoTracking().Where(z=>z.MaHopDong==h.MaHopDong).Select(z=>z.MaThietBi).ToListAsync();ViewBag.Devices=await db.ThietBi.AsNoTracking().Where(z=>devices.Contains(z.MaThietBi)).ToListAsync();ViewBag.Conflicts=new List<string>();return View(x);}
    [HttpPost,ValidateAntiForgeryToken]public async Task<IActionResult> Review(string id,string decision,string? reason){
        var ghiChu=reason?.Trim()??"";
        if(decision is not ("DUYET" or "TU_CHOI")){TempData["Error"]="Quyết định xử lý không hợp lệ.";return RedirectToAction(nameof(Details),new{id});}
        if(decision=="TU_CHOI"&&ghiChu.Length==0){TempData["Error"]="Vui lòng chọn lý do từ chối gia hạn.";return RedirectToAction(nameof(Details),new{id});}
        if(ghiChu.Length>500){TempData["Error"]="Ghi chú tối đa 500 ký tự.";return RedirectToAction(nameof(Details),new{id});}
        // Ô lý do chỉ dành cho từ chối; API luôn yêu cầu ghi chú nên duyệt thì dùng câu mặc định
        if(decision=="DUYET")ghiChu="Đã duyệt gia hạn";
        using var api=Api();using var request=new HttpRequestMessage(HttpMethod.Put,$"api/gia-han/{Uri.EscapeDataString(id)}/xu-ly"){Content=JsonContent.Create(new{QuyetDinh=decision,GhiChu=ghiChu})};using var response=await api.SendAsync(request);TempData[response.IsSuccessStatusCode?"Ok":"Error"]=response.IsSuccessStatusCode?(decision=="DUYET"?"Đã duyệt; đang chờ khách hàng ký phụ lục.":"Đã từ chối gia hạn."):await Error(response);return RedirectToAction(nameof(Details),new{id});}
}
