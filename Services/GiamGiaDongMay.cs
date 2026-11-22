using System.Text.Json;
using RentalCamera.Models;

namespace RentalCamera.Services;

/// <summary>Giảm giá dòng máy theo API. Mốc thời gian ở đây đã đổi sang giờ Việt Nam để hiển thị.</summary>
public sealed record GiamGiaHienThi(decimal PhanTramCauHinh, decimal PhanTramHieuLuc, DateTime? BatDau, DateTime? KetThuc)
{
    public string? MoTaThoiGian()
    {
        if (BatDau is null || KetThuc is null) return null;
        var bayGio = GiamGiaDongMay.GioVietNam(DateTime.UtcNow);
        if (bayGio < BatDau) return $"Áp dụng từ {BatDau:dd/MM/yyyy HH:mm} đến {KetThuc:dd/MM/yyyy HH:mm}";
        if (bayGio >= KetThuc) return $"Đã kết thúc lúc {KetThuc:dd/MM/yyyy HH:mm}";
        return $"Đang giảm đến {KetThuc:dd/MM/yyyy HH:mm}";
    }
}

/// <summary>
/// Đọc qua API thay vì EF: bản DB chưa chạy migration TimedPromotion không có cột TGBatDau, TGKetThuc.
/// API so hai cột này với DateTime.UtcNow nên chúng là giờ UTC, khác các cột giờ Việt Nam còn lại.
/// </summary>
public static class GiamGiaDongMay
{
    private const int SoGioLechVietNam = 7;
    private const int KichThuocTrang = 100;

    public static DateTime GioVietNam(DateTime utc) => DateTime.SpecifyKind(utc.AddHours(SoGioLechVietNam), DateTimeKind.Unspecified);

    public static DateTime GioUtc(DateTime vietNam) => DateTime.SpecifyKind(vietNam.AddHours(-SoGioLechVietNam), DateTimeKind.Utc);

    public static string HienThi(DongMay? dong, GiamGiaHienThi? giam)
    {
        // Giảm giá đã hẹn giờ nhưng chưa tới giờ bắt đầu: API trả mức hiệu lực 0%, hiện mức đã cài kèm ghi chú
        if (giam is { PhanTramHieuLuc: 0, PhanTramCauHinh: > 0, BatDau: { } batDau } && GioVietNam(DateTime.UtcNow) < batDau)
            return giam.PhanTramCauHinh.ToString("0.##") + "% (chưa bắt đầu)";
        return (giam?.PhanTramHieuLuc ?? dong?.PhanTramGiamGia ?? 0).ToString("0.##") + "%";
    }

    /// <returns>null khi API không đọc được hoặc chưa hỗ trợ giảm giá theo thời gian.</returns>
    public static async Task<GiamGiaHienThi?> DocAsync(HttpClient api, string maDongMay, CancellationToken ct = default)
    {
        var goc = await DocJsonAsync(api, $"api/dong-may/{Uri.EscapeDataString(maDongMay)}", ct);
        return goc is null ? null : Doc(goc.Value);
    }

    /// <returns>null khi API không đọc được hoặc chưa hỗ trợ giảm giá theo thời gian.</returns>
    public static async Task<Dictionary<string, GiamGiaHienThi>?> DocTatCaAsync(HttpClient api, CancellationToken ct = default)
    {
        var ketQua = new Dictionary<string, GiamGiaHienThi>();
        for (var trang = 1; ; trang++)
        {
            var goc = await DocJsonAsync(api, $"api/dong-may?trang={trang}&kichThuocTrang={KichThuocTrang}", ct);
            if (goc is null || Lay(goc.Value, "duLieu") is not { ValueKind: JsonValueKind.Array } duLieu) return null;
            var soDong = 0;
            foreach (var dong in duLieu.EnumerateArray())
            {
                soDong++;
                var giam = Doc(dong);
                if (giam is null) return null;
                if (Lay(dong, "maDongMay")?.GetString() is { } ma) ketQua[ma] = giam;
            }
            if (soDong < KichThuocTrang) return ketQua;
        }
    }

    private static GiamGiaHienThi? Doc(JsonElement dong)
    {
        // API cũ không trả các trường này
        if (Lay(dong, "phanTramGiamGiaCauHinh") is not { } cauHinh || Lay(dong, "phanTramGiamGia") is not { } hieuLuc) return null;
        return new GiamGiaHienThi(cauHinh.GetDecimal(), hieuLuc.GetDecimal(), Gio(dong, "tgBatDau"), Gio(dong, "tgKetThuc"));
    }

    private static DateTime? Gio(JsonElement dong, string ten) =>
        Lay(dong, ten) is { ValueKind: JsonValueKind.String } gio ? GioVietNam(gio.GetDateTime()) : null;

    private static JsonElement? Lay(JsonElement dong, string ten)
    {
        foreach (var truong in dong.EnumerateObject())
            if (truong.Name.Equals(ten, StringComparison.OrdinalIgnoreCase)) return truong.Value;
        return null;
    }

    private static async Task<JsonElement?> DocJsonAsync(HttpClient api, string duongDan, CancellationToken ct)
    {
        try
        {
            using var response = await api.GetAsync(duongDan, ct);
            if (!response.IsSuccessStatusCode) return null;
            using var json = JsonDocument.Parse(await response.Content.ReadAsStringAsync(ct));
            return json.RootElement.Clone();
        }
        catch (Exception ex) when (ex is HttpRequestException or JsonException || (ex is TaskCanceledException && !ct.IsCancellationRequested))
        {
            return null;
        }
    }
}
