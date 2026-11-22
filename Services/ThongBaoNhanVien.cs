using System.Globalization;
using System.Text.Json;
using Microsoft.EntityFrameworkCore;
using RentalCamera.Data;
using RentalCamera.Models;

namespace RentalCamera.Services;

/// <summary>
/// Backend chỉ gửi thông báo về hợp đồng, thanh toán, gia hạn cho khách, không gửi cho cửa hàng.
/// Web đối chiếu việc đang chờ cửa hàng xử lý trong DB và ghi thành thông báo của tài khoản đang đăng nhập.
/// EventKey là duy nhất nên mỗi sự kiện chỉ tạo một lần cho mỗi tài khoản.
/// </summary>
public static class ThongBaoNhanVien
{
    private const int SoNgayGiuHuy = 7;
    private const string QuaHanTra = "STORE_RETURN_OVERDUE";
    private const string TraTre = "STORE_RETURN_LATE";
    // Nhắc trước hạn: giống mốc 24 giờ / 2 giờ của ReturnReminderWorker bên backend
    private static readonly TimeSpan MocXa = TimeSpan.FromHours(24);
    private static readonly TimeSpan MocGan = TimeSpan.FromHours(2);

    // Trùng RentalPolicy.ProtectedContracts của backend: các hợp đồng này không chạy quy trình nhận trả
    private static readonly string[] HopDongBaoToan = ["HD588670599EC646F8AD", "HDC1BF800950C74295A7"];
    private static readonly CultureInfo TiengViet = new("vi-VN");

    private sealed record SuKien(string Code, string Loai, string MaHopDong, string TieuDe, string NoiDung, string? Khoa = null);

