# Install + launch + capture hilog + screenshot from the tablet.
# The device serial is NOT hardcoded: set $env:NM_HDC_TARGET to pick a device, or leave it
# empty to use the first device reported by `hdc list targets`.
param(
    [int]$WaitSec = 6,
    [switch]$NoInstall,
    [switch]$NoShot,
    [string]$LogName = "nm_run.log"
)

$ErrorActionPreference = "Continue"
$hdc = "C:\Program Files\Huawei\DevEco Studio\sdk\default\openharmony\toolchains\hdc.exe"
$dev = $env:NM_HDC_TARGET
$bundle = "com.abrah.nightmare"
$hap = Join-Path $PSScriptRoot "out\entry-default-signed.hap"
$log = Join-Path $env:TEMP $LogName
$shot = Join-Path $PSScriptRoot "out\shot.jpeg"

# Windows reserves dynamic port ranges (on this PC 8692-8791), which includes hdc's
# default 8710: the hdc server then dies with "uv_tcp_bind -4092 permission denied".
# Serve on a free port instead and point the client at it.
$env:OHOS_HDC_SERVER_PORT = "33017"
$targets = & $hdc list targets 2>$null
if (-not $targets) {
    & $hdc start 2>&1 | Out-Null
    Start-Sleep -Seconds 2
    $targets = & $hdc list targets 2>$null
}
if (-not $targets) {
    Write-Output "[fatal] no device on hdc (server port $env:OHOS_HDC_SERVER_PORT); check USB debugging authorization and that the tablet is unlocked"
    exit 1
}
if (-not $dev) {
    $dev = ($targets | Where-Object { $_ -and $_.Trim().Length -gt 0 } | Select-Object -First 1)
}
if (-not $dev) {
    Write-Output "[fatal] could not pick a device from hdc list targets; set env:NM_HDC_TARGET"
    exit 1
}
Write-Output "[device] $dev  (set env:NM_HDC_TARGET to choose another)"

if (-not $NoInstall) {
    & $hdc -t $dev install -r $hap 2>&1 | Select-Object -Last 1
}
& $hdc -t $dev shell "aa force-stop $bundle" 2>&1 | Out-Null
& $hdc -t $dev shell "hilog -r" 2>&1 | Out-Null
Start-Sleep -Milliseconds 400

$job = Start-Job -ScriptBlock {
    param($h, $d, $f)
    & $h -t $d shell "hilog" 2>&1 | Out-File -Encoding utf8 $f
} -ArgumentList $hdc, $dev, $log
Start-Sleep -Seconds 2

& $hdc -t $dev shell "aa start -a EntryAbility -b $bundle" 2>&1 | Select-Object -Last 1
Start-Sleep -Seconds $WaitSec

if (-not $NoShot) {
    & $hdc -t $dev shell "snapshot_display -f /data/local/tmp/nm.jpeg" 2>&1 | Out-Null
    & $hdc -t $dev file recv /data/local/tmp/nm.jpeg $shot 2>&1 | Out-Null
    if (Test-Path $shot) { Write-Output ("[shot] {0}  {1:N0} bytes" -f $shot, (Get-Item $shot).Length) }
}

Stop-Job $job
Remove-Job $job -Force

$lines = Select-String -Path $log -Pattern "Nightmare|nightmare|Ace|jsapp|error|Error" | ForEach-Object { $_.Line }
$lines | Select-Object -Last 40
Write-Output "==== log: $log ===="
