@echo off
rem Windows Setup runs this as SYSTEM once OOBE of the build VM is done.
rem On client editions OOBE may disable the built-in Administrator again after
rem the answer file creates the client OOBE account (Microsoft documents that
rem it is disabled once a user account exists after OOBE). Packer logs on with
rem it, so enable it again first; the log shows whether OOBE had disabled it.
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -File "%SystemRoot%\Setup\Scripts\Enable-BuiltinAdministrator.ps1" >> "%SystemRoot%\Setup\Scripts\Enable-BuiltinAdministrator.log" 2>&1
"%SystemRoot%\System32\WindowsPowerShell\v1.0\powershell.exe" -NoProfile -ExecutionPolicy Bypass -File "%SystemRoot%\Setup\Scripts\Initialize-PackerBuild.ps1" >> "%SystemRoot%\Setup\Scripts\Initialize-PackerBuild.log" 2>&1
