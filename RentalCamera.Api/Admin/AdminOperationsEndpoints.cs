using System.Security.Claims;
using Microsoft.EntityFrameworkCore;
using RentalCamera.Api.Data;
using RentalCamera.Api.Infrastructure;

namespace RentalCamera.Api.Admin;

/// <summary>
/// Read-only aggregate endpoints used by the administration website.
/// These endpoints intentionally keep the existing Staff/Admin scope rules.
/// </summary>
public static class AdminOperationsEndpoints
{
    public static void MapAdminOperationsEndpoints(this IEndpointRouteBuilder app)
    {
        app.MapGet("/api/admin/hop-dong", async (
            string? maCuaHang, string? trangThai, DateTime? tuNgay, DateTime? denNgay,
            int? trang, int? kichThuocTrang, ClaimsPrincipal principal,
            RentalCameraContext db, CancellationToken ct) =>
        {
            var scope = await ApiAccess.StaffScopeAsync(principal, db, ct);
            if (scope is null) return Results.Forbid();
            if (!scope.IsAdmin && !string.IsNullOrWhiteSpace(maCuaHang) && maCuaHang != scope.StoreId)
                return Results.Forbid();

            var storeId = scope.IsAdmin ? maCuaHang?.Trim() : scope.StoreId;
            var page = Math.Max(trang ?? 1, 1);
            var size = Math.Clamp(kichThuocTrang ?? 20, 1, 100);
            var query = db.HopDong.AsNoTracking().AsQueryable();
            if (!string.IsNullOrWhiteSpace(storeId)) query = query.Where(x => x.MaCuaHang == storeId);
            if (!string.IsNullOrWhiteSpace(trangThai)) query = query.Where(x => x.TrangThai == trangThai.Trim().ToUpperInvariant());
            if (tuNgay.HasValue) query = query.Where(x => x.NgayTaoHopDong >= tuNgay.Value);
            if (denNgay.HasValue) query = query.Where(x => x.NgayTaoHopDong < denNgay.Value.Date.AddDays(1));

            var total = await query.CountAsync(ct);
            var rows = await query.OrderByDescending(x => x.NgayTaoHopDong)
                .Skip((page - 1) * size).Take(size)
                .Select(x => new
                {
                    x.MaHopDong, x.MaGiuCho, x.MaKhachThue, x.MaCuaHang, x.MaNhanVien,
                    x.NgayTaoHopDong, x.NgayKy, x.TrangThai, x.ThoiGianBanGiao,
                    x.ThoiGianTraDuKien, x.TongTien, x.TongTienCoc, x.DaXacNhanBanGiao,
                    TenKhachHang = db.KhachThue.Where(k => k.MaKhachThue == x.MaKhachThue).Select(k => k.HoTen).FirstOrDefault() ?? "",
                    TenCuaHang = db.CuaHang.Where(c => c.MaCuaHang == x.MaCuaHang).Select(c => c.TenCuaHang).FirstOrDefault() ?? "",
                    SoLuongThietBi = db.ChiTietHopDong.Count(d => d.MaHopDong == x.MaHopDong),
                    SoLanKhongDen = db.DoiSoatHuyHopDong.Count(n => n.MaHopDong == x.MaHopDong && n.LoaiHuy == "KHONG_DEN")
                }).ToListAsync(ct);

            return Results.Ok(new
            {
                trang = page, kichThuocTrang = size, tongSo = total,
                tongTrang = total == 0 ? 0 : (int)Math.Ceiling(total / (double)size),
                duLieu = rows
            });
        }).RequireAuthorization("Staff").WithName("Danh sách hợp đồng Admin Nhân viên");

        app.MapGet("/api/admin/giu-cho", async (
            string? maCuaHang, string? trangThai, bool? conHieuLuc,
            int? trang, int? kichThuocTrang, ClaimsPrincipal principal,
            RentalCameraContext db, CancellationToken ct) =>
        {
            var scope = await ApiAccess.StaffScopeAsync(principal, db, ct);
            if (scope is null) return Results.Forbid();
            if (!scope.IsAdmin && !string.IsNullOrWhiteSpace(maCuaHang) && maCuaHang != scope.StoreId)
                return Results.Forbid();

            var storeId = scope.IsAdmin ? maCuaHang?.Trim() : scope.StoreId;
            var page = Math.Max(trang ?? 1, 1);
            var size = Math.Clamp(kichThuocTrang ?? 20, 1, 100);
            var query = db.GiuCho.AsNoTracking().AsQueryable();
            if (!string.IsNullOrWhiteSpace(storeId)) query = query.Where(x => x.MaCuaHang == storeId);
            if (!string.IsNullOrWhiteSpace(trangThai)) query = query.Where(x => x.TrangThai == trangThai.Trim().ToUpperInvariant());
            if (conHieuLuc == true) query = query.Where(x => x.TrangThai == "DANG_GIU" && x.HetHanLuc > DateTime.UtcNow);
            var total = await query.CountAsync(ct);
            var rows = await query.OrderByDescending(x => x.NgayTao)
                .Skip((page - 1) * size).Take(size)
                .Select(x => new
                {
                    x.MaGiuCho, x.MaGioHang, x.MaKhachThue, x.MaCuaHang,
                    x.NgayTao, x.HetHanLuc, x.TrangThai,
                    TenKhachHang = db.KhachThue.Where(k => k.MaKhachThue == x.MaKhachThue).Select(k => k.HoTen).FirstOrDefault() ?? "",
                    TenCuaHang = db.CuaHang.Where(c => c.MaCuaHang == x.MaCuaHang).Select(c => c.TenCuaHang).FirstOrDefault() ?? "",
                    ChiTiet = db.ChiTietGiuCho.Where(d => d.MaGiuCho == x.MaGiuCho)
                        .Select(d => new { d.MaChiTietGiuCho, d.MaDongMay, d.SoLuong, d.NgayBatDau, d.NgayKetThuc })
                        .ToList()
                }).ToListAsync(ct);

            return Results.Ok(new
            {
                trang = page, kichThuocTrang = size, tongSo = total,
                tongTrang = total == 0 ? 0 : (int)Math.Ceiling(total / (double)size),
                duLieu = rows
            });
        }).RequireAuthorization("Staff").WithName("Danh sách giỏ hàng và giữ chỗ Admin Nhân viên");

        app.MapGet("/api/admin/danh-gia", async (
            string? trangThai, string? maCuaHang, int? trang, int? kichThuocTrang,
            ClaimsPrincipal principal, RentalCameraContext db, CancellationToken ct) =>
        {
            var scope = await ApiAccess.StaffScopeAsync(principal, db, ct);
            if (scope is null) return Results.Forbid();
            if (!scope.IsAdmin && !string.IsNullOrWhiteSpace(maCuaHang) && maCuaHang != scope.StoreId)
                return Results.Forbid();
            var storeId = scope.IsAdmin ? maCuaHang?.Trim() : scope.StoreId;
            var page = Math.Max(trang ?? 1, 1);
            var size = Math.Clamp(kichThuocTrang ?? 20, 1, 100);
            var query = db.DanhGia.AsNoTracking()
                .Join(db.ChiTietHopDong, r => r.MaChiTietHopDong, d => d.MaChiTietHopDong, (r, d) => new { r, d })
                .Join(db.HopDong, x => x.d.MaHopDong, h => h.MaHopDong, (x, h) => new { x.r, x.d, h });
            if (!string.IsNullOrWhiteSpace(storeId)) query = query.Where(x => x.h.MaCuaHang == storeId);
            if (!string.IsNullOrWhiteSpace(trangThai)) query = query.Where(x => x.r.TrangThaiKiemDuyet == trangThai.Trim().ToUpperInvariant());
            var total = await query.CountAsync(ct);
            var rows = await query.OrderByDescending(x => x.r.NgayDanhGia)
                .Skip((page - 1) * size).Take(size)
                .Select(x => new
                {
                    x.r.MaDanhGia, x.r.MaChiTietHopDong, x.r.MaKhachThue, x.r.SoSao,
                    x.r.NhanXet, x.r.NgayDanhGia, x.r.TrangThaiKiemDuyet,
                    x.r.GhiChuKiemDuyet, x.r.NgayKiemDuyet, x.r.TraLoi,
                    x.h.MaHopDong, x.h.MaCuaHang,
                    TenKhachHang = db.KhachThue.Where(k => k.MaKhachThue == x.r.MaKhachThue).Select(k => k.HoTen).FirstOrDefault() ?? "",
                    HinhAnh = db.AnhDanhGia.Where(i => i.MaDanhGia == x.r.MaDanhGia).OrderBy(i => i.ThuTu).Select(i => new { i.MaAnhDanhGia, i.DuongDanAnh, i.ThuTu }).ToList()
                }).ToListAsync(ct);
            return Results.Ok(new
            {
                trang = page, kichThuocTrang = size, tongSo = total,
                tongTrang = total == 0 ? 0 : (int)Math.Ceiling(total / (double)size),
                duLieu = rows
            });
        }).RequireAuthorization("Staff").WithName("Danh sách đánh giá chờ kiểm duyệt");

        app.MapGet("/api/hop-dong/{id}/phu-luc", async (
            string id, ClaimsPrincipal principal, RentalCameraContext db, CancellationToken ct) =>
        {
            if (!await ApiAccess.CanAccessContractAsync(id, principal, db, ct)) return Results.Forbid();
            if (!await db.HopDong.AnyAsync(x => x.MaHopDong == id, ct)) return Results.NotFound();
            var rows = await db.PhuLuc.AsNoTracking().Where(x => x.MaHopDong == id)
                .OrderByDescending(x => x.NgayLap).Select(x => new
                {
                    x.MaPhuLuc, x.MaHopDong, x.NgayLap, x.TrangThai, x.HieuLucTu,
                    x.ThoiHanTraMoi, x.ChiPhiPhatSinh, x.TienCocBoSung, x.LyDoGiaHan,
                    x.GhiChu, x.NguoiXuLy, x.HanXuLyUtc, x.HanKyUtc,
                    x.DuyetLucUtc, x.KyLucUtc, x.DongLucUtc, x.MaBamNoiDung, x.MaBamTepPdf
                }).ToListAsync(ct);
            return Results.Ok(rows);
        }).RequireAuthorization();

        app.MapGet("/api/hop-dong/{id}/anh-bien-ban", async (
            string id, ClaimsPrincipal principal, RentalCameraContext db, CancellationToken ct) =>
        {
            if (!await ApiAccess.CanAccessContractAsync(id, principal, db, ct)) return Results.Forbid();
            if (!await db.HopDong.AnyAsync(x => x.MaHopDong == id, ct)) return Results.NotFound();
            var rows = await db.AnhBienBan.AsNoTracking()
                .Join(db.ChiTietHopDong, image => image.MaChiTietHopDong, detail => detail.MaChiTietHopDong, (image, detail) => new { image, detail })
                .Where(x => x.detail.MaHopDong == id).OrderBy(x => x.image.ThoiGianChup)
                .Select(x => new
                {
                    x.image.MaAnhBienBan, x.image.MaChiTietHopDong, x.detail.MaThietBi,
                    x.image.Loai, x.image.DuongDanAnh, x.image.MoTa, x.image.ThoiGianChup
                }).ToListAsync(ct);
            return Results.Ok(rows);
        }).RequireAuthorization();

        app.MapGet("/api/khach-hang/{id}/so-lan-khong-den", async (
            string id, string? maCuaHang, ClaimsPrincipal principal,
            RentalCameraContext db, CancellationToken ct) =>
        {
            var scope = await ApiAccess.StaffScopeAsync(principal, db, ct);
            if (scope is null) return Results.Forbid();
            if (!scope.IsAdmin && !string.IsNullOrWhiteSpace(maCuaHang) && maCuaHang != scope.StoreId)
                return Results.Forbid();
            var storeId = scope.IsAdmin ? maCuaHang?.Trim() : scope.StoreId;
            var contracts = db.HopDong.AsNoTracking().Where(x => x.MaKhachThue == id && (storeId == null || x.MaCuaHang == storeId));
            var noShow = await db.DoiSoatHuyHopDong.AsNoTracking()
                .Join(contracts, row => row.MaHopDong, contract => contract.MaHopDong, (row, contract) => row)
                .Where(x => x.LoaiHuy == "KHONG_DEN").OrderByDescending(x => x.HuyLucUtc)
                .Select(x => new { x.MaHopDong, x.HuyLucUtc, x.LyDoHuy, x.TyLeKhauTruHuy }).ToListAsync(ct);
            return Results.Ok(new { maKhachThue = id, soLanKhongDen = noShow.Count, chiTiet = noShow });
        }).RequireAuthorization("Staff").WithName("Số lần khách không đến theo khách hàng");
    }
}
