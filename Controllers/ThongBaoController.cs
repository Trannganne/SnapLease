using System.Net.Http.Headers;
using Microsoft.AspNetCore.Mvc;
using RentalCamera.Services;

namespace RentalCamera.Controllers;

[Route("ThongBao")]
public class ThongBaoController : BaseController
{
    private readonly IHttpClientFactory _clients;
    private readonly ILogger<ThongBaoController> _logger;

    public ThongBaoController(IHttpClientFactory clients, ILogger<ThongBaoController> logger)
    {
        _clients = clients;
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

        // Thông báo do Backend tạo; web không tự ghi thông báo vào CSDL nữa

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

    /// <summary>
    /// Luồng sự kiện tức thời (Server-Sent Events) cho tab đang mở. Mỗi sự kiện là payload hub của Backend,
    /// ví dụ {"loai":"TIN_NHAN","maTinNhan":"..."}; trình duyệt nhận được thì tải lại thông báo / tin nhắn.
    /// </summary>
    [HttpGet("SuKien")]
    public async Task SuKien([FromServices] ThongBaoTucThoi tucThoi)
    {
        var maTaiKhoan = HttpContext.Session.GetString("AccountId");
        var token = HttpContext.Session.GetString("AccessToken");
        if (string.IsNullOrWhiteSpace(maTaiKhoan) || string.IsNullOrWhiteSpace(token))
        {
            Response.StatusCode = 401;
            return;
        }

        Response.Headers.ContentType = "text/event-stream";
        Response.Headers.CacheControl = "no-cache";
        Response.Headers["X-Accel-Buffering"] = "no";
        var ct = HttpContext.RequestAborted;
        var (reader, huy) = await tucThoi.DangKyAsync(maTaiKhoan, token, ct);
        try
        {
            await Response.WriteAsync("event: ready\ndata: {}\n\n", ct);
            await Response.Body.FlushAsync(ct);
            while (!ct.IsCancellationRequested)
            {
                // Chờ sự kiện; cứ 25 giây gửi dòng giữ kết nối để proxy (ngrok, Funnel) không cắt
                using var cho = CancellationTokenSource.CreateLinkedTokenSource(ct);
                cho.CancelAfter(TimeSpan.FromSeconds(25));
                string? json = null;
                try
                {
                    if (await reader.WaitToReadAsync(cho.Token)) reader.TryRead(out json);
                    else break;
                }
                catch (OperationCanceledException) when (!ct.IsCancellationRequested) { }

                await Response.WriteAsync(json == null ? ": giu-ket-noi\n\n" : $"data: {json}\n\n", ct);
                await Response.Body.FlushAsync(ct);
            }
        }
        catch (OperationCanceledException) { }
        finally { await huy(); }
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
