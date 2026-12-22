#Requires -Version 5.1

# Sysprep refuses a pending restart. Before Sysprep, windows.pkr.hcl runs a
# configurable number of windows-restart rounds whose restart command is this script
# with -Mode Restart: it restarts Windows only while Windows reports a pending
# restart, and Packer reconnects over WinRM before the next round checks
# again. Assert-WindowsBuild.ps1 then calls -Mode Report and stops the build
# when a flag is still there, naming the flag, where it was found, and the OS
# build. The flags are only read, never removed, and nothing is installed
# again.

param(
    [Parameter(Mandatory)]
    [ValidateSet('Restart', 'Report')]
    [string]$Mode,

    [ValidateRange(1, 10)]
    [int]$MaxRestarts
)

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

if ($Mode -eq 'Restart' -and -not $PSBoundParameters.ContainsKey('MaxRestarts')) {
    throw 'Specify -MaxRestarts in Restart mode.'
}

# The flags Sysprep checks for a pending restart that the build can wait out.
$flagKeys = [ordered]@{
    'Component Based Servicing RebootPending' = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending'
    'Windows Update RebootRequired'           = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired'
}
$buildKey = 'HKLM:\SOFTWARE\ProxmoxWindowsTemplates\Build'

function Get-PendingRestartFlag {
    foreach ($name in $flagKeys.Keys) {
        $path = $flagKeys[$name]
        if (Test-Path -LiteralPath $path) {
            $key = Get-Item -LiteralPath $path
            $entries = @($key.GetSubKeyNames()) + @($key.GetValueNames() | Where-Object { $_ })
            [pscustomobject]@{
                Flag    = $name
                Source  = $path
                Entries = if ($entries.Count) { $entries -join ', ' } else { '(empty key)' }
            }
        }
    }
}

$version = Get-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Windows NT\CurrentVersion'
$osBuild = '{0}.{1}' -f $version.CurrentBuildNumber, $version.UBR
$record = Get-ItemProperty -LiteralPath $buildKey -Name PendingRestarts -ErrorAction SilentlyContinue
$restarts = if ($null -ne $record) { [int]$record.PendingRestarts } else { 0 }
$pending = @(Get-PendingRestartFlag)
$stamp = [DateTime]::UtcNow.ToString('o')

if ($Mode -eq 'Report') {
    foreach ($flag in $pending) {
        '{0} at {1} [{2}]; OS build {3}; restarts for pending flags: {4}' -f `
            $flag.Flag, $flag.Source, $flag.Entries, $osBuild, $restarts
    }
    exit 0
}

if ($pending.Count -eq 0) {
    Write-Output "$stamp No restart pending (OS build $osBuild, restarts for pending flags so far: $restarts)."
    exit 0
}
foreach ($flag in $pending) {
    Write-Output "$stamp Restart pending: $($flag.Flag) at $($flag.Source) [$($flag.Entries)]."
}
if ($restarts -ge $MaxRestarts) {
    # Assert-WindowsBuild.ps1 stops the build with the details.
    Write-Output "$stamp Still pending after $restarts restarts (OS build $osBuild); not restarting again."
    exit 0
}
$restarts++
Set-ItemProperty -LiteralPath $buildKey -Name PendingRestarts -Value $restarts -Type DWord
Write-Output "$stamp Restarting ($restarts of $MaxRestarts, OS build $osBuild)."
& shutdown.exe /r /t 5 /c 'proxmox-windows-templates: restart pending before Sysprep'
exit $LASTEXITCODE
