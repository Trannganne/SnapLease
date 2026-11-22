namespace RentalCamera.Services;

/// <summary>Danh sách kiểm tra trước bàn giao của một máy, chọn theo tên danh mục của dòng máy.</summary>
public static class KiemTraBanGiao
{
    public static string[] DanhSach(string? tenDanhMuc)
    {
        var ten = (tenDanhMuc ?? "").ToLowerInvariant();

        if (ten.Contains("máy ảnh") || ten.Contains("camera"))
            return new[]
            {
                "Thân máy hoạt động bình thường",
                "Ống kính không trầy xước",
                "Pin, sạc và thẻ nhớ đầy đủ",
                "Phụ kiện đã được kiểm đếm"
            };

        if (ten.Contains("ống kính") || ten.Contains("lens"))
            return new[]
            {
                "Thân ống kính không nứt, móp",
                "Mặt kính không trầy xước, mốc",
                "Lấy nét và zoom hoạt động bình thường",
                "Nắp trước, nắp sau đầy đủ"
            };

        if (ten.Contains("pin") || ten.Contains("sạc"))
            return new[]
            {
                "Pin không phồng, không nứt vỏ",
                "Pin sạc và giữ điện bình thường",
                "Chân tiếp xúc sạch, không cháy",
                "Bộ sạc và dây sạc đầy đủ"
            };

        if (ten.Contains("thẻ nhớ") || ten.Contains("lưu trữ"))
            return new[]
            {
                "Thẻ không nứt, không cong",
                "Đọc và ghi dữ liệu bình thường",
                "Dung lượng đúng thông số",
                "Đã xóa dữ liệu của khách trước"
            };

        return new[]
        {
            "Thiết bị hoạt động bình thường",
            "Vỏ ngoài không nứt, móp",
            "Khớp nối và nút điều khiển hoạt động tốt",
            "Phụ kiện đã được kiểm đếm"
        };
    }
}
