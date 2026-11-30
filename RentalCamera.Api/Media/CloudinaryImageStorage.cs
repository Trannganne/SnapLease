using System.Globalization;
using System.Net.Http.Headers;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json;
using Microsoft.Extensions.Options;

namespace RentalCamera.Api.Media;

public sealed class CloudinaryImageStorage(
    HttpClient httpClient,
    IOptions<CloudinaryOptions> options,
    IOptions<MediaStorageOptions> mediaOptions)
{
    private readonly CloudinaryOptions _options = options.Value;
    private readonly MediaStorageOptions _mediaOptions = mediaOptions.Value;

    public int MaximumBytes => Math.Max(1, _options.MaximumMegabytes) * 1024 * 1024;

    public async Task<CloudinaryUploadResult> UploadEvidenceAsync(
        IFormFile file,
        string contractDetailId,
        CancellationToken ct)
        => await UploadAsync(file, _options.EvidenceFolder, contractDetailId, ct);

    public async Task<CloudinaryUploadResult> UploadReviewImageAsync(
        IFormFile file,
        string reviewId,
        CancellationToken ct)
        => await UploadAsync(file, _options.ReviewFolder, reviewId, ct);

    public async Task<CloudinaryUploadResult> UploadModelImageAsync(
        IFormFile file,
        string modelId,
        CancellationToken ct)
        => await UploadAsync(file, "rental-camera/dong-may", modelId, ct);

    // Only call after a fresh primary DB read proves the unique public ID was not committed.
    public async Task DeleteReviewImageAsync(string publicId, CancellationToken ct)
    {
        if (!_mediaOptions.UsesCloudinary) { await TrialMediaStorage.DeleteAsync(publicId); return; }
        EnsureConfigured();
        var parameters = new SortedDictionary<string, string>(StringComparer.Ordinal)
        {
            ["invalidate"] = "true", ["public_id"] = publicId,
            ["timestamp"] = DateTimeOffset.UtcNow.ToUnixTimeSeconds().ToString(CultureInfo.InvariantCulture)
        };
        var signature = Sign(parameters);
        parameters["api_key"] = _options.ApiKey;
        parameters["signature"] = signature;
        using var form = new FormUrlEncodedContent(parameters);
        using var response = await httpClient.PostAsync(
            $"https://api.cloudinary.com/v1_1/{Uri.EscapeDataString(_options.CloudName)}/image/destroy", form, ct);
        response.EnsureSuccessStatusCode();
        using var body = JsonDocument.Parse(await response.Content.ReadAsStringAsync(ct));
        if (body.RootElement.GetProperty("result").GetString() is not ("ok" or "not found"))
            throw new HttpRequestException("Cloudinary did not confirm image cleanup.");
    }

    private async Task<CloudinaryUploadResult> UploadAsync(
        IFormFile file,
        string configuredFolder,
        string ownerId,
        CancellationToken ct)
    {
        if (file.Length<=0 || file.Length>MaximumBytes) throw new InvalidOperationException("Kích thước ảnh không hợp lệ.");
        if (!_mediaOptions.UsesCloudinary) return await TrialMediaStorage.UploadAsync(file,ct);
        EnsureConfigured();

        var timestamp = DateTimeOffset.UtcNow.ToUnixTimeSeconds()
            .ToString(CultureInfo.InvariantCulture);
        var folder = configuredFolder.Trim().Trim('/');
        var publicId = $"{ownerId}-{Guid.NewGuid():N}";
        var signature = Sign(new SortedDictionary<string, string>(StringComparer.Ordinal)
        {
            ["folder"] = folder,
            ["public_id"] = publicId,
            ["timestamp"] = timestamp
        });

        using var form = new MultipartFormDataContent();
        await using var stream = file.OpenReadStream();
        using var fileContent = new StreamContent(stream);
        fileContent.Headers.ContentType = MediaTypeHeaderValue.Parse(file.ContentType);
        form.Add(fileContent, "file", Path.GetFileName(file.FileName));
        form.Add(new StringContent(_options.ApiKey), "api_key");
        form.Add(new StringContent(timestamp), "timestamp");
        form.Add(new StringContent(folder), "folder");
        form.Add(new StringContent(publicId), "public_id");
        form.Add(new StringContent(signature), "signature");

        var endpoint = $"https://api.cloudinary.com/v1_1/{Uri.EscapeDataString(_options.CloudName)}/image/upload";
        using var response = await httpClient.PostAsync(endpoint, form, ct);
        var body = await response.Content.ReadAsStringAsync(ct);
        if (!response.IsSuccessStatusCode)
            throw new HttpRequestException($"Cloudinary từ chối ảnh ({(int)response.StatusCode}): {ReadError(body)}");

        using var json = JsonDocument.Parse(body);
        var root = json.RootElement;
        var secureUrl = root.GetProperty("secure_url").GetString();
        var uploadedPublicId = root.GetProperty("public_id").GetString();
        if (!Uri.TryCreate(secureUrl, UriKind.Absolute, out var imageUri) ||
            imageUri.Scheme != Uri.UriSchemeHttps ||
            !string.Equals(imageUri.Host, "res.cloudinary.com", StringComparison.OrdinalIgnoreCase) ||
            string.IsNullOrWhiteSpace(uploadedPublicId))
            throw new HttpRequestException("Cloudinary không trả về URL ảnh hợp lệ.");

        return new CloudinaryUploadResult(imageUri.AbsoluteUri, uploadedPublicId);
    }

    private string Sign(IReadOnlyDictionary<string, string> parameters)
    {
        var value = string.Join('&', parameters.Select(x => $"{x.Key}={x.Value}")) + _options.ApiSecret;
        return Convert.ToHexString(SHA1.HashData(Encoding.UTF8.GetBytes(value))).ToLowerInvariant();
    }

    private void EnsureConfigured()
    {
        var error = MediaStorageOptions.Validate(_mediaOptions, _options);
        if (error is not null) throw new InvalidOperationException(error);
    }

    private static string ReadError(string body)
    {
        try
        {
            using var json = JsonDocument.Parse(body);
            return json.RootElement.GetProperty("error").GetProperty("message").GetString()
                ?? "Không có mô tả lỗi.";
        }
        catch (JsonException)
        {
            return "Không đọc được phản hồi lỗi.";
        }
    }
}

public sealed record CloudinaryUploadResult(string SecureUrl, string PublicId);
