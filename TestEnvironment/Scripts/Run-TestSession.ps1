[CmdletBinding()]
param(
    [switch]$SkipSaveBackup
)

$ErrorActionPreference = "Stop"
$root = Split-Path -Parent $PSScriptRoot
$configPath = Join-Path $root "config.json"
if (-not (Test-Path $configPath)) {
    throw "config.json not found. Run Scripts/Initialize-TestEnvironment.ps1 first."
}

$config = Get-Content -LiteralPath $configPath -Raw | ConvertFrom-Json
$gameExe = [Environment]::ExpandEnvironmentVariables([string]$config.GameExe)
if ([string]::IsNullOrWhiteSpace($gameExe) -or -not (Test-Path -LiteralPath $gameExe)) {
    throw "PAYDAY2.exe not found. Set GameExe in $configPath"
}

$gameName = [IO.Path]::GetFileNameWithoutExtension($gameExe)
if (Get-Process -Name $gameName -ErrorAction SilentlyContinue) {
    throw "$gameName is already running. Close it before starting a test session."
}

$sessionId = Get-Date -Format "yyyyMMdd-HHmmss"
$sessionDir = Join-Path (Join-Path $root "Sessions") $sessionId
New-Item -ItemType Directory -Force -Path $sessionDir | Out-Null

if (-not $SkipSaveBackup -and -not [string]::IsNullOrWhiteSpace([string]$config.SaveDirectory)) {
    $saveDir = [Environment]::ExpandEnvironmentVariables([string]$config.SaveDirectory)
    if (Test-Path -LiteralPath $saveDir) {
        $saveBackup = Join-Path $sessionDir "saves-before-test"
        Copy-Item -LiteralPath $saveDir -Destination $saveBackup -Recurse -Force
        Write-Host "Save backup created: $saveBackup"
    } else {
        Write-Warning "SaveDirectory does not exist; no save backup was made: $saveDir"
    }
}

if ($config.DeployMod -eq $true) {
    $source = [Environment]::ExpandEnvironmentVariables([string]$config.ModSourcePath)
    $destination = [Environment]::ExpandEnvironmentVariables([string]$config.ModDestinationPath)
    if ([string]::IsNullOrWhiteSpace($source) -or -not (Test-Path -LiteralPath $source)) {
        throw "DeployMod is enabled but ModSourcePath is invalid."
    }
    if ([string]::IsNullOrWhiteSpace($destination)) {
        throw "DeployMod is enabled but ModDestinationPath is empty."
    }

    $modsRoot = Join-Path (Split-Path -Parent $gameExe) "mods"
    $fullDestination = [IO.Path]::GetFullPath($destination).TrimEnd([IO.Path]::DirectorySeparatorChar)
    $fullModsRoot = [IO.Path]::GetFullPath($modsRoot).TrimEnd([IO.Path]::DirectorySeparatorChar)
    $allowedPrefix = $fullModsRoot + [IO.Path]::DirectorySeparatorChar
    if (-not $fullDestination.StartsWith($allowedPrefix, [StringComparison]::OrdinalIgnoreCase)) {
        throw "ModDestinationPath must be a child directory of the game's mods directory: $modsRoot"
    }

    if (Test-Path -LiteralPath $fullDestination) {
        $backupName = "mod-backup-" + (Split-Path -Leaf $fullDestination)
        $backupPath = Join-Path $sessionDir $backupName
        Copy-Item -LiteralPath $fullDestination -Destination $backupPath -Recurse -Force
        Write-Host "Existing mod backed up (original left in place): $backupPath"
    }
    New-Item -ItemType Directory -Force -Path (Split-Path -Parent $fullDestination) | Out-Null
    Copy-Item -LiteralPath $source -Destination $fullDestination -Recurse -Force
}

$arguments = @()
if ($config.ExtraProcessArguments) { $arguments = @($config.ExtraProcessArguments) }

@{
    SessionId = $sessionId
    StartedAt = (Get-Date).ToString("o")
    GameExe = $gameExe
    Arguments = $arguments
    SaveBackupMade = (Test-Path (Join-Path $sessionDir "saves-before-test"))
    ModDeploymentEnabled = ($config.DeployMod -eq $true)
} | ConvertTo-Json -Depth 5 | Set-Content -LiteralPath (Join-Path $sessionDir "run.json") -Encoding UTF8

Write-Host "Launching $gameExe"
Write-Host "Session: $sessionDir"
$process = Start-Process -FilePath $gameExe -ArgumentList $arguments -PassThru
Write-Host "Game started (PID $($process.Id)). Close the game normally after completing the manual test."
$process.WaitForExit()

@{
    ExitedAt = (Get-Date).ToString("o")
    ExitCode = $process.ExitCode
    ProcessId = $process.Id
} | ConvertTo-Json | Set-Content -LiteralPath (Join-Path $sessionDir "exit.json") -Encoding UTF8

& (Join-Path $PSScriptRoot "Collect-Logs.ps1") -ConfigPath $configPath -OutputDirectory (Join-Path $sessionDir "Logs")
Write-Host "Session finished. Exit code: $($process.ExitCode)"
Write-Host "Results: $sessionDir"
