using System.Net.Http.Headers;
using System.Text.Json;
using Microsoft.AspNetCore.Mvc;

namespace RentalCamera.Controllers;

// Bản in hợp đồng lấy từ API, không truy vấn database MVC và không tạo dữ liệu mẫu.
public class HopDongPdfController : BaseController
{
    protected override string[] GetAllowedRoles() => new[] { "ADMIN", "NHAN_VIEN" };
    private readonly IHttpClientFactory _factory;
    public HopDongPdfController(IHttpClientFactory factory) => _factory = factory;

    [HttpGet]
    public async Task<IActionResult> Index(string id)
    {
        if (string.IsNullOrWhiteSpace(id) || id.Length > 100 || id.Contains('/') || id.Contains('\\'))
            return BadRequest("Mã hợp đồng không hợp lệ.");
        var token = HttpContext.Session.GetString("AccessToken");
        if (string.IsNullOrWhiteSpace(token)) return Unauthorized("Vui lòng đăng nhập lại.");
        try
        {
            using var client = _factory.CreateClient("RentalCameraApi");
            client.DefaultRequestHeaders.Authorization = new AuthenticationHeaderValue("Bearer", token);
            var encoded = Uri.EscapeDataString(id);
            using var response = await client.GetAsync($"api/hop-dong/{encoded}");
            if (!response.IsSuccessStatusCode)
                return StatusCode((int)response.StatusCode, "Không lấy được hợp đồng. Hãy kiểm tra mã hợp đồng và quyền truy cập.");
            using var doc = JsonDocument.Parse(await response.Content.ReadAsStringAsync());
            ViewBag.ContractId = id;
            // Nội dung khách đã xác nhận khi ký (chưa ký thì Backend trả 409) và điều khoản hiện hành để đối chiếu
            ViewBag.NoiDungDaKy = await DocJson(client, $"api/hop-dong/{encoded}/noi-dung-da-ky");
            ViewBag.DieuKhoanHienHanh = await DocJson(client, "api/dieu-khoan/hien-hanh");
            return View(doc.RootElement.Clone());
        }
        catch (HttpRequestException) { return StatusCode(503, "Không kết nối được hệ thống. Vui lòng thử lại sau."); }
        catch (JsonException) { return StatusCode(502, "Dữ liệu hợp đồng không hợp lệ. Vui lòng thử lại sau."); }
    }

    private static async Task<JsonElement?> DocJson(HttpClient client, string path)
    {
        using var response = await client.GetAsync(path);
        if (!response.IsSuccessStatusCode) return null;
        using var doc = JsonDocument.Parse(await response.Content.ReadAsStringAsync());
        return doc.RootElement.Clone();
    }
}
