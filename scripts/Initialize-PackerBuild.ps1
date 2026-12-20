#Requires -Version 5.1

# Runs once on the build VM, as SYSTEM, from SetupComplete.cmd at the end of
# Windows Setup. It installs the VirtIO drivers and the QEMU guest agent from
# the virtio-win CD (both MSIs checked against pinned SHA-256 values), gives
# the only NIC the static build address, and opens a WinRM HTTPS listener for
# Packer. Packer's WinRM client authenticates with NTLM but cannot encrypt
# messages, so it needs TLS; the certificate is self-signed here and expires
# after a week. The build-only listener, certificate, and firewall rule are
# recorded under HKLM:\SOFTWARE\ProxmoxWindowsTemplates\Build, and
# Initialize-Clone.ps1 removes them on the first boot of each clone. No
# secret reaches this script.

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$buildKey = 'HKLM:\SOFTWARE\ProxmoxWindowsTemplates\Build'
$firewallRuleName = 'ProxmoxWindowsTemplates-Build-WinRM-HTTPS-In'
$logDirectory = Join-Path $env:SystemRoot 'Setup\Scripts\Logs'

function Write-Step {
    param(
        [Parameter(Mandatory)]
        [string]$Message
    )

    Write-Output ('{0} {1}' -f [DateTime]::UtcNow.ToString('o'), $Message)
}

