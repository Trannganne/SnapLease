# Chạy web SnapLease kết nối API Backend (link trong appsettings.json, ApiSettings:BaseUrl).
#   powershell -ExecutionPolicy Bypass -File .\chay-web.ps1          -> chỉ chạy web ở http://localhost:5001
#   powershell -ExecutionPolicy Bypass -File .\chay-web.ps1 -Link    -> chạy web và bật link Tailscale Funnel
param(
    [switch]$Link,
    [int]$Port = 5001
)

$ErrorActionPreference = 'Stop'
Set-Location $PSScriptRoot

function Dung($thongBao) {
    Write-Host ""
    Write-Host "LỖI: $thongBao" -ForegroundColor Red
    exit 1
}

Write-Host "== Kiểm tra trước khi chạy ==" -ForegroundColor Cyan

# 1. .NET SDK 8
if (-not (Get-Command dotnet -ErrorAction SilentlyContinue)) {
    Dung "Chưa cài .NET. Cài .NET SDK 8 tại https://dotnet.microsoft.com/download/dotnet/8.0 rồi mở lại PowerShell."
}
$sdk = & dotnet --list-sdks 2>$null | Where-Object { $_ -match '^8\.' }
if (-not $sdk) { Dung "Máy chưa có .NET SDK 8 (chỉ có Runtime hoặc bản khác). Cài .NET SDK 8 rồi chạy lại." }
Write-Host "[OK] .NET SDK 8"

# 2. API Backend (web chỉ làm việc qua API, không nối thẳng CSDL)
$apiUrl = $null
try { $apiUrl = (Get-Content (Join-Path $PSScriptRoot 'appsettings.json') -Raw | ConvertFrom-Json).ApiSettings.BaseUrl } catch { }
if (-not $apiUrl) { Dung "Chưa cấu hình ApiSettings:BaseUrl trong appsettings.json (link API Backend, ví dụ link ngrok)." }
if (-not $apiUrl.EndsWith('/')) { $apiUrl += '/' }
$apiOk = $false
for ($i = 0; $i -lt 3 -and -not $apiOk; $i++) {
    try {
        $r = Invoke-WebRequest ($apiUrl + 'api/health') -Headers @{ 'ngrok-skip-browser-warning' = '1' } -UseBasicParsing -TimeoutSec 15
        $apiOk = $r.StatusCode -eq 200 -and $r.Content -match '"status"\s*:\s*"ok"'
    } catch { Start-Sleep 3 }
}
if (-not $apiOk) {
    Dung "Không gọi được API Backend tại $apiUrl. Nhờ bạn phụ trách backend kiểm tra máy Docker và cửa sổ ngrok đang mở."
}
Write-Host "[OK] API Backend hoạt động: $apiUrl"

# Bỏ các biến môi trường có thể trỏ web sang cấu hình khác, để dùng đúng appsettings.json
foreach ($k in 'ConnectionStrings__RentalCameraConnection', 'ApiSettings__BaseUrl', 'ASPNETCORE_ENVIRONMENT', 'ASPNETCORE_URLS') {
    Remove-Item "env:$k" -ErrorAction SilentlyContinue
}

# 3. Bật link (tùy chọn, cần Tailscale)
if ($Link) {
    $tailscale = Get-Command tailscale -ErrorAction SilentlyContinue
    if (-not $tailscale -and (Test-Path 'C:\Program Files\Tailscale\tailscale.exe')) {
        $tailscale = Get-Command 'C:\Program Files\Tailscale\tailscale.exe'
    }
    if (-not $tailscale) { Dung "Bật link cần Tailscale. Cài tại https://tailscale.com/download rồi đăng nhập." }
    Write-Host ""
    Write-Host "== Bật link Tailscale Funnel cho cổng $Port ==" -ForegroundColor Cyan
    & $tailscale.Source funnel --bg $Port
    if ($LASTEXITCODE -ne 0) {
        Write-Host "Không bật được link. Nếu Tailscale in ra đường dẫn login.tailscale.com, mở nó để cho phép Funnel rồi chạy lại." -ForegroundColor Yellow
        Write-Host "Web vẫn tiếp tục chạy trên máy này." -ForegroundColor Yellow
    } else {
        $trangThai = (& $tailscale.Source funnel status 2>&1) -join "`n"
        $linkWeb = [regex]::Match($trangThai, 'https://[A-Za-z0-9.-]+\.ts\.net').Value
        Write-Host ""
        if ($linkWeb) {
            Write-Host "LINK GỬI CHO NGƯỜI KHÁC:  $linkWeb" -ForegroundColor Green
        } else {
            Write-Host $trangThai
        }
        Write-Host "Lần đầu bật, link có thể mất 3-5 phút mới mở được từ máy khác." -ForegroundColor Yellow
        Write-Host "Tắt link khi xong việc: bấm đúp TAT-LINK.bat" -ForegroundColor Yellow
    }
}

# Tự mở trình duyệt khi web đã sẵn sàng (chạy ngầm, không chặn cửa sổ này)
$urlWeb = "http://localhost:$Port"
$moTrinhDuyet = "for(`$i=0;`$i -lt 180;`$i++){ try{ `$null=Invoke-WebRequest '$urlWeb' -UseBasicParsing -TimeoutSec 3; Start-Process '$urlWeb'; break }catch{ Start-Sleep 2 } }"
Start-Process powershell -WindowStyle Hidden -ArgumentList '-NoProfile', '-Command', $moTrinhDuyet

Write-Host ""
Write-Host "== Đang chạy web tại $urlWeb ==" -ForegroundColor Cyan
Write-Host "Lần đầu có thể mất 1-2 phút. Trình duyệt sẽ tự mở khi web sẵn sàng." -ForegroundColor Cyan
Write-Host "GIỮ CỬA SỔ NÀY MỞ trong lúc dùng web. Đóng cửa sổ (hoặc nhấn Ctrl+C) là web tắt." -ForegroundColor Cyan
Write-Host ""
& dotnet run --urls $urlWeb
