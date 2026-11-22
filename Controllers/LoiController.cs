using Microsoft.AspNetCore.Mvc;

namespace RentalCamera.Controllers;

/// <summary>Trang lỗi chung. Không kế thừa BaseController để vẫn hiển thị được khi chưa đăng nhập.</summary>
public class LoiController : Controller
{
    [Route("Loi/{ma:int}")]
    public IActionResult Index(int ma)
    {
        Response.StatusCode = ma;
        var noiDung = ma switch
        {
            400 => "Yêu cầu không hợp lệ hoặc trang đã mở quá lâu. Vui lòng tải lại trang rồi thử lại.",
            403 => "Bạn không có quyền truy cập chức năng này.",
            404 => "Không tìm thấy trang hoặc dữ liệu bạn yêu cầu.",
            _ => "Hệ thống gặp sự cố. Vui lòng thử lại sau."
        };
        return View("~/Views/Shared/Loi.cshtml", new LoiVM(ma, noiDung));
    }
}

public record LoiVM(int Ma, string NoiDung);
