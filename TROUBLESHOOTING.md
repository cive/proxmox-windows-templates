# Troubleshooting

**English** | [日本語](TROUBLESHOOTING.ja.md)

Find the symptom, then work through its checks in order. The procedures themselves are in the [README](README.md) and in [Cloning and the first connection](docs/clones.md).

- [Build](#build)
- [Cloned VMs](#cloned-vms)
  - [Reading the guest from the node](#reading-the-guest-from-the-node)
  - [The guest agent does not respond](#the-guest-agent-does-not-respond)
  - [The configured IP does not appear](#the-configured-ip-does-not-appear)
  - [WinRM cannot be reached](#winrm-cannot-be-reached)
  - [The credentials are rejected](#the-credentials-are-rejected)
  - [An OOBE account page appears after signing in](#an-oobe-account-page-appears-after-signing-in)
- [Evaluation shuts down every hour](#evaluation-shuts-down-every-hour)

## Build

| Symptom | What to check |
|---|---|
| Packer keeps waiting for WinRM | The Proxmox console: is Setup stuck on a screen? `C:\Windows\Setup\Scripts\Initialize-PackerBuild.log` in the guest. Proxy variables on the Packer host, and whether the host is on the same subnet as `build_ip` ([checks before a build](docs/build.ja.md#始める前に確かめること), Japanese). |
| The ISO upload fails | Free space in `/var/tmp` and in the ISO storage on the node, the type and content types of `iso_storage_pool`, and the token's ACLs (same checks). |
| After the upload, creating the VM fails because the ISO is not found | The file name behind `windows_iso_path`. Proxmox replaces characters other than letters, digits and `_.-` with `_` when it saves the file. |
| The VM passes "Press any key to boot from CD or DVD" and ends up in the UEFI screen | Change `boot_wait`. The keys are sent for about 15 seconds. You can also use an ISO that needs no key ([Configure the Windows ISO](README.md#configure-the-windows-iso)). |
| Windows Boot Manager stops at "Windows Setup [EMS Enabled]" | In the report, pressing Enter let it go on (not reproduced with the Evaluation ISO here). Sending no keys (`host/make-noprompt-iso.sh` with `windows_iso_noprompt = true`) has been checked with the Evaluation ISO only. Whether this screen then stays away is unknown ([No-prompt boot ISO test](docs/noprompt-iso-test.md)). |
| With `windows_iso_noprompt = true`, Packer keeps waiting for WinRM and the console shows "BdsDxe: No bootable option or device was found." | The ISO is an unmodified one. Without keys, an unmodified ISO does not start Setup. Point the variable file to an ISO made by `host/make-noprompt-iso.sh`, or remove the `windows_iso_noprompt` line. |
| The build stops with "A restart is still pending: ..." | A flag remained at the final check before Sysprep. Check the flag, registry key, OS build and number of extra restarts in the message. In `Restarting (n of N, ...)`, `N` is `max_pending_restarts` (default 3, range 0–10). Keep the VM with `-on-error=abort` and check that key and `C:\Windows\Logs\CBS\CBS.log`. Do not delete the flag by hand ([pending restarts before Sysprep](docs/build.ja.md#sysprep-の前の再起動待ち), Japanese). |
| A Windows 10 or Windows 11 build stops on an OOBE account page (such as "Who's going to use this device?") | Whether the oobeSystem pass of the answer file creates an account. On client editions `HideLocalAccountScreen` has no effect, and OOBE does not go on until a user exists. This repository creates `pwtbuild` only when `windows_installation_type = "Client"`. Check that the variable file you copied from a sample sets `windows_installation_type` to `Client` ([OOBE account of client editions](docs/build.ja.md#クライアント版の-oobe-用アカウント), Japanese). |
| The build stops with "The client OOBE account pwtbuild that the answer file creates is missing." | The account of the answer file was not created. In a VM kept with `-on-error=abort`, read `C:\Windows\Panther\setupact.log` and `setuperr.log` for the oobeSystem pass of `Microsoft-Windows-Shell-Setup` (same page). |
| "Waiting up to ... minutes for VM ... to shut down after Sysprep" ends in a timeout | Sysprep failed. Keep the VM with `-on-error=abort` and read `C:\Windows\Setup\Scripts\Invoke-TemplateSysprep.log` (it also copies the end of `setuperr.log`) and `C:\Windows\System32\Sysprep\Panther\`. |
| "The Proxmox API refused the token" | Check the token ID (`proxmox_username`) and the secret. The wait after Sysprep and `host/fetch-virtio-win.sh` read the secret from `PROXMOX_TOKEN`; if you pass it with `-var`, also put it in `PROXMOX_TOKEN`. |
| `host/fetch-virtio-win.sh` stops with "The token may not do this (HTTP 403)" | The token needs `Sys.AccessNetwork` on the node (`/nodes/<node>`) and `Datastore.AllocateTemplate` on the ISO storage (`WindowsTemplateMedia` in step 1 of the README). Without that privilege, download with `pvesh` as root on the node, or upload the ISO yourself ([media details](docs/build.ja.md#メディアの詳細), Japanese). |
| `host/fetch-virtio-win.sh` stops with "Could not connect to the Proxmox API" | curl prints the reason just before. For a certificate error, set `SSL_CERT_FILE` to the cluster CA (`/etc/pve/pve-root-ca.pem` on the node), as for the build. |
| The build VM of the Windows 11 Enterprise Evaluation powers off mid-build | See [Evaluation shuts down every hour](#evaluation-shuts-down-every-hour). The build must finish within an hour of the VM's start. |

## Cloned VMs

Find where [5. Using the template](README.md#5-using-the-template) stopped, then work through the checks in order. Do the same when `terraform apply` or `terraform test` keeps waiting for the address. The examples use VM 190 at 192.168.56.90.

### Reading the guest from the node

Even when the network does not reach the VM, root on the node can read the guest's registry and logs through the guest agent. Japanese text in the output of `qm guest exec` comes out garbled (for example, `イーサネット` appears as `C[Tlbg`). `ga_text` below decodes the output of Japanese Windows (code page 932); for another display language, replace `cp932` with that system's OEM code page, such as `cp437`.

```bash
ga_text() {  # ga_text <VM ID> <PowerShell command>: run it through the guest agent and print readable output
  qm guest exec "$1" -- powershell.exe -NoProfile -Command "$2" | python3 -c '
import json, sys
r = json.load(sys.stdin)
for key in ("out-data", "err-data"):
    sys.stdout.write(r.get(key, "").encode("latin-1").decode("cp932"))'
}
ga_text 190 "reg query 'HKLM\SOFTWARE\ProxmoxWindowsTemplates\Clone'"
ga_text 190 "Get-Content C:\Windows\Setup\Scripts\Initialize-Clone.log"
ga_text 190 "Select-String -Path 'C:\Program Files\Cloudbase Solutions\Cloudbase-Init\log\cloudbase-init.log' -Pattern 'failed with error'"
```

On a Windows 11 clone, the first run may fail with `got timeout`; wait about 30 seconds and run it again (item 3 of [The guest agent does not respond](#the-guest-agent-does-not-respond)).

A healthy clone prints the following (from a clone of the Windows 11 Enterprise Evaluation template; times in UTC), and no `failed with error` lines.

```text
HKEY_LOCAL_MACHINE\SOFTWARE\ProxmoxWindowsTemplates\Clone
    Status    REG_SZ    ready
    Initialized    REG_SZ    2026-12-20T07:23:19.4758724Z

2026-12-20T07:23:15.0614043Z Removed the build firewall rule.
2026-12-20T07:23:16.8377328Z Removed the build HTTPS listener and its certificate.
2026-12-20T07:23:17.2972513Z Opened the bootstrap WinRM HTTP listener for LocalSubnet.
2026-12-20T07:23:18.6310577Z Removed the OOBE account defaultuser0.
2026-12-20T07:23:19.4778906Z Started cloudbase-init; the clone is ready once its static address appears.
```

- `Status` is `running` while the first-boot script runs, `ready` when it has finished, and `failed: <reason>` if it stopped.
- `Removed the OOBE account defaultuser0.` appears only when that account existed (Windows 11).
- The current revision also prints `Turned OOBE off for the next sign-in (LaunchUserOOBE was 1, now 0).` when it clears the OOBE values. The example above is from before that step.
- `Skipping password reset, service running as a built-in account: LocalSystem` appears in `cloudbase-init.log` at every start. It is about the account of the Cloudbase-Init service, not about the Administrator password.

### The guest agent does not respond

`qm guest cmd 190 ping` fails, for example with `QEMU guest agent is not running`.

1. Check `qm status 190`. A Windows 11 Enterprise Evaluation clone that stopped about an hour after its start has hit the [evaluation shutdown](#evaluation-shuts-down-every-hour), not a template fault.
2. Check whether the first boot is still running. For about the first minute, Windows Setup is still at work (Windows restarts once on its own), and the agent has not started yet. Also open the VM console in the web UI and look for a setup screen or an error.
3. Check whether this is right after the first `qm guest exec` on a Windows 11 clone. Where the clone's DNS server does not answer, the guest agent may answer nothing for 12 to 24 seconds after the first `qm guest exec` (`got timeout`, then `QEMU guest agent is not running`). With Smart App Control in evaluation mode, starting the command waits for Microsoft Defender to query its cloud, and that wait lasts until the name lookup times out. In the test environment it did not happen again on the same clone, even after a restart. Wait about 30 seconds and try again ([Test status](docs/test-status.md#why-the-guest-agent-stops-answering-for-a-while)). To avoid it, use a template built with `disable_smart_app_control = true` ([Build details](docs/build.ja.md#スマート-アプリ-コントロール), Japanese).
4. Check that `qm config 190` shows `agent: 1`. Clones inherit it from the template.

### The configured IP does not appear

The guest agent answers but reports only 169.254.x.x or another address.

1. Check `qm config 190`: `ipconfig0` is set, `ostype` is `win10` or `win11`, and one drive (usually `ide0`) is marked `cloudinit`.
2. Changes made while the VM runs stay pending (`qm pending 190` shows them) until Proxmox starts the VM again: `qm shutdown 190`, then `qm start 190`. A restart inside Windows does not apply them.
3. Read `Status` and `Initialize-Clone.log` ([Reading the guest from the node](#reading-the-guest-from-the-node)). `running` means the first-boot script has not finished. `failed: ...` means that it stopped before it started Cloudbase-Init, and says why.
4. Look for `failed with error` lines in `cloudbase-init.log`.
5. With more than one NIC: Proxmox writes no MAC address into the network settings it gives Windows, so Cloudbase-Init 1.1.9 assigns `ipconfigN` to the N-th adapter in the order of the Windows adapter names. This is read from the source and not tested.
6. A Windows 11 clone whose `Status` fails with "WinRM firewall exception will not work since one of the network connection types on this machine is set to Public" (shown in the display language): client editions of Windows refuse writes to the WinRM service configuration (`winrm/config/service`) while a network is Public, even writes of the current values. Until Cloudbase-Init assigns the static address, the clone's network is an unidentified network and therefore Public. `Initialize-Clone.ps1` writes a value only when it differs. If you change the script, do not add unconditional writes.

### WinRM cannot be reached

Ansible reports `UNREACHABLE!` with `HTTPConnectionPool(...): Max retries exceeded`, followed by `Connection refused` or `timed out`.

1. Check whether the VM has just restarted. The WinRM service starts as Automatic (Delayed Start). In the test environment it opened about two minutes (128 seconds) after Windows started, while the guest agent reported the address after about 20 seconds; connections in between failed with `ConnectTimeoutError` (`timed out`). Wait until port 5985 answers, then try again ([how to wait](docs/clones.md#winrm-after-a-restart)). On the first boot, WinRM is already listening when the address appears.
2. Check that the management host's address is within `bootstrap_winrm_remote_address`. The default, `LocalSubnet`, admits only the clone's own subnet. Behind a router or NAT, the source address that the VM sees is what counts.
3. From another subnet, the clone also needs a gateway, for example `--ipconfig0 ip=192.168.56.90/24,gw=192.168.56.1`.
4. Check the proxy variables on the management host (`http_proxy`, `HTTP_PROXY`): pywinrm sends HTTP through them. Add the clone's address to `no_proxy`.
5. Inside the guest, check the HTTP listener and the firewall rule, with `ga_text` from [Reading the guest from the node](#reading-the-guest-from-the-node):

   ```bash
   ga_text 190 "winrm enumerate winrm/config/listener"
   ga_text 190 "(Get-NetFirewallRule -Name ProxmoxWindowsTemplates-Bootstrap-WinRM-HTTP-In | Get-NetFirewallAddressFilter).RemoteAddress"
   ```

   In a healthy clone, the listener shows `Transport = HTTP` and `Port = 5985`, with the `ipconfig0` address under `ListeningOn`, and the rule's remote address is `bootstrap_winrm_remote_address` (`LocalSubnet` by default).

### The credentials are rejected

Ansible reports `the specified credentials were rejected by the server`. pywinrm reports every HTTP 401 this way.

1. The user is the built-in `Administrator` (`ciuser` is not used), and the password is that VM's `cipassword`. With several clones, check that you did not mix them up.
2. Use transport `ntlm` with message encryption `always`. Basic and unencrypted WinRM are disabled, and a Basic attempt also ends in a 401.
3. Check that `qm config 190 | grep -c '^cipassword:'` prints 1. If the VM started without `cipassword`, Cloudbase-Init set a random password that nobody knows. Shut the VM down, set `cipassword`, and start it. Cloudbase-Init runs again only when the Cloud-Init data that Proxmox generates is a combination this VM has not processed yet: going back to values the VM already used does not make it run again. Use a password this VM has not had, or also change another value such as the VM name ([When Cloudbase-Init runs again](docs/clones.md#when-cloudbase-init-runs-again)).
4. `ostype` must be a Windows type when `cipassword` is set. Otherwise Proxmox stores a hash, and Cloudbase-Init sets that hash as the password. Set a Windows `ostype`, set `cipassword` again, then shut the VM down and start it.
5. Check what Cloudbase-Init did with the password. If the guest's password policy (length, complexity) rejects the password, it is not set, but Cloudbase-Init goes on and still assigns the address. A visible address does not prove that the password was set.

   ```bash
   ga_text 190 "Select-String -Path 'C:\Program Files\Cloudbase Solutions\Cloudbase-Init\log\cloudbase-init.log' -Pattern 'SetUserPasswordPlugin|admin_pass|succesfully updated|failed with error'"
   ```

   `Using admin_pass metadata user password` followed by `Password succesfully updated for user Administrator` (spelled as in the log) means that `cipassword` was set. `Password succesfully updated` without the `admin_pass` line means a random password.

6. Check whether your configuration tool changed the password after the first connection. Also, while Cloudbase-Init is still enabled, a change of the Cloud-Init values (including the VM name) followed by a start resets the password to `cipassword`.

### An OOBE account page appears after signing in

On a Windows 11 clone, signing in as Administrator at the console leads to "Who's going to use this device?", which asks for a name, a password and security questions. Internet access makes no difference.

An earlier `Initialize-Clone.ps1` removed `defaultuser0`, the temporary account of OOBE, but left the registry values that ask for OOBE at the next sign-in. The current one clears them too, on the first boot.

1. Check the values. If `LaunchUserOOBE` is `0x1`, this is the problem.

   ```bash
   ga_text 190 "reg query 'HKLM\SOFTWARE\Microsoft\Windows\CurrentVersion\OOBE'"
   ```

2. Fix existing clones with the sample playbook [`clear-pending-oobe.yml`](docs/examples/ansible/clear-pending-oobe.yml). It sets `LaunchUserOOBE` to 0, removes `DefaultAccountAction`, `DefaultAccountSAMName` and `DefaultAccountSID`, and restarts Windows only if something changed. With `--check --diff` it shows the changes without making them.

   ```bash
   ansible-playbook -i '192.168.56.90,' -u Administrator --ask-pass \
     docs/examples/ansible/clear-pending-oobe.yml
   ```

3. For new clones, rebuild the template with the current revision.

No Microsoft documentation of these values has been found.

## Evaluation shuts down every hour

Microsoft states that if the Windows 11 Enterprise evaluation is not activated after installation, or its evaluation period (90 days) expires, the desktop background turns black, a notification says that the system is not genuine, and "the PC will shut down every hour" ([Windows 11 Enterprise | Microsoft Evaluation Center](https://www.microsoft.com/en-gb/evalcenter/download-windows-11-enterprise), Installation Guidelines). This is how the evaluation license works, not a template fault.

- Clones of this template start unactivated, because the template skips automatic activation (`SkipAutoActivation`). They also have no gateway by default. Activating an evaluation clone is not part of this template and has not been tested.
- The evaluation build 26300.9457 in the test environment has passed its evaluation end date (see the comment in `windows-11-enterprise-eval.pkrvars.hcl`). In earlier tests it powered off about an hour after every start. In the checks of 2026-12-20, the clones reported `LicenseStatus` 5 (Notification) and `GracePeriodRemaining` 0. Those clones were destroyed within the hour, so the shutdown itself was not observed then.
- Each build and each clone must finish its work within an hour of starting.

If a VM stops, tell the cause apart with these three checks.

1. Did it stop about an hour after its last start?
2. Is there no Proxmox stop or shutdown task at that time? A guest that shuts itself down leaves no task.

   ```bash
   pvenode task list --vmid 190
   ```

3. Start the VM again, then read event 1074 in the Windows System log (which process asked for the shutdown, and why) and the license state. A `LicenseStatus` of 1 is Licensed (activated), 0 is Unlicensed, and 2 to 6 are grace or notification states. `GracePeriodRemaining` is the time left, in minutes, before notification mode ([SoftwareLicensingProduct class](https://learn.microsoft.com/en-us/previous-versions/windows/desktop/sppwmi/softwarelicensingproduct)).

   ```bash
   ansible -i '192.168.56.90,' all -m ansible.windows.win_shell -u Administrator --ask-pass \
     -e 'ansible_connection=winrm ansible_port=5985 ansible_winrm_scheme=http ansible_winrm_transport=ntlm ansible_winrm_message_encryption=always' \
     -a "Get-WinEvent -FilterHashtable @{LogName='System'; Id=1074} -MaxEvents 3 | Format-List TimeCreated, Message; Get-CimInstance SoftwareLicensingProduct -Filter 'PartialProductKey IS NOT NULL' | Where-Object Name -like 'Windows*' | Format-List Name, LicenseStatus, GracePeriodRemaining"
   ```

   If WinRM does not answer, run the same PowerShell through `ga_text` ([Reading the guest from the node](#reading-the-guest-from-the-node)). In the test environment, event 1074 for a stop from Proxmox (`qm shutdown` or `qm reboot`) names `wininit.exe` with the reason "Legacy API shutdown" (shown in the display language). The event for the evaluation shutdown has not been observed yet.

If the three checks do not all agree, record the cause as unknown. Failures within minutes of the first start, such as a missing IP or rejected credentials, are not the evaluation shutdown.
