$ErrorActionPreference = "Stop"
$env:DEVECO_SDK_HOME = "D:\harmony\DevEcoStudio\sdk"
$env:JAVA_HOME = "D:\harmony\DevEcoStudio\jbr"
$env:PATH = "D:\harmony\DevEcoStudio\tools\node;D:\harmony\DevEcoStudio\tools\ohpm\bin;D:\harmony\DevEcoStudio\tools\hvigor\bin;D:\harmony\DevEcoStudio\sdk\default\openharmony\toolchains;" + $env:PATH

Set-Location "D:\harmony\NodysseyHarmony"
if (Test-Path "build-profile.local.json5") {
  Copy-Item "build-profile.local.json5" "build-profile.json5" -Force
}

Write-Host "[1/3] Building HAP..." -ForegroundColor Cyan
hvigorw assembleHap --mode module -p module=entry@default -p product=default -p buildMode=debug -p requiredDeviceType=default --no-daemon

$signedHap = "entry\build\default\outputs\default\entry-default-signed.hap"
if (-not (Test-Path $signedHap)) {
  throw "Signed HAP not found at $signedHap. Configure Signing Configs in DevEco Studio (or build-profile.local.json5) first."
}

Write-Host "[2/3] Installing to connected HarmonyOS device..." -ForegroundColor Cyan
hdc install -r $signedHap

Write-Host "[3/3] Launching Nodyssey..." -ForegroundColor Cyan
hdc shell aa start -a EntryAbility -b com.nodyssey.harmony
Write-Host "Done!" -ForegroundColor Green
