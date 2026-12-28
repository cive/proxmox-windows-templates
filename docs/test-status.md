# Test status

**English** | [日本語](test-status.ja.md)

What has been tested on real hardware, and what has not. The procedures are in the [README](../README.md) and in [Cloning and the first connection](clones.md).

## Test environment

| Component | Version |
|---|---|
| Proxmox VE | 9.3.1 (kernel 7.0.14-30-pve) |
| Packer | 1.15.4 (Proxmox plugin 1.2.4) |
| Packer host and management host | Ubuntu 24.04 (WSL 2) |
| Windows Server 2025 | Datacenter Evaluation 26100.32230 (Japanese) |
| Windows 11 Enterprise | Evaluation 26300.9457 (Japanese) |
| virtio-win | 0.1.302 |
| Cloudbase-Init | 1.1.9 |
| Ansible (checks of 2026-12-20) | ansible-core 2.21.7, pywinrm 0.5.0, ansible.windows 3.9.2 |
| Terraform (checks of 2026-12-20) | Terraform 1.15.7, bpg/proxmox 0.127.0 |
| ISO processing (checks of 2026-12-21 to 23) | xorriso 1.5.6, 7-Zip 23.01, wimlib-imagex 1.14.4 |

Proxmox VE ran nested in a Hyper-V VM with 32 GB of fixed memory, 12 processors and a 400 GB disk, with nested virtualization and MAC address spoofing enabled. A PC without Proxmox can be set up the same way. The node has a single bridge, `vmbr0` (no VLANs).

## One clone per template (earlier records)