    /// <param name="api">Client đã gắn token của người đang đăng nhập, dùng để lấy phí trả trễ từ API.</param>
    /// <param name="maCuaHang">Chi nhánh của nhân viên; null là Admin, xem mọi chi nhánh.</param>
    public static async Task DongBoAsync(RentalCameraDbContext db, HttpClient api, string maTaiKhoan, string? maCuaHang, CancellationToken ct = default)
    {
        var hopDong = db.HopDong.AsNoTracking().Where(x => maCuaHang == null || x.MaCuaHang == maCuaHang);
        var huyTu = DateTime.Now.AddDays(-SoNgayGiuHuy);

        var dangXuLy = await hopDong
            .Where(x => x.TrangThai == "CHO_KY" || x.TrangThai == "DA_KY" || (x.TrangThai == "DA_HUY" && x.ThoiGianBanGiao >= huyTu))
            .Select(x => new { x.MaHopDong, x.TrangThai })
            .ToListAsync(ct);

        var coc = await (from p in db.ThanhToan.AsNoTracking()
                         join h in hopDong on p.MaHopDong equals h.MaHopDong
                         where p.LoaiThanhToan == "TIEN_COC" && h.TrangThai == "DA_KY" &&
                               ((p.TrangThai == "CHO_THANH_TOAN" && p.PhuongThuc == "TIEN_MAT") || p.TrangThai == "THANH_CONG")
                         select new { p.MaThanhToan, p.MaHopDong, p.TrangThai })
                        .ToListAsync(ct);

        var giaHan = await (from p in db.PhuLuc.AsNoTracking()
                            join h in hopDong on p.MaHopDong equals h.MaHopDong
                            where p.TrangThai == "CHO_XAC_NHAN"
                            select new { p.MaPhuLuc, p.MaHopDong })
                           .ToListAsync(ct);

        var thietBiNhanTra = await (from d in db.ChiTietHopDong.AsNoTracking()
                                    join h in hopDong on d.MaHopDong equals h.MaHopDong
                                    where h.TrangThai == "DANG_THUE" || h.TrangThai == "CHO_HOAN_TRA"
                                    select new { h.MaHopDong, h.TrangThai, h.ThoiGianTraDuKien, d.NgayNhanThucTe })
                                   .ToListAsync(ct);

        var hanPhuLuc = await (from p in db.PhuLuc.AsNoTracking()
                               join h in hopDong on p.MaHopDong equals h.MaHopDong
                               where (h.TrangThai == "DANG_THUE" || h.TrangThai == "CHO_HOAN_TRA") &&
                                     (p.TrangThai == "DA_XAC_NHAN" || p.TrangThai == "DA_HIEU_LUC")
                               select new { p.MaHopDong, p.ThoiHanTraMoi })
                              .ToListAsync(ct);

        var suKien = new List<SuKien>();
        // Giờ trong DB là giờ Việt Nam, không kèm múi giờ
        var gioVn = DateTime.UtcNow.AddHours(7);

        // Đến hạn bàn giao: hợp đồng đã ký / chờ bàn giao, giờ giao trong 24 giờ tới hoặc vừa đến giờ mà chưa giao
        var choBanGiao = await hopDong
            .Where(x => (x.TrangThai == "DA_KY" || x.TrangThai == "CHO_BAN_GIAO") &&
                        x.ThoiGianBanGiao <= gioVn.Add(MocXa) && x.ThoiGianBanGiao >= gioVn.AddHours(-12))
            .Select(x => new { x.MaHopDong, x.ThoiGianBanGiao })
            .ToListAsync(ct);
        foreach (var h in choBanGiao)
        {
            var gio = h.ThoiGianBanGiao;
            var (ma, tieuDe, noiDung) = gioVn >= gio
                ? ("STORE_HANDOVER_NOW", "Đã đến giờ bàn giao thiết bị", $"Hợp đồng {h.MaHopDong} hẹn giao máy lúc {gio:HH:mm dd/MM/yyyy}. Kiểm tra máy và bàn giao cho khách.")
                : gioVn >= gio - MocGan
                    ? ("STORE_HANDOVER_DUE_2H", "Sắp đến giờ bàn giao (còn dưới 2 giờ)", $"Hợp đồng {h.MaHopDong} giao máy lúc {gio:HH:mm dd/MM/yyyy}. Chuẩn bị thiết bị và biên bản bàn giao.")
                    : ("STORE_HANDOVER_DUE_24H", "Đến hạn bàn giao trong 24 giờ tới", $"Hợp đồng {h.MaHopDong} giao máy lúc {gio:HH:mm dd/MM/yyyy}. Kiểm tra máy đã phân bổ và sẵn sàng.");
            suKien.Add(new SuKien(ma, "BAN_GIAO", h.MaHopDong, tieuDe, noiDung, $"{h.MaHopDong}:{gio:yyyyMMddHHmm}"));
        }
        // Giờ trong DB là giờ Việt Nam, không kèm múi giờ; so sánh theo cùng cách với RentalPolicy.LocalNow
        var bayGio = DateTime.UtcNow.AddHours(7);
        foreach (var nhom in thietBiNhanTra.Where(x => !HopDongBaoToan.Contains(x.MaHopDong)).GroupBy(x => x.MaHopDong))
        {
            var hopDongTra = nhom.First();
            // Hạn trả có hiệu lực: giống RenewalEndpoints.EffectiveReturnAsync
            var han = hanPhuLuc.Where(p => p.MaHopDong == nhom.Key).Select(p => p.ThoiHanTraMoi).Append(hopDongTra.ThoiGianTraDuKien).Max();
            if (hopDongTra.TrangThai == "DANG_THUE")
            {
                var chuaTra = nhom.Count(x => x.NgayNhanThucTe == null);
                if (chuaTra == 0) continue;
                if (bayGio <= han)
                {
                    // Đến hạn nhận lại thiết bị: nhắc trước 24 giờ và 2 giờ, mỗi mốc một lần cho mỗi hạn trả
                    if (bayGio < han - MocXa) continue;
                    var gan = bayGio >= han - MocGan;
                    suKien.Add(new SuKien(gan ? "STORE_RETURN_DUE_2H" : "STORE_RETURN_DUE_24H", "HOP_DONG", nhom.Key,
                        gan ? "Sắp đến giờ nhận lại thiết bị (còn dưới 2 giờ)" : "Đến hạn nhận lại thiết bị trong 24 giờ tới",
                        $"Hợp đồng {nhom.Key} hết hạn thuê lúc {han:HH:mm dd/MM/yyyy}, còn {chuaTra} thiết bị cần nhận lại.",
                        $"{nhom.Key}:{han:yyyyMMddHHmm}"));
                    continue;
                }
                // Mỗi ngày quá hạn báo một lần, giống mốc RETURN_OVERDUE của ReturnReminderWorker
                var soNgay = (int)Math.Floor((bayGio - han).TotalDays);
                suKien.Add(new SuKien(QuaHanTra, "HOP_DONG", nhom.Key, "Khách quá hạn trả thiết bị",
                    $"Hợp đồng {nhom.Key} đã quá hạn trả từ {han:dd/MM/yyyy HH:mm}, còn {chuaTra} thiết bị chưa trả.",
                    $"{nhom.Key}:{han:yyyyMMddHHmmss}:{soNgay}"));
            }
            else
            {
                var nhanLuc = nhom.Max(x => x.NgayNhanThucTe);
                if (nhanLuc == null || nhanLuc.Value <= han) continue;
                suKien.Add(new SuKien(TraTre, "HOP_DONG", nhom.Key, "Khách trả thiết bị trễ",
                    $"Hợp đồng {nhom.Key} nhận trả lúc {nhanLuc.Value:dd/MM/yyyy HH:mm}, sau hạn trả {han:dd/MM/yyyy HH:mm}.",
                    $"{nhom.Key}:{han:yyyyMMddHHmmss}:{nhanLuc.Value:yyyyMMddHHmmss}"));
            }
        }
        foreach (var h in dangXuLy)
        {
            suKien.Add(h.TrangThai switch
            {
                "CHO_KY" => new SuKien("STORE_CONTRACT_NEW", "HOP_DONG", h.MaHopDong, "Có hợp đồng mới", $"Hợp đồng {h.MaHopDong} vừa được tạo, đang chờ khách ký."),
                "DA_KY" => new SuKien("STORE_CONTRACT_SIGNED", "HOP_DONG", h.MaHopDong, "Khách đã ký hợp đồng", $"Hợp đồng {h.MaHopDong} đã được ký."),
                _ => new SuKien("STORE_CONTRACT_CANCELLED", "HOP_DONG", h.MaHopDong, "Hợp đồng đã hủy", $"Hợp đồng {h.MaHopDong} đã bị hủy. Kiểm tra khoản hoàn nếu có.")
            });
        }
        foreach (var p in coc)
        {
            suKien.Add(p.TrangThai == "THANH_CONG"
                ? new SuKien("STORE_DEPOSIT_PAID", "THANH_TOAN", p.MaHopDong, "Khách đã thanh toán cọc", $"Hợp đồng {p.MaHopDong} đã nhận cọc, cần phân bổ thiết bị.", p.MaThanhToan)
                : new SuKien("STORE_DEPOSIT_CASH", "THANH_TOAN", p.MaHopDong, "Cọc tiền mặt chờ xác nhận", $"Hợp đồng {p.MaHopDong}: khách chọn trả cọc tiền mặt tại cửa hàng.", p.MaThanhToan));
        }
        foreach (var p in giaHan)
            suKien.Add(new SuKien("STORE_EXTENSION_REQUEST", "GIA_HAN", p.MaHopDong, "Có yêu cầu gia hạn mới", $"Hợp đồng {p.MaHopDong} có yêu cầu gia hạn chờ duyệt.", p.MaPhuLuc));

        if (suKien.Count == 0) return;

        var khoa = suKien.ToDictionary(x => $"web:{x.Code}:{x.Khoa ?? x.MaHopDong}:{maTaiKhoan}");
        var daCo = await db.ThongBao.AsNoTracking()
            .Where(x => x.MaTaiKhoan == maTaiKhoan && x.EventKey != null && x.EventKey.StartsWith("web:"))
            .Select(x => x.EventKey!)
            .ToListAsync(ct);

        var moi = khoa.Where(x => !daCo.Contains(x.Key)).ToList();
        if (moi.Count == 0) return;

        foreach (var (eventKey, x) in moi)
        {
            var noiDung = x.Code is QuaHanTra or TraTre ? $"{x.NoiDung} {await MoTaPhiTraTreAsync(api, x.MaHopDong, ct)}" : x.NoiDung;
            db.ThongBao.Add(new ThongBao
            {
                MaThongBao = "TB" + Guid.NewGuid().ToString("N")[..18].ToUpperInvariant(),
                MaTaiKhoan = maTaiKhoan,
                Loai = x.Loai,
                TieuDe = x.TieuDe,
                NoiDung = noiDung,
                ThoiGianGui = DateTime.UtcNow,
                DaDoc = false,
                EventKey = eventKey,
                EventCode = x.Code,
                TargetType = "HOP_DONG",
                TargetId = x.MaHopDong
            });
        }
        try
        {
            await db.SaveChangesAsync(ct);
        }
        catch (DbUpdateException)
        {
            // Hai tab cùng ghi một sự kiện thì bên sau bị chặn bởi khóa duy nhất; lần kiểm tra sau sẽ bổ sung phần còn thiếu
            db.ChangeTracker.Clear();
        }
    }

