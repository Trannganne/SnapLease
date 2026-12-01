using Microsoft.AspNetCore.Mvc;
using RentalCamera.Services;

namespace RentalCamera.Controllers;

/// <summary>
/// Bảo trì thiết bị, dữ liệu hoàn toàn qua API Backend:
/// - phiếu bảo trì: /api/bao-tri (tạo, hoàn tất)
/// - báo hỏng: /api/thiet-bi/{id}/hu-hong (Backend chuyển máy sang Hỏng)
/// - đổi trạng thái khác: /api/thiet-bi/{id}/trang-thai
/// </summary>
public class BaoTriController : BaseController
{
    public async Task<IActionResult> Index()
    {
        // PHÂN QUYỀN: API tự giới hạn nhân viên trong thiết bị của chi nhánh mình
        List<RentalCamera.Models.ThietBi> allDevices;
        List<ApiDto.LichThueApi> lich;
        List<ApiDto.PhieuBaoTriApi> phieu;
        try
        {
            allDevices = (await Api.GetAsync<List<ApiDto.ThietBiApi>>("api/thiet-bi"))
                .Select(x => x.ToEntity()).OrderBy(x => x.MaThietBi).ToList();
            (lich, phieu) = await BaoTriDinhKy.DocAsync(Api);
        }
        catch (ApiException ex) { return LoiApi(ex); }
        ViewBag.AllDevices = allDevices;

        // Máy đủ số lần cho thuê nhưng chưa ở trạng thái bảo trì
        var counts = BaoTriDinhKy.DemSoLanThue(lich, phieu);
        ViewBag.SoLanThue = counts;
        ViewBag.DenHan = allDevices
            .Where(x => x.TrangThai is "SAN_SANG" or "DU_PHONG" &&
                        counts.GetValueOrDefault(x.MaThietBi) >= BaoTriDinhKy.SoLanThueToiDa)
            .ToList();

        // Lịch sử phiếu bảo trì (API đã giới hạn theo chi nhánh của nhân viên)
        ViewBag.PhieuBaoTri = phieu.OrderByDescending(x => x.ThoiGianTao).Take(50)
            .Select(x => new PhieuBaoTriVM(x.MaPhieuBaoTri, x.MaThietBi, x.MaCuaHang, x.MoTaLoi, x.TrangThai,
                x.ChiPhiThucTe, x.ThoiGianTao, x.ThoiGianHoanTat)).ToList();

        return View(allDevices.Where(x => x.TrangThai == "BAO_TRI" || x.TrangThai == "HONG").ToList());
    }

