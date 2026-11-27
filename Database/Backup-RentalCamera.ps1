[CmdletBinding()]
param(
    [string]$ContainerName = "rentalcamera-sql",
    [string]$DatabaseName = "RentalCameraDb20",
    [string]$OutputDirectory = (Join-Path (Get-Location) "Database\Backups")
)

$ErrorActionPreference = "Stop"
$password = Read-Host "SQL sa password" -AsSecureString
$bstr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($password)
try { $plain = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($bstr) }
finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr) }

New-Item -ItemType Directory -Force -Path $OutputDirectory | Out-Null
$stamp = Get-Date -Format "yyyyMMdd-HHmmss"
$containerFile = "/var/opt/mssql/backup/$DatabaseName-$stamp.bak"
$hostFile = Join-Path $OutputDirectory "$DatabaseName-$stamp.bak"

docker exec -e "SQLCMDPASSWORD=$plain" $ContainerName bash -lc "mkdir -p /var/opt/mssql/backup && /opt/mssql-tools18/bin/sqlcmd -S localhost -U sa -C -b -Q \"BACKUP DATABASE [$DatabaseName] TO DISK = N'$containerFile' WITH CHECKSUM, INIT, STATS = 10\""
if ($LASTEXITCODE -ne 0) { throw "SQL backup failed." }
docker cp "${ContainerName}:$containerFile" $hostFile
if ($LASTEXITCODE -ne 0) { throw "Could not copy backup out of SQL container." }
docker exec $ContainerName rm -f $containerFile | Out-Null
Write-Host "Backup created: $hostFile"
