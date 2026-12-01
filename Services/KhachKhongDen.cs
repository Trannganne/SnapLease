
namespace RentalCamera.Services;

/// <summary>
/// Theo dõi khách không đến nhận máy (no-show).
/// Nguồn dữ liệu (qua API): Backend ghi hồ sơ hủy LoaiHuy = KHONG_DEN khi nhân viên xác nhận khách không đến
/// (hợp đồng chuyển DA_HUY, đối soát hủy giữ cọc theo tỷ lệ khấu trừ, hoàn tiền thuê đã trả).
/// Lần hủy có căn cứ ngoại lệ (bất khả kháng, lỗi cửa hàng) không tính lỗi cho khách.
///
/// Mức xử lý: lần 1 nhắc nhở, lần 2 cảnh báo, lần 3 rủi ro cao (Admin xem xét),
/// từ lần 4 (quá 3 lần) đề xuất tạm khóa vài ngày; chỉ mở lại sau khi Admin xem xét.
/// </summary>
public static class KhachKhongDen
{
    public const int NguongRuiRoCao = 3;
    public const int NguongTamKhoa = 4;
    public static readonly int[] SoNgayKhoa = { 3, 7, 14 };

    /// <summary>Nhãn và kiểu hiển thị theo số lần không đến.</summary>
    public static (string Nhan, string Css) Muc(int soLan) => soLan switch
    {
        <= 0 => ("", ""),
        1 => ("Nhắc nhở", "nhac-nho"),
        2 => ("Cảnh báo", "canh-bao"),
        3 => ("Rủi ro cao", "rui-ro"),
        _ => ("Cần tạm khóa", "tam-khoa")
    };

    // ---- Hạn tạm khóa: đọc từ lịch sử khóa tài khoản của Backend (/api/tai-khoan/{id}/lich-su-trang-thai).
    // Lý do khóa do web gửi có dạng "Không đến nhận máy N lần. Tạm khóa X ngày, xem xét mở lại từ dd/MM/yyyy."

    public sealed record TamKhoa(string MaKhachThue, DateTime KhoaDen, int SoLan, string NguoiKhoa, DateTime LucKhoa);

    public const string TienToLyDo = "Không đến nhận máy";

    private static readonly System.Text.RegularExpressions.Regex MauLyDo =
        new(@"^Không đến nhận máy (\d+) lần\..*?(\d{2}/\d{2}/\d{4})", System.Text.RegularExpressions.RegexOptions.Compiled);

    /// <summary>Lần tạm khóa vì không đến gần nhất, nếu lần đổi trạng thái gần nhất chính là lần khóa đó.</summary>
    public static TamKhoa? TuLichSu(string maKhachThue, IEnumerable<(string TrangThaiMoi, string? LyDo, string NguoiThaoTac, DateTime ThoiGian)>? lichSu)
    {
        var ganNhat = lichSu?.OrderByDescending(x => x.ThoiGian).FirstOrDefault();
        if (ganNhat is not { TrangThaiMoi: "TAM_KHOA" } x || x.LyDo is null) return null;
        var m = MauLyDo.Match(x.LyDo);
        if (!m.Success || !DateTime.TryParseExact(m.Groups[2].Value, "dd/MM/yyyy",
                System.Globalization.CultureInfo.InvariantCulture, System.Globalization.DateTimeStyles.None, out var khoaDen))
            return null;
        return new TamKhoa(maKhachThue, khoaDen, int.Parse(m.Groups[1].Value), x.NguoiThaoTac, GiamGiaDongMay.GioVietNam(x.ThoiGian));
    }
}