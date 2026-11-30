/* Bulk demo accounts/contracts. Idempotent and isolated in the DEMO2_ namespace. */
SET XACT_ABORT ON;
BEGIN TRANSACTION;
IF EXISTS (SELECT 1 FROM dbo.HopDong WHERE MaHopDong = 'DEMO2_HD01')
BEGIN
    COMMIT TRANSACTION;
    RETURN;
END;

DECLARE @hash varchar(500) = 'AQAAAAIAAYagAAAAEG+G7VXnEGatOiFkkyUkCN+TpBwkHgCnWBH/6gQsyaT0FHMPOXAdBrRSOWgAtyhHMg==';
DECLARE @now datetime2 = DATEADD(HOUR, 7, SYSUTCDATETIME());
DECLARE @terms varchar(30) = '2026-11-02';
DECLARE @i int = 1;
DECLARE @n varchar(2);

WHILE @i <= 10
BEGIN
    SET @n = RIGHT('0' + CONVERT(varchar(2), @i), 2);
    INSERT dbo.TaiKhoan (MaTaiKhoan, TenDangNhap, MatKhauHash, VaiTro, TrangThai, NgayTao, PhienBanBaoMat)
    VALUES ('DEMO2_C' + @n, 'demo.bulk' + @n, @hash, 'KHACH_HANG', 'HOAT_DONG', @now, 0);
    INSERT dbo.KhachThue (MaKhachThue, MaTaiKhoan, HoTen, SoDienThoai, Email, CCCD, DiaChi, DaXacNhanThongTin, EmailXacMinhLucUtc)
    VALUES ('DEMO2_K' + @n, 'DEMO2_C' + @n, N'Khách trình diễn ' + @n, '09400000' + @n,
            'demo.bulk' + @n + '@example.invalid', 'DEMO2-CCCD-' + @n, N'Dữ liệu trình diễn mở rộng', 1, SYSUTCDATETIME());
    SET @i += 1;
END;

INSERT dbo.TaiKhoan (MaTaiKhoan, TenDangNhap, MatKhauHash, VaiTro, TrangThai, NgayTao, PhienBanBaoMat)
VALUES ('DEMO2_N01', 'demo.staff02', @hash, 'NHAN_VIEN', 'HOAT_DONG', @now, 0);
INSERT dbo.NhanVien (MaNhanVien, MaTaiKhoan, MaCuaHang, HoTen, SoDienThoai, ChucVu, Email, TrangThai)
VALUES ('DEMO2_NV01', 'DEMO2_N01', 'TR33_S02', N'Nhân viên trình diễn 02', '0940000099', 'NHAN_VIEN', 'demo.staff02@example.invalid', 'HOAT_DONG');

DECLARE @devices TABLE (rn int PRIMARY KEY, MaThietBi varchar(20), MaDongMay varchar(20), MaCuaHang varchar(20));
INSERT @devices
SELECT ROW_NUMBER() OVER (ORDER BY MaCuaHang, MaDongMay, MaThietBi), MaThietBi, MaDongMay, MaCuaHang
FROM dbo.ThietBi
WHERE TrangThai = 'SAN_SANG' AND MaThietBi LIKE 'TR33[_]%';

