using System.Security.Claims;
using Microsoft.EntityFrameworkCore;
using RentalCamera.Api.Chatbot;
using RentalCamera.Api.Data;
using RentalCamera.Api.Infrastructure;
using RentalCamera.Api.Notifications;
using Microsoft.AspNetCore.SignalR;

namespace RentalCamera.Api.Messaging;

public static class MessageEndpoints
{
    public static void MapMessageEndpoints(this IEndpointRouteBuilder app)
    {
        var group = app.MapGroup("/api/tin-nhan").RequireAuthorization();

        group.MapGet("/hoi-thoai", async (string? q, string? maCuaHang, ClaimsPrincipal user, RentalCameraContext db, CancellationToken ct) =>
        {
            var scope = await ApiAccess.StaffScopeAsync(user, db, ct); if (scope is null) return Results.Forbid();
            if (!scope.IsAdmin && !string.IsNullOrWhiteSpace(maCuaHang) && maCuaHang != scope.StoreId) return Results.Forbid();
            var allowed = AllowedCustomers(db, scope, scope.IsAdmin ? maCuaHang : null);
            if (!string.IsNullOrWhiteSpace(q))
            {
                var term = q.Trim(); allowed = allowed.Where(k => (k.HoTen ?? "").Contains(term) || k.SoDienThoai.Contains(term));
            }
            var customers = await allowed.Select(k => new { k.MaKhachThue, k.HoTen, k.SoDienThoai }).ToListAsync(ct);
            var ids = customers.Select(x => x.MaKhachThue).ToArray();
            var messages = await db.TinNhan.AsNoTracking().Where(x => ids.Contains(x.MaKhachThue)).OrderByDescending(x => x.GuiLucUtc).ToListAsync(ct);
            var data = customers.Select(k => new { k.MaKhachThue, k.HoTen, k.SoDienThoai,
                tinNhanCuoi = messages.FirstOrDefault(x => x.MaKhachThue == k.MaKhachThue),
                soChuaDoc = messages.Count(x => x.MaKhachThue == k.MaKhachThue && x.LaKhach && x.DaDocLucUtc == null) })
                .OrderByDescending(x => x.tinNhanCuoi?.GuiLucUtc).ToList();
            return Results.Ok(data);
        }).RequireAuthorization("Staff");

        group.MapGet("/khach/{customerId}", async (string customerId, DateTime? truoc, ClaimsPrincipal user, RentalCameraContext db, CancellationToken ct) =>
        {
            var scope = await ApiAccess.StaffScopeAsync(user, db, ct); if (scope is null) return Results.Forbid();
            if (!await AllowedCustomers(db, scope).AnyAsync(x => x.MaKhachThue == customerId, ct)) return Results.Forbid();
            var query = db.TinNhan.AsNoTracking().Where(x => x.MaKhachThue == customerId);
            if (truoc.HasValue) query = query.Where(x => x.GuiLucUtc < truoc.Value);
            return Results.Ok(await query.OrderByDescending(x => x.GuiLucUtc).Take(50).OrderBy(x => x.GuiLucUtc).ToListAsync(ct));
        }).RequireAuthorization("Staff");

        group.MapPost("/khach/{customerId}", async (string customerId, MessageRequest request, ClaimsPrincipal user, RentalCameraContext db, IHubContext<NotificationHub> hub, CancellationToken ct) =>
        {
            var validation = Validate(request.NoiDung); if (validation is not null) return validation;
            var scope = await ApiAccess.StaffScopeAsync(user, db, ct); if (scope is null) return Results.Forbid();
            var customer = await AllowedCustomers(db, scope).SingleOrDefaultAsync(x => x.MaKhachThue == customerId, ct); if (customer is null) return Results.Forbid();
            var message = NewMessage(customerId, scope.StoreId, ApiAccess.AccountId(user)!, false, request.NoiDung);
            db.TinNhan.Add(message); ApiAccess.AddNotification(db, customer.MaTaiKhoan, "TIN_NHAN", "Cửa hàng đã trả lời", message.NoiDung, "MESSAGE_RECEIVED", "TIN_NHAN", message.MaTinNhan);
            await db.SaveChangesAsync(ct);
            await hub.Clients.Group("account:" + customer.MaTaiKhoan).SendAsync("notification", new { loai = "TIN_NHAN", message.MaTinNhan }, ct);
            return Results.Created($"/api/tin-nhan/khach/{customerId}", message);
        }).RequireAuthorization("Staff");

        group.MapPut("/khach/{customerId}/da-doc", async (string customerId, ClaimsPrincipal user, RentalCameraContext db, CancellationToken ct) =>
        {
            var scope = await ApiAccess.StaffScopeAsync(user, db, ct); if (scope is null) return Results.Forbid();
            if (!await AllowedCustomers(db, scope).AnyAsync(x => x.MaKhachThue == customerId, ct)) return Results.Forbid();
            var now = DateTime.UtcNow; var unread = await db.TinNhan.Where(x => x.MaKhachThue == customerId && x.LaKhach && x.DaDocLucUtc == null).ToListAsync(ct);
            foreach (var item in unread) item.DaDocLucUtc = now; await db.SaveChangesAsync(ct); return Results.Ok(new { daDoc = unread.Count, lucUtc = now });
        }).RequireAuthorization("Staff");

        group.MapGet("/cua-toi", async (DateTime? truoc, ClaimsPrincipal user, RentalCameraContext db, CancellationToken ct) =>
        {
            var customerId = await ApiAccess.CustomerIdAsync(user, db, ct); if (customerId is null) return Results.Forbid();
            var query = db.TinNhan.AsNoTracking().Where(x => x.MaKhachThue == customerId); if (truoc.HasValue) query = query.Where(x => x.GuiLucUtc < truoc.Value);
            return Results.Ok(await query.OrderByDescending(x => x.GuiLucUtc).Take(50).OrderBy(x => x.GuiLucUtc).ToListAsync(ct));
        }).RequireAuthorization("Customer");

        group.MapPost("/cua-toi", async (MessageRequest request, ClaimsPrincipal user, RentalCameraContext db, IHubContext<NotificationHub> hub, CancellationToken ct) =>
        {
            var validation = Validate(request.NoiDung); if (validation is not null) return validation;
            var customerId = await ApiAccess.CustomerIdAsync(user, db, ct); if (customerId is null) return Results.Forbid();
            var requestedStoreId = request.MaCuaHang?.Trim();
            var storeId = string.IsNullOrWhiteSpace(requestedStoreId)
                ? await db.HopDong.Where(x => x.MaKhachThue == customerId).OrderByDescending(x => x.NgayTaoHopDong).Select(x => x.MaCuaHang).FirstOrDefaultAsync(ct)
                : requestedStoreId;
            if (!string.IsNullOrWhiteSpace(requestedStoreId))
            {
                var canChatWithStore = await db.CuaHang.AnyAsync(s => s.MaCuaHang == requestedStoreId && s.TrangThai == "HOAT_DONG" &&
                    (db.HopDong.Any(h => h.MaKhachThue == customerId && h.MaCuaHang == requestedStoreId) ||
                     db.GiuCho.Any(g => g.MaKhachThue == customerId && g.MaCuaHang == requestedStoreId)), ct);
                if (!canChatWithStore) return Results.BadRequest(new { loi = "Khách hàng chưa có hợp đồng hoặc giữ chỗ tại chi nhánh này.", code = "STORE_NOT_AVAILABLE" });
            }
            var message = NewMessage(customerId, storeId, ApiAccess.AccountId(user)!, true, request.NoiDung); db.TinNhan.Add(message);
            if (storeId is not null)
            {
                var staffAccounts = await db.NhanVien.Where(x => x.MaCuaHang == storeId && x.TrangThai == "HOAT_DONG").Join(db.TaiKhoan, n => n.MaTaiKhoan, a => a.MaTaiKhoan, (_, a) => a.MaTaiKhoan).ToListAsync(ct);
                foreach (var staff in staffAccounts) ApiAccess.AddNotification(db, staff, "TIN_NHAN", "Khách hàng gửi tin nhắn", message.NoiDung, "MESSAGE_RECEIVED", "TIN_NHAN", message.MaTinNhan);
                await db.SaveChangesAsync(ct);
                foreach (var staff in staffAccounts) await hub.Clients.Group("account:" + staff).SendAsync("notification", new { loai = "TIN_NHAN", message.MaTinNhan }, ct);
            }
            else await db.SaveChangesAsync(ct);
            return Results.Created("/api/tin-nhan/cua-toi", message);
        }).RequireAuthorization("Customer").RequireRateLimiting("auth");

        // Khách hàng mở hội thoại thì đánh dấu các tin nhắn do nhân viên gửi là đã đọc.
        // Tách endpoint này khỏi GET để việc đọc tin nhắn không làm thay đổi dữ liệu ngoài ý muốn.
        group.MapPut("/cua-toi/da-doc", async (ClaimsPrincipal user, RentalCameraContext db, CancellationToken ct) =>
        {
            var customerId = await ApiAccess.CustomerIdAsync(user, db, ct);
            if (customerId is null) return Results.Forbid();
            var now = DateTime.UtcNow;
            var unread = await db.TinNhan
                .Where(x => x.MaKhachThue == customerId && !x.LaKhach && x.DaDocLucUtc == null)
                .ToListAsync(ct);
            foreach (var item in unread) item.DaDocLucUtc = now;
            await db.SaveChangesAsync(ct);
            return Results.Ok(new { daDoc = unread.Count, lucUtc = now });
        }).RequireAuthorization("Customer");
    }

