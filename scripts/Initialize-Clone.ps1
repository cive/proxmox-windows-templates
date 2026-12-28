#Requires -Version 5.1

# Runs once on the first boot of every clone, as SYSTEM, from SetupComplete.cmd
# after OOBE. In this order it
#   1. closes the build's firewall opening, before WinRM can start,
#   2. drops the build address if the NIC kept it,
#   3. removes the build's HTTPS listener and self-signed certificate and opens
#      the bootstrap path for the first configuration run (README.md): one
#      HTTP listener on 5985 with Negotiate (NTLM), no Basic, no CredSSP, no
#      unencrypted messages, reachable from BootstrapWinRMRemoteAddress only,
#   4. removes what generalized the template (the Sysprep task and script,
#      the answer files, the build record) and what Windows client OOBE leaves
#      behind: its temporary account and its request to run at the next sign-in,
#   5. starts cloudbase-init, which sets the built-in Administrator password
#      from the Proxmox cipassword and then the address from ipconfig0.
# The static address therefore shows up (also in Proxmox, through the guest
# agent) only when the clone is ready for its first WinRM connection. A
# failure stops before cloudbase-init and is recorded in
# HKLM:\SOFTWARE\ProxmoxWindowsTemplates\Clone.

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$buildKey = 'HKLM:\SOFTWARE\ProxmoxWindowsTemplates\Build'
$cloneKey = 'HKLM:\SOFTWARE\ProxmoxWindowsTemplates\Clone'
$bootstrapRuleName = 'ProxmoxWindowsTemplates-Bootstrap-WinRM-HTTP-In'

function Write-Step {
    param(
        [Parameter(Mandatory)]
        [string]$Message
    )

    Write-Output ('{0} {1}' -f [DateTime]::UtcNow.ToString('o'), $Message)
}

function Set-CloneStatus {
    param(
        [Parameter(Mandatory)]
        [string]$Value
    )

    if (-not (Test-Path -LiteralPath $cloneKey)) {
        New-Item -Path $cloneKey -Force | Out-Null
    }
    Set-ItemProperty -LiteralPath $cloneKey -Name Status -Value $Value
}

