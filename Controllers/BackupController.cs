using Microsoft.AspNetCore.Mvc;

namespace RentalCamera.Controllers;

public sealed class BackupController : BaseController
{
    public IActionResult Index()
    {
        if (!IsAdmin()) return Forbid();
        return View();
    }

    private bool IsAdmin() => string.Equals(HttpContext.Session.GetString("Role"), "ADMIN", StringComparison.OrdinalIgnoreCase);
}
