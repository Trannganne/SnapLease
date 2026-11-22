using System.Globalization;
using System.Text.RegularExpressions;

namespace RentalCamera.Services;

/// <summary>
/// Lưu ảnh khi báo hỏng thiết bị. DB Schema33 không có bảng ảnh theo thiết bị (AnhBienBan bắt buộc gắn với hợp đồng),
/// nên ảnh nằm ở App_Data, ngoài wwwroot, và chỉ xem được qua BaoTriController (có kiểm tra chi nhánh).
/// </summary>
public static class AnhBaoTriStore
{
    public const long KichThuocToiDa = 5 * 1024 * 1024;
    private const string DinhDangThoiGian = "yyyyMMddHHmmss";

    private static string ThuMuc(string contentRoot, string maThietBi)
    {
        if (!Regex.IsMatch(maThietBi, @"^[A-Za-z0-9_-]{1,100}$"))
            throw new ArgumentException("Mã thiết bị không hợp lệ.", nameof(maThietBi));
        return Path.Combine(contentRoot, "App_Data", "bao-tri", maThietBi);
    }

    /// <summary>Đuôi file theo nội dung thật của ảnh; null nếu không phải JPG, PNG hoặc WEBP.</summary>
    public static async Task<string?> NhanDangAsync(IFormFile file)
    {
        var header = new byte[12];
        await using var stream = file.OpenReadStream();
        var read = await stream.ReadAsync(header);
        if (read < 12) return null;
        if (header[0] == 0xFF && header[1] == 0xD8 && header[2] == 0xFF) return ".jpg";
        if (header[0] == 0x89 && header[1] == 0x50 && header[2] == 0x4E && header[3] == 0x47) return ".png";
        if (header[0] == 0x52 && header[1] == 0x49 && header[2] == 0x46 && header[3] == 0x46 &&
            header[8] == 0x57 && header[9] == 0x45 && header[10] == 0x42 && header[11] == 0x50) return ".webp";
        return null;
    }

    public static async Task LuuAsync(string contentRoot, string maThietBi, IFormFile file, string extension)
    {
        var folder = ThuMuc(contentRoot, maThietBi);
        Directory.CreateDirectory(folder);
        var name = DateTime.Now.ToString(DinhDangThoiGian, CultureInfo.InvariantCulture) + "-" + Guid.NewGuid().ToString("N") + extension;
        await using var output = File.Create(Path.Combine(folder, name));
        await file.CopyToAsync(output);
    }

    public static List<(string Ten, DateTime? ThoiGian)> DanhSach(string contentRoot, string maThietBi)
    {
        var folder = ThuMuc(contentRoot, maThietBi);
        if (!Directory.Exists(folder)) return new();
        return Directory.GetFiles(folder).Select(Path.GetFileName).OfType<string>()
            .Select(name => (Ten: name, ThoiGian: DocThoiGian(name)))
            .OrderByDescending(x => x.ThoiGian).ToList();
    }

    /// <summary>Đường dẫn file ảnh; null nếu tên không hợp lệ hoặc file không tồn tại.</summary>
    public static string? DuongDan(string contentRoot, string maThietBi, string ten)
    {
        if (!Regex.IsMatch(ten, @"^\d{14}-[0-9a-f]{32}\.(jpg|png|webp)$")) return null;
        var path = Path.Combine(ThuMuc(contentRoot, maThietBi), ten);
        return File.Exists(path) ? path : null;
    }

    private static DateTime? DocThoiGian(string name) =>
        name.Length >= 14 && DateTime.TryParseExact(name[..14], DinhDangThoiGian, CultureInfo.InvariantCulture, DateTimeStyles.None, out var time)
            ? time : null;
}
