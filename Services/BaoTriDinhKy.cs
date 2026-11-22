using System.Text;
using System.Text.Json;
using System.Text.RegularExpressions;
using Microsoft.EntityFrameworkCore;
using RentalCamera.Data;

namespace RentalCamera.Services;

/// <summary>
/// Quy tắc: thiết bị đủ 3 lần cho thuê kể từ lần bảo trì gần nhất thì phải bảo trì trước khi cho thuê tiếp.
/// DB Schema33 không có bảng lịch sử bảo trì và Backend không có quy tắc này, nên từng lần đổi trạng thái
/// được ghi vào App_Data của web. Việc đổi trạng thái thiết bị vẫn đi qua API Backend.
/// </summary>
public static class BaoTriDinhKy
{
    public const int SoLanThueToiDa = 3;
    public const string TinhTrangTuDong = "Đến hạn bảo trì định kỳ sau 3 lần cho thuê";

    public sealed record SuKien(DateTime ThoiGian, string TuTrangThai, string DenTrangThai, string? TinhTrang, string? NguoiThucHien, bool TuDong);

    private static readonly object KhoaGhi = new();

    private static string DuongDan(string contentRoot, string maThietBi)
    {
        if (!Regex.IsMatch(maThietBi, @"^[A-Za-z0-9_-]{1,100}$"))
            throw new ArgumentException("Mã thiết bị không hợp lệ.", nameof(maThietBi));
        return Path.Combine(contentRoot, "App_Data", "bao-tri-lich-su", maThietBi + ".jsonl");
    }

    public static void Ghi(string contentRoot, string maThietBi, string tuTrangThai, string denTrangThai,
        string? tinhTrang, string? nguoiThucHien, bool tuDong = false)
    {
        var path = DuongDan(contentRoot, maThietBi);
        var line = JsonSerializer.Serialize(new SuKien(DateTime.Now, tuTrangThai, denTrangThai, tinhTrang, nguoiThucHien, tuDong));
        lock (KhoaGhi)
        {
            Directory.CreateDirectory(Path.GetDirectoryName(path)!);
            File.AppendAllText(path, line + "\n", new UTF8Encoding(false));
        }
    }

    public static List<SuKien> Doc(string contentRoot, string maThietBi)
    {
        var path = DuongDan(contentRoot, maThietBi);
        if (!File.Exists(path)) return new();
        lock (KhoaGhi)
        {
            return File.ReadAllLines(path)
                .Where(line => !string.IsNullOrWhiteSpace(line))
                .Select(line => JsonSerializer.Deserialize<SuKien>(line))
                .OfType<SuKien>()
                .ToList();
        }
    }

    /// <summary>Lúc hoàn tất bảo trì gần nhất: máy từ Bảo trì/Hỏng trở lại Sẵn sàng hoặc Dự phòng.</summary>
    public static DateTime? MocBaoTriGanNhat(string contentRoot, string maThietBi) =>
        Doc(contentRoot, maThietBi)
            .Where(x => x.TuTrangThai is "BAO_TRI" or "HONG" && x.DenTrangThai is "SAN_SANG" or "DU_PHONG")
            .Select(x => (DateTime?)x.ThoiGian)
            .Max();

    /// <summary>Số lần đã nhận lại máy sau lần bảo trì gần nhất, theo từng thiết bị (không tính hợp đồng đã hủy).</summary>
    public static async Task<Dictionary<string, int>> DemSoLanThueAsync(
        RentalCameraDbContext db, string contentRoot, ICollection<string> maThietBi)
    {
        var rows = await (
            from c in db.ChiTietHopDong.AsNoTracking()
            join h in db.HopDong.AsNoTracking() on c.MaHopDong equals h.MaHopDong
            where maThietBi.Contains(c.MaThietBi) && c.NgayNhanThucTe != null && h.TrangThai != "DA_HUY"
            select new { c.MaThietBi, c.NgayNhanThucTe }
        ).ToListAsync();

        return rows.GroupBy(x => x.MaThietBi).ToDictionary(g => g.Key, g =>
        {
            var moc = MocBaoTriGanNhat(contentRoot, g.Key);
            return g.Count(x => moc == null || x.NgayNhanThucTe > moc);
        });
    }

    /// <summary>Các thiết bị trong danh sách đã đủ số lần cho thuê và phải bảo trì.</summary>
    public static async Task<HashSet<string>> MayDenHanAsync(
        RentalCameraDbContext db, string contentRoot, ICollection<string> maThietBi)
    {
        var counts = await DemSoLanThueAsync(db, contentRoot, maThietBi);
        return counts.Where(x => x.Value >= SoLanThueToiDa).Select(x => x.Key).ToHashSet();
    }
}