These earlier checks cloned each of two templates once. They are recorded separately from the [checks of 2026-12-20](#checks-of-2026-12-20).

| Step | Result |
|---|---|
| Media | Builds used the MSI that `host/fetch-cloudbase-init.sh` downloaded from GitHub. A rerun, an existing file with another hash, a failed hash check, and Ctrl+C were also tested. |
| Build | `host/build.sh` built both templates. From VM creation to template: about 11 to 12 minutes for Windows Server 2025 and 13 to 14 minutes for Windows 11, about the same when both ran at once. About one minute from the start of Sysprep to the VM's shutdown. The temporary folder of `host/build.sh` does not remain after a build; that it is also removed after a failure or Ctrl+C was checked with a small script in place of Packer. |
| Cloning and first boot | Both templates were cloned with `qm clone`, `qm set` and `qm start`. About 90 seconds after the start, the clone had its static address, which Proxmox also showed through the guest agent. No build certificate, listener, firewall rule, answer file, Sysprep task or Packer temporary file remained, and Administrator was the only enabled account (on Windows 11, `defaultuser0` was removed). The first connection (HTTP 5985, NTLM, encrypted) signed in as Administrator; unencrypted connections and a wrong password were rejected. A restart before the first connection kept the address and the password. |
| Configuration tool | With an earlier template revision, Ansible built Active Directory on three clones from the first connection (switching to HTTPS, disabling Cloudbase-Init, joining the domain). After removing `cipassword` and the Cloud-Init drive and restarting, a rerun of the configuration changed nothing (`changed=0`) and its checks passed. Not yet repeated with the current template. |
| Hourly shutdown of the evaluation | The Windows 11 Enterprise Evaluation build 26300.9457 has passed its evaluation end date and powered off about an hour after every start ([Troubleshooting](../TROUBLESHOOTING.md#evaluation-shuts-down-every-hour)). |

## Checks of 2026-12-20

In the environment above, with the Windows 11 Enterprise Evaluation template built by this repository (`tmpl-win11-eval`, `Built` 2026-12-19 15:12 UTC in its description). Times are in Japan time.

### Two clones

Two full clones of the same template got different static IPs and initial passwords, and each VM ID was checked. The procedure, the records, and the background (how this relates to a Proxmox forum report from 2020) are in the [Two-clone test](clone-test.md).

| Pass condition | VM A | VM B |
|---|---|---|
| ① The guest agent reports the configured IP | pass (1 min 30 s after the start) | pass (1 min 31 s after the start) |
| ② `win_ping` passes with that VM's credentials | pass | pass |
| ③ ① and ② still pass after a restart | pass | pass |

- On both VMs, the other VM's password was rejected.
- Right after the restart, `win_ping` timed out on both VMs because WinRM opens late. A retry about two minutes later passed ([WinRM after a restart](clones.md#winrm-after-a-restart)).
- On both VMs, the Windows host name was one that Windows generated, starting with `WIN-`, unrelated to the VM name (not a pass condition).

### Terraform

bpg/proxmox cloned the same template, with a configuration that had the values written in and with the sample in [`docs/examples/terraform`](examples/terraform/) as is.

| Configuration | Check | Result |
|---|---|---|
| Values written in | `terraform apply` | Finished after 1 minute 32 seconds. WinRM already answered then, and `win_ping` passed with the `cipassword` password |
| Values written in | A configuration without `interface` (not started) | The template's `ide0` was used; no second Cloud-Init drive was created |
| Sample | `terraform test` | Passed. Creating and destroying the VM took 2 minutes 25 seconds |
| Sample | `terraform apply` (with `ipv4_gateway`), `terraform plan` and `terraform destroy` | The apply took 2 minutes 14 seconds. `win_ping` passed 5 seconds later, and another password was rejected. The Windows default gateway was the `ipv4_gateway` value. The plan reported "No changes"; the destroy took 8 seconds |

After the sample's apply, `qm guest exec` about 20 seconds after the address was reported failed with `got timeout`; a retry 24 seconds later got an answer. This is the same behavior as in [First start and reading the guest](#first-start-and-reading-the-guest) below; the cause is in [Why the guest agent stops answering for a while](#why-the-guest-agent-stops-answering-for-a-while).

What the clone keeps from the template, the `on_boot` default and the password in the state are in [Cloning with Terraform](clones.md#cloning-with-terraform).

### Cleanup, and when Cloudbase-Init runs again

- Steps 2 (stop and disable Cloudbase-Init) and 5 (shut the VM down, remove `cipassword` and the Cloud-Init drive) of the README's cleanup were done in this order. After a new start, `win_ping` passed with the same password, and Cloudbase-Init stayed disabled and stopped.
- What happens to the password when Cloud-Init values change while Cloudbase-Init is enabled: removing only `cipassword` led to a random password; going back to an earlier value did not make Cloudbase-Init run again; renaming the VM reset the password to `cipassword`. The table is in [When Cloudbase-Init runs again](clones.md#when-cloudbase-init-runs-again).
- The WinRM service is Automatic (Delayed Start). After a restart it started 128 seconds after Windows did, on both VMs.

### First start and reading the guest

Another clone was used to check `ga_text` from [Troubleshooting](../TROUBLESHOOTING.md#reading-the-guest-from-the-node), the healthy output, the WinRM listener, and the firewall rule. It had no `cipassword`, and no WinRM connection was made to it.

Its first start went as follows. The node's clock and the Windows clock (event log and log files) may differ by a few seconds.

1. 16:22:01 (node): `qm start`.
2. 16:22:07 (Windows): Windows starts. From 16:22:40 to 16:22:55, Windows Setup restarts Windows once.
3. 16:23:05 (Windows): the QEMU guest agent starts.
4. 16:23:15 to 16:23:19 (Windows): `Initialize-Clone.ps1` removes the build settings, opens the WinRM listener, and starts Cloudbase-Init.
5. 16:23:22 to 16:23:24 (Windows): Cloudbase-Init handles the password, the address and the volume, then stops.
6. 16:23:29 (node): the wait loop sees the address.

`qm guest exec` right after that failed with `got timeout`, followed by about 20 seconds of `QEMU guest agent is not running`. In the guest agent's log, about 24 seconds passed between receiving the `guest-exec` (16:23:27, Windows) and answering the next request (16:23:51, Windows), while the process kept running. In between, at 16:23:39 (Windows), the System log recorded a timed-out lookup of `wdcp.microsoft.com` (DNS Client event 1014). The next section explains why.

### Why the guest agent stops answering for a while

The pauses of the guest agent seen in "Terraform" and "First start and reading the guest" above were investigated with throwaway clones (three of Windows 11 Enterprise evaluation, one of Windows Server 2025 Datacenter evaluation). In this environment, the clones' DNS server does not answer queries.

| Clone | Condition | What ran | Guest agent |
|---|---|---|---|
| Windows 11 (1) | Two minutes after the address appeared; all 49 `ping`s before were answered | The first `qm guest exec` (`cmd.exe`) | Paused 12.1 seconds |
| Windows 11 (1) | Next | A new unsigned program | Paused 12.6 seconds |
| Windows 11 (1) | DNS server changed to 127.0.0.1 (name lookups fail at once) | A new unsigned program | No pause |
| Windows 11 (1) | DNS server restored, then a restart | The first `qm guest exec` after the restart | No pause |
| Windows 11 (1) | Smart App Control turned off, then a restart | A new unsigned program | No pause |
| Windows 11 (2) | Cloud-Init `nameserver` set to 127.0.0.1 | The first `qm guest exec` | No pause |
| Windows 11 (3) | Nothing changed | The first `qm guest exec`; a new unsigned program after a restart in evaluation mode | No pause (the query failed within a second) |
| Windows 11 (3) | Smart App Control turned off, then a restart | A new unsigned program | No pause |
| Windows Server 2025 | Nothing changed | The first `qm guest exec`; a new unsigned program | No pause |

Findings:

- In both pauses on clone (1), a Defender cloud protection (MAPS) request started right after the guest agent received the `guest-exec`, and it ended with a name-not-resolved error (0x80072ee7). At that moment, Defender's record (`LastMAPSFailureTime` in event 5007) was updated, and the guest agent answered the `ping`s it had queued. For the second pause the DNS client log was also collected: Defender's (`MsMpEng.exe`) lookup of `wdcp.microsoft.com`, its cloud protection endpoint, timed out after 12.0 seconds because the DNS server does not answer. The lookup of `wdcpalt.microsoft.com` that followed failed within milliseconds.
- In this Windows 11 template, Smart App Control is in evaluation mode (`SmartAppControlState` of `Get-MpComputerStatus` is `Eval`). When an app runs, Smart App Control sends information about it to Microsoft's Defender cloud service ([Microsoft Support](https://support.microsoft.com/en-us/topic/what-is-smart-app-control-285ea03d-fa88-4d56-882e-6698afdb7003)). On Windows 11 in evaluation mode, starting a new unsigned program made Defender query its cloud; on Windows 11 after turning Smart App Control off, and on Windows Server 2025, where it is off, it did not.
- The helper program that the guest agent uses to start commands (`C:\Program Files\Qemu-ga\gspawn-win64-helper-console.exe`) is unsigned. Since only the first `qm guest exec` of a clone paused, and later ones and those after a restart did not, the query is most likely made at the first start of this helper, and its result is kept across restarts (the logs do not name the file that was queried).
- How long the agent pauses depends on whether the lookup waits for the timeout. When lookups failed at once (with 127.0.0.1, and on clone (3)), there was no pause; on clone (1), the pause was one timeout, 12 seconds. Why lookups failed at once on clone (3) was not investigated. On the clone in the previous section that paused for 24 seconds, a timed-out lookup of `wdcp.microsoft.com` was recorded 12 seconds after the `guest-exec`, but the logs do not show what the other 12 seconds waited for.
- For the same reason, on a Windows 11 clone whose DNS server does not answer, the first start of any unsigned program can wait too (tested only for programs started through the guest agent).
- `terraform apply` and `terraform test` of the Terraform sample finished without meeting this pause. It was the first `qm guest exec` after them that paused.
- A clone of a template with Smart App Control turned off did not pause (next section).

### Template with Smart App Control turned off

A Windows 11 Enterprise evaluation template was built with `disable_smart_app_control = true`, and one full clone of it was tested. As above, the clone's DNS server does not answer queries.

| What was checked | Result |
|---|---|
| Build | Finished in 13 minutes 51 seconds. The build log showed `Turned Smart App Control off (VerifiedAndReputablePolicyState was 2, now 0).` |
| State of the clone | `SmartAppControlState` was `Off` and `VerifiedAndReputablePolicyState` was 0. Neither of the clone's two boots (during setup and after it) loaded a Smart App Control policy (CodeIntegrity event 3099); the boots during the build had loaded `VerifiedAndReputableDesktopEvaluation`. |
| The first `qm guest exec` | Run right after the address appeared, it finished in 1.5 seconds, as long as the second one: no pause (clone (1), in evaluation mode, paused for 12.1 seconds). |
| New unsigned programs | Two were started and finished in 1.6 and 1.5 seconds; each time the guest agent answered the next `ping` about 30 milliseconds later. The second was started when no other query was in flight, and in the 27 seconds that followed, Defender made no name lookups and recorded no cloud protection failures. |
| Microsoft Defender Antivirus | `AntivirusEnabled` and `RealTimeProtectionEnabled` stayed `True`. |
| First connection | `win_ping` succeeded with the `cipassword` password. |

- Defender still queries its cloud at times. While the PowerShell that wrote the first program ran, Defender began a lookup of `wdcp.microsoft.com`, which timed out (event 5007 was recorded too); what started it was not investigated. The guest agent kept answering meanwhile, and the first program, started during the lookup, did not wait.

### Passwords

- `qm config` masks `cipassword` as `**********`, and `qm set` prints `-cipassword <hidden>`. `qm pending` does not show it.
- It is in plain text in `/etc/pve/qemu-server/<VM ID>.conf`, in `qm cloudinit dump <VM ID> user`, and in `meta_data.json` and `user_data` on the Cloud-Init drive. `qm cloudinit dump` with `meta` or `network` does not contain it.
- The records of these checks were searched with `grep -F -f` (the value passed as a file) and contain no password and no token secret.

### Scripts and settings

- `host/fetch-cloudbase-init.sh`: the file was already there with the right hash, so nothing was downloaded, and the script succeeded.
- `host/fetch-virtio-win.sh`: with a token without `Sys.AccessNetwork`, it stopped with HTTP 403 and a message naming the missing privileges. With `WindowsTemplateMedia` from step 1 of the README, Proxmox checked the existing file's hash ("no need to download") and the script succeeded. `pveum acl delete` restored the previous state.
- `packer validate`: no errors with the evaluation files for Windows Server 2025, 2022 and 2019 and Windows 11 Enterprise (for Windows 11 also with `-var disable_smart_app_control=true`).
- The README's wait loop ended at once when the address was there, and printed "did not report" after its timeout for a wrong address.

### Evaluation license

The clones' `SoftwareLicensingProduct` showed `Name` `Windows(R), EnterpriseEval edition`, `LicenseStatus` 5 (Notification) and `GracePeriodRemaining` 0. The clones were destroyed within an hour of their start, so the hourly shutdown itself was not observed in these checks.

## Checks of 2026-12-21 to 23

The two reported problems were tried with Evaluation ISOs. The reported ISOs (the December Windows 11 Enterprise ISO from a Visual Studio subscription and a paid-license Windows Server 2025 ISO) were not used ([Not tested](#not-tested)).

| Check | Media | Result | Record |
|---|---|---|---|
| Pending restart before Sysprep | Windows 11 Enterprise Evaluation 26300.9457 | With the revision that fixed the limit at three restarts, all four paths behaved as expected: no restart needed, a flag cleared by a restart, a flag that stays to the limit, and a flag set by Windows. A clone of the template from the cleared-flag path reported its IP and passed `win_ping`. The current revision (`max_pending_restarts`) was checked without Proxmox for its steps and value range, and on a live node only on the path without a flag, in the build below | [Pending restart test](pending-restart-test.md) |
| No-prompt boot ISO (`host/make-noprompt-iso.sh`) | Windows Server 2025 Datacenter Evaluation 26100.32230 | With `install.wim` split into two `.swm` files and `efisys_noprompt.bin` as the UEFI boot image, Setup started with no keys, applied the image, booted the virtual disk, and the build went through to the end (once with the earlier revision and twice with the current one). The third build used no working copy: as the README's Quick Start says, it used the variable `windows_iso_noprompt = true` and `windows_iso_path`, which uploads the ISO from the Packer host. The original ISO did not boot without keys | [No-prompt boot ISO test](noprompt-iso-test.md) |

## Checks of 2026-12-28

Signing in as Administrator at the console of a Windows 11 clone led to the OOBE page "Who's going to use this device?", also without internet access. After [`clear-pending-oobe.yml`](examples/ansible/clear-pending-oobe.yml) it no longer appeared ([Troubleshooting](../TROUBLESHOOTING.md#an-oobe-account-page-appears-after-signing-in)). The earlier records contain no sign-in at the console.

## Configuration checks for licensed Windows Server 2025 and Windows 11 media

Both `sh host/validate-profiles.sh --samples` and `sh host/validate-profiles.sh --private` passed `packer validate` for Windows Server 2025 Datacenter (Desktop Experience and Server Core) and Windows 11 Enterprise. The `--private` run used temporary settings that referenced ISO files on Proxmox. These checks used no Windows ISO or live Proxmox node. See [Validate all three profiles](../README.md#validate-all-three-profiles).

## Not tested

- Build, Sysprep, cloning and first boot for Windows Server 2025 Datacenter Server Core, Windows Server 2022 and 2019, and Windows 10 Enterprise (22H2, LTSC 2021 and 2019).
- Building from Visual Studio subscription media (such as Windows 11 Enterprise business editions) or volume license media. The samples (`*.pkrvars.hcl.sample`) and the split between `setup_product_key` and `product_key` are checked only up to `packer validate` and the generated answer file. Uploading the ISO from the Packer host (`windows_iso_path`) was tried once, with a no-prompt ISO made from the Evaluation ISO.
- The two reported problems: a pending restart left before Sysprep with the December Windows 11 Enterprise ISO from a Visual Studio subscription, and a stop at "Windows Setup [EMS Enabled]" in Windows Boot Manager with a paid-license Windows Server 2025 ISO. Both were tried with Evaluation ISOs only, and those results are not taken as results with the reported ISOs. Steps to reproduce are under "Not verified" in each record ([pending restarts](pending-restart-test.md#not-verified), [boot ISO](noprompt-iso-test.md#not-verified)).
- Activation with a product key, such as a MAK, KMS or a Visual Studio subscription key. This is a separate item from building with that media. The template skips automatic activation (`SkipAutoActivation`), and activation is described only in [Build details](build.ja.md#プロダクトキー) (Japanese).
- Clones with two or more NICs, bridges other than `vmbr0`, VLAN tags, DHCP, and linked clones.
- Whether the guest agent pauses where the DNS server answers but the internet cannot be reached, or where the internet can be reached (tested only where the DNS server does not answer and where name lookups fail at once).
- `disable_smart_app_control` with Windows 11 media other than the evaluation media, or in builds of Windows without Smart App Control (Windows Server, Windows 10). Turning Smart App Control back on in a clone where it is off.
- The minimum privileges of a token for Terraform.
- The Terraform sample with Terraform versions other than 1.15.7, or from hosts other than Linux (WSL).
- A full Ansible Active Directory deployment with the current template (tested with an earlier revision).
- Older Proxmox VE versions such as 6.1. This repository does not claim to fix the problem reported in the forum ([Two-clone test](clone-test.md#background)).
- The current `Initialize-Clone.ps1`, which clears the OOBE values on the first boot. Only the playbook, which clears the same values, was run on a real clone. Clone a Windows 11 template built with this revision and sign in at the console to check it.

## Static tests

These checks need no Proxmox. Run them after a change.

```bash
python3 -m unittest tests/test_template.py
packer fmt -check .
```

The guest scripts go through the Windows PowerShell 5.1 parser, on Windows or from WSL. If WSL does not find `powershell.exe`, use `/mnt/c/Windows/System32/WindowsPowerShell/v1.0/powershell.exe`.

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File tests\Test-PowerShellSyntax.ps1
```

`packer validate` runs without a connection to Proxmox. Put a value of the right form in `PROXMOX_TOKEN` (for example `00000000-0000-0000-0000-000000000000`) and pass the two variable files as for a build. The `cloudbase_init_msi` file must exist on the Packer host, since it goes on the setup CD; the Windows ISO need not.

Check the Terraform sample as follows. `terraform init` downloads the provider from the registry.

```bash
terraform -chdir=docs/examples/terraform fmt -check
terraform -chdir=docs/examples/terraform init
terraform -chdir=docs/examples/terraform validate
```

The PowerShell 5.1 parser check (8 files) and the Terraform sample's `fmt -check` and `validate` passed on 2026-12-20. After adding the Server Core sample, `tests/test_template.py` (25 tests) and `packer fmt -check .` passed. On 2026-12-22, with the current revision, `tests/test_template.py` (28 tests), `packer fmt -check .`, the PowerShell 5.1 parser check (9 files) and `sh host/validate-profiles.sh --samples` passed.
