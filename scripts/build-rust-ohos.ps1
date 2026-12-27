$ErrorActionPreference = "Stop"

$crateDir = "D:\harmony\NodysseyHarmony\native\ohos-network"
$ndkRoot = "D:\harmony\DevEcoStudio\sdk\default\openharmony\native"
$cmakeBin = "$ndkRoot\build-tools\cmake\bin"
$llvmBin = "$ndkRoot\llvm\bin"
$ccWrapper = "$crateDir\scripts\ohos-aarch64-clang.cmd"
$cxxWrapper = "$crateDir\scripts\ohos-aarch64-clang++.cmd"
$arExe = "$llvmBin\llvm-ar.exe"
$ranlibExe = "$llvmBin\llvm-ranlib.exe"

$env:Path = "D:\.cargo\bin;$cmakeBin;$llvmBin;" + $env:Path
$env:CC_aarch64_unknown_linux_ohos = $ccWrapper
$env:CXX_aarch64_unknown_linux_ohos = $cxxWrapper
$env:AR_aarch64_unknown_linux_ohos = $arExe
$env:RANLIB_aarch64_unknown_linux_ohos = $ranlibExe
$env:CARGO_TARGET_AARCH64_UNKNOWN_LINUX_OHOS_LINKER = $ccWrapper
$env:CARGO_TARGET_AARCH64_UNKNOWN_LINUX_OHOS_AR = $arExe
$env:CMAKE_GENERATOR = "Ninja"
$env:CMAKE_TOOLCHAIN_FILE_aarch64_unknown_linux_ohos = "$ndkRoot\build\cmake\ohos.toolchain.cmake"
$env:OHOS_ARCH = "arm64-v8a"
$env:AWS_LC_SYS_CMAKE_BUILDER = "1"
$env:AWS_LC_SYS_NO_JITTER_ENTROPY = "1"

Push-Location $crateDir
try {
  Write-Host "[1/2] Building nodyssey-network for aarch64-unknown-linux-ohos (release)..."
  cargo build --release --target aarch64-unknown-linux-ohos
  if ($LASTEXITCODE -ne 0) {
    throw "cargo build failed with exit code $LASTEXITCODE"
  }

  $srcLib = "$crateDir\target\aarch64-unknown-linux-ohos\release\libnodyssey_network.a"
  $dstDir = "D:\harmony\NodysseyHarmony\entry\src\main\cpp\prebuilt\arm64-v8a"
  New-Item -ItemType Directory -Force -Path $dstDir | Out-Null
  Copy-Item -Force $srcLib "$dstDir\libnodyssey_network.a"

  $hdrDst = "D:\harmony\NodysseyHarmony\entry\src\main\cpp\include"
  New-Item -ItemType Directory -Force -Path $hdrDst | Out-Null
  Copy-Item -Force "$crateDir\include\nodyssey_network.h" "$hdrDst\nodyssey_network.h"

  Write-Host "[2/2] Done! Static lib copied to $dstDir\libnodyssey_network.a"
  Get-Item "$dstDir\libnodyssey_network.a" | Format-Table FullName, Length, LastWriteTime
} finally {
  Pop-Location
}
