using System.Net;
using System.Net.Http.Headers;
using System.Net.Http.Json;
using System.Text.Json;
using System.Text.Json.Serialization;

namespace RentalCamera.Services;

/// <summary>Lỗi khi gọi API Backend; Message đã là câu dễ hiểu để hiện cho người dùng.</summary>
public sealed class ApiException : Exception
{
    public HttpStatusCode? Status { get; }
    public ApiException(HttpStatusCode? status, string message) : base(message) => Status = status;
    public bool HetPhien => Status == HttpStatusCode.Unauthorized;
}

/// <summary>
/// Web chỉ làm việc với dữ liệu qua API Backend (không đọc/ghi thẳng CSDL),
/// để mọi thao tác đi qua phân quyền và quy tắc nghiệp vụ của Backend.
/// Mọi lời gọi dùng token của người đang đăng nhập.
/// </summary>
public sealed class BackendApi
{
    public static readonly JsonSerializerOptions Json = new(JsonSerializerDefaults.Web)
    {
        NumberHandling = JsonNumberHandling.AllowReadingFromString,
        PropertyNameCaseInsensitive = true
    };

    private readonly IHttpClientFactory _clients;
    private readonly IHttpContextAccessor _http;

    public BackendApi(IHttpClientFactory clients, IHttpContextAccessor http)
    {
        _clients = clients;
        _http = http;
    }

    private HttpClient TaoClient(string? token = null)
    {
        var client = _clients.CreateClient("RentalCameraApi");
        token ??= _http.HttpContext?.Session.GetString("AccessToken");
        if (!string.IsNullOrWhiteSpace(token))
            client.DefaultRequestHeaders.Authorization = new AuthenticationHeaderValue("Bearer", token);
        return client;
    }

    /// <summary>GET và đọc JSON thành kiểu T. Lỗi thì ném ApiException.</summary>
    public async Task<T> GetAsync<T>(string path, string? token = null)
    {
        using var client = TaoClient(token);
        HttpResponseMessage response;
        try { response = await client.GetAsync(path, _http.HttpContext?.RequestAborted ?? default); }
        catch (Exception ex) when (ex is HttpRequestException or TaskCanceledException)
        { throw new ApiException(null, "Không kết nối được hệ thống. Vui lòng thử lại sau."); }
        using (response)
        {
            if (!response.IsSuccessStatusCode) throw new ApiException(response.StatusCode, await DocLoiAsync(response));
            try
            {
                return (await response.Content.ReadFromJsonAsync<T>(Json))!;
            }
            catch (JsonException)
            {
                throw new ApiException(response.StatusCode, "Dữ liệu hệ thống trả về không đúng định dạng.");
            }
        }
    }

    /// <summary>GET nhưng trả null khi không tìm thấy (404).</summary>
    public async Task<T?> TimAsync<T>(string path) where T : class
    {
        try { return await GetAsync<T>(path); }
        catch (ApiException ex) when (ex.Status == HttpStatusCode.NotFound) { return null; }
    }

    /// <summary>POST/PUT/DELETE có body JSON. Trả về (thành công, thông báo lỗi).</summary>
    public async Task<(bool Ok, string Loi, HttpStatusCode? Status)> GuiAsync(HttpMethod method, string path, object? body = null)
    {
        using var client = TaoClient();
        try
        {
            using var request = new HttpRequestMessage(method, path);
            if (body != null) request.Content = JsonContent.Create(body, options: Json);
            using var response = await client.SendAsync(request);
            if (response.IsSuccessStatusCode) return (true, "", response.StatusCode);
            return (false, await DocLoiAsync(response), response.StatusCode);
        }
        catch (Exception ex) when (ex is HttpRequestException or TaskCanceledException)
        {
            return (false, "Không kết nối được hệ thống. Vui lòng thử lại sau.", null);
        }
    }

    /// <summary>Gọi API và trả nguyên mã HTTP + nội dung JSON (để chuyển thẳng cho JavaScript của trang).</summary>
    public async Task<(int Status, string Json)> ChuyenTiepAsync(HttpMethod method, string path, object? body = null)
    {
        using var client = TaoClient();
        try
        {
            using var request = new HttpRequestMessage(method, path);
            if (body != null) request.Content = JsonContent.Create(body, options: Json);
            using var response = await client.SendAsync(request);
            var text = await response.Content.ReadAsStringAsync();
            if (response.IsSuccessStatusCode) return ((int)response.StatusCode, string.IsNullOrWhiteSpace(text) ? "{}" : text);
            var loi = await DocLoiTuNoiDung(response.StatusCode, text);
            return ((int)response.StatusCode, JsonSerializer.Serialize(new { loi }));
        }
        catch (Exception ex) when (ex is HttpRequestException or TaskCanceledException)
        {
            return (503, JsonSerializer.Serialize(new { loi = "Không kết nối được hệ thống. Vui lòng thử lại sau." }));
        }
    }

    private static Task<string> DocLoiTuNoiDung(HttpStatusCode status, string text)
    {
        using var fake = new HttpResponseMessage(status) { Content = new StringContent(text) };
        return DocLoiAsync(fake);
    }

    public static async Task<string> DocLoiAsync(HttpResponseMessage response)
    {
        var macDinh = response.StatusCode switch
        {
            HttpStatusCode.Unauthorized => "Phiên đăng nhập đã hết hạn. Vui lòng đăng nhập lại.",
            HttpStatusCode.Forbidden => "Bạn không có quyền thực hiện thao tác này.",
            HttpStatusCode.NotFound => "Không tìm thấy dữ liệu hoặc hệ thống chưa hỗ trợ thao tác này.",
            HttpStatusCode.TooManyRequests => "Thao tác quá nhanh. Vui lòng thử lại sau ít phút.",
            HttpStatusCode.BadGateway or HttpStatusCode.ServiceUnavailable or HttpStatusCode.GatewayTimeout
                => "Máy chủ Backend đang tạm thời không phản hồi. Vui lòng thử lại sau.",
            _ => "Hệ thống chưa xử lý được yêu cầu. Vui lòng thử lại sau."
        };
        try
        {
            using var json = JsonDocument.Parse(await response.Content.ReadAsStringAsync());
            if (json.RootElement.ValueKind == JsonValueKind.Object &&
                json.RootElement.TryGetProperty("loi", out var loi) && loi.ValueKind == JsonValueKind.String &&
                !string.IsNullOrWhiteSpace(loi.GetString()))
                return loi.GetString()!;
        }
        catch (JsonException) { }
        return macDinh;
    }

    /// <summary>Trang dữ liệu chung của các API danh sách có phân trang.</summary>
    public sealed class TrangDuLieu<T>
    {
        public int Trang { get; set; }
        public int KichThuocTrang { get; set; }
        public int TongSo { get; set; }
        public List<T> DuLieu { get; set; } = new();
    }

    /// <summary>Kết quả có trường duLieu (báo cáo...).</summary>
    public sealed class CoDuLieu<T>
    {
        public List<T> DuLieu { get; set; } = new();
    }
}
