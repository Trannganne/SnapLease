using Microsoft.AspNetCore.Mvc;
using RentalCamera.Services;

namespace RentalCamera.Controllers;

/// <summary>
/// Chẩn đoán kết nối (chỉ Admin, môi trường Development). Web không còn nối CSDL,
/// nên chỉ kiểm tra API Backend: /api/health và /api/auth/me bằng token hiện tại.
/// </summary>
public class ChuanDoanController : BaseController
{
    private readonly IWebHostEnvironment _environment;
    private readonly IConfiguration _config;

    public ChuanDoanController(IWebHostEnvironment environment, IConfiguration config)
    {
        _environment = environment;
        _config = config;
    }

    protected override string[] GetAllowedRoles() => new[] { "ADMIN" };

    private sealed class HealthApi { public string? Status { get; set; } }

    public async Task<IActionResult> Database()
    {
        if (!_environment.IsDevelopment()) return NotFound();
        string? health, me;
        try { health = (await Api.GetAsync<HealthApi>("api/health")).Status; }
        catch (ApiException ex) { health = "Lỗi: " + ex.Message; }
        try { await Api.GetAsync<object>("api/auth/me"); me = "OK"; }
        catch (ApiException ex) { me = "Lỗi: " + ex.Message; }
        return Json(new { api = _config["ApiSettings:BaseUrl"], health, phienDangNhap = me });
    }
}
