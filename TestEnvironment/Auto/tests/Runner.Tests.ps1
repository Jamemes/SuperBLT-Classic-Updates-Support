# Runs without Steam/Windows using mocked game and download entry points.
$ErrorActionPreference='Stop'
. (Join-Path $PSScriptRoot '../Runner.ps1')
$work=Join-Path ([IO.Path]::GetTempPath()) ('pd2-runner-test-'+[guid]::NewGuid().ToString('N'))
New-Item -ItemType Directory -Path $work | Out-Null
$root=Join-Path $work 'runner'
New-Item -ItemType Directory -Path $root | Out-Null
Copy-Item -LiteralPath (Join-Path $PSScriptRoot '../Probe') -Destination (Join-Path $root 'Probe') -Recurse
function Check($ok,[string]$msg) { if (-not $ok) { throw $msg } }
function Reject([scriptblock]$f) { $failed=$false;try { & $f } catch { $failed=$true }; Check $failed 'Expected rejection' }
$job=[pscustomobject]@{id='demo-1';profile='original-pack-250';commit=('a'*40);scenario='firestarter'}
Validate-Job $job
Reject { Validate-Job ([pscustomobject]@{id='../escape';profile='original-pack-250';commit=('a'*40);scenario='menu'}) }
Reject { Validate-Job ([pscustomobject]@{id='valid';profile='original-pack-250';commit=('a'*40);scenario='menu';command='anything'}) }
Reject { Validate-Job ([pscustomobject]@{id='valid';profile='original-pack-250';commit='main';scenario='menu'}) }
function Make-Zip([string]$path,[string[]]$names) {
    $z=[IO.Compression.ZipFile]::Open($path,[IO.Compression.ZipArchiveMode]::Create)
    try {
        foreach ($n in $names) {
            $e=$z.CreateEntry($n)
            $w=[IO.StreamWriter]::new($e.Open());$w.Write('{"version":"test"}');$w.Dispose()
        }
    } finally {$z.Dispose()}
}
$zip=Join-Path $work 'fixture.zip'
Make-Zip $zip @('Original-Pack-sha/mod.txt','Original-Pack-sha/hooks/test.lua')
$bad=Join-Path $work 'bad.zip';Make-Zip $bad @('Original-Pack-sha/mod.txt','Original-Pack-sha/../outside')
$bad2=Join-Path $work 'bad2.zip';Make-Zip $bad2 @('Original-Pack-sha/mod.txt','Original-Pack-sha/MOD.TXT')
$stage=Join-Path $work 'stage';New-Item -ItemType Directory $stage | Out-Null
Expand-PinnedMod $zip $stage
Check (Test-Path (Join-Path $stage 'mod.txt')) 'Extraction failed'
Reject { Expand-PinnedMod $bad (Join-Path $work 'badstage') }
Reject { Expand-PinnedMod $bad2 (Join-Path $work 'badstage2') }
$game=Join-Path $work 'game';$main=Join-Path $work 'main';$env:LOCALAPPDATA=Join-Path $work 'appdata'
$env:USERNAME='PD2Test'
foreach ($dir in @($game,$main,$env:LOCALAPPDATA,(Join-Path $game 'mods/base'),(Join-Path $game 'mods/Original-Pack'))) { New-Item -ItemType Directory -Path $dir -Force | Out-Null }
foreach ($exe in @((Join-Path $game 'payday2_win64_release.exe'),(Join-Path $main 'payday2_win64_release.exe'))) { Set-Content -LiteralPath $exe 'fixture' }
Set-Content -LiteralPath (Join-Path $game 'mods/base/mod.txt') '{}'
Set-Content -LiteralPath (Join-Path $game 'mods/Original-Pack/old.txt') 'old'
$cfg=[pscustomobject]@{TestGameExe=(Join-Path $game 'payday2_win64_release.exe');MainGameExe=(Join-Path $main 'payday2_win64_release.exe');DedicatedWindowsUser='PD2Test';MainWindowsUser='Main';SaveIsolationConfirmed=$true;QueueRepository='';UploadCrashExcerpt=$false;PollSeconds=60;TimeoutSeconds=30}
Assert-Config $cfg
$cfg.SaveIsolationConfirmed=$false
Reject { Assert-Config $cfg }
$cfg.SaveIsolationConfirmed=$true
$cfg.MainGameExe=$cfg.TestGameExe
Reject { Assert-Config $cfg }
$cfg.MainGameExe=Join-Path $main 'payday2_win64_release.exe'
function Assert-PinnedCommit([string]$Commit) {}
function Invoke-WebRequest { param($Uri,$OutFile,$TimeoutSec,[switch]$UseBasicParsing) Copy-Item -LiteralPath $zip -Destination $OutFile }
$script:mode='pass'
function Start-GameProcess([string]$Game,[string]$GameDir) {
    $probe=Join-Path $GameDir 'mods/PD2TestProbe'
    $nonce=(Get-Content -LiteralPath (Join-Path $probe 'job.txt'))[0]
    Check (Test-Path (Join-Path $GameDir 'mods/Original-Pack/mod.txt')) 'Staging missing'
    if ($script:mode -eq 'pass') { @('MENU','START_JOB','WAITING_STATE','BRIEFING','PASS') | ForEach-Object { "$nonce|$_" } | Set-Content (Join-Path $probe 'events.txt') }
    if ($script:mode -eq 'crash') { Set-Content (Join-Path $GameDir 'crash.txt') 'new crash' }
    [pscustomobject]@{HasExited=$true;ExitCode=0}
}
Set-Content (Join-Path $game 'crash.txt') 'old crash (must not count)'
$p=Run-Job $cfg $job
$r=Read-Json $p
Check ($r.status -eq 'PASS' -and $r.restored -and -not $r.crash) 'Expected fresh PASS'
Check (Test-Path (Join-Path $game 'mods/Original-Pack/old.txt')) 'Original mod not restored'
Check (-not (Test-Path (Join-Path $game 'mods/PD2TestProbe'))) 'Probe not removed'
Check ((Run-Job $cfg $job) -eq $p) 'Idempotent queue should reuse report'
$job.id='demo-2';$script:mode='crash'
$r=Read-Json (Run-Job $cfg $job)
Check ($r.status -eq 'CRASH_OR_ERROR' -and $r.crash -and $r.restored) 'New crash not detected'
$job.id='demo-3';$script:mode='early'
$r=Read-Json (Run-Job $cfg $job)
Check ($r.status -eq 'NO_MARKER' -and -not $r.crash -and $r.restored) 'Early normal exit must not pass'
Write-Host 'PASS: job allowlist, ZIP safety, isolated paths, stale crash rejection, PASS/crash/no-marker, rollback and idempotence.'
# Mock gh API: enforce private repository before read/write and idempotent delivery.
$script:private=$false
$script:remote=$null
function gh {
    $global:LASTEXITCODE=0
    $argsList=@($args)
    if ($argsList -contains 'repos/Jamemes/PD2-TestQueue') {
        return (@{private=$script:private;full_name='Jamemes/PD2-TestQueue'} | ConvertTo-Json -Compress)
    }
    if ($argsList -contains 'repos/Jamemes/PD2-TestQueue/contents/queue.json') {
        return ($job | ConvertTo-Json -Compress)
    }
    if ($argsList -contains '--method') {
        $i=[array]::IndexOf($argsList,'--input')
        $payload=Read-Json $argsList[$i+1]
        $script:remote=[Text.Encoding]::UTF8.GetString([Convert]::FromBase64String($payload.content))
        return '{}'
    }
    if ($script:remote) { return $script:remote }
    $global:LASTEXITCODE=1
}
Reject { Get-Queue 'Jamemes/PD2-TestQueue' }
$script:private=$true
Check ((Get-Queue 'Jamemes/PD2-TestQueue').id -eq $job.id) 'Queue read failed'
Send-Report 'Jamemes/PD2-TestQueue' $p 'demo-1'
Check (($script:remote | ConvertFrom-Json).id -eq 'demo-1') 'Report upload failed'
Send-Report 'Jamemes/PD2-TestQueue' $p 'demo-1'
Reject { Send-Report 'Jamemes/PD2-TestQueue' (Join-Path $root 'Sessions/demo-2/report.json') 'demo-1' }
Write-Host 'PASS: private queue/report round trip and report collision rejection (mock GitHub CLI).'
