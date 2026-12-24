[CmdletBinding()]
param(
    [Parameter(Mandatory = $true)][string]$ConfigPath,
    [Parameter(Mandatory = $true)][string]$OutputDirectory
)

$ErrorActionPreference = "Stop"
$config = Get-Content -LiteralPath $ConfigPath -Raw | ConvertFrom-Json
New-Item -ItemType Directory -Force -Path $OutputDirectory | Out-Null

$paths = @()
if ($config.LogPaths) { $paths += @($config.LogPaths) }

foreach ($path in $paths) {
    if ([string]::IsNullOrWhiteSpace([string]$path)) { continue }
    $expanded = [Environment]::ExpandEnvironmentVariables([string]$path)
    if (-not (Test-Path -LiteralPath $expanded)) { continue }

    $item = Get-Item -LiteralPath $expanded -ErrorAction SilentlyContinue
    if ($null -eq $item) { continue }

    if ($item.PSIsContainer) {
        $target = Join-Path $OutputDirectory ("logs-" + $item.Name)
        Copy-Item -LiteralPath $item.FullName -Destination $target -Recurse -Force
    } else {
        Copy-Item -LiteralPath $item.FullName -Destination $OutputDirectory -Force
    }
}

$gameDir = Split-Path -Parent ([Environment]::ExpandEnvironmentVariables([string]$config.GameExe))
foreach ($name in @("log.txt", "crash.txt", "crash.log")) {
    $candidate = Join-Path $gameDir $name
    if (Test-Path -LiteralPath $candidate) {
        Copy-Item -LiteralPath $candidate -Destination $OutputDirectory -Force
    }
}

@{
    CollectedAt = (Get-Date).ToString("o")
    Computer = $env:COMPUTERNAME
    User = $env:USERNAME
    GameExe = $config.GameExe
} | ConvertTo-Json -Depth 4 | Set-Content -LiteralPath (Join-Path $OutputDirectory "session-info.json") -Encoding UTF8

Write-Host "Log collection complete: $OutputDirectory"
