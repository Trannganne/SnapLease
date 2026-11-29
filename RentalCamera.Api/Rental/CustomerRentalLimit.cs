using Microsoft.EntityFrameworkCore;
using RentalCamera.Api.Data;

namespace RentalCamera.Api.Rental;

/// <summary>Applies the high-value quantity limit across a customer's overlapping active rentals.</summary>
public static class CustomerRentalLimit
{
    private static readonly string[] ActiveContractStatuses =
        ["CHO_KY", "DA_KY", "CHO_BAN_GIAO", "DANG_THUE", "CHO_HOAN_TRA"];

    public static async Task<RentalLimitDecision> EvaluateAsync(
        RentalCameraContext db, string customerId, DateTime startAt, DateTime endAt,
        IEnumerable<(decimal Deposit, int Quantity)> requested,
        string? excludedHoldId, IConfiguration configuration, CancellationToken ct)
    {
        var existingContracts = await (
            from contract in db.HopDong.AsNoTracking()
            join detail in db.ChiTietHopDong.AsNoTracking() on contract.MaHopDong equals detail.MaHopDong
            join device in db.ThietBi.AsNoTracking() on detail.MaThietBi equals device.MaThietBi
            join model in db.DongMay.AsNoTracking() on device.MaDongMay equals model.MaDongMay
            where contract.MaKhachThue == customerId
                && ActiveContractStatuses.Contains(contract.TrangThai)
                && contract.ThoiGianBanGiao < endAt && contract.ThoiGianTraDuKien > startAt
            select new { model.TienCoc, Quantity = 1 }
        ).ToListAsync(ct);

        var now = DateTime.UtcNow;
        var existingHolds = await (
            from hold in db.GiuCho.AsNoTracking()
            join detail in db.ChiTietGiuCho.AsNoTracking() on hold.MaGiuCho equals detail.MaGiuCho
            join line in db.ChiTietGioHang.AsNoTracking() on detail.MaChiTietGioHang equals line.MaChiTietGioHang
            join model in db.DongMay.AsNoTracking() on line.MaDongMay equals model.MaDongMay
            where hold.MaKhachThue == customerId && hold.TrangThai == "DANG_GIU"
                && hold.HetHanLuc > now && (excludedHoldId == null || hold.MaGiuCho != excludedHoldId)
                && detail.NgayBatDau < endAt && detail.NgayKetThuc > startAt
            select new { model.TienCoc, detail.SoLuong }
        ).ToListAsync(ct);

        return RentalRiskPolicy.Evaluate(
            existingContracts.Select(x => (x.TienCoc, x.Quantity))
                .Concat(existingHolds.Select(x => (x.TienCoc, x.SoLuong)))
                .Concat(requested), configuration);
    }
}