try {
    Set-CloneStatus -Value 'running'
    $settings = Get-Content -LiteralPath (Join-Path $PSScriptRoot 'pwt-build.json') -Raw |
        ConvertFrom-Json
    $record = Get-ItemProperty -LiteralPath $buildKey
    $thumbprint = [string]$record.ListenerThumbprint
    $buildAddress = [string]$record.BuildAddress
    $buildGateway = [string]$record.BuildGateway

    # 1. The build rule allowed 5986 from the Packer side.
    Get-NetFirewallRule -Name ([string]$record.FirewallRuleName) -ErrorAction SilentlyContinue |
        Remove-NetFirewallRule
    Write-Step 'Removed the build firewall rule.'

    # 2. Generalize normally gives the NIC a fresh configuration; make sure.
    $stale = @(
        Get-NetIPAddress -AddressFamily IPv4 -ErrorAction SilentlyContinue |
            Where-Object { $_.IPAddress -eq $buildAddress }
    )
    foreach ($address in $stale) {
        Remove-NetIPAddress -InputObject $address -Confirm:$false
        Set-NetIPInterface -InterfaceIndex $address.InterfaceIndex -AddressFamily IPv4 -Dhcp Enabled
        Write-Step "Removed the build address from interface $($address.InterfaceIndex)."
    }
    if (-not [string]::IsNullOrEmpty($buildGateway)) {
        Get-NetRoute -AddressFamily IPv4 -ErrorAction SilentlyContinue |
            Where-Object { $_.DestinationPrefix -eq '0.0.0.0/0' -and $_.NextHop -eq $buildGateway } |
            Remove-NetRoute -Confirm:$false
    }

    # 3. WinRM: no HTTPS listener until the configuration tool creates its
    # own, one HTTP listener for the bootstrap connection.
    Set-Service -Name WinRM -StartupType Automatic
    Start-Service -Name WinRM
    $listeners = @(Get-WSManInstance -ResourceURI winrm/config/Listener -Enumerate)
    foreach ($listener in @($listeners | Where-Object { [string]$_.Transport -eq 'HTTPS' })) {
        Remove-WSManInstance -ResourceURI winrm/config/Listener -SelectorSet @{
            Address = [string]$listener.Address
            Transport = 'HTTPS'
        }
    }
    # Invoke-TemplateSysprep.ps1 removes the certificate before Sysprep; a
    # template made before that still carries it. After /generalize its private
    # key no longer opens and -DeleteKey fails ("Keyset does not exist"), so
    # the certificate goes alone then. -DeleteKey exists only when the path is
    # bound by name.
    if (-not [string]::IsNullOrEmpty($thumbprint)) {
        $certificatePath = "Cert:\LocalMachine\My\$thumbprint"
        if (Test-Path -LiteralPath $certificatePath) {
            try {
                Remove-Item -LiteralPath $certificatePath -DeleteKey -Force
            } catch {
                # Seen: the certificate was gone and only its key failed.
                Write-Step "The build certificate's private key did not open: $($_.Exception.Message)"
                if (Test-Path -LiteralPath $certificatePath) {
                    Remove-Item -LiteralPath $certificatePath -Force
                }
            }
        }
    }
    Write-Step 'Removed the build HTTPS listener and its certificate.'

    if (@($listeners | Where-Object { [string]$_.Transport -eq 'HTTP' }).Count -eq 0) {
        New-WSManInstance -ResourceURI winrm/config/Listener `
            -SelectorSet @{ Address = '*'; Transport = 'HTTP' } | Out-Null
    }
    # Write only what differs. On Windows client editions WinRM refuses any
    # write to winrm/config/service while a network is Public, even one that
    # repeats the current value, and the clone's network is Public until
    # cloudbase-init gives it its address (seen on Windows 11). The defaults
    # already match, so a clone normally writes nothing here.
    $service = Get-WSManInstance -ResourceURI winrm/config/service
    if ([string]$service.AllowUnencrypted -ne 'false') {
        Set-WSManInstance -ResourceURI winrm/config/service -ValueSet @{ AllowUnencrypted = 'false' } | Out-Null
    }
    $desiredAuth = @{ Basic = 'false'; CredSSP = 'false'; Negotiate = 'true' }
    $auth = Get-WSManInstance -ResourceURI winrm/config/service/auth
    $authUpdate = @{}
    foreach ($name in $desiredAuth.Keys) {
        if ([string]$auth.$name -ne $desiredAuth[$name]) {
            $authUpdate[$name] = $desiredAuth[$name]
        }
    }
    if ($authUpdate.Count -gt 0) {
        Set-WSManInstance -ResourceURI winrm/config/service/auth -ValueSet $authUpdate | Out-Null
    }
    Get-NetFirewallRule -Name $bootstrapRuleName -ErrorAction SilentlyContinue | Remove-NetFirewallRule
    New-NetFirewallRule -Name $bootstrapRuleName `
        -DisplayName 'Proxmox Windows templates bootstrap WinRM HTTP' `
        -Direction Inbound -Protocol TCP -LocalPort 5985 `
        -RemoteAddress ([string]$settings.BootstrapWinRMRemoteAddress) `
        -Action Allow -Profile Any | Out-Null
    Write-Step "Opened the bootstrap WinRM HTTP listener for $($settings.BootstrapWinRMRemoteAddress)."

    # 4. No Sysprep task, answer file, OOBE account, or build record stays.
    Get-ScheduledTask -TaskName 'ProxmoxWindowsTemplates-Sysprep' -ErrorAction SilentlyContinue |
        Unregister-ScheduledTask -Confirm:$false
    Remove-Item -LiteralPath (Join-Path $PSScriptRoot 'Invoke-TemplateSysprep.ps1') -Force -ErrorAction SilentlyContinue
    Get-ChildItem -LiteralPath (Join-Path $env:SystemRoot 'Panther') -Filter 'unattend*.xml' -File -ErrorAction SilentlyContinue |
        Remove-Item -Force
    Remove-Item -LiteralPath (Join-Path $PSScriptRoot 'unattend-clone.xml') -Force -ErrorAction SilentlyContinue

    # Windows 11 OOBE signs in with a temporary local administrator,
    # defaultuser0, that requires no password. A clone creates no user through
    # OOBE (the build's account is gone before Sysprep), so it stays, enabled
    # and in Administrators (seen in a Windows 11 clone). OOBE records its SID
    # in DefaultAccountSID; Windows Server 2025 records none.
    $oobeKey = 'HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\OOBE'
    $oobe = Get-Item -LiteralPath $oobeKey -ErrorAction SilentlyContinue
    $oobeSid = if ($null -ne $oobe) { [string]$oobe.GetValue('DefaultAccountSID') } else { '' }
    if ($oobeSid -match '^S-1-5-21-\d+-\d+-\d+-(\d+)$' -and [int64]$Matches[1] -ge 1000) {
        foreach ($user in @(Get-LocalUser | Where-Object { $_.SID.Value -eq $oobeSid })) {
            Remove-LocalUser -InputObject $user
            Write-Step "Removed the OOBE account $($user.Name)."
        }
        # A profile still in use stays behind; the account is gone either way.
        try {
            Get-CimInstance -ClassName Win32_UserProfile -Filter "SID = '$oobeSid'" | Remove-CimInstance
        } catch {
            Write-Step "The profile of the OOBE account stays: $($_.Exception.Message)"
        }
    }
    # The key also asks for OOBE at the next sign-in. Without its account, OOBE
    # then stops whoever signs in first at the console with "Who's going to use
    # this device?" (seen in a Windows 11 clone, and gone once these values were
    # cleared). No Microsoft documentation of them was found.
    if ($null -ne $oobe) {
        $launchUserOobe = $oobe.GetValue('LaunchUserOOBE')
        if ($launchUserOobe) {
            Set-ItemProperty -LiteralPath $oobeKey -Name 'LaunchUserOOBE' -Value 0 -Type DWord
            Write-Step "Turned OOBE off for the next sign-in (LaunchUserOOBE was $launchUserOobe, now 0)."
        }
        foreach ($name in @('DefaultAccountAction', 'DefaultAccountSAMName', 'DefaultAccountSID')) {
            if ($null -ne $oobe.GetValue($name)) {
                Remove-ItemProperty -LiteralPath $oobeKey -Name $name
            }
        }
    }
    Remove-Item -LiteralPath $buildKey -Recurse -Force

    # 5. Last: cloudbase-init. The first configuration run should stop and
    # disable it (README.md): changed Cloud-Init data would make it set the
    # cipassword again on the next boot.
    Set-Service -Name 'cloudbase-init' -StartupType Automatic
    Start-Service -Name 'cloudbase-init'
    Set-ItemProperty -LiteralPath $cloneKey -Name Initialized -Value ([DateTime]::UtcNow.ToString('o'))
    Set-CloneStatus -Value 'ready'
    Write-Step 'Started cloudbase-init; the clone is ready once its static address appears.'
} catch {
    Set-CloneStatus -Value ('failed: ' + $_.Exception.Message)
    Write-Step "FAILED: $($_.Exception.Message)"
    throw
}
