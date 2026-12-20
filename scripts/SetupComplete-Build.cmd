@echo off
rem Windows Setup runs this as SYSTEM once OOBE of the build VM is done.
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -File "%SystemRoot%\Setup\Scripts\Initialize-PackerBuild.ps1" >> "%SystemRoot%\Setup\Scripts\Initialize-PackerBuild.log" 2>&1
