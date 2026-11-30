/* Spread demo rentals across all branches and dates in December 2026. */
SET XACT_ABORT ON;
BEGIN TRANSACTION;
IF EXISTS (SELECT 1 FROM dbo.HopDong WHERE MaHopDong = 'CAL_HD01')
BEGIN
    COMMIT TRANSACTION;
    RETURN;
END;

DECLARE @now datetime2 = DATEADD(HOUR, 7, SYSUTCDATETIME());
DECLARE @terms varchar(30) = '2026-11-02';
DECLARE @devices TABLE (rn int PRIMARY KEY, MaThietBi varchar(20), MaDongMay varchar(20), MaCuaHang varchar(20));
INSERT @devices
SELECT ROW_NUMBER() OVER (ORDER BY MaCuaHang, MaDongMay, MaThietBi), MaThietBi, MaDongMay, MaCuaHang
FROM dbo.ThietBi
WHERE TrangThai = 'SAN_SANG' AND MaThietBi LIKE 'TR33[_]%';

DECLARE @i int = 1;
WHILE @i <= 18
BEGIN
    DECLARE @device varchar(20), @model varchar(20), @store varchar(20);
    SELECT @device = MaThietBi, @model = MaDongMay, @store = MaCuaHang FROM @devices WHERE rn = @i;
    IF @device IS NULL BREAK;
    DECLARE @n varchar(2) = RIGHT('0' + CONVERT(varchar(2), @i), 2);
    DECLARE @gh varchar(20) = 'CAL_GH' + @n, @gc varchar(20) = 'CAL_GC' + @n, @ctg varchar(20) = 'CAL_CTG' + @n, @ctgc varchar(20) = 'CAL_CTGC' + @n, @hd varchar(20) = 'CAL_HD' + @n, @cth varchar(20) = 'CAL_CTH' + @n;
    DECLARE @start datetime2 = DATEADD(DAY, ((@i - 1) % 6) * 5 + 1, CONVERT(datetime2, '2026-12-01'));
    DECLARE @finish datetime2 = DATEADD(HOUR, 54, @start);
    DECLARE @status varchar(20) = CASE @i % 3 WHEN 1 THEN 'DA_KY' WHEN 2 THEN 'CHO_BAN_GIAO' ELSE 'CHO_KY' END;
    DECLARE @agreed bit = CASE WHEN @status = 'CHO_KY' THEN 0 ELSE 1 END;
    DECLARE @customer varchar(20) = 'DEMO2_K' + RIGHT('0' + CONVERT(varchar(2), ((@i - 1) % 10) + 1), 2);
    INSERT dbo.GioHang (MaGioHang, MaKhachThue, NgayTao, NgayCapNhat, TrangThai) VALUES (@gh, @customer, @now, @now, 'DA_CHUYEN_HOP_DONG');
    INSERT dbo.ChiTietGioHang (MaChiTietGioHang, MaGioHang, MaCuaHang, NguonTao, PhienBan, DaChuyenHopDong, MaDongMay, SoLuong, NgayBatDau, NgayKetThuc, DonGia, TienCoc, ThanhTien)
    VALUES (@ctg, @gh, @store, 'GIO_HANG', NEWID(), 1, @model, 1, @start, @finish, 350000, 10000000, 700000);
    INSERT dbo.GiuCho (MaGiuCho, MaGioHang, MaKhachThue, MaCuaHang, NgayTao, HetHanLuc, TrangThai)
    VALUES (@gc, @gh, @customer, @store, @now, DATEADD(MINUTE, 30, @now), 'DA_CHUYEN_HOP_DONG');
    INSERT dbo.ChiTietGiuCho (PhienBanGioHang, MaChiTietGiuCho, MaGiuCho, MaChiTietGioHang, MaDongMay, SoLuong, NgayBatDau, NgayKetThuc)
    VALUES (NEWID(), @ctgc, @gc, @ctg, @model, 1, @start, @finish);
    INSERT dbo.HopDong (MaHopDong, MaGioHang, MaGiuCho, MaKhachThue, MaNhanVien, MaCuaHang, NgayTaoHopDong, NgayKy, TrangThai, ThoiGianBanGiao, ThoiGianTraDuKien, TongTien, TongTienCoc, HinhThucKy, DaDongYDieuKhoan, PhienBanDieuKhoan, NoiDungHopDongJson, DaXacNhanBanGiao)
    VALUES (@hd, @gh, @gc, @customer, 'DEMO2_NV01', @store, @now, CASE WHEN @agreed = 1 THEN @now ELSE NULL END, @status, @start, @finish, 700000, 10000000, CASE WHEN @agreed = 1 THEN 'DIEN_TU' ELSE NULL END, @agreed, @terms, N'{"demo":true,"scenario":"BRANCH_CALENDAR","month":"2026-12"}', 0);
    INSERT dbo.ChiTietHopDong (MaChiTietHopDong, MaHopDong, MaThietBi, DonGia, CoHuHong) VALUES (@cth, @hd, @device, 350000, 0);
    IF @status IN ('DA_KY', 'CHO_BAN_GIAO') UPDATE dbo.ThietBi SET TrangThai = 'DANG_GIU' WHERE MaThietBi = @device;
    SET @i += 1;
END;
COMMIT TRANSACTION;
