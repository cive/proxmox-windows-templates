#Requires -Version 5.1

# Packer provisioner. Installs cloudbase-init from the setup CD (pinned
# SHA-256) as a LocalSystem service, so the installer creates no extra local
# account, and replaces its configuration: the config drive is the only
# metadata source, and three plugins run, the password before the address.
# The service stays Manual and stopped in the template. Initialize-Clone.ps1
# starts it on the first boot of each clone once the bootstrap WinRM path is
# ready, so a clone's static address appears last.

Set-StrictMode -Version Latest
$ErrorActionPreference = 'Stop'

$serviceName = 'cloudbase-init'
$installDirectory = Join-Path $env:ProgramFiles 'Cloudbase Solutions\Cloudbase-Init'
$logDirectory = Join-Path $env:SystemRoot 'Setup\Scripts\Logs'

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

$msi = Join-Path $setupRoots[0] ([string]$settings.CloudbaseInitMsi)
$expected = ([string]$settings.CloudbaseInitMsiSha256).ToLowerInvariant()
$actual = (Get-FileHash -LiteralPath $msi -Algorithm SHA256).Hash.ToLowerInvariant()
if ($actual -cne $expected) {
    throw "SHA-256 of $msi is $actual, not the pinned $expected."
}

New-Item -ItemType Directory -Path $logDirectory -Force | Out-Null
$log = Join-Path $logDirectory 'cloudbase-init-install.log'
$arguments = '/i "{0}" /qn /norestart RUN_SERVICE_AS_LOCAL_SYSTEM=1 /l*v "{1}"' -f $msi, $log
$process = Start-Process -FilePath (Join-Path $env:SystemRoot 'System32\msiexec.exe') `
    -ArgumentList $arguments -Wait -PassThru
if ($process.ExitCode -notin @(0, 3010)) {
    throw "msiexec returned $($process.ExitCode) for $msi (log: $log)."
}

$service = Get-CimInstance -ClassName Win32_Service -Filter "Name = '$serviceName'"
if ($null -eq $service) {
    throw 'The cloudbase-init service is missing after the installation.'
}
if ([string]$service.StartName -ne 'LocalSystem') {
    throw "The cloudbase-init service runs as $($service.StartName), not LocalSystem."
}
if ($null -ne (Get-LocalUser -Name 'cloudbase-init' -ErrorAction SilentlyContinue)) {
    throw 'The installer created a cloudbase-init account although the service runs as LocalSystem.'
}
if ((Get-Service -Name $serviceName).Status -ne 'Stopped') {
    Stop-Service -Name $serviceName -Force
}
Set-Service -Name $serviceName -StartupType Manual

$administrator = @(
    Get-LocalUser | Where-Object { $_.SID.Value -match '^S-1-5-21-.+-500$' }
)
if ($administrator.Count -ne 1) {
    throw "Expected one built-in Administrator; found $($administrator.Count)."
}

# Only the plugins the clones need. The user data of a Proxmox config drive
# carries the VM name and the password as #cloud-config, so the user data,
# host name, user creation, and WinRM plugins stay off: the configuration tool
# names the host, and Initialize-Clone.ps1 owns the bootstrap listener. Debug
# logging stays off because the log directory is readable by local users.
$configuration = @"
[DEFAULT]
# Written by scripts/Install-CloudbaseInit.ps1 of proxmox-windows-templates.
username=$($administrator[0].Name)
inject_user_password=true
first_logon_behaviour=no
metadata_services=cloudbaseinit.metadata.services.configdrive.ConfigDriveService
plugins=cloudbaseinit.plugins.common.setuserpassword.SetUserPasswordPlugin,cloudbaseinit.plugins.common.networkconfig.NetworkConfigPlugin,cloudbaseinit.plugins.windows.extendvolumes.ExtendVolumesPlugin
allow_reboot=false
stop_service_on_exit=true
check_latest_version=false
mtu_use_dhcp_config=false
ntp_use_dhcp_config=false
bsdtar_path=$installDirectory\bin\bsdtar.exe
mtools_path=$installDirectory\bin\
verbose=true
debug=false
log_dir=$installDirectory\log\
log_file=cloudbase-init.log
default_log_levels=comtypes=INFO,suds=INFO,iso8601=WARN,requests=WARN
"@
$configurationPath = Join-Path $installDirectory 'conf\cloudbase-init.conf'
[IO.File]::WriteAllText($configurationPath, $configuration.Replace("`r`n", "`n").Replace("`n", "`r`n"), [Text.Encoding]::ASCII)

Write-Output ('cloudbase-init {0} is installed as a Manual LocalSystem service for {1}.' -f `
    (Get-Item -LiteralPath $msi).Name, $administrator[0].Name)
# Packer's wrapper exits with $LASTEXITCODE, which a native command may have left.
exit 0