function Find-CdRoot {
    param(
        [Parameter(Mandatory)]
        [string[]]$RequiredPath
    )

    $roots = @(
        Get-CimInstance -ClassName Win32_LogicalDisk -Filter 'DriveType = 5' |
            ForEach-Object { $_.DeviceID + '\' } |
            Where-Object {
                $root = $_
                $missing = @(
                    $RequiredPath | Where-Object {
                        -not (Test-Path -LiteralPath (Join-Path $root $_) -PathType Leaf)
                    }
                )
                $missing.Count -eq 0
            }
    )
    if ($roots.Count -ne 1) {
        throw "Expected one CD with $($RequiredPath -join ', '); found $($roots.Count)."
    }
    return $roots[0]
}

function Install-VerifiedMsi {
    param(
        [Parameter(Mandatory)]
        [string]$Path,

        [Parameter(Mandatory)]
        [string]$Sha256,

        [Parameter(Mandatory)]
        [string]$LogName
    )

    $actual = (Get-FileHash -LiteralPath $Path -Algorithm SHA256).Hash.ToLowerInvariant()
    if ($actual -cne $Sha256.ToLowerInvariant()) {
        throw "SHA-256 of $Path is $actual, not the pinned $Sha256."
    }
    $log = Join-Path $logDirectory $LogName
    $arguments = '/i "{0}" /qn /norestart /l*v "{1}"' -f $Path, $log
    $process = Start-Process -FilePath (Join-Path $env:SystemRoot 'System32\msiexec.exe') `
        -ArgumentList $arguments -Wait -PassThru
    if ($process.ExitCode -notin @(0, 3010)) {
        throw "msiexec returned $($process.ExitCode) for $Path (log: $log)."
    }
    Write-Step "Installed $Path (msiexec $($process.ExitCode))."
}

try {
    New-Item -ItemType Directory -Path $logDirectory -Force | Out-Null
    $settings = Get-Content -LiteralPath (Join-Path $PSScriptRoot 'pwt-build.json') -Raw |
        ConvertFrom-Json
    if ([int]$settings.SchemaVersion -ne 1) {
        throw "Unsupported pwt-build.json schema $($settings.SchemaVersion)."
    }
    $buildAddress = [string]$settings.BuildAddress

    # 1. Drivers first: their installer may restart the NIC, which must not
    # happen once Packer is connected. The serial driver carries the agent.
    $virtio = Find-CdRoot -RequiredPath @('virtio-win-gt-x64.msi', 'guest-agent\qemu-ga-x86_64.msi')
    Install-VerifiedMsi -Path (Join-Path $virtio 'virtio-win-gt-x64.msi') `
        -Sha256 ([string]$settings.VirtioWinGtMsiSha256) -LogName 'virtio-win-gt.log'
    Install-VerifiedMsi -Path (Join-Path $virtio 'guest-agent\qemu-ga-x86_64.msi') `
        -Sha256 ([string]$settings.QemuGaMsiSha256) -LogName 'qemu-ga.log'
    try {
        Set-Service -Name 'QEMU-GA' -StartupType Automatic
        Start-Service -Name 'QEMU-GA'
        Write-Step 'The QEMU guest agent is running.'
    } catch {
        # Assert-WindowsBuild.ps1 fails the build if it still does not run
        # after the restart.
        Write-Step "The QEMU guest agent did not start yet: $($_.Exception.Message)"
    }

    # 2. The static build address on the only NIC, without DNS servers.
    $deadline = [DateTime]::UtcNow.AddMinutes(5)
    while ($true) {
        $adapters = @(
            Get-NetAdapter | Where-Object { $_.InterfaceDescription -like 'Red Hat VirtIO Ethernet Adapter*' }
        )
        if ($adapters.Count -eq 1 -and [string]$adapters[0].Status -eq 'Up') {
            break
        }
        if ([DateTime]::UtcNow -gt $deadline) {
            throw "Expected one VirtIO network adapter that is up; found $($adapters.Count)."
        }
        Start-Sleep -Seconds 5
    }
    $index = $adapters[0].ifIndex
    Set-NetIPInterface -InterfaceIndex $index -AddressFamily IPv4 -Dhcp Disabled
    Get-NetIPAddress -InterfaceIndex $index -AddressFamily IPv4 -ErrorAction SilentlyContinue |
        Where-Object { $_.IPAddress -ne $buildAddress } |
        Remove-NetIPAddress -Confirm:$false
    Get-NetRoute -InterfaceIndex $index -AddressFamily IPv4 -ErrorAction SilentlyContinue |
        Where-Object { $_.DestinationPrefix -eq '0.0.0.0/0' } |
        Remove-NetRoute -Confirm:$false
    $current = @(
        Get-NetIPAddress -InterfaceIndex $index -AddressFamily IPv4 -ErrorAction SilentlyContinue |
            Where-Object { $_.IPAddress -eq $buildAddress }
    )
    if ($current.Count -eq 0) {
        $address = @{
            InterfaceIndex = $index
            AddressFamily = 'IPv4'
            IPAddress = $buildAddress
            PrefixLength = [byte]$settings.PrefixLength
        }
        if (-not [string]::IsNullOrEmpty([string]$settings.Gateway)) {
            $address['DefaultGateway'] = [string]$settings.Gateway
        }
        New-NetIPAddress @address | Out-Null
    }
    Set-DnsClientServerAddress -InterfaceIndex $index -ResetServerAddresses
    Write-Step "The NIC $($adapters[0].Name) has $buildAddress/$($settings.PrefixLength)."

    # 3. WinRM over HTTPS for Packer. The record comes first, so that a clone
    # can always find what to remove.
    $hostName = $env:COMPUTERNAME
    $certificate = New-SelfSignedCertificate -DnsName $hostName `
        -CertStoreLocation 'Cert:\LocalMachine\My' -KeyExportPolicy NonExportable `
        -KeyAlgorithm RSA -KeyLength 3072 -HashAlgorithm SHA256 `
        -NotAfter ([DateTime]::Now.AddDays(7)) `
        -FriendlyName 'Proxmox Windows templates build WinRM'
    if (-not (Test-Path -LiteralPath $buildKey)) {
        New-Item -Path $buildKey -Force | Out-Null
    }
    Set-ItemProperty -LiteralPath $buildKey -Name ListenerThumbprint -Value $certificate.Thumbprint
    Set-ItemProperty -LiteralPath $buildKey -Name FirewallRuleName -Value $firewallRuleName
    Set-ItemProperty -LiteralPath $buildKey -Name BuildAddress -Value $buildAddress
    Set-ItemProperty -LiteralPath $buildKey -Name BuildGateway -Value ([string]$settings.Gateway)

    Set-Service -Name WinRM -StartupType Automatic
    Start-Service -Name WinRM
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
    New-WSManInstance -ResourceURI winrm/config/Listener `
        -SelectorSet @{ Address = '*'; Transport = 'HTTPS' } `
        -ValueSet @{ Hostname = $hostName; CertificateThumbprint = $certificate.Thumbprint; Port = '5986' } |
        Out-Null
    Get-NetFirewallRule -Name $firewallRuleName -ErrorAction SilentlyContinue | Remove-NetFirewallRule
    New-NetFirewallRule -Name $firewallRuleName `
        -DisplayName 'Proxmox Windows templates build WinRM HTTPS' `
        -Direction Inbound -Protocol TCP -LocalPort 5986 `
        -RemoteAddress ([string]$settings.BuildWinRMRemoteAddress) `
        -Action Allow -Profile Any | Out-Null

    # Setup masks the passwords in its cached answer files; delete them anyway.
    Get-ChildItem -LiteralPath (Join-Path $env:SystemRoot 'Panther') -Filter 'unattend*.xml' -File -ErrorAction SilentlyContinue |
        Remove-Item -Force
    Set-ItemProperty -LiteralPath $buildKey -Name BootstrapCompleted -Value ([DateTime]::UtcNow.ToString('o'))
    Write-Step "Packer can connect to https://${buildAddress}:5986 now."
} catch {
    Write-Step "FAILED: $($_.Exception.Message)"
    throw
}
