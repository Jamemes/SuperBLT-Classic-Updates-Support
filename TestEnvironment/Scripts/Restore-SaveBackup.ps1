[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][string]$SessionDirectory
)

$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $PSScriptRoot
$configPath = Join-Path $root "config.json"
if (-not (Test-Path $configPath)) { throw "config.json not found." }

$config = Get-Content -LiteralPath $configPath -Raw | ConvertFrom-Json
$session = (Resolve-Path -LiteralPath $SessionDirectory).Path
$backup = Join-Path $session "saves-before-test"
if (-not (Test-Path -LiteralPath $backup)) { throw "No save backup found in $session" }

$saveDir = [Environment]::ExpandEnvironmentVariables([string]$config.SaveDirectory)
if ([string]::IsNullOrWhiteSpace($saveDir)) { throw "SaveDirectory is empty in config.json." }

Write-Host "This will replace the current save folder:"
Write-Host "  Current: $saveDir"
Write-Host "  Restore: $backup"
$answer = Read-Host "Type RESTORE to continue"
if ($answer -cne "RESTORE") { Write-Host "Cancelled."; exit 0 }

if (Test-Path -LiteralPath $saveDir) {
    $currentBackup = Join-Path $session "saves-after-test"
    Copy-Item -LiteralPath $saveDir -Destination $currentBackup -Recurse -Force
    Remove-Item -LiteralPath $saveDir -Recurse -Force
}
New-Item -ItemType Directory -Force -Path (Split-Path -Parent $saveDir) | Out-Null
Copy-Item -LiteralPath $backup -Destination $saveDir -Recurse -Force
Write-Host "Original save backup restored. Current test saves were kept in $session\saves-after-test"
