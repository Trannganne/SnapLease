namespace RentalCamera.Services;

/// <summary>
/// Câu trả lời của cửa hàng cho một đánh giá. Dữ liệu lấy từ Backend (cột DanhGia.TraLoi,
/// trả về trong GET /api/admin/danh-gia); ghi qua PUT/DELETE /api/danh-gia/{id}/tra-loi.
/// </summary>
public sealed record PhanHoiDanhGia(string MaDanhGia, string NoiDung);

public static class PhanHoiDanhGiaStore
{
    /// <summary>Giới hạn của Backend (ReviewEndpoints: 1–500 ký tự).</summary>
    public const int DoDaiToiDa = 500;

    /// <summary>Câu trả lời theo mã đánh giá, chỉ những đánh giá đã có trả lời.</summary>
    public static Dictionary<string, PhanHoiDanhGia> TuApi(IEnumerable<ApiDto.DanhGiaApi> danhGia) =>
        danhGia.Where(x => !string.IsNullOrWhiteSpace(x.TraLoi))
            .GroupBy(x => x.MaDanhGia)
            .ToDictionary(g => g.Key, g => new PhanHoiDanhGia(g.Key, g.First().TraLoi!));
}
