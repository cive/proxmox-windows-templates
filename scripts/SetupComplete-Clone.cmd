@echo off
rem Windows Setup runs this as SYSTEM once OOBE of a clone is done.
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -File "%SystemRoot%\Setup\Scripts\Initialize-Clone.ps1" >> "%SystemRoot%\Setup\Scripts\Initialize-Clone.log" 2>&1
