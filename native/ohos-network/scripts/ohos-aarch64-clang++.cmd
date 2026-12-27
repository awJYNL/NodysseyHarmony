@echo off
"D:\harmony\DevEcoStudio\sdk\default\openharmony\native\llvm\bin\clang++.exe" --target=aarch64-linux-ohos --sysroot="D:\harmony\DevEcoStudio\sdk\default\openharmony\native\sysroot" -D__MUSL__ %*
