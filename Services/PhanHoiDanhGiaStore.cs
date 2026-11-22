using System.Text;
using System.Text.Json;
using System.Text.RegularExpressions;

namespace RentalCamera.Services;

/// <summary>
/// Câu trả lời của cửa hàng cho một đánh giá của khách.
/// Backend chưa có cột hay API lưu câu trả lời, nên web ghi vào App_Data/phan-hoi-danh-gia/{MaDanhGia}.json.
/// Mỗi đánh giá có một câu trả lời; trả lời lại là sửa câu trả lời đó.
/// </summary>
public sealed record PhanHoiDanhGia(string MaDanhGia, string NoiDung, string NguoiTraLoi, string MaTaiKhoan,
    DateTime TraLoiLuc, DateTime? SuaLuc);

public static class PhanHoiDanhGiaStore
{
    public const int DoDaiToiDa = 500;
    private static readonly Regex MaHopLe = new("^[A-Za-z0-9_-]{1,40}$");
    private static readonly object Khoa = new();
    private static readonly JsonSerializerOptions Json = new() { WriteIndented = true };

    private static string ThuMuc(string contentRoot) => Path.Combine(contentRoot, "App_Data", "phan-hoi-danh-gia");

    private static string? DuongDan(string contentRoot, string maDanhGia) =>
        MaHopLe.IsMatch(maDanhGia) ? Path.Combine(ThuMuc(contentRoot), maDanhGia + ".json") : null;

    public static PhanHoiDanhGia? Doc(string contentRoot, string maDanhGia)
    {
        var path = DuongDan(contentRoot, maDanhGia);
        if (path is null || !File.Exists(path)) return null;
        try { return JsonSerializer.Deserialize<PhanHoiDanhGia>(File.ReadAllText(path, Encoding.UTF8)); }
        catch (JsonException) { return null; }
        catch (IOException) { return null; }
    }

    public static Dictionary<string, PhanHoiDanhGia> DocNhieu(string contentRoot, IEnumerable<string> maDanhGia)
    {
        var kq = new Dictionary<string, PhanHoiDanhGia>();
        foreach (var ma in maDanhGia.Distinct())
            if (Doc(contentRoot, ma) is { } x) kq[ma] = x;
        return kq;
    }

    /// <returns>Câu trả lời đã lưu và true nếu đây là lần trả lời đầu tiên.</returns>
    public static (PhanHoiDanhGia PhanHoi, bool LanDau) Luu(string contentRoot, string maDanhGia, string noiDung,
        string nguoiTraLoi, string maTaiKhoan)
    {
        var path = DuongDan(contentRoot, maDanhGia) ?? throw new ArgumentException("Mã đánh giá không hợp lệ.", nameof(maDanhGia));
        lock (Khoa)
        {
            Directory.CreateDirectory(ThuMuc(contentRoot));
            var cu = Doc(contentRoot, maDanhGia);
            var bayGio = DateTime.Now;
            var moi = cu is null
                ? new PhanHoiDanhGia(maDanhGia, noiDung, nguoiTraLoi, maTaiKhoan, bayGio, null)
                : cu with { NoiDung = noiDung, NguoiTraLoi = nguoiTraLoi, MaTaiKhoan = maTaiKhoan, SuaLuc = bayGio };
            // Ghi tệp tạm rồi thay thế, để tệp không bị hỏng nếu web dừng giữa chừng
            var tam = path + ".tmp";
            File.WriteAllText(tam, JsonSerializer.Serialize(moi, Json), new UTF8Encoding(false));
            File.Move(tam, path, overwrite: true);
            return (moi, cu is null);
        }
    }

    public static bool Xoa(string contentRoot, string maDanhGia)
    {
        var path = DuongDan(contentRoot, maDanhGia);
        if (path is null) return false;
        lock (Khoa)
        {
            if (!File.Exists(path)) return false;
            File.Delete(path);
            return true;
        }
    }
}
