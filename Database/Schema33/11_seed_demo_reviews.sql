/* Idempotent demo reviews: mixed 3/4/5-star feedback for completed rentals. */
SET XACT_ABORT ON;
BEGIN TRANSACTION;

DECLARE @localNow datetime2 = DATEADD(HOUR, 7, SYSUTCDATETIME());

;WITH Candidates AS
(
    SELECT TOP (12)
        d.MaChiTietHopDong, h.MaKhachThue,
        ROW_NUMBER() OVER (ORDER BY h.NgayKy DESC, d.MaChiTietHopDong) AS rn
    FROM dbo.ChiTietHopDong d
    JOIN dbo.HopDong h ON h.MaHopDong = d.MaHopDong
    WHERE h.TrangThai = 'HOAN_THANH'
      AND d.NgayNhanThucTe IS NOT NULL
      AND NOT EXISTS (SELECT 1 FROM dbo.DanhGia r WHERE r.MaChiTietHopDong = d.MaChiTietHopDong)
)
INSERT dbo.DanhGia
    (MaDanhGia, MaChiTietHopDong, MaKhachThue, SoSao, NhanXet, NgayDanhGia, TrangThaiKiemDuyet)
SELECT
    CONCAT('DEMO_RV', RIGHT(CONCAT('00', CONVERT(varchar(2), rn)), 2)),
    MaChiTietHopDong,
    MaKhachThue,
    CASE rn % 4 WHEN 1 THEN 3 WHEN 2 THEN 4 WHEN 3 THEN 4 ELSE 5 END,
    CASE rn % 6
        WHEN 1 THEN N'Máy hoạt động ổn định, hình ảnh đẹp. Nhân viên hướng dẫn khá rõ ràng.'
        WHEN 2 THEN N'Thiết bị sạch và đủ phụ kiện, thủ tục nhận trả nhanh. Thời gian chờ hơi lâu.'
        WHEN 3 THEN N'Chất lượng máy tốt, đúng mô tả. Sẽ quay lại thuê cho chuyến sau.'
        WHEN 4 THEN N'Nhân viên hỗ trợ nhiệt tình, nhưng phần tư vấn ban đầu có thể chi tiết hơn.'
        WHEN 5 THEN N'Giá hợp lý, máy dùng ổn. Giao nhận đúng hẹn và đóng gói cẩn thận.'
        ELSE N'Trải nghiệm khá tốt, giao diện đặt thuê dễ dùng và thông tin hợp đồng rõ ràng.'
    END,
    DATEADD(DAY, -CONVERT(int, rn), @localNow),
    'CONG_KHAI'
FROM Candidates;

COMMIT TRANSACTION;