SET @i = 1;
WHILE @i <= 10
BEGIN
    SET @n = RIGHT('0' + CONVERT(varchar(2), @i), 2);
    DECLARE @device varchar(20), @model varchar(20), @store varchar(20);
    SELECT @device = MaThietBi, @model = MaDongMay, @store = MaCuaHang FROM @devices WHERE rn = @i;
    IF @device IS NULL BREAK;

    DECLARE @gh varchar(20) = 'DEMO2_GH' + @n, @gc varchar(20) = 'DEMO2_GC' + @n;
    DECLARE @ctg varchar(20) = 'DEMO2_CTG' + @n, @ctgc varchar(20) = 'DEMO2_CTGC' + @n, @cth varchar(20) = 'DEMO2_CTH' + @n, @hd varchar(20) = 'DEMO2_HD' + @n;
    DECLARE @start datetime2 = DATEADD(DAY, CASE WHEN @i <= 6 THEN 5 + @i ELSE -20 + @i END, CONVERT(date, @now));
    DECLARE @finish datetime2 = DATEADD(HOUR, 54, @start);
    DECLARE @status varchar(20) = CASE @i WHEN 1 THEN 'DA_KY' WHEN 2 THEN 'DA_KY' WHEN 3 THEN 'CHO_BAN_GIAO' WHEN 4 THEN 'CHO_BAN_GIAO' WHEN 5 THEN 'CHO_KY' WHEN 6 THEN 'DA_HUY' WHEN 7 THEN 'HOAN_THANH' WHEN 8 THEN 'HOAN_THANH' WHEN 9 THEN 'DA_KY' ELSE 'CHO_KY' END;
    DECLARE @agreed bit = CASE WHEN @status IN ('CHO_KY') THEN 0 ELSE 1 END;
    DECLARE @signed datetime2 = CASE WHEN @agreed = 1 THEN @now ELSE NULL END;
    DECLARE @total decimal(18,2) = CASE WHEN @i % 2 = 0 THEN 1200000 ELSE 700000 END;
    DECLARE @deposit decimal(18,2) = CASE WHEN @i % 2 = 0 THEN 10000000 ELSE 5000000 END;

    INSERT dbo.GioHang (MaGioHang, MaKhachThue, NgayTao, NgayCapNhat, TrangThai) VALUES (@gh, 'DEMO2_K' + @n, @now, @now, 'DA_CHUYEN_HOP_DONG');
    INSERT dbo.ChiTietGioHang (MaChiTietGioHang, MaGioHang, MaCuaHang, NguonTao, PhienBan, DaChuyenHopDong, MaDongMay, SoLuong, NgayBatDau, NgayKetThuc, DonGia, TienCoc, ThanhTien)
    VALUES (@ctg, @gh, @store, 'GIO_HANG', NEWID(), 1, @model, 1, @start, @finish, @total / 2, @deposit, @total);
    INSERT dbo.GiuCho (MaGiuCho, MaGioHang, MaKhachThue, MaCuaHang, NgayTao, HetHanLuc, TrangThai)
    VALUES (@gc, @gh, 'DEMO2_K' + @n, @store, @now, DATEADD(MINUTE, 30, @now), 'DA_CHUYEN_HOP_DONG');
    INSERT dbo.ChiTietGiuCho (PhienBanGioHang, MaChiTietGiuCho, MaGiuCho, MaChiTietGioHang, MaDongMay, SoLuong, NgayBatDau, NgayKetThuc)
    VALUES (NEWID(), @ctgc, @gc, @ctg, @model, 1, @start, @finish);
    INSERT dbo.HopDong (MaHopDong, MaGioHang, MaGiuCho, MaKhachThue, MaNhanVien, MaCuaHang, NgayTaoHopDong, NgayKy, TrangThai, ThoiGianBanGiao, ThoiGianTraDuKien, TongTien, TongTienCoc, HinhThucKy, DaDongYDieuKhoan, PhienBanDieuKhoan, NoiDungHopDongJson, DaXacNhanBanGiao)
    VALUES (@hd, @gh, @gc, 'DEMO2_K' + @n, 'DEMO2_NV01', @store, @now, @signed, @status, @start, @finish, @total, @deposit, CASE WHEN @agreed = 1 THEN 'DIEN_TU' ELSE NULL END, @agreed, @terms, N'{"demo":true,"scenario":"BULK","index":' + CONVERT(nvarchar(2), @i) + N'}', CASE WHEN @status = 'HOAN_THANH' THEN 1 ELSE 0 END);
    INSERT dbo.ChiTietHopDong (MaChiTietHopDong, MaHopDong, MaThietBi, DonGia, CoHuHong)
    VALUES (@cth, @hd, @device, @total / 2, 0);
    IF @status IN ('DA_KY', 'CHO_BAN_GIAO') UPDATE dbo.ThietBi SET TrangThai = 'DANG_GIU' WHERE MaThietBi = @device;
    SET @i += 1;
END;
COMMIT TRANSACTION;
