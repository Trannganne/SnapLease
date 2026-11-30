/* Ensure the third branch also has a full December calendar. */
SET XACT_ABORT ON;
BEGIN TRANSACTION;
IF EXISTS (SELECT 1 FROM dbo.HopDong WHERE MaHopDong = 'CAL3_HD01')
BEGIN
    COMMIT TRANSACTION;
    RETURN;
END;
DECLARE @now datetime2 = DATEADD(HOUR, 7, SYSUTCDATETIME()), @terms varchar(30) = '2026-11-02';
DECLARE @devices TABLE (rn int PRIMARY KEY, MaThietBi varchar(20), MaDongMay varchar(20));
INSERT @devices SELECT ROW_NUMBER() OVER (ORDER BY MaDongMay, MaThietBi), MaThietBi, MaDongMay FROM dbo.ThietBi WHERE MaCuaHang='TR33_S03' AND TrangThai='SAN_SANG';
DECLARE @i int=1;
DECLARE @device varchar(20), @model varchar(20), @n varchar(2), @gh varchar(20), @gc varchar(20), @ctg varchar(20), @ctgc varchar(20), @hd varchar(20), @cth varchar(20), @start datetime2, @finish datetime2, @customer varchar(20), @status varchar(20), @agreed bit;
WHILE @i<=6
BEGIN
    SELECT @device=MaThietBi,@model=MaDongMay FROM @devices WHERE rn=@i; IF @device IS NULL BREAK;
    SET @n=RIGHT('0'+CONVERT(varchar(2),@i),2); SET @gh='CAL3_GH'+@n; SET @gc='CAL3_GC'+@n; SET @ctg='CAL3_CTG'+@n; SET @ctgc='CAL3_CTGC'+@n; SET @hd='CAL3_HD'+@n; SET @cth='CAL3_CTH'+@n;
    SET @start=DATEADD(DAY,(@i-1)*5+1,CONVERT(datetime2,'2026-12-01')); SET @finish=DATEADD(HOUR,54,@start); SET @customer='DEMO2_K'+@n;
    SET @status=CASE @i%3 WHEN 1 THEN 'DA_KY' WHEN 2 THEN 'CHO_BAN_GIAO' ELSE 'CHO_KY' END; SET @agreed=CASE WHEN @status='CHO_KY' THEN 0 ELSE 1 END;
    INSERT dbo.GioHang VALUES(@gh,@customer,@now,@now,'DA_CHUYEN_HOP_DONG');
    INSERT dbo.ChiTietGioHang VALUES(@ctg,@gh,'TR33_S03','GIO_HANG',NEWID(),1,@model,1,@start,@finish,450000,10000000,900000);
    INSERT dbo.GiuCho VALUES(@gc,@gh,@customer,'TR33_S03',@now,DATEADD(MINUTE,30,@now),'DA_CHUYEN_HOP_DONG');
    INSERT dbo.ChiTietGiuCho VALUES(NEWID(),@ctgc,@gc,@ctg,@model,1,@start,@finish,NULL);
    INSERT dbo.HopDong (MaHopDong,MaGioHang,MaGiuCho,MaKhachThue,MaNhanVien,MaCuaHang,NgayTaoHopDong,NgayKy,TrangThai,ThoiGianBanGiao,ThoiGianTraDuKien,TongTien,TongTienCoc,HinhThucKy,DaDongYDieuKhoan,PhienBanDieuKhoan,NoiDungHopDongJson,DaXacNhanBanGiao)
    VALUES(@hd,@gh,@gc,@customer,'DEMO2_NV01','TR33_S03',@now,CASE WHEN @agreed=1 THEN @now ELSE NULL END,@status,@start,@finish,900000,10000000,CASE WHEN @agreed=1 THEN 'DIEN_TU' ELSE NULL END,@agreed,@terms,N'{"demo":true,"scenario":"BRANCH3_CALENDAR","month":"2026-12"}',0);
    INSERT dbo.ChiTietHopDong(MaChiTietHopDong,MaHopDong,MaThietBi,DonGia,CoHuHong) VALUES(@cth,@hd,@device,450000,0);
    IF @status IN ('DA_KY','CHO_BAN_GIAO') UPDATE dbo.ThietBi SET TrangThai='DANG_GIU' WHERE MaThietBi=@device;
    SET @i+=1;
END;
COMMIT TRANSACTION;
