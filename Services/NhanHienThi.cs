using System.Text.RegularExpressions;

namespace RentalCamera.Services;

/// <summary>Đổi mã nghiệp vụ trong DB (HU_HONG, TIEN_MAT...) thành chữ cho người dùng đọc.</summary>
public static class NhanHienThi
{
    private static readonly Dictionary<string, string> Nhan = new(StringComparer.OrdinalIgnoreCase)
    {
        // Hợp đồng
        ["CHO_KY"] = "Chờ ký", ["DA_KY"] = "Đã ký", ["CHO_COC"] = "Chờ cọc", ["CHO_THANH_TOAN_COC"] = "Chờ thanh toán cọc",
        ["CHO_BAN_GIAO"] = "Chờ bàn giao", ["DANG_THUE"] = "Đang thuê", ["CHO_HOAN_TRA"] = "Chờ hoàn trả",
        ["HOAN_THANH"] = "Hoàn thành", ["DA_HUY"] = "Đã hủy", ["QUA_HAN"] = "Quá hạn",
        // Thiết bị
        ["SAN_SANG"] = "Sẵn sàng", ["DU_PHONG"] = "Dự phòng", ["DANG_GIU"] = "Đang giữ", ["BAO_TRI"] = "Bảo trì",
        ["HONG"] = "Hỏng", ["NGUNG_KINH_DOANH"] = "Ngừng kinh doanh",
        ["TOT"] = "Tốt", ["TRAY_XUOC"] = "Trầy xước", ["CAN_KIEM_TRA"] = "Cần kiểm tra",
        // Phiếu phạt
        ["TRA_TRE"] = "Trả trễ", ["HU_HONG"] = "Hư hỏng", ["THIEU_PHU_KIEN"] = "Thiếu phụ kiện", ["KHAC"] = "Khác",
        ["CHO_XAC_NHAN"] = "Chờ xác nhận", ["DA_XAC_NHAN"] = "Đã xác nhận", ["HUY"] = "Đã hủy",
        // Thanh toán
        ["TIEN_THUE"] = "Tiền thuê", ["TIEN_COC"] = "Tiền cọc", ["PHI_GIA_HAN"] = "Phí gia hạn", ["PHI_PHAT"] = "Phí phạt",
        ["PHI_TRA_TRE"] = "Phí trả trễ", ["BOI_THUONG"] = "Bồi thường", ["HOAN_COC"] = "Hoàn cọc", ["HOAN_THU_THUA"] = "Hoàn thu thừa", ["HOAN_TIEN_THUE"] = "Hoàn tiền thuê", ["THU_QUYET_TOAN"] = "Thu thêm quyết toán", ["VI_DIEN_TU"] = "Ví điện tử",
        ["CONG_KHAI"] = "Công khai", ["AN"] = "Đã ẩn", ["CHO_KIEM_DUYET"] = "Chờ kiểm duyệt", ["HET_HAN_KY"] = "Hết hạn ký", ["HET_HAN_XU_LY"] = "Hết hạn xử lý", ["DA_HIEU_LUC"] = "Đã có hiệu lực", ["DONG_QUY_TRINH_CU"] = "Đã đóng", ["CHO_KY_PHU_LUC"] = "Chờ ký phụ lục",
        ["TIEN_MAT"] = "Tiền mặt", ["CHUYEN_KHOAN"] = "Chuyển khoản", ["VNPAY"] = "VNPAY",
        ["THANH_CONG"] = "Thành công", ["CHO_THANH_TOAN"] = "Chờ thanh toán", ["THAT_BAI"] = "Thất bại",
        ["DA_THANH_TOAN"] = "Đã thanh toán", ["DA_HOAN"] = "Đã hoàn",
        // Ảnh biên bản
        ["BAN_GIAO"] = "Bàn giao", ["NHAN_LAI"] = "Nhận lại",
        // Ký hợp đồng
        ["DIEN_TU"] = "Ký điện tử", ["TRUC_TIEP"] = "Ký trực tiếp", ["GIAY"] = "Hợp đồng giấy",
        // Tài khoản, nhân viên, chi nhánh
        ["HOAT_DONG"] = "Hoạt động", ["NGHI_VIEC"] = "Nghỉ việc", ["TAM_KHOA"] = "Tạm khóa", ["TAM_AN"] = "Tạm ẩn", ["KHOA"] = "Đã khóa",
        ["ADMIN"] = "Quản trị viên", ["NHAN_VIEN"] = "Nhân viên", ["KHACH_HANG"] = "Khách hàng",
        // Giữ chỗ, gia hạn
        ["DANG_CHON"] = "Đang chọn", ["DA_CHECKOUT"] = "Đã đặt", ["DA_CHUYEN_HOP_DONG"] = "Đã chuyển hợp đồng", ["HET_HAN"] = "Hết hạn", ["TU_CHOI"] = "Từ chối", ["DA_DUYET"] = "Đã duyệt"
    };

    /// <summary>Chỉ đổi mã đã biết; giá trị khác (mã hợp đồng, mã khách...) giữ nguyên.</summary>
    public static string NeuBiet(string value) => Nhan.TryGetValue(value.Trim(), out var label) ? label : value;

    /// <summary>Mã đã biết thì trả về nhãn; mã lạ bỏ gạch dưới; chữ tự do (tình trạng do người nhập) giữ nguyên.</summary>
    public static string Ma(string? ma)
    {
        if (string.IsNullOrWhiteSpace(ma)) return "—";
        var value = ma.Trim();
        if (Nhan.TryGetValue(value, out var label)) return label;
        if (!Regex.IsMatch(value, @"^[A-Z0-9_]+$")) return value;
        var words = value.Replace('_', ' ').ToLowerInvariant();
        return char.ToUpperInvariant(words[0]) + words[1..];
    }
}
