#Requires -Version 5.1

# Last guest-side Packer provisioner. Installs the first-boot scripts of the
# clones, removes what the build left behind, and starts Sysprep in a SYSTEM
# scheduled task (Invoke-TemplateSysprep.ps1). Sysprep /generalize removes the
# network adapter while it runs, so this WinRM session cannot wait for it: the
# task shuts the VM down when Sysprep succeeds, and the next provisioner
# (host/wait-vm-stopped.sh on the Packer host) waits for that through the
# Proxmox API. This session needs the build-only listener, certificate, and
# firewall rule until it ends, so the task removes them before Sysprep.

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$scripts = Join-Path $env:SystemRoot 'Setup\Scripts'
$taskName = 'ProxmoxWindowsTemplates-Sysprep'

function Write-Step {
    param(
        [Parameter(Mandatory)]
        [string]$Message
    )

    Write-Output ('{0} {1}' -f [DateTime]::UtcNow.ToString('o'), $Message)
}

$setupRoots = @(
    Get-CimInstance -ClassName Win32_LogicalDisk -Filter 'DriveType = 5' |
        ForEach-Object { $_.DeviceID + '\' } |
        Where-Object { Test-Path -LiteralPath (Join-Path $_ 'pwt-build.json') -PathType Leaf }
)
if ($setupRoots.Count -ne 1) {
    throw "Expected one setup CD with pwt-build.json; found $($setupRoots.Count)."
}
$setupRoot = $setupRoots[0]
$settings = Get-Content -LiteralPath (Join-Path $setupRoot 'pwt-build.json') -Raw |
    ConvertFrom-Json

# 1. The clones run Initialize-Clone.ps1 from SetupComplete.cmd after OOBE,
# and Enable-BuiltinAdministrator.ps1 from the specialize pass. The Sysprep
# task runs Invoke-TemplateSysprep.ps1; the clones delete it.
Copy-Item -LiteralPath (Join-Path $setupRoot 'scripts\SetupComplete-Clone.cmd') `
    -Destination (Join-Path $scripts 'SetupComplete.cmd') -Force
foreach ($name in @('Initialize-Clone.ps1', 'Enable-BuiltinAdministrator.ps1', 'Invoke-TemplateSysprep.ps1')) {
    Copy-Item -LiteralPath (Join-Path $setupRoot "scripts\$name") -Destination $scripts -Force
}
$unattend = Join-Path $scripts 'unattend-clone.xml'
Copy-Item -LiteralPath (Join-Path $setupRoot 'unattend-clone.xml') -Destination $unattend -Force
# Files copied from a CD are read-only.
Get-ChildItem -LiteralPath $scripts -File | ForEach-Object { $_.IsReadOnly = $false }
Remove-Item -LiteralPath (Join-Path $scripts 'Initialize-PackerBuild.ps1') -Force -ErrorAction SilentlyContinue
Write-Step 'Installed the first-boot scripts of the clones.'

# 2. Template settings. A hybrid (fast startup) shutdown would let a clone
# resume this session, and a product key belongs in the licensing store only.
& powercfg.exe /hibernate off
if ($LASTEXITCODE -ne 0) {
    throw "powercfg /hibernate off returned $LASTEXITCODE."
}
# slmgr prints localized text, which reaches Packer garbled; keep the code.
& cscript.exe //NoLogo (Join-Path $env:SystemRoot 'System32\slmgr.vbs') /cpky | Out-Null
Write-Step "slmgr /cpky returned $LASTEXITCODE."

# Smart App Control only when the build asks for it (disable_smart_app_control).
# Windows reads the state at boot, so the clones start with it off. Images
# without Smart App Control have no such value and stay unchanged.
$disableSmartAppControl = $settings.PSObject.Properties['DisableSmartAppControl']
if ($null -ne $disableSmartAppControl -and $disableSmartAppControl.Value -eq $true) {
    $ciPolicyPath = 'HKLM:\SYSTEM\CurrentControlSet\Control\CI\Policy'
    $ciPolicy = Get-Item -LiteralPath $ciPolicyPath -ErrorAction SilentlyContinue
    $smartAppControlState = $null
    if ($null -ne $ciPolicy) {
        $smartAppControlState = $ciPolicy.GetValue('VerifiedAndReputablePolicyState', $null)
    }
    if ($null -eq $smartAppControlState) {
        Write-Step 'Smart App Control is not part of this image; nothing to turn off.'
    } else {
        Set-ItemProperty -LiteralPath $ciPolicyPath -Name 'VerifiedAndReputablePolicyState' -Value 0 -Type DWord
        Write-Step "Turned Smart App Control off (VerifiedAndReputablePolicyState was $smartAppControlState, now 0)."
    }
}

# WinRM starts on demand only. Initialize-Clone.ps1 removes the build
# listener first and then sets it back to Automatic.
Set-Service -Name WinRM -StartupType Manual
$cloudbase = Get-Service -Name 'cloudbase-init'
if ($cloudbase.Status -ne 'Stopped') {
    Stop-Service -Name 'cloudbase-init' -Force
}
Set-Service -Name 'cloudbase-init' -StartupType Manual
Get-ChildItem -LiteralPath (Join-Path $env:ProgramFiles 'Cloudbase Solutions\Cloudbase-Init\log') -File -ErrorAction SilentlyContinue |
    Remove-Item -Force

# 3. Leftovers: the OOBE account of a client build, cached answer files and
# temporary files. Nobody logs on with the account, so it has no profile as a
# rule; one that exists goes with it.
$oobeAccountSetting = $settings.PSObject.Properties['ClientOobeAccount']
if ($null -ne $oobeAccountSetting -and [string]$oobeAccountSetting.Value -ne '') {
    $oobeAccount = Get-LocalUser -Name ([string]$oobeAccountSetting.Value) -ErrorAction SilentlyContinue
    if ($null -eq $oobeAccount) {
        throw "The client OOBE account $($oobeAccountSetting.Value) that the answer file creates is missing."
    }
    $oobeAccountSid = $oobeAccount.SID.Value
    Remove-LocalUser -InputObject $oobeAccount
    Get-CimInstance -ClassName Win32_UserProfile -Filter "SID = '$oobeAccountSid'" | Remove-CimInstance
    Write-Step "Removed the client OOBE account $($oobeAccountSetting.Value)."
}

# Packer deletes its own files (script-*.ps1, packer-*.ps1) after this
# script returns, and its clean-up fails if they are gone already.
# Setup caches the answer file, which holds the product key, under Panther
# (also in subfolders such as Panther\Unattend); none may reach the template.
$panther = Join-Path $env:SystemRoot 'Panther'
Get-ChildItem -LiteralPath $panther -Filter '*unattend*.xml' -File -Recurse -Force -ErrorAction SilentlyContinue |
    Remove-Item -Force
$cachedAnswerFiles = @(
    Get-ChildItem -LiteralPath $panther -Filter '*unattend*.xml' -File -Recurse -Force -ErrorAction SilentlyContinue
)
if ($cachedAnswerFiles.Count -gt 0) {
    throw "Cached answer files are still there: $(($cachedAnswerFiles | ForEach-Object FullName) -join ', ')"
}
foreach ($directory in @((Join-Path $env:SystemRoot 'Temp'), $env:TEMP)) {
    Get-ChildItem -LiteralPath $directory -Force -ErrorAction SilentlyContinue |
        Where-Object { $_.Name -notlike 'packer-*' -and $_.Name -notlike 'script-*.ps1' } |
        Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
}

# 4. Generalize, outside this session. The task account is resolved from its
# SID because the account names are localized.
$system = ([System.Security.Principal.SecurityIdentifier]'S-1-5-18').Translate(
    [System.Security.Principal.NTAccount]).Value
$action = New-ScheduledTaskAction -Execute (Join-Path $PSHOME 'powershell.exe') `
    -Argument ('-NoProfile -ExecutionPolicy Bypass -File "{0}"' -f (Join-Path $scripts 'Invoke-TemplateSysprep.ps1'))
$principal = New-ScheduledTaskPrincipal -UserId $system -LogonType ServiceAccount -RunLevel Highest
$taskSettings = New-ScheduledTaskSettingsSet -ExecutionTimeLimit (New-TimeSpan -Hours 2) `
    -AllowStartIfOnBatteries -DontStopIfGoingOnBatteries
Register-ScheduledTask -TaskName $taskName -Action $action -Principal $principal -Settings $taskSettings -Force |
    Out-Null
Start-ScheduledTask -TaskName $taskName
$deadline = [DateTime]::UtcNow.AddMinutes(2)
while ([string](Get-ScheduledTask -TaskName $taskName).State -ne 'Running') {
    if ([DateTime]::UtcNow -gt $deadline) {
        throw "The scheduled task $taskName did not start."
    }
    Start-Sleep -Seconds 2
}
Write-Step 'Sysprep runs in a scheduled task; the VM shuts down when it succeeds.'
exit 0
