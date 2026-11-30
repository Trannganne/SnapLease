/*
   Demo rental scenarios for the Schema33 trial database.
   Idempotent: the DEMO_ namespace is inserted once and never overwrites
   existing application data. Fixture password: TrialOnly!2026a
*/
SET XACT_ABORT ON;
BEGIN TRANSACTION;

IF EXISTS (SELECT 1 FROM dbo.HopDong WHERE MaHopDong = 'DEMO_HD01')
BEGIN
    COMMIT TRANSACTION;
    RETURN;
END;

DECLARE @now datetime2 = SYSUTCDATETIME();
DECLARE @localNow datetime2 = DATEADD(HOUR, 7, @now);
DECLARE @terms varchar(30) = '2026-11-02';
DECLARE @hash varchar(500) = 'AQAAAAIAAYagAAAAEG+G7VXnEGatOiFkkyUkCN+TpBwkHgCnWBH/6gQsyaT0FHMPOXAdBrRSOWgAtyhHMg==';

INSERT dbo.TaiKhoan (MaTaiKhoan, TenDangNhap, MatKhauHash, VaiTro, TrangThai, NgayTao, PhienBanBaoMat)
VALUES
 ('DEMO_C01', 'demo.customer01', @hash, 'KHACH_HANG', 'HOAT_DONG', @localNow, 0),
 ('DEMO_C02', 'demo.customer02', @hash, 'KHACH_HANG', 'HOAT_DONG', @localNow, 0),
 ('DEMO_N01', 'demo.staff01',    @hash, 'NHAN_VIEN',  'HOAT_DONG', @localNow, 0);

INSERT dbo.KhachThue (MaKhachThue, MaTaiKhoan, HoTen, SoDienThoai, Email, CCCD, DiaChi, DaXacNhanThongTin, EmailXacMinhLucUtc)
VALUES
 ('DEMO_K01', 'DEMO_C01', N'Khách demo còn lịch', '0939000001', 'demo.customer01@example.invalid', 'DEMO-CCCD-01', N'Dữ liệu trình diễn', 1, @now),
 ('DEMO_K02', 'DEMO_C02', N'Khách demo hết máy', '0939000002', 'demo.customer02@example.invalid', 'DEMO-CCCD-02', N'Dữ liệu trình diễn', 1, @now);

INSERT dbo.NhanVien (MaNhanVien, MaTaiKhoan, MaCuaHang, HoTen, SoDienThoai, ChucVu, Email, TrangThai)
VALUES ('DEMO_NV01', 'DEMO_N01', 'TR33_S01', N'Nhân viên demo', '0939000010', 'NHAN_VIEN', 'demo.staff01@example.invalid', 'HOAT_DONG');

