namespace RentalCamera.Services;

/// <summary>
/// Quy tắc của cửa hàng: thiết bị đủ 3 lần cho thuê kể từ lần bảo trì gần nhất thì phải bảo trì trước khi cho thuê tiếp.
/// Dữ liệu lấy hoàn toàn từ API: lượt thuê từ /api/lich-thue, mốc bảo trì từ phiếu bảo trì đã hoàn tất (/api/bao-tri).
/// </summary>
public static class BaoTriDinhKy
{
    public const int SoLanThueToiDa = 3;
    public const string TinhTrangTuDong = "Đến hạn bảo trì định kỳ sau 3 lần cho thuê";

    /// <summary>Lúc hoàn tất phiếu bảo trì gần nhất của thiết bị (giờ địa phương); null nếu chưa từng bảo trì.</summary>
    public static DateTime? MocBaoTriGanNhat(string maThietBi, IEnumerable<ApiDto.PhieuBaoTriApi> phieu) =>
        phieu.Where(x => x.MaThietBi == maThietBi && x.TrangThai == "HOAN_TAT" && x.ThoiGianHoanTat != null)
            .Select(x => (DateTime?)GiamGiaDongMay.GioVietNam(x.ThoiGianHoanTat!.Value))
            .Max();

    /// <summary>
    /// Số lượt thuê đã nhận lại máy (CHO_HOAN_TRA, HOAN_THANH) sau lần bảo trì gần nhất, theo từng thiết bị.
    /// Tính theo giờ nhận lại thực tế trong biên bản (API lịch thuê); thiếu thì dùng hạn trả dự kiến.
    /// </summary>
    public static Dictionary<string, int> DemSoLanThue(IEnumerable<ApiDto.LichThueApi> lich, IEnumerable<ApiDto.PhieuBaoTriApi> phieu)
    {
        var dsPhieu = phieu.ToList();
        return lich.Where(x => x.TrangThai is "CHO_HOAN_TRA" or "HOAN_THANH")
            .GroupBy(x => x.MaThietBi)
            .ToDictionary(g => g.Key, g =>
            {
                var moc = MocBaoTriGanNhat(g.Key, dsPhieu);
                return g.GroupBy(x => x.MaHopDong).Count(h => moc == null || (h.First().ThoiGianNhanThucTe ?? h.First().ThoiGianTraDuKien) > moc);
            });
    }

    public static HashSet<string> MayDenHan(IEnumerable<ApiDto.LichThueApi> lich, IEnumerable<ApiDto.PhieuBaoTriApi> phieu, ICollection<string> maThietBi) =>
        DemSoLanThue(lich.Where(x => maThietBi.Contains(x.MaThietBi)), phieu)
            .Where(x => x.Value >= SoLanThueToiDa).Select(x => x.Key).ToHashSet();

    /// <summary>Đọc lịch thuê và phiếu bảo trì trong phạm vi người dùng (Backend tự giới hạn chi nhánh nhân viên).</summary>
    public static async Task<(List<ApiDto.LichThueApi> Lich, List<ApiDto.PhieuBaoTriApi> Phieu)> DocAsync(BackendApi api, string? maCuaHang = null)
    {
        var loc = string.IsNullOrWhiteSpace(maCuaHang) ? "" : "&maCuaHang=" + Uri.EscapeDataString(maCuaHang);
        var lich = await api.GetAsync<List<ApiDto.LichThueApi>>($"api/lich-thue?denNgay={DateTime.Now.AddDays(1):yyyy-MM-ddTHH:mm:ss}{loc}");
        var phieu = await api.GetAsync<List<ApiDto.PhieuBaoTriApi>>("api/bao-tri?" + loc.TrimStart('&'));
        return (lich, phieu);
    }
}
