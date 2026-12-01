namespace RentalCamera.Services;

/// <summary>
/// Kiểm tra ảnh trước khi gửi lên API (ảnh biên bản, ảnh minh chứng phiếu phạt).
/// Web không tự lưu ảnh nữa; ảnh được lưu ở Backend.
/// </summary>
public static class AnhBaoTriStore
{
    public const long KichThuocToiDa = 5 * 1024 * 1024;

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
}