/* One red case: all currently-ready S01/M01 capacity is occupied. */
INSERT dbo.GioHang (MaGioHang, MaKhachThue, NgayTao, NgayCapNhat, TrangThai)
VALUES ('DEMO_GH01', 'DEMO_K02', @localNow, @localNow, 'DA_CHUYEN_HOP_DONG');
INSERT dbo.ChiTietGioHang (MaChiTietGioHang, MaGioHang, MaCuaHang, NguonTao, PhienBan, DaChuyenHopDong, MaDongMay, SoLuong, NgayBatDau, NgayKetThuc, DonGia, TienCoc, ThanhTien)
VALUES ('DEMO_CTG01', 'DEMO_GH01', 'TR33_S01', 'GIO_HANG', NEWID(), 1, 'TR33_M01', 1, '2026-12-05T08:00:00', '2026-12-07T18:00:00', 650000, 20000000, 1300000);
INSERT dbo.GiuCho (MaGiuCho, MaGioHang, MaKhachThue, MaCuaHang, NgayTao, HetHanLuc, TrangThai)
VALUES ('DEMO_GC01', 'DEMO_GH01', 'DEMO_K02', 'TR33_S01', @localNow, '2026-12-05T07:30:00', 'DA_CHUYEN_HOP_DONG');
INSERT dbo.ChiTietGiuCho (PhienBanGioHang, MaChiTietGiuCho, MaGiuCho, MaChiTietGioHang, MaDongMay, SoLuong, NgayBatDau, NgayKetThuc)
VALUES (NEWID(), 'DEMO_CTGC01', 'DEMO_GC01', 'DEMO_CTG01', 'TR33_M01', 1, '2026-12-05T08:00:00', '2026-12-07T18:00:00');
INSERT dbo.HopDong (MaHopDong, MaGioHang, MaGiuCho, MaKhachThue, MaNhanVien, MaCuaHang, NgayTaoHopDong, NgayKy, TrangThai, ThoiGianBanGiao, ThoiGianTraDuKien, TongTien, TongTienCoc, HinhThucKy, DaDongYDieuKhoan, PhienBanDieuKhoan, NoiDungHopDongJson, DaXacNhanBanGiao)
VALUES ('DEMO_HD01', 'DEMO_GH01', 'DEMO_GC01', 'DEMO_K02', 'DEMO_NV01', 'TR33_S01', @localNow, @localNow, 'DA_KY', '2026-12-05T08:00:00', '2026-12-07T18:00:00', 1300000, 20000000, 'DIEN_TU', 1, @terms, N'{"demo":true,"scenario":"RED_NO_DEVICE","note":"Hết thiết bị khả dụng trong khoảng thời gian mẫu"}', 0);
INSERT dbo.ChiTietHopDong (MaChiTietHopDong, MaHopDong, MaThietBi, DonGia, CoHuHong)
VALUES ('DEMO_CTH01', 'DEMO_HD01', 'TR33_S01M01D2', 650000, 0);
UPDATE dbo.ThietBi SET TrangThai = 'DANG_GIU' WHERE MaThietBi = 'TR33_S01M01D2';

/* Two yellow cases: one device is occupied while other devices remain available. */
INSERT dbo.GioHang (MaGioHang, MaKhachThue, NgayTao, NgayCapNhat, TrangThai)
VALUES ('DEMO_GH02', 'DEMO_K01', @localNow, @localNow, 'DA_CHUYEN_HOP_DONG'),
       ('DEMO_GH03', 'DEMO_K01', @localNow, @localNow, 'DA_CHUYEN_HOP_DONG');
INSERT dbo.ChiTietGioHang (MaChiTietGioHang, MaGioHang, MaCuaHang, NguonTao, PhienBan, DaChuyenHopDong, MaDongMay, SoLuong, NgayBatDau, NgayKetThuc, DonGia, TienCoc, ThanhTien)
VALUES ('DEMO_CTG02', 'DEMO_GH02', 'TR33_S02', 'GIO_HANG', NEWID(), 1, 'TR33_M03', 1, '2026-12-10T08:00:00', '2026-12-12T18:00:00', 350000, 12000000, 700000),
       ('DEMO_CTG03', 'DEMO_GH03', 'TR33_S03', 'GIO_HANG', NEWID(), 1, 'TR33_M04', 1, '2026-12-15T08:00:00', '2026-12-17T18:00:00', 450000, 10000000, 900000);
INSERT dbo.GiuCho (MaGiuCho, MaGioHang, MaKhachThue, MaCuaHang, NgayTao, HetHanLuc, TrangThai)
VALUES ('DEMO_GC02', 'DEMO_GH02', 'DEMO_K01', 'TR33_S02', @localNow, '2026-12-10T07:30:00', 'DA_CHUYEN_HOP_DONG'),
       ('DEMO_GC03', 'DEMO_GH03', 'DEMO_K01', 'TR33_S03', @localNow, '2026-12-15T07:30:00', 'DA_CHUYEN_HOP_DONG');
INSERT dbo.ChiTietGiuCho (PhienBanGioHang, MaChiTietGiuCho, MaGiuCho, MaChiTietGioHang, MaDongMay, SoLuong, NgayBatDau, NgayKetThuc)
VALUES (NEWID(), 'DEMO_CTGC02', 'DEMO_GC02', 'DEMO_CTG02', 'TR33_M03', 1, '2026-12-10T08:00:00', '2026-12-12T18:00:00'),
       (NEWID(), 'DEMO_CTGC03', 'DEMO_GC03', 'DEMO_CTG03', 'TR33_M04', 1, '2026-12-15T08:00:00', '2026-12-17T18:00:00');
