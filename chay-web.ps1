# Chạy web SnapLease kết nối server.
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

# 2. Tailscale
$tailscale = Get-Command tailscale -ErrorAction SilentlyContinue
if (-not $tailscale -and (Test-Path 'C:\Program Files\Tailscale\tailscale.exe')) {
    $tailscale = Get-Command 'C:\Program Files\Tailscale\tailscale.exe'
}
if (-not $tailscale) { Dung "Chưa cài Tailscale. Cài tại https://tailscale.com/download và đăng nhập vào mạng của nhóm." }
& $tailscale.Source status *> $null
if ($LASTEXITCODE -ne 0) { Dung "Tailscale chưa kết nối. Mở Tailscale và đăng nhập (Connect)." }
Write-Host "[OK] Tailscale đang kết nối"

# 3. Thông tới CSDL server
$tcp = New-Object Net.Sockets.TcpClient
try {
    $ok = $tcp.ConnectAsync('100.117.159.33', 14330).Wait(5000) -and $tcp.Connected
} catch { $ok = $false } finally { $tcp.Dispose() }
if (-not $ok) {
    Dung "Không kết nối được CSDL server 100.117.159.33:14330. Kiểm tra máy đã ở trong mạng Tailscale của nhóm và máy server đang bật."
}
Write-Host "[OK] Kết nối được CSDL server"

# Bỏ các biến môi trường có thể trỏ web sang cấu hình khác, để dùng đúng appsettings.json (server)
foreach ($k in 'ConnectionStrings__RentalCameraConnection', 'ApiSettings__BaseUrl', 'ASPNETCORE_ENVIRONMENT', 'ASPNETCORE_URLS') {
    Remove-Item "env:$k" -ErrorAction SilentlyContinue
}

# 4. Bật link (tùy chọn)
if ($Link) {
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
