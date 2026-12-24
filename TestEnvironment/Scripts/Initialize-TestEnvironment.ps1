[CmdletBinding()]
param()

$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $PSScriptRoot
$example = Join-Path $root "config.example.json"
$config = Join-Path $root "config.json"

if (Test-Path $config) {
    Write-Host "config.json already exists; leaving it unchanged." -ForegroundColor Yellow
    exit 0
}
if (-not (Test-Path $example)) {
    throw "Missing config.example.json: $example"
}

Copy-Item -LiteralPath $example -Destination $config
New-Item -ItemType Directory -Force -Path (Join-Path $root "Sessions") | Out-Null
Write-Host "Created $config"
Write-Host "Edit GameExe and verify SaveDirectory / LogPaths before running the game."