INSERT dbo.HopDong (MaHopDong, MaGioHang, MaGiuCho, MaKhachThue, MaNhanVien, MaCuaHang, NgayTaoHopDong, NgayKy, TrangThai, ThoiGianBanGiao, ThoiGianTraDuKien, TongTien, TongTienCoc, HinhThucKy, DaDongYDieuKhoan, PhienBanDieuKhoan, NoiDungHopDongJson, DaXacNhanBanGiao)
VALUES
 ('DEMO_HD02', 'DEMO_GH02', 'DEMO_GC02', 'DEMO_K01', 'DEMO_NV01', 'TR33_S02', @localNow, @localNow, 'DA_KY', '2026-12-10T08:00:00', '2026-12-12T18:00:00', 700000, 12000000, 'DIEN_TU', 1, @terms, N'{"demo":true,"scenario":"YELLOW_REMAINING_DEVICES"}', 0),
 ('DEMO_HD03', 'DEMO_GH03', 'DEMO_GC03', 'DEMO_K01', 'DEMO_NV01', 'TR33_S03', @localNow, @localNow, 'DA_KY', '2026-12-15T08:00:00', '2026-12-17T18:00:00', 900000, 10000000, 'DIEN_TU', 1, @terms, N'{"demo":true,"scenario":"YELLOW_REMAINING_DEVICES"}', 0);
INSERT dbo.ChiTietHopDong (MaChiTietHopDong, MaHopDong, MaThietBi, DonGia, CoHuHong)
VALUES ('DEMO_CTH02', 'DEMO_HD02', 'TR33_S02M03D1', 350000, 0),
       ('DEMO_CTH03', 'DEMO_HD03', 'TR33_S03M04D1', 450000, 0);
UPDATE dbo.ThietBi SET TrangThai = 'DANG_GIU' WHERE MaThietBi IN ('TR33_S02M03D1', 'TR33_S03M04D1');

/* Additional completed and cancelled examples for admin filtering screens. */
INSERT dbo.GioHang (MaGioHang, MaKhachThue, NgayTao, NgayCapNhat, TrangThai)
VALUES ('DEMO_GH04', 'DEMO_K01', '2026-11-01', '2026-11-04', 'DA_CHUYEN_HOP_DONG'),
       ('DEMO_GH05', 'DEMO_K02', '2026-11-02', '2026-11-03', 'DA_CHUYEN_HOP_DONG');
INSERT dbo.GiuCho (MaGiuCho, MaGioHang, MaKhachThue, MaCuaHang, NgayTao, HetHanLuc, TrangThai)
VALUES ('DEMO_GC04', 'DEMO_GH04', 'DEMO_K01', 'TR33_S01', '2026-11-01', '2026-11-01T07:30:00', 'DA_CHUYEN_HOP_DONG'),
       ('DEMO_GC05', 'DEMO_GH05', 'DEMO_K02', 'TR33_S02', '2026-11-02', '2026-11-02T07:30:00', 'DA_CHUYEN_HOP_DONG');
INSERT dbo.HopDong (MaHopDong, MaGioHang, MaGiuCho, MaKhachThue, MaNhanVien, MaCuaHang, NgayTaoHopDong, NgayKy, TrangThai, ThoiGianBanGiao, ThoiGianTraDuKien, TongTien, TongTienCoc, HinhThucKy, DaDongYDieuKhoan, PhienBanDieuKhoan, NoiDungHopDongJson, DaXacNhanBanGiao)
VALUES
 ('DEMO_HD04', 'DEMO_GH04', 'DEMO_GC04', 'DEMO_K01', 'DEMO_NV01', 'TR33_S01', '2026-11-01', '2026-11-01', 'HOAN_THANH', '2026-11-02T08:00:00', '2026-11-04T18:00:00', 700000, 12000000, 'DIEN_TU', 1, @terms, N'{"demo":true,"scenario":"COMPLETED"}', 1),
 ('DEMO_HD05', 'DEMO_GH05', 'DEMO_GC05', 'DEMO_K02', 'DEMO_NV01', 'TR33_S02', '2026-11-02', '2026-11-02', 'DA_HUY', '2026-11-03T08:00:00', '2026-11-05T18:00:00', 900000, 10000000, 'DIEN_TU', 1, @terms, N'{"demo":true,"scenario":"CANCELLED"}', 0);

COMMIT TRANSACTION;
