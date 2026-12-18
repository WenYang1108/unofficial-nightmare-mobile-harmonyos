# Build script for the Nightmare HarmonyOS HAP.
#
# Two-stage build: hvigor compiles ArkTS and packs the HAP (its own SignHap step fails
# because the DevEco-generated debug certificate for this machine expired on 2026-11-14),
# then this script signs the unsigned HAP with a fresh debug identity:
#   - profile : signing\com_abrah_nightmare.p7b  (issued 2026-12-13, valid to 2027-12-12,
#               belongs to bundle com.abrah.nightmare and this tablet's UDID)
#   - cert/key: signing\xiaobai-cert.cer + signing\xiaobai.p12 (alias xiaobai, pwd xiaobai123)
# If the certificate ever expires again, re-issue the profile with
# H:\dsh-work\hw_profile.py (Huawei AGC debug-provision API) and drop the new files here.
param(
    [switch]$SkipBuild,
    [switch]$Release
)

$ErrorActionPreference = "Stop"

$src = $PSScriptRoot
$env:DEVECO_SDK_HOME = "C:\Program Files\Huawei\DevEco Studio\sdk"
$env:NODE_HOME       = "C:\Program Files\Huawei\DevEco Studio\tools\node"
$env:JAVA_HOME       = "C:\Program Files\Huawei\DevEco Studio\jbr"
$env:PATH            = "$env:JAVA_HOME\bin;$env:PATH"

$buildMode = if ($Release) { "release" } else { "debug" }
$signDir = Join-Path $src "signing"
$signTool = "C:\Program Files\Huawei\DevEco Studio\sdk\default\openharmony\toolchains\lib\hap-sign-tool.jar"
$pwdPlain = "xiaobai123"

$code = 0
if (-not $SkipBuild) {
    $stamp = Get-Date -Format "yyyyMMdd-HHmmss"
    $log = Join-Path $src "build-$stamp.log"
    $hvigor = "C:\Program Files\Huawei\DevEco Studio\tools\hvigor\bin\hvigorw.bat"
    $hargs = "--mode module -p product=default -p buildMode=$buildMode assembleHap --no-daemon"

    $old = $ErrorActionPreference
    $ErrorActionPreference = "Continue"
    Push-Location $src
    & cmd /c "`"$hvigor`" $hargs > `"$log`" 2>&1"
    $code = $LASTEXITCODE
    Pop-Location
    $ErrorActionPreference = $old

    if (Test-Path $log) {
        $errs = Select-String -Path $log -Pattern "ERROR:|error:" | Where-Object { $_.Line -notmatch "SignHap|Tools execution failed|Certificate format" }
        if ($errs) { $errs | ForEach-Object { $_.Line } | Select-Object -First 40 }
        if (-not (Test-Path "$src\entry\build\default\outputs\default")) { Get-Content $log -Tail 40 }
    }
}

$outDir = "$src\entry\build\default\outputs\default"
$unsigned = "$outDir\entry-default-unsigned.hap"
if (-not (Test-Path $unsigned)) {
    Write-Output "[fatal] no unsigned hap at $unsigned"
    exit 1
}

New-Item -ItemType Directory -Force -Path "$src\out" | Out-Null
$signed = "$src\out\entry-default-signed.hap"
& "$env:JAVA_HOME\bin\java.exe" -jar $signTool sign-app -mode localSign -keyAlias xiaobai `
    -keyPwd $pwdPlain -appCertFile "$signDir\xiaobai-cert.cer" -profileFile "$signDir\com_abrah_nightmare.p7b" `
    -inFile $unsigned -signAlg SHA256withECDSA -keystoreFile "$signDir\xiaobai.p12" `
    -keystorePwd $pwdPlain -outFile $signed -compatibleVersion 26 -signCode 1 2>&1 |
    Select-String -Pattern "sign-app success|ERROR|Error Message" | ForEach-Object { $_.Line }

if (Test-Path $signed) {
    Write-Output ("[hap] {0}  {1:N0} bytes" -f $signed, (Get-Item $signed).Length)
    exit 0
}
Write-Output "[fatal] signing failed"
exit 1
