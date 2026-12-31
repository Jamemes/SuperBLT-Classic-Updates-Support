[CmdletBinding()]
param(
    [string]$ConfigPath = (Join-Path $PSScriptRoot 'config.auto.json'),
    [string]$JobPath,
    [switch]$Watch
)
$ErrorActionPreference = 'Stop'
Set-StrictMode -Version 2
Add-Type -AssemblyName System.IO.Compression.FileSystem
$root = $PSScriptRoot
function Read-Json([string]$Path) {
    Get-Content -LiteralPath $Path -Raw | ConvertFrom-Json
}
function Save-Json($Value,[string]$Path) {
    [IO.File]::WriteAllText($Path,($Value | ConvertTo-Json -Depth 8),[Text.UTF8Encoding]::new($false))
}
function Full([string]$Path) {
    [IO.Path]::GetFullPath([Environment]::ExpandEnvironmentVariables($Path)).TrimEnd('\','/')
}
function Is-Within([string]$Child,[string]$Parent) {
    $Child.Equals($Parent,[StringComparison]::OrdinalIgnoreCase) -or
        $Child.StartsWith($Parent+[IO.Path]::DirectorySeparatorChar,[StringComparison]::OrdinalIgnoreCase)
}
function Assert-PlainPath([string]$Path) {
    $p = $Path
    while ($p) {
        if (Test-Path -LiteralPath $p) {
            $item=Get-Item -LiteralPath $p -Force
            if ($item.Attributes -band [IO.FileAttributes]::ReparsePoint) { throw "Reparse point refused: $p" }
        }
        $next=Split-Path -Parent $p
        if (-not $next -or $next -eq $p) { break }
        $p=$next
    }
}
function Validate-Job($job) {
    $allowed=@('id','profile','commit','scenario','sha256')
    foreach ($p in $job.PSObject.Properties.Name) { if ($p -notin $allowed) { throw "Unknown job field: $p" } }
    if ($job.id -cnotmatch '^[a-z0-9][a-z0-9-]{0,47}$') { throw 'Invalid job id' }
    if ($job.profile -cne 'original-pack-250') { throw 'Unknown profile' }
    if ($job.commit -cnotmatch '^[0-9a-f]{40}$') { throw 'Commit must be a full SHA' }
    if ($job.scenario -cnotmatch '^(menu|firestarter|framing_frame|nightclub)$') { throw 'Unknown scenario' }
    if ($job.PSObject.Properties['sha256'] -and $job.sha256 -cnotmatch '^[0-9a-f]{64}$') { throw 'Invalid SHA256' }
}
function Assert-Config($cfg) {
    Assert-PlainPath $root
    if ($cfg.SaveIsolationConfirmed -ne $true -or $env:USERNAME -ine $cfg.DedicatedWindowsUser -or
        $env:USERNAME -ieq $cfg.MainWindowsUser -or $cfg.DedicatedWindowsUser -ieq $cfg.MainWindowsUser) {
        throw 'Use a separate Windows test account, verify separate Steam saves/Steam Cloud, then explicitly confirm isolation in config.'
    }
    $test=Full $cfg.TestGameExe; $main=Full $cfg.MainGameExe
    if (-not (Test-Path -LiteralPath $test -PathType Leaf)) { throw 'Test game EXE missing' }
    if (-not (Test-Path -LiteralPath $main -PathType Leaf)) { throw 'Main game EXE must be identified to protect it' }
    if ([IO.Path]::GetFileName($test) -ine 'payday2_win64_release.exe') { throw 'Only current x64 PAYDAY 2 is supported in this profile' }
    $td=Split-Path -Parent $test; $md=Split-Path -Parent $main
    if ((Is-Within $td $md) -or (Is-Within $md $td)) { throw 'Test and main game must be separate directories' }
    if ((Is-Within $root $td) -or (Is-Within $root $md)) { throw 'Install runner outside both game directories' }
    Assert-PlainPath $test; Assert-PlainPath (Join-Path $td 'mods')
    if (-not (Test-Path -LiteralPath (Join-Path $td 'mods\base\mod.txt'))) { throw 'Install SuperBLT in test copy first' }
    if ($cfg.TimeoutSeconds -lt 30 -or $cfg.TimeoutSeconds -gt 900 -or $cfg.PollSeconds -lt 30 -or $cfg.PollSeconds -gt 3600) { throw 'Invalid timeout/poll values' }
}
function Expand-PinnedMod([string]$Zip,[string]$Destination) {
    $archive=[IO.Compression.ZipFile]::OpenRead($Zip)
    $prefix=$null; $seen=@{}; [long]$total=0
    try {
        foreach ($e in $archive.Entries) {
            $name=$e.FullName
            if ($name -match '[\\:]' -or $name.StartsWith('/') -or $name -match '(^|/)\.\.?(/|$)') { throw 'Unsafe archive path' }
            $segments=$name.Split('/')
            if ($segments.Count -lt 2) { throw 'Archive must have one enclosing directory' }
            if (-not $segments[0]) { throw 'Empty archive root' }
            if (-not $prefix) { $prefix=$segments[0] }
            if ($segments[0] -cne $prefix) { throw 'Multiple archive roots' }
            if ($name.EndsWith('/')) { continue }
            if (($e.ExternalAttributes -shr 16 -band 0xF000) -eq 0xA000) { throw 'Symlink refused' }
            $relative=($segments[1..($segments.Count-1)] -join '/')
            if ($relative -match '(^|/)(CON|PRN|AUX|NUL|COM[1-9]|LPT[1-9])(\.|/|$)' -or $relative -match '[<>"|?*]' -or $relative -match '[. ](/|$)') { throw 'Invalid Windows archive path' }
            $path=Full (Join-Path $Destination $relative)
            if (-not (Is-Within $path $Destination) -or $seen.ContainsKey($path)) { throw 'Archive collision or traversal' }
            $seen[$path]=$true; $total+=$e.Length
            if ($total -gt 536870912 -or $seen.Count -gt 20000) { throw 'Archive extraction limit exceeded' }
            New-Item -ItemType Directory -Force -Path (Split-Path -Parent $path) | Out-Null
            [IO.Compression.ZipFileExtensions]::ExtractToFile($e,$path,$false)
        }
    } finally { $archive.Dispose() }
    if (-not (Test-Path -LiteralPath (Join-Path $Destination 'mod.txt') -PathType Leaf)) { throw 'Missing mod.txt' }
}
function Get-GameCrashes([string]$GameDir) {
    $folders=@($GameDir,(Join-Path $env:LOCALAPPDATA 'PAYDAY 2'))
    foreach ($folder in $folders) {
        foreach ($name in @('crash.txt','crash.log','crashlog.txt')) {
            $p=Join-Path $folder $name
            if (Test-Path -LiteralPath $p -PathType Leaf) { Get-Item -LiteralPath $p }
        }
    }
}
function Get-Fingerprint($File) {
    [string]$File.LastWriteTimeUtc.Ticks+':'+[string]$File.Length+':'+(Get-FileHash -LiteralPath $File.FullName -Algorithm SHA256).Hash
}
function Assert-GhPrivate([string]$Repo) {
    if ($Repo -cnotmatch '^Jamemes/[A-Za-z0-9_.-]+$') { throw 'Queue must be a private repository owned by Jamemes' }
    $info=& gh api "repos/$Repo" 2>$null
    if ($LASTEXITCODE -ne 0) { throw 'GitHub CLI authentication/repository access failed' }
    $meta=($info -join "`n") | ConvertFrom-Json
    if ($meta.private -ne $true -or $meta.full_name -ine $Repo) { throw 'Refusing a public or mismatched queue/report repository' }
}
function Get-Queue([string]$Repo) {
    Assert-GhPrivate $Repo
    $json=& gh api "repos/$Repo/contents/queue.json" -H 'Accept: application/vnd.github.raw+json' 2>$null
    if ($LASTEXITCODE -ne 0) { return $null }
    ($json -join "`n") | ConvertFrom-Json
}
function Send-Report([string]$Repo,[string]$ReportPath,[string]$Id) {
    Assert-GhPrivate $Repo
    $endpoint="repos/$Repo/contents/reports/$Id.json"
    $body=@{message="Test result $Id";content=[Convert]::ToBase64String([IO.File]::ReadAllBytes($ReportPath))}
    # Idempotent: never overwrite a different report.
    $existing=& gh api $endpoint -H 'Accept: application/vnd.github.raw+json' 2>$null
    if ($LASTEXITCODE -eq 0) {
        $a=($existing -join "`n") | ConvertFrom-Json
        $b=Read-Json $ReportPath
        if ($a.id -ceq $b.id -and $a.nonce -ceq $b.nonce) { return }
        throw 'Report ID already used; refusing to overwrite'
    }
    $payload=$ReportPath+'.upload.json'
    Save-Json $body $payload
    try {
        & gh api --method PUT $endpoint --input $payload | Out-Null
        if ($LASTEXITCODE -ne 0) { throw 'Report upload failed; saved locally for retry' }
    } finally { Remove-Item -LiteralPath $payload -Force -ErrorAction SilentlyContinue }
}
function Assert-PinnedCommit([string]$Commit) {
    # Reject commits not reachable from the designated test branch.
    $comparison=Invoke-RestMethod -Uri "https://api.github.com/repos/Jamemes/Original-Pack/compare/$Commit...Update_2-250.1-Recreation" -Headers @{'User-Agent'='PD2-TestEnvironment';'Accept'='application/vnd.github+json'} -TimeoutSec 30
    if ($comparison.status -notin @('ahead','identical') -or $comparison.merge_base_commit.sha -cne $Commit) { throw 'Commit is not on the designated test branch' }
}
function Start-GameProcess([string]$Game,[string]$GameDir) {
    $psi=New-Object Diagnostics.ProcessStartInfo
    $psi.FileName=$Game; $psi.WorkingDirectory=$GameDir; $psi.UseShellExecute=$false
    foreach ($var in @('GH_TOKEN','GITHUB_TOKEN','GH_ENTERPRISE_TOKEN','GITHUB_ENTERPRISE_TOKEN')) { [void]$psi.EnvironmentVariables.Remove($var) }
    [Diagnostics.Process]::Start($psi)
}
function Run-Job($cfg,$job) {
    Validate-Job $job
    Assert-Config $cfg
    $game=Full $cfg.TestGameExe; $gameDir=Split-Path -Parent $game
    if (Get-Process -Name 'payday2_win64_release','payday2_win32_release','PAYDAY2' -ErrorAction SilentlyContinue) { throw 'PAYDAY 2 is already running; no deployment' }
    $session=Join-Path (Join-Path $root 'Sessions') $job.id
    Assert-PlainPath $session
    if (Test-Path -LiteralPath $session) {
        $prev=Join-Path $session 'report.json'
        if (Test-Path -LiteralPath $prev) {
            $saved=Read-Json $prev
            if ($saved.commit -cne $job.commit -or $saved.scenario -cne $job.scenario) { throw 'Job ID already used with different parameters' }
            return $prev
        }
        throw 'Unfinished session exists; inspect backups before retrying with a new ID'
    }
    New-Item -ItemType Directory -Path $session -Force | Out-Null
    Assert-PlainPath $session
    $nonce=[Guid]::NewGuid().ToString('N')
    $report=[ordered]@{id=$job.id;nonce=$nonce;profile=$job.profile;commit=$job.commit;scenario=$job.scenario;started=(Get-Date).ToUniversalTime().ToString('o');status='SETUP_ERROR';phases=@();exitCode=$null;crash=$false;restored=$false}
    $dest=Join-Path $gameDir 'mods\Original-Pack'
    $probe=Join-Path $gameDir 'mods\PD2TestProbe'
    # Keep all directory moves within the test game volume, outside mods.
    $backupRoot=Join-Path $gameDir '.pd2-test-backups'
    $pending=Join-Path $backupRoot 'pending.json'
    Assert-PlainPath $backupRoot
    if (Test-Path -LiteralPath $pending) { throw 'Unfinished session: inspect pending.json and recover before another run' }
    $gameBackup=Join-Path $backupRoot $job.id
    if (Test-Path -LiteralPath $gameBackup) { throw 'Existing game backup: choose another job ID' }
    $backup=Join-Path $gameBackup 'mod-before-test'
    $stage=Full (Join-Path $session 'staged-mod')
    $archive=Join-Path $session 'commit.zip'
    $moved=$false; $installed=$false; $probeInstalled=$false; $process=$null; $journal=$false
    $prior=@{}
    try {
        Assert-PlainPath $dest; Assert-PlainPath $probe
        if (Test-Path -LiteralPath $probe) { throw 'Existing test probe refused; inspect old session' }
        foreach ($f in @(Get-GameCrashes $gameDir)) { $prior[$f.FullName]=Get-Fingerprint $f }
        # Fixed repository mapping; no arbitrary remote URLs, commands, arguments or destinations.
        Assert-PinnedCommit $job.commit
        $url="https://codeload.github.com/Jamemes/Original-Pack/zip/$($job.commit)"
        Invoke-WebRequest -UseBasicParsing -Uri $url -OutFile $archive -TimeoutSec 120
        if ((Get-Item -LiteralPath $archive).Length -gt 268435456) { throw 'Download too large' }
        $hash=(Get-FileHash -LiteralPath $archive -Algorithm SHA256).Hash.ToLowerInvariant()
        if ($job.PSObject.Properties['sha256'] -and $hash -cne $job.sha256) { throw 'Archive hash mismatch' }
        $report.archiveSha256=$hash
        New-Item -ItemType Directory -Path $stage | Out-Null
        Expand-PinnedMod $archive $stage
        $report.version=[string](Read-Json (Join-Path $stage 'mod.txt')).version
        # Refuse any auto-updater for test mod, including accidentally selected release builds.
        $manifest=Read-Json (Join-Path $stage 'mod.txt')
        if ($manifest.PSObject.Properties['updates'] -and @($manifest.updates).Count -gt 0) { throw 'Build enables auto-updates; only isolated test commits allowed' }
        New-Item -ItemType Directory -Path $gameBackup -Force | Out-Null
        Save-Json @{id=$job.id;nonce=$nonce;backupDirectory=$gameBackup;hadMod=(Test-Path -LiteralPath $dest)} $pending
        $journal=$true
        if (Test-Path -LiteralPath $dest) { Move-Item -LiteralPath $dest -Destination $backup; $moved=$true }
        $installed=$true
        Copy-Item -LiteralPath $stage -Destination $dest -Recurse
        $probeInstalled=$true
        Copy-Item -LiteralPath (Join-Path $root 'Probe') -Destination $probe -Recurse
        @($nonce,$job.scenario) | Set-Content -LiteralPath (Join-Path $probe 'job.txt') -Encoding ASCII
        $report.status='NO_MARKER'
        $process=Start-GameProcess $game $gameDir
        $watch=[Diagnostics.Stopwatch]::StartNew()
        while (-not $process.HasExited -and $watch.Elapsed.TotalSeconds -lt $cfg.TimeoutSeconds) {
            Start-Sleep -Seconds 1; $process.Refresh()
        }
        if (-not $process.HasExited) {
            $report.status='TIMEOUT'
            [void]$process.CloseMainWindow()
            if (-not $process.WaitForExit(10000)) { $process.Kill(); $process.WaitForExit() }
        }
        $report.exitCode=$process.ExitCode
        $eventPath=Join-Path $probe 'events.txt'
        if (Test-Path -LiteralPath $eventPath) {
            $raw=@(Get-Content -LiteralPath $eventPath)
            Copy-Item -LiteralPath $eventPath -Destination (Join-Path $session 'events.txt')
            $report.phases=@($raw | Where-Object { $_ -cmatch "^$nonce\|(TITLE|MENU|START_JOB|JOB_UNAVAILABLE|SESSION_BUSY|WAITING_STATE|BRIEFING|PASS)$" } | ForEach-Object { ($_ -split '\|')[1] })
        }
        $i=0
        foreach ($f in @(Get-GameCrashes $gameDir)) {
            if (-not $prior.ContainsKey($f.FullName) -or $prior[$f.FullName] -ne (Get-Fingerprint $f)) {
                $report.crash=$true; $i++
                Copy-Item -LiteralPath $f.FullName -Destination (Join-Path $session "crash-$i.txt")
                if ($cfg.UploadCrashExcerpt -eq $true) {
                    # Only the Lua error/stack portion, not system, account or chat data.
                    $excerpt=(Get-Content -LiteralPath $f.FullName -TotalCount 70) -join "`n"
                    $excerpt=($excerpt -split '(?im)^-+\s*$|^System information:')[0]
                    $excerpt=$excerpt.Replace($env:USERPROFILE,'<USERPROFILE>').Replace($gameDir,'<GAME>')
                    $excerpt=$excerpt -replace '(?i)C:\\Users\\[^\\\s]+','<USER>' -replace '\b7656119\d{10}\b','<STEAMID>'
                    $report.crashExcerpt=$excerpt.Substring(0,[Math]::Min(8000,$excerpt.Length))
                }
            }
        }
        # BLT files are local-only; copy only newly written files, bounded.
        $logs=Join-Path $gameDir 'mods\logs'
        if (Test-Path -LiteralPath $logs) {
            $logDest=Join-Path $session 'BLT'; New-Item -ItemType Directory -Path $logDest | Out-Null
            Get-ChildItem -LiteralPath $logs -File | Where-Object {$_.LastWriteTimeUtc -ge [datetime]$report.started -and $_.Length -le 16777216} | Select-Object -First 20 | Copy-Item -Destination $logDest
        }
        if ($report.crash -or ($report.exitCode -ne 0 -and $report.status -ne 'TIMEOUT')) { $report.status='CRASH_OR_ERROR' }
        elseif ($report.status -ne 'TIMEOUT' -and 'PASS' -cin $report.phases -and 'MENU' -cin $report.phases -and
            ($job.scenario -ceq 'menu' -or ('WAITING_STATE' -cin $report.phases -and 'BRIEFING' -cin $report.phases))) { $report.status='PASS' }
    } catch {
        Write-Warning $_.Exception.Message
        $report.failure='Runner or setup error; see local console'
        $report.status='SETUP_ERROR'
    } finally {
        try {
            if ($process -and -not $process.HasExited) { $process.Kill(); $process.WaitForExit() }
            if ($probeInstalled -and (Test-Path -LiteralPath $probe)) { Move-Item -LiteralPath $probe -Destination (Join-Path $gameBackup 'probe-after-test') }
            if ($installed -and (Test-Path -LiteralPath $dest)) { Move-Item -LiteralPath $dest -Destination (Join-Path $gameBackup 'mod-after-test') }
            if ($moved) { Move-Item -LiteralPath $backup -Destination $dest }
            if ($journal) { Remove-Item -LiteralPath $pending -Force }; $report.restored=$true
        } catch {
            $report.status='RESTORE_ERROR'; Write-Warning "Restore incomplete; inspect $session before another run."
        }
        $report.finished=(Get-Date).ToUniversalTime().ToString('o')
        $reportPath=Join-Path $session 'report.json'
        Save-Json $report $reportPath
    }
    return $reportPath
}
if ($MyInvocation.InvocationName -eq '.') { return }
$cfg=Read-Json $ConfigPath
Assert-Config $cfg
if ([bool]$Watch -eq [bool]$JobPath) { throw 'Choose -JobPath (one local job) OR -Watch (private queue)' }
# One worker in this runner directory. No background services, tasks or ports.
$lockPath=Join-Path $root 'worker.lock'
$lock=[IO.File]::Open($lockPath,[IO.FileMode]::OpenOrCreate,[IO.FileAccess]::ReadWrite,[IO.FileShare]::None)
try {
    if ($Watch) {
        if (-not $cfg.QueueRepository) { throw 'Set private QueueRepository before enabling Watch' }
        Write-Host 'Watching private queue. Ctrl+C stops polling.'
        while ($true) {
            try {
                $job=Get-Queue $cfg.QueueRepository
                if ($job) {
                    $p=Run-Job $cfg $job
                    Send-Report $cfg.QueueRepository $p $job.id
                    if ((Read-Json $p).status -eq 'RESTORE_ERROR') { throw 'Restore incomplete; stop worker' }
                }
            } catch { Write-Warning $_.Exception.Message; if ($_.Exception.Message -match 'Restore incomplete|Unfinished session') { break } }
            Start-Sleep -Seconds $cfg.PollSeconds
        }
    } else {
        $path=Run-Job $cfg (Read-Json $JobPath)
        Write-Host "Report: $path"
        Get-Content -LiteralPath $path
    }
} finally { $lock.Dispose() }