    [HttpPost, ValidateAntiForgeryToken]
    public async Task<IActionResult> SetStatus(string id, string status, string? tinhTrang,
        string? mucDo, string? moTaHuHong, decimal? chiPhiSua)
    {
        if (status is not ("BAO_TRI" or "HONG" or "SAN_SANG" or "DU_PHONG" or "NGUNG_KINH_DOANH"))
        {
            TempData["Error"] = "Trạng thái không hợp lệ.";
            return RedirectToAction(nameof(Index));
        }

        ApiDto.ThietBiApi? device;
        List<ApiDto.PhieuBaoTriApi> phieuMoDs;
        try
        {
            device = await Api.TimAsync<ApiDto.ThietBiApi>($"api/thiet-bi/{Uri.EscapeDataString(id)}");
            if (device == null) return NotFound();
            phieuMoDs = await Api.GetAsync<List<ApiDto.PhieuBaoTriApi>>($"api/bao-tri?maThietBi={Uri.EscapeDataString(id)}");
        }
        catch (ApiException ex) { return LoiApi(ex); }
        if (!DuocThaoTacChiNhanh(device.MaCuaHang))
            return KhongCoQuyen("Thiết bị này thuộc chi nhánh khác.");

        // Báo hỏng: Backend yêu cầu mô tả và mức độ (NHE, TRUNG_BINH, NANG)
        if (status == "HONG" && (string.IsNullOrWhiteSpace(moTaHuHong) || mucDo is not ("NHE" or "TRUNG_BINH" or "NANG")))
        {
            TempData["Error"] = "Vui lòng chọn mức độ và mô tả hư hỏng khi báo hỏng.";
            return RedirectToAction(nameof(Index));
        }

        var tinhTrangGui = string.IsNullOrWhiteSpace(tinhTrang) ? null : tinhTrang.Trim();
        var phieuMo = phieuMoDs.FirstOrDefault(x => x.TrangThai is "MOI_TAO" or "DANG_XU_LY")?.MaPhieuBaoTri;
        bool ok; string loi;

        if (status == "BAO_TRI" && device.TrangThai != "BAO_TRI")
        {
            // Đưa vào bảo trì = tạo phiếu (API tự chuyển máy sang BAO_TRI)
            (ok, loi, _) = await Api.GuiAsync(HttpMethod.Post, "api/bao-tri", new
            {
                MaThietBi = id,
                MoTaLoi = NhanHienThi.Ma(tinhTrangGui ?? device.TinhTrang) is { Length: > 0 } moTa && moTa != "—" ? moTa : "Bảo trì thiết bị",
                ChiPhiDuKien = (decimal?)null,
                GhiChu = (string?)null
            });
            if (ok && tinhTrangGui != null)
                await Api.GuiAsync(HttpMethod.Put, $"api/thiet-bi/{Uri.EscapeDataString(id)}/trang-thai", new { TrangThai = "BAO_TRI", TinhTrang = tinhTrangGui });
        }
        else if (status == "HONG")
        {
            // Đang có phiếu bảo trì: kết thúc phiếu với kết quả Hỏng, rồi ghi nhận hư hỏng gắn với phiếu
            ok = true; loi = "";
            if (phieuMo != null)
                (ok, loi, _) = await Api.GuiAsync(HttpMethod.Put, $"api/bao-tri/{Uri.EscapeDataString(phieuMo)}/hoan-tat", new
                {
                    ChiPhiThucTe = 0m, TrangThaiThietBi = "HONG", TinhTrangThietBi = tinhTrangGui, GhiChu = (string?)null
                });
            if (ok)
                (ok, loi, _) = await Api.GuiAsync(HttpMethod.Post, $"api/thiet-bi/{Uri.EscapeDataString(id)}/hu-hong", new
                {
                    MoTa = moTaHuHong!.Trim(), MucDo = mucDo, ChiPhiSuaChua = Math.Max(0, chiPhiSua ?? 0), MaPhieuBaoTri = phieuMo
                });
        }
        else if (phieuMo != null && status is "SAN_SANG" or "NGUNG_KINH_DOANH" or "DU_PHONG")
        {
            // API chỉ cho hoàn tất sang Sẵn sàng/Hỏng/Ngừng: chuyển dự phòng thì hoàn tất về Sẵn sàng rồi đổi tiếp
            (ok, loi, _) = await Api.GuiAsync(HttpMethod.Put, $"api/bao-tri/{Uri.EscapeDataString(phieuMo)}/hoan-tat", new
            {
                ChiPhiThucTe = 0m,
                TrangThaiThietBi = status == "DU_PHONG" ? "SAN_SANG" : status,
                TinhTrangThietBi = tinhTrangGui,
                GhiChu = (string?)null
            });
            if (ok && status == "DU_PHONG")
                (ok, loi, _) = await Api.GuiAsync(HttpMethod.Put, $"api/thiet-bi/{Uri.EscapeDataString(id)}/trang-thai", new { TrangThai = "DU_PHONG", TinhTrang = tinhTrangGui });
        }
        else
        {
            (ok, loi, _) = await Api.GuiAsync(HttpMethod.Put, $"api/thiet-bi/{Uri.EscapeDataString(id)}/trang-thai",
                new { TrangThai = status, TinhTrang = tinhTrangGui });
        }

        TempData[ok ? "Ok" : "Error"] = ok ? (status == "HONG" ? "Đã ghi nhận hư hỏng thiết bị." : "Đã cập nhật tình trạng bảo trì.") : loi;
        return RedirectToAction(nameof(Index));
    }

    public sealed record PhieuBaoTriVM(string MaPhieuBaoTri, string MaThietBi, string MaCuaHang, string MoTaLoi,
        string TrangThai, decimal? ChiPhiThucTe, DateTime ThoiGianTao, DateTime? ThoiGianHoanTat);
}
