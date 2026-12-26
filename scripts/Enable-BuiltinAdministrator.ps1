#Requires -Version 5.1

# Enables the built-in Administrator (RID 500), found by SID rather than by
# name. Windows client editions install it disabled and disable it again when
# Sysprep generalizes the image. Packer logs on with it during the build, and
# cloudbase-init gives it the Proxmox cipassword on each clone. Runs as SYSTEM
# in the specialize pass of the build (pwt-setup.cmd) and of every clone
# (unattend-clone.xml), and again after OOBE of the build
# (SetupComplete-Build.cmd): on client editions OOBE may disable it once the
# answer file has created the client OOBE account.

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$administrator = @(
    Get-LocalUser | Where-Object { $_.SID.Value -match '^S-1-5-21-.+-500$' }
)
if ($administrator.Count -ne 1) {
    throw "Expected one built-in Administrator; found $($administrator.Count)."
}
$state = 'was enabled already'
if (-not $administrator[0].Enabled) {
    Enable-LocalUser -InputObject $administrator[0]
    $state = 'was disabled and is enabled now'
}
Write-Output ('{0} The built-in Administrator {1} {2}.' -f `
    [DateTime]::UtcNow.ToString('o'), $administrator[0].Name, $state)
