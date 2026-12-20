#Requires -Version 5.1

# Enables the built-in Administrator (RID 500), found by SID rather than by
# name. Windows client editions install it disabled and disable it again when
# Sysprep generalizes the image. Packer logs on with it during the build, and
# cloudbase-init gives it the Proxmox cipassword on each clone. Runs as SYSTEM
# in the specialize pass of the build (pwt-setup.cmd) and of every clone
# (unattend-clone.xml).

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$administrator = @(
    Get-LocalUser | Where-Object { $_.SID.Value -match '^S-1-5-21-.+-500$' }
)
if ($administrator.Count -ne 1) {
    throw "Expected one built-in Administrator; found $($administrator.Count)."
}
if (-not $administrator[0].Enabled) {
    Enable-LocalUser -InputObject $administrator[0]
}
Write-Output ('{0} The built-in Administrator {1} is enabled.' -f `
    [DateTime]::UtcNow.ToString('o'), $administrator[0].Name)
