[CmdletBinding(SupportsShouldProcess)]
param(
    [Parameter(Mandatory)] [string]$BackupFile,
    [string]$ContainerName = "rentalcamera-sql",
    [string]$DatabaseName = "RentalCameraDb20",
    [string]$DataLogicalName = "RentalCameraDb20",
    [string]$LogLogicalName = "RentalCameraDb20_log"
)

$ErrorActionPreference = "Stop"
if (-not (Test-Path -LiteralPath $BackupFile -PathType Leaf)) { throw "Backup file not found: $BackupFile" }
Write-Warning "Restore replaces all data in [$DatabaseName]. Verify the backup and target before continuing."
$confirm = Read-Host "Type RESTORE to continue"
if ($confirm -cne "RESTORE") { Write-Host "Restore cancelled."; exit 0 }

$password = Read-Host "SQL sa password" -AsSecureString
$bstr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($password)
try { $plain = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($bstr) }
finally { [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($bstr) }

$name = [IO.Path]::GetFileName($BackupFile)
$containerFile = "/var/opt/mssql/backup/$name"
docker cp $BackupFile "${ContainerName}:$containerFile"
if ($LASTEXITCODE -ne 0) { throw "Could not copy backup into SQL container." }
$sql = "ALTER DATABASE [$DatabaseName] SET SINGLE_USER WITH ROLLBACK IMMEDIATE; RESTORE DATABASE [$DatabaseName] FROM DISK = N'$containerFile' WITH REPLACE, MOVE N'$DataLogicalName' TO N'/var/opt/mssql/data/$DatabaseName.mdf', MOVE N'$LogLogicalName' TO N'/var/opt/mssql/data/${DatabaseName}_log.ldf', CHECKSUM, STATS = 10; ALTER DATABASE [$DatabaseName] SET MULTI_USER;"
docker exec -e "SQLCMDPASSWORD=$plain" $ContainerName bash -lc "/opt/mssql-tools18/bin/sqlcmd -S localhost -U sa -C -b -Q \"$sql\""
if ($LASTEXITCODE -ne 0) { throw "SQL restore failed. Check database state before retrying." }
docker exec $ContainerName rm -f $containerFile | Out-Null
Write-Host "Restore completed for [$DatabaseName]."
