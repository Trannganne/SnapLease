using Microsoft.AspNetCore.Mvc;
using RentalCamera.Services;

namespace RentalCamera.Controllers;

/// <summary>
/// Cửa hàng trả lời đánh giá của khách qua API PUT/DELETE /api/danh-gia/{id}/tra-loi.
/// Backend kiểm tra quyền theo chi nhánh và tự gửi thông báo cho khách ở lần trả lời đầu tiên.
/// Không có trang riêng: form nằm ở tab Đánh giá của Danh mục và của Chi tiết chi nhánh.
/// </summary>
public class DanhGiaController : BaseController
{
    [HttpPost, ValidateAntiForgeryToken]
    public async Task<IActionResult> TraLoi(string id, string? noiDung, string? returnUrl)
    {
        var text = noiDung?.Trim() ?? "";
        if (text.Length == 0) return Ve(returnUrl, "Vui lòng nhập nội dung trả lời.", false);
        if (text.Length > PhanHoiDanhGiaStore.DoDaiToiDa)
            return Ve(returnUrl, $"Nội dung trả lời không được vượt quá {PhanHoiDanhGiaStore.DoDaiToiDa} ký tự.", false);

        var (ok, loi, _) = await Api.GuiAsync(HttpMethod.Put, $"api/danh-gia/{Uri.EscapeDataString(id)}/tra-loi", new { TraLoi = text });
        return ok ? Ve(returnUrl, "Đã lưu câu trả lời đánh giá.", true) : Ve(returnUrl, loi, false);
    }

    [HttpPost, ValidateAntiForgeryToken]
    public async Task<IActionResult> XoaTraLoi(string id, string? returnUrl)
    {
        var (ok, loi, _) = await Api.GuiAsync(HttpMethod.Delete, $"api/danh-gia/{Uri.EscapeDataString(id)}/tra-loi");
        return ok ? Ve(returnUrl, "Đã xóa câu trả lời.", true) : Ve(returnUrl, loi, false);
    }

    private IActionResult Ve(string? returnUrl, string thongBao, bool ok)
    {
        TempData[ok ? "Ok" : "Error"] = thongBao;
        return Url.IsLocalUrl(returnUrl) ? Redirect(returnUrl!) : RedirectToAction("Index", "DanhMuc", new { tab = "danh-gia" });
    }
}