    // Số tiền lấy từ API để khớp quyết toán; API lỗi thì thông báo vẫn được tạo, không kèm số tiền
    private static async Task<string> MoTaPhiTraTreAsync(HttpClient api, string maHopDong, CancellationToken ct)
    {
        const string KhongLayDuoc = "Xem phí trả trễ trong hợp đồng.";
        try
        {
            using var response = await api.GetAsync($"api/hop-dong/{Uri.EscapeDataString(maHopDong)}/tien-tra-tre", ct);
            if (!response.IsSuccessStatusCode) return KhongLayDuoc;
            using var json = JsonDocument.Parse(await response.Content.ReadAsStringAsync(ct));
            var goc = json.RootElement;
            if (!goc.GetProperty("apDungChinhSachMoi").GetBoolean()) return "Phí trả trễ tính theo điều khoản đã ký.";
            var tongTien = goc.GetProperty("tongTien").GetDecimal();
            if (tongTien == 0) return "Chưa tính phí vì chưa trễ quá 2 giờ.";
            var nhan = goc.GetProperty("laDuKien").GetBoolean() ? "Phí trả trễ tạm tính đến hiện tại" : "Phí trả trễ";
            return $"{nhan}: {tongTien.ToString("N0", TiengViet)} đ.";
        }
        catch (Exception ex) when (ex is HttpRequestException or JsonException or KeyNotFoundException or InvalidOperationException or FormatException
                                   || (ex is TaskCanceledException && !ct.IsCancellationRequested))
        {
            return KhongLayDuoc;
        }
    }
}