    private static IQueryable<KhachThue> AllowedCustomers(RentalCameraContext db, StaffScope scope, string? storeId = null) => scope.IsAdmin
        ? string.IsNullOrWhiteSpace(storeId) ? db.KhachThue : db.KhachThue.Where(k => db.HopDong.Any(h => h.MaKhachThue == k.MaKhachThue && h.MaCuaHang == storeId) || db.GiuCho.Any(g => g.MaKhachThue == k.MaKhachThue && g.MaCuaHang == storeId))
        : db.KhachThue.Where(k => db.HopDong.Any(h => h.MaKhachThue == k.MaKhachThue && h.MaCuaHang == scope.StoreId)
            || db.GiuCho.Any(g => g.MaKhachThue == k.MaKhachThue && g.MaCuaHang == scope.StoreId));
    private static TinNhan NewMessage(string customer, string? store, string sender, bool isCustomer, string content) => new()
        { MaTinNhan = ApiAccess.NewId("TN"), MaKhachThue = customer, MaCuaHang = store, NguoiGui = sender, LaKhach = isCustomer, NoiDung = content.Trim(), GuiLucUtc = DateTime.UtcNow };
    private static IResult? Validate(string? content)
    {
        if (string.IsNullOrWhiteSpace(content) || content.Trim().Length > 1000) return Results.BadRequest(new { loi = "Tin nhắn phải từ 1 đến 1000 ký tự.", code = "INVALID_MESSAGE" });
        if (ChatPrivacy.Sensitive(content)) return Results.BadRequest(new { loi = "Không gửi CCCD, OTP, mật khẩu hoặc thông tin nhạy cảm qua tin nhắn.", code = "SENSITIVE_MESSAGE" });
        return null;
    }
}

public sealed record MessageRequest(string NoiDung, string? MaCuaHang = null);
