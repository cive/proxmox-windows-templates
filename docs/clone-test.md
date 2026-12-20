# Two-clone test

**English** | [日本語](clone-test.ja.md)

Clone the same Windows 11 Enterprise Evaluation template twice, give each clone its own static IP and initial password, and record three checks per VM ID. This page holds the procedure and its results. It extends the `qm` procedure in [Cloning and the first connection](clones.md#cloning-with-qm) to two clones and a restart.

| | Pass condition (per VM ID) |
|---|---|
| ① | The guest agent reports the IPv4 address and prefix length configured for that VM |
| ② | Ansible's `win_ping` returns `pong` with that VM's credentials: the built-in `Administrator` and that VM's `cipassword` |
| ③ | ① and ② still pass after a restart |

- Not a pass condition: the Windows host name matching the Proxmox VM name. The current implementation lets Windows generate the name (`ComputerName` is `*` in the answer file, and the Cloudbase-Init host name plugin is not used). DNS is not a pass condition either.
- Recorded, but not a pass condition: the other VM's password is rejected. This shows that the two clones received different passwords.

## Results

**Run on 2026-12-20: both VMs passed ①, ② and ③.** Times are in Japan time.

| Check | VM 291 (`pwt-test-a`) | VM 292 (`pwt-test-b`) |
|---|---|---|
| `ipconfig0` | `ip=192.168.56.95/24` | `ip=192.168.56.96/24` |
| MAC address of `net0` | `BC:24:11:9E:0E:AA` | `BC:24:11:36:43:C1` |
| Started at | 15:48:55 | 15:48:56 |
| ① Guest agent reported the address at | 15:50:25: `192.168.56.95/24`, MAC equal to `net0` | 15:50:27: `192.168.56.96/24`, MAC equal to `net0` |
| ② `win_ping` with this VM's password | 15:50:55 `SUCCESS`, `"ping": "pong"` | 15:51:00 `SUCCESS`, `"ping": "pong"` |
| The other VM's password (must be rejected) | 15:51:04 rejected (`ntlm: the specified credentials were rejected by the server`) | 15:51:04 rejected (same message) |
| Restarted at (`qm reboot` finished) | 15:51:27 | 15:51:34 |
| ③ ① after the restart | 15:51:48 reported (same MAC) | 15:51:49 reported (same MAC) |
| ③ ② after the restart | 15:51:51 timed out (`ConnectTimeoutError`); 15:53:35 `SUCCESS` | 15:52:21 timed out (same); 15:53:50 `SUCCESS` |
| Verdict | ①②③ pass | ①②③ pass |
| Notes | Windows host name `WIN-88GMVCM911K` (not a pass condition). No evaluation shutdown | Windows host name `WIN-BU2K5HH39SS` (not a pass condition). No evaluation shutdown |

- For ①, besides the configured address, both VMs reported only 127.0.0.1. No 169.254.x.x or build address remained.
- The first `win_ping` of ③ failed because the WinRM service starts delayed, about two minutes (128 seconds) after Windows. Step 6 therefore waits for port 5985 before `win_ping`.
- Each full clone took about 50 seconds. `qm config` showed one `cipassword` line (`**********`) for each VM.

Other recorded values:

| Item | Value |
|---|---|
| Proxmox VE | `pve-manager/9.3.1` (kernel 7.0.14-30-pve) |
| Template | VM 101 `tmpl-win11-eval`, `Built` 2026-12-19 15:12 UTC in its description; Windows from `26300.9457...CLIENTENTERPRISEEVAL...ja-jp.iso`, image 1 (EnterpriseEval) |
| Management host | Ubuntu 24.04 (WSL 2), ansible-core 2.21.7, pywinrm 0.5.0, ansible.windows 3.9.2. Source address seen by the VMs: 192.168.56.1 (NAT on the Hyper-V host) |
| Password check | The published record files were checked for both passwords as in [What not to publish](#what-not-to-publish); neither is there |

After this test, the same two VMs were also used to check the cleanup steps and what changes of the Cloud-Init values do ([Test status](test-status.md#cleanup-and-when-cloudbase-init-runs-again)). The earlier checks with one clone per template are recorded separately, in [Test status](test-status.md#one-clone-per-template-earlier-records).

## Background

A Proxmox forum post from April 2020, [Cloudbase-init set DNS and Windows administrator password problem in PVE 6.1](https://forum.proxmox.com/threads/cloudbase-init-set-dns-and-windows-administrator-password-problem-in-pve-6-1.69026/), reports that after an upgrade from Proxmox VE 5.4 to 6.1, Cloud-Init no longer set the Windows password on clones. The Cloudbase-Init log showed a warning that the password had not been set (`Cannot execute plugin as the password has not been set ...`). The post itself says nothing about DNS or IP addresses despite the title, and the thread records no fix. A Proxmox staff reply at the time said that Cloud-Init for Windows was not officially supported.

This test does not show that the reported problem is fixed, and Proxmox VE 6.1 was not tested. It records what works with the current setup: Proxmox VE 9.3.1, Cloudbase-Init 1.1.9, and this repository's template.

From the source code, the expected behavior is as follows.

- When the VM's `ostype` is a Windows type, Proxmox VE writes `cipassword` in plain text to `admin_pass` in the config drive's (configdrive2) `meta_data.json`. It writes the network settings per `ethN` and writes no MAC address ([qemu-server `Cloudinit.pm`](https://github.com/proxmox/qemu-server/blob/master/src/PVE/QemuServer/Cloudinit.pm)).
- If `cipassword` is set while `ostype` is not a Windows type, Proxmox stores a hash, and Cloudbase-Init uses that hash as the password ([Proxmox VE documentation](https://pve.proxmox.com/pve-docs/chapter-qm.html), Cloud-Init on Windows). The template is built with `ostype` `win11`, and its clones inherit it.
- With `inject_user_password=true`, Cloudbase-Init 1.1.9 sets `admin_pass` as the built-in Administrator's password. Without `admin_pass`, it sets a random password ([`setuserpassword.py`](https://github.com/cloudbase/cloudbase-init/blob/1.1.9/cloudbaseinit/plugins/common/setuserpassword.py)).
- Cloudbase-Init records finished plugins per instance ID, the `uuid` in `meta_data.json`. Proxmox derives it from the user data and the network settings. Unless the Cloud-Init values change, the password and network plugins do not run again on a restart ([`init.py`](https://github.com/cloudbase/cloudbase-init/blob/1.1.9/cloudbaseinit/init.py)). This is why ③ is expected to pass.
- Cloudbase-Init runs the next plugin even when one fails. The IP is set even if setting the password failed, so ① alone does not show ②.

Besides ①, ② and ③, the tests of 2026-12-20 also confirmed on real hardware the random password without `admin_pass`, and that the plugins do not run again while the instance ID stays the same ([When Cloudbase-Init runs again](clones.md#when-cloudbase-init-runs-again)). On VM 291's first start, the Cloudbase-Init log showed `Using admin_pass metadata user password` and `Password succesfully updated for user Administrator` (VM 292's log was not read).

## What you need

- A Windows 11 Enterprise Evaluation template built with `windows-11-enterprise-eval.pkrvars.hcl`.
- A root shell on the Proxmox node. To do the same with a non-root API token, it needs `VM.Clone` on the template, `VM.Allocate` for the new VMs, `VM.Config.Cloudinit`, `VM.PowerMgmt`, `VM.Audit`, `VM.GuestAgent.Audit` to query the guest agent, `Datastore.AllocateSpace` on the storage, and `SDN.Use` on the bridge (read from the source; this exact set is not tested). The Packer token from step 1 of the README has neither `VM.Clone` nor `VM.GuestAgent.Audit`.
- A management host with Ansible (ansible-core), `pywinrm` in the same Python environment, and the `ansible.windows` collection. It must connect from an address that `bootstrap_winrm_remote_address` allows (by default, the clones' subnet).
- Two unused VM IDs and two unused IPv4 addresses outside any DHCP range.
- Two different initial passwords that meet the guest's password policy. Do not write them to a file or a command line; type them when prompted.
- Time: an evaluation clone may shut down about an hour after it starts ([Telling the evaluation shutdown apart](#telling-the-evaluation-shutdown-apart)). Finish the checks on each clone within an hour of its start.

The examples use the values of the results above; replace them with your own. In the test environment, VM IDs 191 and 192 and the addresses .91 and .92 belonged to other VMs, so the test used 291, 292, .95 and .96.

| | VM A | VM B |
|---|---|---|
| Template VM ID | 101 | 101 |
| VM ID | 291 | 292 |
| Proxmox VM name | `pwt-test-a` | `pwt-test-b` |
| `ipconfig0` | `ip=192.168.56.95/24` | `ip=192.168.56.96/24` |

## Procedure

Run node commands in a root Bash shell and Ansible commands on the management host. Use the times that the commands print (`date -Is`) for the record.

### 1. Check the template and free resources (node)

```bash
TEMPLATE=101   # VM ID of the Windows 11 Enterprise Evaluation template
pveversion
qm config "$TEMPLATE" | grep -E '^(name|ostype|template|agent|net0|ide[0-9]|description):'
qm status 291; qm status 292
grep -lE 'ip=192\.168\.56\.9[56]/' /etc/pve/nodes/*/qemu-server/*.conf
```

- The template shows `template: 1`, `ostype: win11`, `agent: 1`, and a drive marked `cloudinit`.
- Both `qm status` commands end with "does not exist": those VM IDs are free.
- The last `grep` prints nothing: no other VM uses the addresses in its `ipconfig`. Also run `ping -c 2 192.168.56.95` and then `ip neigh show 192.168.56.95` on a host in the same subnet; no MAC address (`lladdr`) should appear.

### 2. Clone twice and set the values (node)

Type a different password for each VM when prompted. It is not echoed.

```bash
(
  set -e
  for spec in '291 pwt-test-a 192.168.56.95/24' '292 pwt-test-b 192.168.56.96/24'; do
    set -- $spec
    qm clone "$TEMPLATE" "$1" --name "$2" --full
    qm set "$1" --ipconfig0 "ip=$3"
    read -r -s -p "Initial password for VM $1: " PW
    printf '\n'
    qm set "$1" --cipassword "$PW"
    unset PW
  done
)
for id in 291 292; do
  echo "== VM $id"
  qm config "$id" | grep -E '^(name|ostype|ipconfig0|net0|agent|ide[0-9]):'
  qm config "$id" | grep -c '^cipassword:'
done
```

- Without `--full`, `qm clone` makes a linked clone of a template.
- A final count of 1 means `cipassword` is set. `qm config` masks the value as `**********`, and `qm set` prints `-cipassword <hidden>`.

### 3. Start the clones (node)

```bash
for id in 291 292; do qm start "$id" && echo "$(date -Is) VM $id started"; done
```

### 4. ① Does the guest agent report the configured IP? (node)

Load these two functions into the same shell.

```bash
ga_ipv4() {  # ga_ipv4 <VM ID>: one line per IPv4 address the guest agent reports: address/prefix, adapter name, MAC
  local json
  json=$(qm guest cmd "$1" network-get-interfaces) || return
  printf '%s' "$json" | perl -CO -MJSON::PP -0777 -ne '
    for my $if (@{ decode_json($_) }) {
      for my $ip (@{ $if->{"ip-addresses"} || [] }) {
        next unless $ip->{"ip-address-type"} eq "ipv4";
        printf "%s/%s\t%s\t%s\n", $ip->{"ip-address"}, $ip->{prefix}, $if->{name}, $if->{"hardware-address"} // "-";
      }
    }'
}
wait_ga_ip() {  # wait_ga_ip <VM ID> <address/prefix> [seconds to wait, default 900]
  local deadline=$(( $(date +%s) + ${3:-900} ))
  while :; do
    if ga_ipv4 "$1" 2>/dev/null | cut -f1 | grep -qxF "$2"; then
      echo "$(date -Is) VM $1: the guest agent reports $2"
      return 0
    fi
    if [ "$(date +%s)" -ge "$deadline" ]; then
      echo "$(date -Is) VM $1: $2 was not reported"
      return 1
    fi
    sleep 10
  done
}
```

```bash
wait_ga_ip 291 192.168.56.95/24; ga_ipv4 291; qm config 291 | grep '^net0:'
wait_ga_ip 292 192.168.56.96/24; ga_ipv4 292; qm config 292 | grep '^net0:'
```

① passes when `wait_ga_ip` prints "reports" and the MAC on that address's line matches the MAC of `net0` (ignore upper and lower case). Also check that no 169.254.x.x address or build address (`build_ip`) remains. If the address does not appear within 15 minutes, see [The configured IP does not appear](../TROUBLESHOOTING.md#the-configured-ip-does-not-appear).

### 5. ② `win_ping` with that VM's credentials (management host)

```bash
winrm_vars='ansible_connection=winrm ansible_port=5985 ansible_winrm_scheme=http ansible_winrm_transport=ntlm ansible_winrm_message_encryption=always'
win_ping() {  # win_ping <IPv4>: type the password when prompted
  date -Is
  ansible -i "$1," all -m ansible.windows.win_ping -u Administrator --ask-pass -e "$winrm_vars"
}
win_ping 192.168.56.95   # type VM 291's password
win_ping 192.168.56.96   # type VM 292's password
```

`--ask-pass` prompts `SSH password:` even for WinRM. ② passes when the output shows `192.168.56.95 | SUCCESS` and `"ping": "pong"`.

Then check, once per VM, that the other VM's password is rejected. Repeated failures can lock the account.

```bash
win_ping 192.168.56.95   # type VM 292's password
win_ping 192.168.56.96   # type VM 291's password
```

The expected output is `UNREACHABLE!` with `ntlm: the specified credentials were rejected by the server`.

### 6. ③ Restart, then repeat ① and ②

On the node, restart the clones from Proxmox. `qm reboot` shuts a VM down and starts it again.

```bash
for id in 291 292; do qm reboot "$id" && echo "$(date -Is) VM $id rebooted"; done
wait_ga_ip 291 192.168.56.95/24; ga_ipv4 291
wait_ga_ip 292 192.168.56.96/24; ga_ipv4 292
```

The WinRM service starts delayed, about two minutes after the address appears. On the management host, wait until port 5985 answers, then run `win_ping` with each VM's password (the first two `win_ping` lines of step 5).

```bash
wait_winrm() {  # wait_winrm <IPv4> [seconds to wait, default 600]: wait until TCP 5985 accepts a connection
  if timeout "${2:-600}" bash -c "until timeout 3 bash -c '</dev/tcp/$1/5985' 2>/dev/null; do sleep 5; done"; then
    echo "$(date -Is) $1: 5985 accepts connections"
  else
    echo "$(date -Is) $1: 5985 did not answer"
    return 1
  fi
}
wait_winrm 192.168.56.95 && win_ping 192.168.56.95   # type VM 291's password
wait_winrm 192.168.56.96 && win_ping 192.168.56.96   # type VM 292's password
```

③ passes when ① and ② pass on both VMs. If you also test a restart from inside Windows, note the method.

## Telling the evaluation shutdown apart

Microsoft states that if the Windows 11 Enterprise evaluation is not activated after installation, or its evaluation period (90 days) expires, "the PC will shut down every hour" ([Windows 11 Enterprise | Microsoft Evaluation Center](https://www.microsoft.com/en-gb/evalcenter/download-windows-11-enterprise), Installation Guidelines). Clones of this template start unactivated, because the template skips automatic activation (`SkipAutoActivation`), and they have no gateway by default. The evaluation build 26300.9457 in the test environment has also passed its evaluation end date (see the comment in `windows-11-enterprise-eval.pkrvars.hcl`). This shutdown is not a template fault: record it as "evaluation shutdown" in the notes, separate from the pass conditions.

If a VM stops during the test, check the following before you record it.

1. Did it stop about an hour after its last start? Compare with the recorded times.
2. Is there no Proxmox stop or shutdown task at that time? A guest that shuts itself down leaves no task. A restart from Proxmox leaves a `qmreboot` and a `qmstart` task.

   ```bash
   pvenode task list --vmid 291
   ```

3. Start the VM again, then read event 1074 in the Windows System log (which process asked for the shutdown, and why) and the license state. A `LicenseStatus` of 1 is Licensed (activated), 0 is Unlicensed, and 2 to 6 are grace or notification states. `GracePeriodRemaining` is the time left, in minutes, before notification mode ([SoftwareLicensingProduct class](https://learn.microsoft.com/en-us/previous-versions/windows/desktop/sppwmi/softwarelicensingproduct)).

   ```bash
   ansible -i '192.168.56.95,' all -m ansible.windows.win_shell -u Administrator --ask-pass -e "$winrm_vars" \
     -a "Get-WinEvent -FilterHashtable @{LogName='System'; Id=1074} -MaxEvents 3 | Format-List TimeCreated, Message; Get-CimInstance SoftwareLicensingProduct -Filter 'PartialProductKey IS NOT NULL' | Where-Object Name -like 'Windows*' | Format-List Name, LicenseStatus, GracePeriodRemaining"
   ```

If the three checks do not all agree, record the cause as unknown. Failures within minutes of the first start, such as a missing IP or rejected credentials, are not the evaluation shutdown.

In the test of 2026-12-20, neither VM stopped (both were destroyed within the hour). Check 3 showed `LicenseStatus` 5 (Notification) and `GracePeriodRemaining` 0. The latest event 1074 was the "Legacy API shutdown" by `wininit.exe` from the `qm reboot` of step 6 (shown in the display language).

## What not to publish

Leave these out of published results:

- Passwords. This procedure never writes them to a file or a command line.
- The output of `qm cloudinit dump <VM ID> user`. For a Windows VM, it contains `cipassword` in plain text (`meta` and `network` do not).
- The contents of the Cloud-Init drive: `meta_data.json` and `user_data` contain `cipassword` in plain text.
- The contents of `/etc/pve/qemu-server/<VM ID>.conf`. For a Windows VM, it holds `cipassword` in plain text (`qm config` masks it).
- Ansible debug output (`-vvvv` and higher), unless you have checked it first.

Safe to publish: the output of `ga_ipv4` and `wait_ga_ip`, the `qm config` lines from steps 1 and 2, whether `cipassword` is set (the `grep -c` count), Ansible's result lines (`SUCCESS` or `UNREACHABLE!` and `msg`), times, and versions.

Before you publish, check that the record files do not contain a password. The password goes to `grep` as a file, not on its command line. `./records` is the folder with the records.

```bash
( read -r -s -p 'Password: ' PW && printf '\n' && [ -n "$PW" ] && grep -rlF -f <(printf '%s\n' "$PW") ./records; unset PW )
```

No output means the password is not there. Run it once for each VM's password.

## Clean up

Destroy the test VMs. This also removes their disks and the Cloud-Init drives that hold the passwords. The cleanup in [After the first connection](clones.md#after-the-first-connection) is for VMs that go into production and is not needed here.

```bash
for id in 291 292; do qm stop "$id"; qm destroy "$id"; done
```

If you created an API token or user for the test, remove it as well (for example, `pveum user delete pwt-test@pve`).
