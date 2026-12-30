$ErrorActionPreference = 'Stop'
$root = $PSScriptRoot
function Invoke-Checked([string] $command, [string[]] $arguments) {
    & $command @arguments
    if ($LASTEXITCODE -ne 0) { throw "$command failed (exit $LASTEXITCODE)" }
}
$source = Join-Path $root "_source"
$build = Join-Path $root "_build"
$dist = Join-Path $root "dist"
Invoke-Checked python @("$root/prepare.py", $source)
Invoke-Checked cmake @("-S", $source, "-B", $build, "-G", "Visual Studio 17 2022", "-A", "Win32", "-DCURL_USE_LIBPSL:BOOL=OFF", "-DCURL_USE_LIBSSH2:BOOL=OFF", "-DCURL_USE_LIBSSH:BOOL=OFF", "-DCMAKE_POLICY_VERSION_MINIMUM=3.5")
Invoke-Checked cmake @("--build", $build, "--config", "Release", "--target", "WSOCK32", "--parallel", "4")
$dll = Join-Path $build "Release/WSOCK32.dll"
if (!(Test-Path $dll)) { throw "Expected WSOCK32.dll not found" }
Invoke-Checked python @("$root/verify_pe.py", $dll)
New-Item -ItemType Directory -Force $dist | Out-Null
Copy-Item $dll "$dist/WSOCK32.dll" -Force
Copy-Item "$root/README.md" "$dist/README.md" -Force
Copy-Item "$root/LICENSE-GPL-3.0.txt" "$dist/LICENSE-GPL-3.0.txt" -Force
Copy-Item "$root/LICENSE-BLT-MIT.md" "$dist/LICENSE-BLT-MIT.md" -Force
Get-FileHash "$dist/WSOCK32.dll" -Algorithm SHA256 | Format-List
