# Pending restart test

**English** | [日本語](pending-restart-test.ja.md)

This records how the build handles a pending-restart flag that is still there just before Sysprep: it restarts and checks again. It was tested with the Windows 11 Enterprise Evaluation. The reported December ISO from a Visual Studio subscription was not tested.

| Path | Expected behavior |
|---|---|
| A. No restart needed | Goes on to Sysprep without a restart |
| B. Cleared by a restart | Restarts once; after Packer reconnects over WinRM, the check finds no flag, and the build goes on to Sysprep |
| C. Still there at the limit | Still there after three restarts; the build stops, naming the flag, where it was found, and the OS build |
| D. A flag set by Windows | As B, but with a flag that Windows set rather than a test key |

## Background

- Report: with the December ISO of Windows 11 Enterprise from a Visual Studio subscription, a pending-restart flag was still there just before Sysprep, and the existing check stopped the build. The Evaluation ISO had passed. Whether the monthly update causes it is not confirmed.
- Until then, the build restarted once after installing Cloudbase-Init, and `Assert-WindowsBuild.ps1` stopped it when either of two flags was there. The change to restart and carry on was not yet in this repository, so it was added on 2026-12-21.
- The change is described in [Build details](build.ja.md#sysprep-の前の再起動待ち) (Japanese). It is a common step before Sysprep, not a branch per ISO. While a flag is there, the build restarts, reconnects over WinRM and checks again, at most three times. A flag that is still there stops the build with the flag, where it was found, and the OS build. Flags are never removed, and nothing is installed again.
- On 2026-12-22 the three repeated `windows-restart` blocks were rewritten as `max_pending_restarts` (default 3, a whole number from 0 to 10) and a `dynamic` block. Each round checks and restarts as before, and Restart mode now requires `-MaxRestarts`. The live tests below used the revision before that rewrite (limit fixed at three). What was checked with the current revision is in [The current revision with a configurable limit](#the-current-revision-with-a-configurable-limit).

## Results

**On 2026-12-21 and 22, all four paths behaved as expected with the revision that fixed the limit at three restarts.** Only Evaluation ISOs were used (see [Not verified](#not-verified)). Times printed by Windows are UTC; the others are Japan time.

| Path | Flag | Three checks | Check before Sysprep (`Assert-WindowsBuild.ps1`) | Build |
|---|---|---|---|---|
| A | None | `No restart pending` all three times (0 restarts). The three took 21 s | Passed | Succeeded (18 min 31 s). A template was created |
| B | A test key that a restart removes (Windows Update `RebootRequired`) | `Restart pending` and `Restarting (1 of 3, ...)` the first time; `No restart pending` the second and third times (1 restart) | Passed | Succeeded (20 min 18 s). A template was created |
| C | A test key that stays after a restart (the same `RebootRequired`) | `Restart pending` and `Restarting (n of 3, ...)` all three times | Failed, naming the flag, the key, OS build 26300.9457 and 3 restarts | Failed (23 min 17 s, exit code 1). Packer deleted the VM and the setup CD |
| D | A flag set by Windows (Component Based Servicing `RebootPending`) | `Restart pending` and `Restarting (1 of 3, ...)` the first time; `No restart pending` the second and third times (1 restart) | Passed | Succeeded (16 min 39 s). A template was created |

- Every template had `template: 1`, `agent: 1` and a `cloudinit` drive on `ide0`.
- One clone of B's template was started. The guest agent reported the configured IP 1 min 49 s after the start, and `win_ping` passed with the `cipassword` password (HTTP 5985, NTLM, encrypted). The clone had none of the uploaded script (`C:\Windows\Temp\pwt-Resolve-PendingRestart.ps1`), the counter in `HKLM\SOFTWARE\ProxmoxWindowsTemplates\Build`, or either flag.
- A Windows Server 2025 Evaluation build (26100.32230) also printed `No restart pending` all three times (the build in the [No-prompt boot ISO test](noprompt-iso-test.md)).
- A check without a restart took about 10 seconds. Packer's `windows-restart` tests for a restart with `shutdown /r /f /t 60` and cancels it with `shutdown /a` when none is under way, so `<host name> restarted.` appears even when nothing restarted. Whether the VM restarted shows in the script's `Restarting (n of 3, ...)` line and in Packer's `A system shutdown has already been scheduled.(1190)` line.

### The current revision with a configurable limit

What was checked with the current revision (`max_pending_restarts`) on 2026-12-22 is listed below. Paths B and C, and limits other than 3, were not run on a live node.

- Live: a Windows Server 2025 Evaluation build from the processed ISO (the default of three rounds) printed `No restart pending` all three times, passed `Assert-WindowsBuild.ps1` and produced a template (path A; see [No-prompt boot ISO test](noprompt-iso-test.md#repeated-with-the-current-revision)).
- Steps listed by `packer inspect`: by default, the restart after Cloudbase-Init, the script upload, three `windows-restart` rounds, then `Assert-WindowsBuild.ps1`. With `-var max_pending_restarts=0` there was no round, and with `1` one round (`tests/test_template.py` checks 0, 1, 3, 5 and 10).
- `packer validate`: 0 and 10 passed; 11, -1 and 2.5 stopped with `The value of max_pending_restarts must be a whole number from 0 to 10.`
- The 28 unit tests, `packer fmt -check .`, the PowerShell 5.1 parser check (9 files) and `packer validate` of the three profiles (`sh host/validate-profiles.sh --samples`) passed.

## Test flags

In a working copy (without `private/`, `media/` and `docs/`), one test-only step was added to `windows.pkr.hcl` just before the `provisioner "file"` that uploads the script. Nothing else was changed (A is the same as the repository).

```hcl
# B: a volatile key that a restart removes
provisioner "powershell" {
  inline = ["[Microsoft.Win32.Registry]::LocalMachine.CreateSubKey('SOFTWARE\\Microsoft\\Windows\\CurrentVersion\\WindowsUpdate\\Auto Update\\RebootRequired', [Microsoft.Win32.RegistryKeyPermissionCheck]::Default, [Microsoft.Win32.RegistryOptions]::Volatile).Close(); Write-Output 'TEST ONLY: created a volatile Windows Update RebootRequired key (gone after a restart)'"]
}
# C: a key that stays after a restart
provisioner "powershell" {
  inline = ["[Microsoft.Win32.Registry]::LocalMachine.CreateSubKey('SOFTWARE\\Microsoft\\Windows\\CurrentVersion\\WindowsUpdate\\Auto Update\\RebootRequired').Close(); Write-Output 'TEST ONLY: created a persistent Windows Update RebootRequired key'"]
}
# D: turn on an optional feature that needs a restart
provisioner "powershell" {
  inline = [
    "$f = Enable-WindowsOptionalFeature -Online -FeatureName Microsoft-Windows-Subsystem-Linux -NoRestart -WarningAction SilentlyContinue",
    "Write-Output ('TEST ONLY: enabled Microsoft-Windows-Subsystem-Linux; RestartNeeded={0}; CBS RebootPending present={1}' -f $f.RestartNeeded, (Test-Path -LiteralPath 'HKLM:\\SOFTWARE\\Microsoft\\Windows\\CurrentVersion\\Component Based Servicing\\RebootPending'))",
  ]
}
```

- The keys in B and C were made for the test; Windows did not set them. B's key is volatile (`RegistryOptions.Volatile`), so a restart removes it.
- Even SYSTEM could not create Component Based Servicing `RebootPending` (access denied). D therefore turned on an optional feature that needs a restart and let Windows set the flag. That feature stayed on in D's template.

## Environment

| Item | Value |
|---|---|
| Proxmox VE | `pve-manager/9.3.1` (kernel 7.0.14-30-pve), nested in Hyper-V |
| Packer | 1.15.4, Proxmox plugin 1.2.4, on Ubuntu 24.04.5 LTS (WSL 2) |
| Windows ISO | `26300.9457.260913-1737.26h2_ge_release_svc_refresh_CLIENTENTERPRISEEVAL_OEMRET_x64FRE_ja-jp.iso` (Windows 11 Enterprise Evaluation 26300.9457, Japanese). Variable file `windows-11-enterprise-eval.pkrvars.hcl` (image 1, `EnterpriseEval`) |
| Others | virtio-win 0.1.302, Cloudbase-Init 1.1.9 |

## Commands

All four used the same command, run at the top of the working copy (A, B and C at the same time, D afterwards). The token secret was read from a file into the environment variable `PROXMOX_TOKEN` and never printed. `$REPO` is the repository's path. Because A, B and C ran at the same time, each path got its own values for `<VM ID>`, `<build_ip>` and `<template name>`.

```bash
export SSL_CERT_FILE=<Proxmox CA certificate>   # when the host does not trust the API certificate
sh host/build.sh -var-file=$REPO/private/proxmox.pkrvars.hcl -var-file=windows-11-enterprise-eval.pkrvars.hcl \
  -var cloudbase_init_msi=$REPO/media/CloudbaseInitSetup_1_1_9_x64.msi \
  -var vm_id=<VM ID> -var build_ip=<build_ip> -var template_name=<template name>
```

## Output (excerpts)

Lines from Packer's output after the script was uploaded. The working copy's path is shown as `<work>`, and the host names that Windows generated (starting with `WIN-`) as `<host name>`. Everything else is as printed. The full output is not in the repository.

A (no restart needed):

```text
==> windows.proxmox-iso.windows: Uploading <work>/scripts/Resolve-PendingRestart.ps1 => C:/Windows/Temp/pwt-Resolve-PendingRestart.ps1
==> windows.proxmox-iso.windows: Restarting Machine
==> windows.proxmox-iso.windows: 2026-12-21T15:14:50.9596827Z No restart pending (OS build 26300.9457, restarts for pending flags so far: 0).
==> windows.proxmox-iso.windows: <host name> restarted.
==> windows.proxmox-iso.windows: Restarting Machine
==> windows.proxmox-iso.windows: 2026-12-21T15:15:01.4413725Z No restart pending (OS build 26300.9457, restarts for pending flags so far: 0).
==> windows.proxmox-iso.windows: <host name> restarted.
==> windows.proxmox-iso.windows: Restarting Machine
==> windows.proxmox-iso.windows: 2026-12-21T15:15:11.7266265Z No restart pending (OS build 26300.9457, restarts for pending flags so far: 0).
==> windows.proxmox-iso.windows: <host name> restarted.
==> windows.proxmox-iso.windows: EnterpriseEval Client build 26300.9457: the checks passed.
Build 'windows.proxmox-iso.windows' finished after 18 minutes 31 seconds.
```

B (cleared by a restart):

```text
==> windows.proxmox-iso.windows: TEST ONLY: created a volatile Windows Update RebootRequired key (gone after a restart)
==> windows.proxmox-iso.windows: Restarting Machine
==> windows.proxmox-iso.windows: 2026-12-21T15:14:51.5537376Z Restart pending: Windows Update RebootRequired at HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired [(empty key)].
==> windows.proxmox-iso.windows: 2026-12-21T15:14:51.5537376Z Restarting (1 of 3, OS build 26300.9457).
==> windows.proxmox-iso.windows: A system shutdown has already been scheduled.(1190)
==> windows.proxmox-iso.windows: <host name> restarted.
==> windows.proxmox-iso.windows: Restarting Machine
==> windows.proxmox-iso.windows: 2026-12-21T15:17:39.6330538Z No restart pending (OS build 26300.9457, restarts for pending flags so far: 1).
==> windows.proxmox-iso.windows: Restarting Machine
==> windows.proxmox-iso.windows: 2026-12-21T15:17:51.3013606Z No restart pending (OS build 26300.9457, restarts for pending flags so far: 1).
==> windows.proxmox-iso.windows: EnterpriseEval Client build 26300.9457: the checks passed.
Build 'windows.proxmox-iso.windows' finished after 20 minutes 18 seconds.
```

C (still there at the limit):

```text
==> windows.proxmox-iso.windows: TEST ONLY: created a persistent Windows Update RebootRequired key
==> windows.proxmox-iso.windows: 2026-12-21T15:15:04.3416554Z Restart pending: Windows Update RebootRequired at HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired [(empty key)].
==> windows.proxmox-iso.windows: 2026-12-21T15:15:04.3416554Z Restarting (1 of 3, OS build 26300.9457).
==> windows.proxmox-iso.windows: 2026-12-21T15:17:48.3030038Z Restart pending: Windows Update RebootRequired at HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired [(empty key)].
==> windows.proxmox-iso.windows: 2026-12-21T15:17:48.3030038Z Restarting (2 of 3, OS build 26300.9457).
==> windows.proxmox-iso.windows: 2026-12-21T15:20:26.6986441Z Restart pending: Windows Update RebootRequired at HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpdate\Auto Update\RebootRequired [(empty key)].
==> windows.proxmox-iso.windows: 2026-12-21T15:20:26.6986441Z Restarting (3 of 3, OS build 26300.9457).
==> windows.proxmox-iso.windows: A system shutdown has already been scheduled.(1190)
==> windows.proxmox-iso.windows: <host name> restarted.
==> windows.proxmox-iso.windows: Provisioning with powershell script: <work>/scripts/Assert-WindowsBuild.ps1
==> windows.proxmox-iso.windows: The build is not ready for Sysprep:
==> windows.proxmox-iso.windows: A restart is still pending: Windows Update RebootRequired at HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\WindowsUpd
==> windows.proxmox-iso.windows: ate\Auto Update\RebootRequired [(empty key)]; OS build 26300.9457; restarts for pending flags: 3
(the rest of the PowerShell error is omitted)
==> windows.proxmox-iso.windows: Provisioning step had errors: Running the cleanup provisioner, if present...
==> windows.proxmox-iso.windows: Stopping VM
==> windows.proxmox-iso.windows: Deleting VM
==> windows.proxmox-iso.windows: Deleted generated ISO from local:iso/packer1383566830.iso
Build 'windows.proxmox-iso.windows' errored after 23 minutes 17 seconds: Script exited with non-zero exit status: 1. Allowed exit codes are: [0]
```

- PowerShell wraps the stop message at about 120 characters (`WindowsUpd` / `ate`).
- After the third restart there is no further check, so no `Still pending after ...` line appears. `restarts for pending flags: 3` in the Assert message shows that the build restarted up to the limit.

D (a flag set by Windows):

```text
==> windows.proxmox-iso.windows: TEST ONLY: enabled Microsoft-Windows-Subsystem-Linux; RestartNeeded=True; CBS RebootPending present=True
==> windows.proxmox-iso.windows: 2026-12-21T15:47:10.7314205Z Restart pending: Component Based Servicing RebootPending at HKLM:\SOFTWARE\Microsoft\Windows\CurrentVersion\Component Based Servicing\RebootPending [(empty key)].
==> windows.proxmox-iso.windows: 2026-12-21T15:47:10.7314205Z Restarting (1 of 3, OS build 26300.9457).
==> windows.proxmox-iso.windows: A system shutdown has already been scheduled.(1190)
==> windows.proxmox-iso.windows: 2026-12-21T15:49:55.3634171Z No restart pending (OS build 26300.9457, restarts for pending flags so far: 1).
==> windows.proxmox-iso.windows: 2026-12-21T15:50:04.5706269Z No restart pending (OS build 26300.9457, restarts for pending flags so far: 1).
==> windows.proxmox-iso.windows: EnterpriseEval Client build 26300.9457: the checks passed.
Build 'windows.proxmox-iso.windows' finished after 16 minutes 39 seconds.
```

- D's excerpt has only the lines that `grep` picked out during the build (no `Restarting Machine` or `<host name> restarted.` lines).

Inside the clone of B's template, run from the node through the guest agent:

```text
Uploaded restart script in C:\Windows\Temp : False
HKLM\SOFTWARE\ProxmoxWindowsTemplates\Build : False
Windows Update RebootRequired               : False
CBS RebootPending                           : False
Clone status                                : ready
OS build                                    : 26300.9457 EnterpriseEval
```

## Not verified

### The December ISO from a Visual Studio subscription

With the reported ISO, which flag stayed and why, and whether this change clears it with restarts, are not verified: this lab does not have that ISO. Whether the monthly update causes it is not known either. Results with the Evaluation ISO are not taken as results with that ISO.

To reproduce:

1. Check the ISO's image index as in [Check the image index and language](../README.md#check-the-image-index-and-language), and prepare `private/windows-11-enterprise.pkrvars.hcl`. Also record `Build` and `Service Pack Build` from `wimlib-imagex info <the ISO's sources/install.wim>` (the build number of the ISO's image).
2. Build as usual with the current repository (`sh host/build.sh -var-file=private/proxmox.pkrvars.hcl -var-file=private/windows-11-enterprise.pkrvars.hcl`).
3. Record the `Restart pending:`, `Restarting (n of 3, OS build ...)`, `No restart pending (...)` and `A restart is still pending: ...` lines of the build output. They show which flag, in which key, cleared (or stayed) after how many restarts.
4. If the build stops, build again with `-on-error=abort` and, in the VM that remains, check the contents of the key in the message and `C:\Windows\Logs\CBS\CBS.log`. Comparing the OS build in the message (`CurrentBuildNumber.UBR`) with the ISO's build number from step 1 hints at whether an update was installed during the build. Afterwards, delete the VM and the setup CD (they hold the key and the password).

### Others

- Other values that mean a pending restart (for example `PendingFileRenameOperations`). The two flags checked are the same as in the earlier check.
- A flag that needs two or three restarts to clear. Tested were a flag cleared by one restart (B, D) and one that never clears (C).
- Windows not coming back within `restart_timeout` (30 minutes).
- Windows Server 2025 with a flag (only tested without one).
- Paths B and C, and limits other than 3, with the current revision on a live node. Build a working copy with a test flag from [Test flags](#test-flags) and add `-var max_pending_restarts=<limit>`.

## Not in the records

- Token secrets, build passwords, clone passwords. The clone password was random, kept in a file, and passed to the node on standard input.
- `grep -F -f` (the value passed in a file) showed that this record and the repository (outside `private/`) do not contain the token secret. For the clone password, the docs were searched for strings of its form (length and kinds of characters), and none was found.
- Values specific to the test environment (VM IDs, IP addresses, host names). In the outputs they are replaced with `<host name>` and the like.
