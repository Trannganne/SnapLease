using System.Collections.Concurrent;
using System.Text.Json;
using System.Threading.Channels;
using Microsoft.AspNetCore.SignalR.Client;

namespace RentalCamera.Services;

/// <summary>
/// Nhận thông báo tức thời từ hub SignalR của Backend (/hubs/notifications) và chuyển tiếp xuống trình duyệt.
/// Hub của Backend chỉ đọc token ở header Authorization và API khác nguồn với trang web, nên trình duyệt
/// không tự kết nối được. Máy chủ web giữ một kết nối hub cho mỗi tài khoản đang mở trang (dùng token của
/// chính người đó), rồi đẩy sự kiện xuống các tab của tài khoản đó qua Server-Sent Events.
/// </summary>
public sealed class ThongBaoTucThoi : IAsyncDisposable
{
    private sealed class KetNoi
    {
        public HubConnection Hub = null!;
        public string Token = "";
        public readonly ConcurrentDictionary<Guid, ChannelWriter<string>> NguoiNghe = new();
    }

    private readonly ConcurrentDictionary<string, KetNoi> _ketNoi = new();
    private readonly SemaphoreSlim _khoa = new(1, 1);
    private readonly string _hubUrl;
    private readonly ILogger<ThongBaoTucThoi> _log;

    public ThongBaoTucThoi(IConfiguration config, ILogger<ThongBaoTucThoi> log)
    {
        var baseUrl = config["ApiSettings:BaseUrl"] ?? "http://127.0.0.1:5003/";
        _hubUrl = baseUrl.TrimEnd('/') + "/hubs/notifications";
        _log = log;
    }

    /// <summary>Đăng ký một tab trình duyệt; trả về kênh nhận sự kiện và hàm hủy đăng ký.</summary>
    public async Task<(ChannelReader<string> Reader, Func<Task> HuyDangKy)> DangKyAsync(string maTaiKhoan, string token, CancellationToken ct)
    {
        var channel = Channel.CreateBounded<string>(new BoundedChannelOptions(50) { FullMode = BoundedChannelFullMode.DropOldest });
        var id = Guid.NewGuid();
        await _khoa.WaitAsync(ct);
        try
        {
            if (_ketNoi.TryGetValue(maTaiKhoan, out var cu) && cu.Token != token)
            {
                // Đăng nhập lại (token mới): bỏ kết nối cũ
                _ketNoi.TryRemove(maTaiKhoan, out _);
                await DungAsync(cu);
            }
            if (!_ketNoi.TryGetValue(maTaiKhoan, out var kn))
            {
                kn = new KetNoi { Token = token };
                kn.Hub = TaoHub(kn);
                _ketNoi[maTaiKhoan] = kn;
                try { await kn.Hub.StartAsync(ct); }
                catch (Exception ex) when (ex is not OperationCanceledException)
                {
                    // Không nối được hub: trình duyệt vẫn cập nhật bằng cách hỏi định kỳ
                    _log.LogWarning(ex, "Không kết nối được hub thông báo của Backend.");
                }
            }
            kn.NguoiNghe[id] = channel.Writer;
        }
        finally { _khoa.Release(); }

        return (channel.Reader, async () =>
        {
            channel.Writer.TryComplete();
            await _khoa.WaitAsync();
            try
            {
                if (_ketNoi.TryGetValue(maTaiKhoan, out var kn) && kn.NguoiNghe.TryRemove(id, out _) && kn.NguoiNghe.IsEmpty)
                {
                    _ketNoi.TryRemove(maTaiKhoan, out _);
                    await DungAsync(kn);
                }
            }
            finally { _khoa.Release(); }
        });
    }

    private HubConnection TaoHub(KetNoi kn)
    {
        var hub = new HubConnectionBuilder()
            .WithUrl(_hubUrl, o =>
            {
                o.AccessTokenProvider = () => Task.FromResult<string?>(kn.Token);
                // ngrok bản miễn phí chặn bằng trang cảnh báo nếu thiếu header này
                o.Headers["ngrok-skip-browser-warning"] = "1";
            })
            .WithAutomaticReconnect()
            .Build();
        hub.On<JsonElement>("notification", payload =>
        {
            var json = payload.GetRawText();
            foreach (var w in kn.NguoiNghe.Values) w.TryWrite(json);
        });
        // Nối lại sau khi mất kết nối: báo trình duyệt tải lại để không sót sự kiện trong lúc mất kết nối
        hub.Reconnected += _ =>
        {
            foreach (var w in kn.NguoiNghe.Values) w.TryWrite("{\"loai\":\"KET_NOI_LAI\"}");
            return Task.CompletedTask;
        };
        return hub;
    }

    private static async Task DungAsync(KetNoi kn)
    {
        foreach (var w in kn.NguoiNghe.Values) w.TryComplete();
        try { await kn.Hub.DisposeAsync(); } catch { /* bỏ qua lỗi khi đóng */ }
    }

    public async ValueTask DisposeAsync()
    {
        foreach (var kn in _ketNoi.Values) await DungAsync(kn);
        _ketNoi.Clear();
    }
}
