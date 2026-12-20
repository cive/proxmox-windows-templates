#Requires -Version 5.1

# Packer provisioner, read-only. After the restart, checks that the image is
# the one the variables describe and that everything the template promises is
# in place, before Complete-WindowsTemplate.ps1 generalizes it.

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$setupRoots = @(
    Get-CimInstance -ClassName Win32_LogicalDisk -Filter 'DriveType = 5' |
        ForEach-Object { $_.DeviceID + '\' } |
        Where-Object { Test-Path -LiteralPath (Join-Path $_ 'pwt-build.json') -PathType Leaf }
)
if ($setupRoots.Count -ne 1) {
    throw "Expected one setup CD with pwt-build.json; found $($setupRoots.Count)."
}
$settings = Get-Content -LiteralPath (Join-Path $setupRoots[0] 'pwt-build.json') -Raw |
    ConvertFrom-Json
$failures = [Collections.Generic.List[string]]::new()

# The media and image index selected the intended Windows release and edition.
$version = Get-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
if ([string]$version.EditionID -cne [string]$settings.EditionId) {
    $failures.Add("EditionID is $($version.EditionID), expected $($settings.EditionId).")
}
if ([string]$version.InstallationType -cne [string]$settings.InstallationType) {
    $failures.Add("InstallationType is $($version.InstallationType), expected $($settings.InstallationType).")
}
$expectedBuild = $settings.PSObject.Properties['WindowsBuildNumber']
if ($null -ne $expectedBuild -and $expectedBuild.Value -and
    [string]$version.CurrentBuildNumber -cne [string]$expectedBuild.Value) {
    $failures.Add("CurrentBuildNumber is $($version.CurrentBuildNumber), expected $($expectedBuild.Value).")
}

# Proxmox reads the addresses through the guest agent.
$agent = Get-CimInstance -ClassName Win32_Service -Filter "Name = 'QEMU-GA'"
if ($null -eq $agent -or [string]$agent.State -ne 'Running' -or [string]$agent.StartMode -ne 'Auto') {
    $failures.Add('The QEMU guest agent must run and start automatically.')
}

# cloudbase-init waits, stopped and Manual, for Initialize-Clone.ps1.
$cloudbase = Get-CimInstance -ClassName Win32_Service -Filter "Name = 'cloudbase-init'"
if ($null -eq $cloudbase -or [string]$cloudbase.StartName -ne 'LocalSystem' -or
    [string]$cloudbase.StartMode -ne 'Manual' -or [string]$cloudbase.State -ne 'Stopped') {
    $failures.Add('cloudbase-init must be a stopped, Manual, LocalSystem service.')
}

$administrator = @(
    Get-LocalUser | Where-Object { $_.SID.Value -match '^S-1-5-21-.+-500$' }
)
if ($administrator.Count -ne 1 -or -not $administrator[0].Enabled) {
    $failures.Add('The built-in Administrator must exist and be enabled.')
}

# Sysprep refuses a pending restart and an encrypted system volume.
foreach ($key in @(
    'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending',
    'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired'
)) {
    if (Test-Path -LiteralPath $key) {
        $failures.Add("A restart is pending: $key")
    }
}
$volume = Get-CimInstance -Namespace 'root\cimv2\Security\MicrosoftVolumeEncryption' `
    -ClassName Win32_EncryptableVolume -Filter "DriveLetter = 'C:'" -ErrorAction SilentlyContinue
if ($null -ne $volume -and ([int]$volume.ConversionStatus -ne 0 -or [int]$volume.ProtectionStatus -ne 0)) {
    $failures.Add("C: is encrypted or encrypting (conversion $($volume.ConversionStatus), protection $($volume.ProtectionStatus)).")
}

# The build record that lets each clone remove the build-only WinRM access.
$record = Get-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\ProxmoxWindowsTemplates\Build' -ErrorAction SilentlyContinue
if ($null -eq $record -or [string]::IsNullOrEmpty([string]$record.ListenerThumbprint)) {
    $failures.Add('The build record HKLM:\SOFTWARE\ProxmoxWindowsTemplates\Build is missing.')
}

if ($failures.Count -ne 0) {
    throw ("The build is not ready for Sysprep:`n" + ($failures -join "`n"))
}
Write-Output ('{0} {1} build {2}.{3}: the checks passed.' -f `
    $version.EditionID, $version.InstallationType, $version.CurrentBuildNumber, $version.UBR)
exit 0
