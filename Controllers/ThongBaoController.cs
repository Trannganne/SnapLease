using System.Net.Http.Headers;
using Microsoft.AspNetCore.Mvc;
using RentalCamera.Data;
using RentalCamera.Services;

namespace RentalCamera.Controllers;

[Route("ThongBao")]
public class ThongBaoController : BaseController
{
    private readonly IHttpClientFactory _clients;
    private readonly RentalCameraDbContext _db;
    private readonly ILogger<ThongBaoController> _logger;

    public ThongBaoController(IHttpClientFactory clients, RentalCameraDbContext db, ILogger<ThongBaoController> logger)
    {
        _clients = clients;
        _db = db;
        _logger = logger;
    }

    private HttpClient? CreateApiClient()
    {
        var token = HttpContext.Session.GetString("AccessToken");

        if (string.IsNullOrWhiteSpace(token))
            return null;

        var client = _clients.CreateClient("RentalCameraApi");

        client.DefaultRequestHeaders.Authorization =
            new AuthenticationHeaderValue("Bearer", token);

        return client;
    }

    [HttpGet("DanhSach")]
    public async Task<IActionResult> DanhSach(
        int trang = 1,
        int kichThuocTrang = 10)
    {
        var client = CreateApiClient();

        if (client == null)
            return Unauthorized();

        await DongBoSuKienCuaHang(client);

        try
        {
            var url = $"api/thong-bao?trang={trang}&kichThuocTrang={kichThuocTrang}";

            using var response = await client.GetAsync(url);

            if (!response.IsSuccessStatusCode)
                return StatusCode((int)response.StatusCode);

            var json = await response.Content.ReadAsStringAsync();

            return Content(json, "application/json");
        }
        catch (HttpRequestException)
        {
            return StatusCode(502, "Không kết nối được hệ thống.");
        }
    }

    // Lỗi khi đối chiếu sự kiện không được làm mất danh sách thông báo đã có
    private async Task DongBoSuKienCuaHang(HttpClient client)
    {
        var maTaiKhoan = HttpContext.Session.GetString("AccountId");
        if (string.IsNullOrWhiteSpace(maTaiKhoan)) return;
        try
        {
            await ThongBaoNhanVien.DongBoAsync(_db, client, maTaiKhoan, IsAdmin ? null : MaCuaHangNhanVien, HttpContext.RequestAborted);
        }
        catch (Exception ex) when (ex is not OperationCanceledException)
        {
            _logger.LogError(ex, "Không đối chiếu được sự kiện cửa hàng.");
        }
    }

    [HttpPut("DanhDauDaDoc/{id}")]
    [ValidateAntiForgeryToken]
    public async Task<IActionResult> DanhDauDaDoc(string id)
    {
        var client = CreateApiClient();

        if (client == null)
            return Unauthorized();

        try
        {
            using var response = await client.PutAsync(
                $"api/thong-bao/{Uri.EscapeDataString(id)}/da-doc",
                null
            );

            return StatusCode((int)response.StatusCode);
        }
        catch (HttpRequestException)
        {
            return StatusCode(502);
        }
    }
}
