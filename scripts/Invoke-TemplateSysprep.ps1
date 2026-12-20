#Requires -Version 5.1

# Generalizes the template. Complete-WindowsTemplate.ps1 starts this script as
# a SYSTEM scheduled task because Sysprep /generalize removes the network
# adapter while it runs: the Packer WinRM session cannot wait for it. Once
# that session has ended, this script first removes the build-only WinRM path
# (HTTPS listener, certificate and private key, firewall rule): after
# /generalize the private key no longer opens, so it could not be deleted
# any more (seen on the nested Proxmox, 2026-12-18). When
# Sysprep succeeds and the image is sealed for OOBE, this script shuts the VM
# down; host/wait-vm-stopped.sh sees that through the Proxmox API, and the
# plugin converts the stopped VM into a template. When anything fails, the VM
# keeps running, the Packer host times out, and the reason is in
# C:\Windows\Setup\Scripts\Invoke-TemplateSysprep.log.

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$scripts = Join-Path $env:SystemRoot 'Setup\Scripts'
$log = Join-Path $scripts 'Invoke-TemplateSysprep.log'
$sysprepDirectory = Join-Path $env:SystemRoot 'System32\Sysprep'

function Write-Log {
    param(
        [Parameter(Mandatory)]
        [string]$Message
    )

    Add-Content -LiteralPath $log -Encoding UTF8 -Value ('{0} {1}' -f [DateTime]::UtcNow.ToString('o'), $Message)
}

try {
    # Packer still has to finish the provisioner over WinRM (it deletes the
    # script it uploaded) before the network adapter goes away.
    Write-Log 'Started; waiting 30 seconds for the Packer session to finish.'
    Start-Sleep -Seconds 30

    $record = Get-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\ProxmoxWindowsTemplates\Build'
    $https = @(
        Get-WSManInstance -ResourceURI winrm/config/Listener -Enumerate |
            Where-Object { [string]$_.Transport -eq 'HTTPS' }
    )
    foreach ($listener in $https) {
        Remove-WSManInstance -ResourceURI winrm/config/Listener -SelectorSet @{
            Address = [string]$listener.Address
            Transport = 'HTTPS'
        }
    }
    # -DeleteKey exists only when the path is bound by name.
    $thumbprint = [string]$record.ListenerThumbprint
    if (-not [string]::IsNullOrEmpty($thumbprint)) {
        $certificatePath = "Cert:\LocalMachine\My\$thumbprint"
        if (Test-Path -LiteralPath $certificatePath) {
            Remove-Item -LiteralPath $certificatePath -DeleteKey -Force
        }
    }
    Get-NetFirewallRule -Name ([string]$record.FirewallRuleName) -ErrorAction SilentlyContinue |
        Remove-NetFirewallRule
    Write-Log 'Removed the build HTTPS listener, its certificate and private key, and the build firewall rule.'

    $unattend = Join-Path $scripts 'unattend-clone.xml'
    if (-not (Test-Path -LiteralPath $unattend -PathType Leaf)) {
        throw "The clone answer file $unattend is missing."
    }
    $tag = Join-Path $sysprepDirectory 'Sysprep_succeeded.tag'
    if (Test-Path -LiteralPath $tag) {
        Remove-Item -LiteralPath $tag -Force
    }

    Write-Log 'Running Sysprep /generalize /oobe /quit.'
    $process = Start-Process -FilePath (Join-Path $sysprepDirectory 'Sysprep.exe') `
        -ArgumentList @('/generalize', '/oobe', '/quit', '/quiet', "/unattend:$unattend") `
        -Wait -PassThru
    $state = [string](Get-ItemProperty -LiteralPath 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Setup\State' -Name ImageState).ImageState
    if ($process.ExitCode -ne 0 -or $state -cne 'IMAGE_STATE_GENERALIZE_RESEAL_TO_OOBE' -or
        -not (Test-Path -LiteralPath $tag -PathType Leaf)) {
        throw "Sysprep failed: exit code $($process.ExitCode), image state $state."
    }

    Write-Log "Sysprep finished: $state. Shutting down."
    Stop-Computer -Force
} catch {
    Write-Log "FAILED: $($_.Exception.Message)"
    $errors = Join-Path $sysprepDirectory 'Panther\setuperr.log'
    if (Test-Path -LiteralPath $errors) {
        Get-Content -LiteralPath $errors -Tail 40 | ForEach-Object { Write-Log "setuperr: $_" }
    }
    $actions = Join-Path $sysprepDirectory 'Panther\setupact.log'
    if (Test-Path -LiteralPath $actions) {
        Select-String -LiteralPath $actions -Pattern 'SYSPRP.*(Error|Failed|failed)' |
            Select-Object -Last 20 |
            ForEach-Object { Write-Log "setupact: $($_.Line)" }
    }
    exit 1
}
