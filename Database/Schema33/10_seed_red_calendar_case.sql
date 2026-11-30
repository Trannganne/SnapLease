/* Force a genuine red calendar window: S01/M01 has zero capacity on 05-07 Dec. */
SET XACT_ABORT ON;
BEGIN TRANSACTION;
IF EXISTS (SELECT 1 FROM dbo.HopDong WHERE MaHopDong = 'RED_HD01')
BEGIN
    COMMIT TRANSACTION;
    RETURN;
END;
DECLARE @now datetime2 = DATEADD(HOUR,7,SYSUTCDATETIME());
INSERT dbo.GioHang (MaGioHang,MaKhachThue,NgayTao,NgayCapNhat,TrangThai) VALUES
 ('RED_GH01','DEMO2_K03',@now,@now,'DA_CHUYEN_HOP_DONG'),('RED_GH02','DEMO2_K04',@now,@now,'DA_CHUYEN_HOP_DONG');
INSERT dbo.ChiTietGioHang (MaChiTietGioHang,MaGioHang,MaCuaHang,NguonTao,PhienBan,DaChuyenHopDong,MaDongMay,SoLuong,NgayBatDau,NgayKetThuc,DonGia,TienCoc,ThanhTien) VALUES
 ('RED_CTG01','RED_GH01','TR33_S01','GIO_HANG',NEWID(),1,'TR33_M01',1,'2026-12-05T08:00:00','2026-12-07T18:00:00',650000,20000000,1300000),
 ('RED_CTG02','RED_GH02','TR33_S01','GIO_HANG',NEWID(),1,'TR33_M01',1,'2026-12-05T08:00:00','2026-12-07T18:00:00',650000,20000000,1300000);
INSERT dbo.GiuCho (MaGiuCho,MaGioHang,MaKhachThue,MaCuaHang,NgayTao,HetHanLuc,TrangThai) VALUES
 ('RED_GC01','RED_GH01','DEMO2_K03','TR33_S01',@now,'2026-12-05T07:30:00','DA_CHUYEN_HOP_DONG'),
 ('RED_GC02','RED_GH02','DEMO2_K04','TR33_S01',@now,'2026-12-05T07:30:00','DA_CHUYEN_HOP_DONG');
INSERT dbo.ChiTietGiuCho (PhienBanGioHang,MaChiTietGiuCho,MaGiuCho,MaChiTietGioHang,MaDongMay,SoLuong,NgayBatDau,NgayKetThuc) VALUES
 (NEWID(),'RED_CTGC01','RED_GC01','RED_CTG01','TR33_M01',1,'2026-12-05T08:00:00','2026-12-07T18:00:00'),
 (NEWID(),'RED_CTGC02','RED_GC02','RED_CTG02','TR33_M01',1,'2026-12-05T08:00:00','2026-12-07T18:00:00');
INSERT dbo.HopDong (MaHopDong,MaGioHang,MaGiuCho,MaKhachThue,MaCuaHang,NgayTaoHopDong,NgayKy,TrangThai,ThoiGianBanGiao,ThoiGianTraDuKien,TongTien,TongTienCoc,HinhThucKy,DaDongYDieuKhoan,PhienBanDieuKhoan,NoiDungHopDongJson,DaXacNhanBanGiao) VALUES
 ('RED_HD01','RED_GH01','RED_GC01','DEMO2_K03','TR33_S01',@now,@now,'DA_KY','2026-12-05T08:00:00','2026-12-07T18:00:00',1300000,20000000,'DIEN_TU',1,'2026-11-02',N'{"demo":true,"scenario":"RED_ZERO_CAPACITY"}',0),
 ('RED_HD02','RED_GH02','RED_GC02','DEMO2_K04','TR33_S01',@now,@now,'DA_KY','2026-12-05T08:00:00','2026-12-07T18:00:00',1300000,20000000,'DIEN_TU',1,'2026-11-02',N'{"demo":true,"scenario":"RED_ZERO_CAPACITY"}',0);
INSERT dbo.ChiTietHopDong (MaChiTietHopDong,MaHopDong,MaThietBi,DonGia,CoHuHong) VALUES
 ('RED_CTH01','RED_HD01','TR33_S01M01D3',650000,0),('RED_CTH02','RED_HD02','TR33_S01M01D4',650000,0);
UPDATE dbo.ThietBi SET TrangThai='DANG_GIU' WHERE MaThietBi IN ('TR33_S01M01D3','TR33_S01M01D4');
COMMIT TRANSACTION;
