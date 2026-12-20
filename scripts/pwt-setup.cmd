@echo off
rem Specialize pass of the build VM, as SYSTEM, started from the setup CD by
rem autounattend.xml. Copies the first-boot bootstrap next to SetupComplete.cmd,
rem keeps Windows from encrypting the disk by itself (Sysprep refuses an
rem encrypted volume), and enables the built-in Administrator for Packer.
setlocal
set "SRC=%~dp0"
set "DST=%SystemRoot%\Setup\Scripts"
if not exist "%DST%" mkdir "%DST%" || exit /b 1
copy /y "%SRC%SetupComplete-Build.cmd" "%DST%\SetupComplete.cmd" >nul || exit /b 1
copy /y "%SRC%Initialize-PackerBuild.ps1" "%DST%\" >nul || exit /b 1
copy /y "%SRC%Enable-BuiltinAdministrator.ps1" "%DST%\" >nul || exit /b 1
copy /y "%SRC%..\pwt-build.json" "%DST%\" >nul || exit /b 1
rem Files copied from a CD are read-only.
attrib -r "%DST%\*" >nul
reg add "HKLM\SYSTEM\CurrentControlSet\Control\BitLocker" /v PreventDeviceEncryption /t REG_DWORD /d 1 /f >nul || exit /b 1
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -File "%DST%\Enable-BuiltinAdministrator.ps1" >> "%DST%\Enable-BuiltinAdministrator.log" 2>&1 || exit /b 1
exit /b 0
