using Microsoft.EntityFrameworkCore;
using RentalCamera.Data;

namespace RentalCamera.Services;

/// <summary>
/// Doanh thu dùng chung cho Tổng quan và Báo cáo: chỉ tính tiền đã thu thực tế, không gồm tiền cọc và các khoản hoàn.
/// - Hợp đồng đã chốt quyết toán: lấy sổ phân bổ của Backend (PhanBoQuyetToan, dòng PHAN_BO). Sổ này ghi từng khoản
///   đã được trả bằng nguồn tiền nào, gồm phần trừ vào cọc và phần khách trả thêm, nên khoản khách còn nợ không bị tính.
/// - Hợp đồng chưa chốt: lấy thanh toán thành công. Hợp đồng đã chốt không cộng lại để tránh tính hai lần.
/// </summary>
public static class DoanhThuService
{
    public sealed record Dong(string Loai, decimal SoTien, DateTime ThoiGian);

    private static readonly string[] LoaiThanhToan = { "TIEN_THUE", "PHI_GIA_HAN", "PHI_PHAT" };

    /// <param name="maCuaHang">null để lấy toàn hệ thống (Admin).</param>
    public static async Task<List<Dong>> LayAsync(RentalCameraDbContext db, string? maCuaHang)
    {
        var hopDong = db.HopDong.AsNoTracking().AsQueryable();
        if (maCuaHang != null) hopDong = hopDong.Where(h => h.MaCuaHang == maCuaHang);

        var daPhanBo = await db.PhanBoQuyetToan.AsNoTracking()
            .Where(p => p.LoaiDong == "PHAN_BO" && hopDong.Any(h => h.MaHopDong == p.MaHopDong))
            .Select(p => new { p.LoaiNghiaVu, p.SoTien, p.TaoLucUtc })
            .ToListAsync();

        var thanhToan = await db.ThanhToan.AsNoTracking()
            .Where(t => t.TrangThai == "THANH_CONG" && t.ThoiGian != null && LoaiThanhToan.Contains(t.LoaiThanhToan) &&
                        hopDong.Any(h => h.MaHopDong == t.MaHopDong) &&
                        !db.QuyetToanHopDong.Any(q => q.MaHopDong == t.MaHopDong))
            .Select(t => new Dong(t.LoaiThanhToan, t.SoTien, t.ThoiGian!.Value))
            .ToListAsync();

        var rows = new List<Dong>(thanhToan);
        rows.AddRange(daPhanBo.Select(p => new Dong(
            p.LoaiNghiaVu == "TRA_TRE" ? "PHI_TRA_TRE" : p.LoaiNghiaVu ?? "KHAC",
            p.SoTien,
            DateTime.SpecifyKind(p.TaoLucUtc, DateTimeKind.Utc).ToLocalTime())));
        return rows.Where(x => x.SoTien != 0).ToList();
    }
}
