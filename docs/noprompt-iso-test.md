# No-prompt boot ISO test

**English** | [日本語](noprompt-iso-test.ja.md)

This records whether a Windows ISO made with `host/make-noprompt-iso.sh` starts Windows Setup with no key presses from Packer, and whether the build then runs to the end. Only the Windows Server 2025 Evaluation ISO was tested. No ISO from a paid license was tested. The third build used no working copy: as the README says, it used the variable `windows_iso_noprompt = true` and `windows_iso_path`, which uploads the ISO from the Packer host ([Build with the variable](#build-with-the-variable)).

## Background

- Report: the Evaluation ISO built with the current procedure, in which Packer sends Space 15 times, one second apart, from 3 seconds after the start. With an ISO from a paid license, the boot stopped after the Space presses at Windows Boot Manager, showing "Windows Setup [EMS Enabled]", and went on after Enter. Repeated key presses and boot timing are suspected but not confirmed.
- The keys answer the ISO's "Press any key to boot from CD or DVD". A Windows ISO has `efisys_noprompt.bin` next to `efisys.bin` in `efi/microsoft/boot/`. `host/make-noprompt-iso.sh` only reads the original ISO and writes a copy whose El Torito UEFI boot entry is `efisys_noprompt.bin`. It needs neither a Windows host nor the ADK.
- This changes only how the CD boots. The BCD that Windows Boot Manager reads (`efi/microsoft/boot/bcd`) is unchanged. Whether the reported menu stays away this way is not known (see [Not verified](#not-verified)).

## Results

**On 2026-12-22, with the Windows Server 2025 Evaluation ISO, the processed ISO passed ①, ② and ③.** The original ISO, with the same settings and no keys, did not start Setup. Seconds count from when the VM started running. The screen and the bytes read from the ISO were recorded about every 2 to 3 seconds for the first minute and about every 12 seconds after that.

| Pass condition | Original ISO (no keys) | Processed ISO (no keys) |
|---|---|---|
| ① Setup starts with no keys | Did not start. "Press any key to boot from CD or DVD..." at 6 s, then "BdsDxe: No bootable option or device was found." from 12 s, unchanged until 297 s. Reads from the ISO (`sata0`) stayed at 3,467,264 bytes from 12 s | Started. None of the 9 screenshots from 0 to 20 s showed "Press any key". By 5 s, 686,401,536 bytes had been read from the ISO (`boot.wim` is 655,101,724 bytes), and at 23 s the screen showed Windows Server being installed, 7% complete |
| ② The image is applied | Not applicable (Setup did not start) | Done. 8,139,986,944 bytes read from the ISO by 172 s, and between 257 and 269 s Setup restarted the VM. The installed Windows was `ServerDatacenterEval`, `Server`, 26100.32230, and passed the build's check (`Assert-WindowsBuild.ps1`) |
| ③ The first restart boots the virtual disk, not the ISO | Not applicable | Booted the virtual disk. From the restart to the end of the build, 432,128 bytes in all were read from the ISO (`boot.wim` was not read again). Setup did not come back, and WinRM answered at `build_ip` 7 min 5 s after the start |
| Build | Watched for 5 minutes, then Packer was stopped with SIGINT (as Ctrl+C does). Packer deleted the VM and the setup CD | Succeeded (11 min 10 s). The template had `template: 1`, `agent: 1` and a `cloudinit` drive on `ide0` |

- ③ holds because the template boots in the order `order=scsi0;sata0`, virtual disk first. On the first boot the disk is empty, so the firmware boots the ISO. With the ISO first, the processed ISO would start Setup again at every restart (not tried).
- The processed ISO was also booted with the template's usual 15 Space presses (keys from about 5 to 20 s after the VM started). None of the 6 screenshots from 0 to 15 s showed a Windows Boot Manager menu; Setup's window ("準備をしています", getting ready) was up at 18 s and the installation screen at 25 s. The build was stopped after 2 min 43 s. The reported stop has not been reproduced with the Evaluation ISO.
- In the processed-ISO build, all three checks for a pending restart before Sysprep printed "No restart pending" ([Pending restart test](pending-restart-test.md)).

### Repeated with the current revision

On the evening of the same day, 2026-12-22, the test was repeated from making the ISO onwards with the current repository (the revision where `max_pending_restarts` sets the number of restarts before Sysprep). The processed ISO again went through the whole build with no keys. Seconds count from when the VM started running; the reads were recorded about every 6 seconds for the first minute and about every 30 seconds after that.

| Check | Result |
|---|---|
| Making the ISO | From the same original ISO (SHA-256 `75731fed…`) with the current `host/make-noprompt-iso.sh`: exit code 0 after 289 s. The sizes of `install.swm` and `install2.swm`, the four images and the SHA-256 of both BCD files were the same as above. The other 1,168 files had the same names and sizes as in the original ISO. The new ISO's SHA-256 was `015f0646…`, different from the ISO above (`ddeed34f…`) |
| ① Setup starts with no keys | Started. Packer's output had no `Typing the boot command` line. The screen at 6 s showed only the firmware logo, without "Press any key"; at 46 s it showed Windows Server being installed, 18% complete. By 6 s, 686,401,536 bytes had been read from the ISO |
| ② The image is applied | Done. 8,140,605,440 bytes read from the ISO by 176 s, with no further reads until 264 s. The installed Windows was `ServerDatacenterEval`, `Server`, 26100.32230, and passed `Assert-WindowsBuild.ps1` |
| ③ The virtual disk boots | It did. After 264 s and until the end of the build, 432,128 bytes were read from the ISO, the same as in the test above (`boot.wim` was not read again). WinRM answered 6 min 55 s after the start |
| Build | Succeeded (12 min 38 s, exit code 0). All three pending-restart checks printed `No restart pending`. The template had `template: 1`, `agent: 1` and a `cloudinit` drive on `ide0`, and the `Windows:` line of its description named the processed ISO and `image 4 (ServerDatacenterEval)` |

### Build with the variable

From the night of 2026-12-22 into the 23rd, the test was repeated from making the ISO onwards, following [Configure the Windows ISO](../README.md#configure-the-windows-iso) in the README. No working copy was used: the repository as it is. A variable file with the README's three lines (`windows_iso_path`, `windows_iso_checksum` and `windows_iso_noprompt = true`) was added on top of the Evaluation variable file. The processed ISO went through the whole build with no keys. Seconds count from when the VM started running; the reads from the ISO were recorded about every 2 seconds for the first minute and about every 12 seconds after that. One screen was kept at each chosen second (4, 7, 11, 16, 21, 30, 47, 60 s and so on).

| Check | Result |
|---|---|
| Making the ISO | From the same original ISO (SHA-256 `75731fed…`): exit code 0 after 238 s. The four images were the same before and after the split. All three ISOs were 8,278,065,152 bytes, but the SHA-256 (`693f700d…`) differed from the two before |
| Upload from the Packer host | Packer read the ISO with `?checksum=sha256…` attached and printed the `=>` line about 3 s later. It then uploaded the ISO to the ISO storage (`local`) in about 16 s. The `Windows:` line of the template's description was `<new ISO> from the Packer host, sha256:693f…, image 4 (ServerDatacenterEval)` |
| No keys | Packer's output had no `Waiting 3s for boot` or `Typing the boot command` line. `Waiting for WinRM to become available...` came 2 s after `Starting VM` |
| ① Setup starts with no keys | Started. The screen showed "Start boot option" at 4 s and only the firmware logo at 7 s, without "Press any key". By 7 s, 686,401,536 bytes had been read from the ISO. The Windows Server Setup window appeared at 16 s, and at 47 s the screen showed Windows Server being installed, 19% complete. None of the 5 screens from 0 to 21 s showed a Windows Boot Manager menu |
| ② Applying the image finishes | Finished. By 170 s, 8,140,519,424 bytes had been read from the ISO, with no increase until 256 s. The installed Windows was `ServerDatacenterEval`, `Server`, 26100.32230 and passed `Assert-WindowsBuild.ps1` |
| ③ Boots from the virtual disk | Booted. After 256 s, the reads from the ISO until the end of the build were 432,128 bytes, as in the two runs before (`boot.wim` was not read again). WinRM connected 6 min 46 s after the start |
| Build | Succeeded (12 min 51 s as Packer reported; exit code 0). The pending-restart check printed `No restart pending` all three times. The template had `template: 1`, `agent: 1` and the `cloudinit` drive on `ide0` |

- `windows_iso_noprompt` changes only `boot_command`, whichever way the ISO is given (`windows_iso_file` or `windows_iso_path`). `packer console` also showed 15 Space presses by default and with `false`, and none with `true` (`tests/test_template.py` checks this too).
- The ISO's SHA-256 changed each time it was made. Put the value shown at that time in the variable file.
- During this test, the Packer host's clock (WSL 2) was reset about every 30 seconds (`systemd-resolved` logged "Clock change detected"). The duration Packer reported and the duration of the same build measured with `date` differed by 69 s. The seconds for ①, ② and ③ are the VM's running time measured on the node. Differences between timestamps in Packer's output may be off by a few seconds.

## Environment

| Item | Value |
|---|---|
| Proxmox VE | `pve-manager/9.3.1` (kernel 7.0.14-30-pve), nested in Hyper-V |
| Packer | 1.15.4, Proxmox plugin 1.2.4 |
| Packer host | Ubuntu 24.04.5 LTS (WSL 2). xorriso 1.5.6 (package `1:1.5.6-1.1ubuntu3`), 7-Zip 23.01 (`7zip 23.01+dfsg-11`; `p7zip-full` is a transitional package that installs it), wimlib-imagex 1.14.4 (`wimtools 1.14.4-1.1build2`) |
| Original ISO | `26100.32230.260111-0550.lt_release_svc_refresh_SERVER_EVAL_x64FRE_ja-jp.iso` (Windows Server 2025 Evaluation 26100.32230, Japanese). 8,313,868,288 bytes, SHA-256 `75731fed31aecec01628b787e66e69aa836a79ad446ba57b3a24f5c74ec10331` |
| Processed ISO | 8,278,065,152 bytes, SHA-256 `ddeed34f7bade8e77d730f8fcbe8a87b2c7e6dbc4487f3c079f78ede64c16f03` (from the first test; the ISOs made in the two later runs have the same size and a different SHA-256: [5. Repeated with the current revision](#5-repeated-with-the-current-revision), [6. Build with the variable](#6-build-with-the-variable)) |
| VM (the same for every build) | As the template defines it: q35 (`pc-q35-11.1`), OVMF (Secure Boot; `efidisk0` with `efitype=4m,ms-cert=2023k,pre-enrolled-keys=1`), TPM 2.0, 4 cores (`x86-64-v2-AES`), 8 GB of memory. Boot order `order=scsi0;sata0`. The Windows ISO on `sata0`, virtio-win on `sata1`, the setup CD on `sata2` |
| Variable file | `windows-server-2025-eval.pkrvars.hcl` (image 4, `ServerDatacenterEval`, `Server`). The build with the variable added a variable file with the README's three lines |

In the first test, the two builds differed only in the Windows ISO (`windows_iso_file`). Because they ran at the same time, `vm_id`, `build_ip` and `template_name` also had different values.

## The processed ISO

| | Original ISO | Processed ISO |
|---|---|---|
| File system | UDF (ISO 9660 shows only `README.TXT`) | ISO 9660, Joliet, Rock Ridge. No UDF |
| El Torito BIOS boot entry | `boot/etfsboot.com` | `/boot/etfsboot.com` (LBA 370) |
| El Torito UEFI boot entry | A boot image not visible as a file | `/efi/microsoft/boot/efisys_noprompt.bin` (LBA 372) |
| Image in `sources/` | `install.wim` (7,369,286,480 bytes) | `install.swm` (3,972,517,967 bytes) and `install2.swm` (3,365,166,676 bytes) |
| Images inside | Four: 1 `ServerStandardEval` Server Core, 2 `ServerStandardEval` Server, 3 `ServerDatacenterEval` Server Core, 4 `ServerDatacenterEval` Server | The same four (wimlib-imagex `info` before and after the split) |
| BCD | `efi/microsoft/boot/bcd` for UEFI, `boot/bcd` for BIOS | The same (matching SHA-256: UEFI `a52ed94192bc7de1bcb06d3595adadf1006b427048bb9c0856f5783d55bd3b45`, BIOS `c16066ec8b606755d65455595955ac4290de817075a74c4ab9fad79cfbab4f5f`) |

- ISO 9660 cannot hold a file of 4 GiB or more in one extent, so wimlib split `install.wim` into parts of 3800 MiB. Windows Setup installed image 4 from the split image (②).
- The original ISO's UDF is not kept. Uses that rely on UDF were not tested.
- The original ISO's SHA-256 was the same before and after.

## Steps and output

The outputs are excerpts from the records. Values specific to the test environment were replaced: the working folder's path is `<work>`, the ISO file names are `<original ISO>` and `<new ISO>`, and the VM ID is `<VM ID>`. Everything else is as printed. The full records (screen images included) are not in the repository.

### 1. Make the ISO (Packer host)

The tools were installed from Ubuntu packages (`apt`). The original ISO was copied from the Proxmox node into a working folder (SHA-256 checked against the node) and made read-only (`chmod 444`) before use.

```bash
sudo apt install xorriso p7zip-full wimtools
sh host/make-noprompt-iso.sh <original ISO> <new ISO>
```

Output (progress lines and the like are shown as `…`):

```text
Extracting <work>/<original ISO> (read only).
Images in sources/install.wim:
Image Count:    4
Index:                  1
Name:                   Windows Server 2025 SERVERSTANDARDCORE
Edition ID:             ServerStandardEval
Installation Type:      Server Core
(indexes 2 to 4 as in the table above)
Splitting sources/install.wim (7369286480 bytes) into parts of 3800 MiB.
…
Finished splitting "<work>/.noprompt-iso.6xrrv3KR/tree/sources/install.wim"
Images in sources/install.swm:
Image Count:    4
(indexes 1 to 4 as before the split)
Writing <work>/<new ISO> (UEFI boot entry: efi/microsoft/boot/efisys_noprompt.bin; BIOS boot entry: boot/etfsboot.com).
xorriso 1.5.6 : RockRidge filesystem manipulator, libburnia project.
…
xorriso : WARNING : -volid text is too long for Joliet (21 > 16)
xorriso : WARNING : -volid text does not comply to ISO 9660 / ECMA 119 rules
…
ISO image produced: 4042024 sectors
Written to medium : 4042024 sectors at LBA 0
Writing to 'stdio:<work>/<new ISO>.part' completed successfully.

El Torito catalog  : 369  1
El Torito cat path : /boot.catalog
El Torito images   :   N  Pltf  B   Emul  Ld_seg  Hdpt  Ldsiz         LBA
El Torito boot img :   1  BIOS  y   none  0x0000  0x00      8         370
El Torito boot img :   2  UEFI  y   none  0x0000  0x00   2880         372
El Torito img path :   1  /boot/etfsboot.com
El Torito img path :   2  /efi/microsoft/boot/efisys_noprompt.bin
SHA-256 of the original: 75731fed31aecec01628b787e66e69aa836a79ad446ba57b3a24f5c74ec10331
SHA-256 of <work>/<new ISO>: ddeed34f7bade8e77d730f8fcbe8a87b2c7e6dbc4487f3c079f78ede64c16f03
```

- The two xorriso warnings are about the length and characters of the volume name `SSS_X64FREE_JA-JP_DV9` (the original ISO's). xorriso writes it anyway, and Setup was not affected.
- After this run, the `Writing` line was extended to say that the copy has no UDF. Only the message changed.

The script was also checked where it should stop. In each case it stops and writes nothing.

| Case | Exit code | Message |
|---|---|---|
| An ISO without `efisys_noprompt.bin` (a small ISO made for the test) | 65 | `<ISO> has no efi/microsoft/boot/efisys_noprompt.bin; this ISO cannot boot without the prompt this way. Nothing was written.` |
| `install.wim` of 4 GiB or more, and no wimlib-imagex (left out of `PATH`) | 69 | `sources/install.wim is 7369286480 bytes, too large for ISO 9660 in one piece, and wimlib-imagex is missing: sudo apt install wimtools` |
| The output file exists | 73 | `<output> exists; give a new file name.` |

`tests/test_template.py` checks these three as well, with stand-ins for `7z` and `xorriso` and no ISO.

### 2. Put it on Proxmox

Over SSH as root on the node, the ISO was copied into the folder of the ISO storage (`/var/lib/vz/template/iso/` for the default `local`) under a temporary name and then renamed, and its SHA-256 was checked on the node (`ddeed34f…`, the same as on the Packer host).

### 3. Build (Packer host)

In a working copy (without `private/`, `media/` and `docs/`), the `boot_command` in `windows.pkr.hcl` was replaced with `boot_command = []`. Nothing else was changed. In the current repository, `windows_iso_noprompt = true` in a variable file gives the same setting ([6. Build with the variable](#6-build-with-the-variable)). The token secret was read from a file into the environment variable `PROXMOX_TOKEN` and never printed. `$REPO` is the repository's path. The two builds got different values for `<VM ID>`, `<build_ip>` and `<template name>`.

```bash
export SSL_CERT_FILE=<Proxmox CA certificate>   # when the host does not trust the API certificate
# Original ISO (windows_iso_file from the variable file)
sh host/build.sh -timestamp-ui -var-file=$REPO/private/proxmox.pkrvars.hcl -var-file=windows-server-2025-eval.pkrvars.hcl \
  -var cloudbase_init_msi=$REPO/media/CloudbaseInitSetup_1_1_9_x64.msi \
  -var vm_id=<VM ID> -var build_ip=<build_ip> -var template_name=<template name>
# Processed ISO
sh host/build.sh -timestamp-ui -var-file=$REPO/private/proxmox.pkrvars.hcl -var-file=windows-server-2025-eval.pkrvars.hcl \
  -var cloudbase_init_msi=$REPO/media/CloudbaseInitSetup_1_1_9_x64.msi \
  -var windows_iso_file=local:iso/<new ISO> \
  -var vm_id=<VM ID> -var build_ip=<build_ip> -var template_name=<template name>
```

Packer's output (excerpts). Neither run has the `Waiting 3s for boot` and `Typing the boot command` lines of a normal build.

```text
# Original ISO
2026-12-22T00:22:07+09:00: ==> windows.proxmox-iso.windows: Starting VM
2026-12-22T00:22:12+09:00: ==> windows.proxmox-iso.windows: Waiting for WinRM to become available...
Cancelling build after receiving interrupt
2026-12-22T00:29:34+09:00: ==> windows.proxmox-iso.windows: Stopping VM
2026-12-22T00:29:36+09:00: ==> windows.proxmox-iso.windows: Deleting VM
2026-12-22T00:29:38+09:00: ==> windows.proxmox-iso.windows: Deleted generated ISO from local:iso/packer4124736730.iso
2026-12-22T00:29:38+09:00: Build 'windows.proxmox-iso.windows' errored after 7 minutes 9 seconds: build was cancelled

# Processed ISO
2026-12-22T00:24:05+09:00: ==> windows.proxmox-iso.windows: Starting VM
2026-12-22T00:24:09+09:00: ==> windows.proxmox-iso.windows: Waiting for WinRM to become available...
2026-12-22T00:31:10+09:00: ==> windows.proxmox-iso.windows: Connected to WinRM!
2026-12-22T00:33:35+09:00: ==> windows.proxmox-iso.windows: 2026-12-21T15:33:27.0838181Z No restart pending (OS build 26100.32230, restarts for pending flags so far: 0).
2026-12-22T00:34:10+09:00: ==> windows.proxmox-iso.windows: ServerDatacenterEval Server build 26100.32230: the checks passed.
2026-12-22T00:34:29+09:00: ==> windows.proxmox-iso.windows: 2026-12-21T15:34:20.7144032Z Sysprep runs in a scheduled task; the VM shuts down when it succeeds.
2026-12-22T00:35:58+09:00: Build 'windows.proxmox-iso.windows' finished after 11 minutes 10 seconds.
<sensitive> windows.proxmox-iso.windows: A template was created: <VM ID>
```

The original-ISO build was stopped by sending SIGINT to Packer's child process (the second `packer build` that `packer build` starts). SIGINT sent to the parent did not stop it. Ctrl+C in a terminal reaches both.

### 4. Record the screen and the ISO reads (node, as root)

From the start of the VM, these two were recorded again and again.

```bash
VMID=<VM ID>   # the VM that Packer created
# Write the screen as PPM (converted to PNG on the Packer host to look at)
printf 'screendump /tmp/pwt-shot.ppm\n' | qm monitor "$VMID"
# Bytes read per drive (QMP query-blockstats). sata0 is the Windows ISO, scsi0 the virtual disk
perl -MPVE::QemuServer::Monitor -e '
  my $r = PVE::QemuServer::Monitor::mon_cmd(shift, "query-blockstats");
  print join(" ", map { "$_->{qdev} rd=$_->{stats}{rd_bytes}" } grep { ($_->{qdev} // "") =~ /^(sata0|scsi0)$/ } @$r), "\n"' "$VMID"
```

`info blockstats` in `qm monitor` does not print drive names in this version, so QMP was used.

Bytes read from the ISO with the processed ISO (excerpt):

| Seconds | Read from `sata0` (bytes) | Screen |
|---|---|---|
| 3 | 40,960 | Proxmox logo, "Start boot option" |
| 5 | 686,401,536 | Proxmox logo (past the size of `boot.wim`) |
| 23 | 985,872,384 | Windows Server being installed, 7% complete |
| 172 | 8,139,986,944 | … 60% complete |
| 257 | 8,139,986,944 | The installation screen |
| 269 | 8,140,027,904 | Black screen (restart) |
| 283 | 8,140,062,720 | A spinner on a black screen (not Setup's screen) |
| 695 | 8,140,419,072 | (after Sysprep, just before the VM stopped) |

### 5. Repeated with the current revision

As in steps 1 to 4, with only the processed-ISO build. The working copy was made from the current repository, with only `boot_command = []` changed. The command that made the ISO took 289 s and ended with exit code 0. After the upload, the SHA-256 on the node matched the Packer host (`015f0646…`).

Output of making the ISO (excerpt):

```text
Splitting sources/install.wim (7369286480 bytes) into parts of 3800 MiB.
Writing <work>/<new ISO> as ISO 9660 with Joliet and Rock Ridge; unlike the original, it has no UDF file system (UEFI boot entry: efi/microsoft/boot/efisys_noprompt.bin; BIOS boot entry: boot/etfsboot.com).
xorriso : WARNING : -volid text is too long for Joliet (21 > 16)
xorriso : WARNING : -volid text does not comply to ISO 9660 / ECMA 119 rules
El Torito img path :   1  /boot/etfsboot.com
El Torito img path :   2  /efi/microsoft/boot/efisys_noprompt.bin
SHA-256 of the original: 75731fed31aecec01628b787e66e69aa836a79ad446ba57b3a24f5c74ec10331
SHA-256 of <work>/<new ISO>: 015f06466d0a8536eef43bcfdbf693e053d1814bcb6fc53cf83077bc270e8b81
```

Packer's output (excerpt):

```text
2026-12-22T22:54:29+09:00: ==> windows.proxmox-iso.windows: Starting VM
2026-12-22T22:54:31+09:00: ==> windows.proxmox-iso.windows: Waiting for WinRM to become available...
2026-12-22T23:01:24+09:00: ==> windows.proxmox-iso.windows: Connected to WinRM!
2026-12-22T23:03:37+09:00: ==> windows.proxmox-iso.windows: 2026-12-22T14:03:35.3109073Z No restart pending (OS build 26100.32230, restarts for pending flags so far: 0).
2026-12-22T23:03:45+09:00: ==> windows.proxmox-iso.windows: 2026-12-22T14:03:43.3006312Z No restart pending (OS build 26100.32230, restarts for pending flags so far: 0).
2026-12-22T23:03:51+09:00: ==> windows.proxmox-iso.windows: 2026-12-22T14:03:51.2250345Z No restart pending (OS build 26100.32230, restarts for pending flags so far: 0).
2026-12-22T23:04:10+09:00: ==> windows.proxmox-iso.windows: ServerDatacenterEval Server build 26100.32230: the checks passed.
2026-12-22T23:04:28+09:00: ==> windows.proxmox-iso.windows: 2026-12-22T14:04:27.4707076Z Sysprep runs in a scheduled task; the VM shuts down when it succeeds.
2026-12-22T23:05:55+09:00: ==> windows.proxmox-iso.windows: VM <VM ID> has shut down.
2026-12-22T23:05:55+09:00: ==> windows.proxmox-iso.windows: Converting VM to template
2026-12-22T23:05:59+09:00: Build 'windows.proxmox-iso.windows' finished after 12 minutes 38 seconds.
<sensitive> windows.proxmox-iso.windows: A template was created: <VM ID>
```

Bytes read from the ISO (excerpt):

| Seconds | Read from `sata0` (bytes) |
|---|---|
| 6 | 686,401,536 |
| 176 | 8,140,605,440 |
| 264 | 8,140,605,440 |
| 293 | 8,140,763,136 |
| 659 | 8,141,037,568 (after Sysprep, the last record before the VM stopped) |

### 6. Build with the variable

The ISO was made as in step 1. The original ISO was copied from the node into the working folder, checked to have the same SHA-256 as on the node (`75731fed…`), and made read-only before use. The command that made the ISO took 238 s and ended with exit code 0. Instead of steps 2 and 3, Packer uploaded the ISO as in [Configure the Windows ISO](../README.md#configure-the-windows-iso).

Output of making the ISO (excerpt):

```text
Splitting sources/install.wim (7369286480 bytes) into parts of 3800 MiB.
Writing <work>/<new ISO> as ISO 9660 with Joliet and Rock Ridge; unlike the original, it has no UDF file system (UEFI boot entry: efi/microsoft/boot/efisys_noprompt.bin; BIOS boot entry: boot/etfsboot.com).
xorriso : WARNING : -volid text is too long for Joliet (21 > 16)
xorriso : WARNING : -volid text does not comply to ISO 9660 / ECMA 119 rules
ISO image produced: 4042024 sectors
El Torito img path :   1  /boot/etfsboot.com
El Torito img path :   2  /efi/microsoft/boot/efisys_noprompt.bin
SHA-256 of the original: 75731fed31aecec01628b787e66e69aa836a79ad446ba57b3a24f5c74ec10331
SHA-256 of <work>/<new ISO>: 693f700d80c6d88197abde238d28a34f4a88b65492d8651d8cca63c1816b81c3
```

The three-line variable file added on top of the Evaluation variable file (the SHA-256 is the value on the last line above):

```hcl
windows_iso_path     = "<work>/<new ISO>"
windows_iso_checksum = "sha256:693f700d80c6d88197abde238d28a34f4a88b65492d8651d8cca63c1816b81c3"
windows_iso_noprompt = true
```

Run from the repository root, without a working copy. The token secret was read from a file into the environment variable `PROXMOX_TOKEN` and never printed.

```bash
export SSL_CERT_FILE=<Proxmox CA certificate>   # when the host does not trust the API certificate
export CHECKPOINT_DISABLE=1                     # no Packer update check
sh host/build.sh -timestamp-ui \
  -var-file=private/proxmox.pkrvars.hcl -var-file=windows-server-2025-eval.pkrvars.hcl \
  -var-file=<three-line variable file> \
  -var=vm_id=<VM ID> -var=template_name=<template name>
```

Packer's output (excerpt). There is no `Waiting 3s for boot` or `Typing the boot command` line between `Starting VM` and `Waiting for WinRM to become available...`.

```text
2026-12-22T23:56:42+09:00: ==> windows.proxmox-iso.windows: Retrieving ISO
2026-12-22T23:56:42+09:00: ==> windows.proxmox-iso.windows: Trying <work>/<new ISO>
2026-12-22T23:56:42+09:00: ==> windows.proxmox-iso.windows: Trying <work>/<new ISO>?checksum=sha256%3A693f700d80c6d88197abde238d28a34f4a88b65492d8651d8cca63c1816b81c3
2026-12-22T23:56:45+09:00: ==> windows.proxmox-iso.windows: <work>/<new ISO>?checksum=sha256%3A693f700d80c6d88197abde238d28a34f4a88b65492d8651d8cca63c1816b81c3 => <work>/<new ISO>
2026-12-22T23:57:01+09:00: ==> windows.proxmox-iso.windows: Uploaded ISO to local:iso/<new ISO>
2026-12-22T23:57:05+09:00: ==> windows.proxmox-iso.windows: Creating VM
2026-12-22T23:57:07+09:00: ==> windows.proxmox-iso.windows: Starting VM
2026-12-22T23:57:09+09:00: ==> windows.proxmox-iso.windows: Using WinRM communicator to connect: <build_ip>
2026-12-22T23:57:09+09:00: ==> windows.proxmox-iso.windows: Waiting for WinRM to become available...
2026-12-23T00:03:53+09:00: ==> windows.proxmox-iso.windows: Connected to WinRM!
2026-12-23T00:06:02+09:00: ==> windows.proxmox-iso.windows: 2026-12-22T15:06:00.2733715Z No restart pending (OS build 26100.32230, restarts for pending flags so far: 0).
2026-12-23T00:06:08+09:00: ==> windows.proxmox-iso.windows: 2026-12-22T15:06:08.1459313Z No restart pending (OS build 26100.32230, restarts for pending flags so far: 0).
2026-12-23T00:06:16+09:00: ==> windows.proxmox-iso.windows: 2026-12-22T15:06:16.0247469Z No restart pending (OS build 26100.32230, restarts for pending flags so far: 0).
2026-12-23T00:06:34+09:00: ==> windows.proxmox-iso.windows: ServerDatacenterEval Server build 26100.32230: the checks passed.
2026-12-23T00:06:52+09:00: ==> windows.proxmox-iso.windows: 2026-12-22T15:06:51.2287518Z Sysprep runs in a scheduled task; the VM shuts down when it succeeds.
2026-12-23T00:08:18+09:00: ==> windows.proxmox-iso.windows: VM <VM ID> has shut down.
2026-12-23T00:08:18+09:00: ==> windows.proxmox-iso.windows: Converting VM to template
2026-12-23T00:08:22+09:00: Build 'windows.proxmox-iso.windows' finished after 12 minutes 51 seconds.
<sensitive> windows.proxmox-iso.windows: A template was created: <VM ID>
```

The screens and the reads from the ISO were recorded as in step 4 (at the intervals given in [Build with the variable](#build-with-the-variable)).

Bytes read from the ISO (excerpt):

| Seconds | Read from `sata0` (bytes) |
|---|---|
| 7 | 686,401,536 |
| 170 | 8,140,519,424 |
| 256 | 8,140,519,424 |
| 268 | 8,140,595,200 |
| 657 | 8,140,951,552 (after Sysprep, the last record before the VM stopped) |

## Not verified

### Windows Server 2025 ISO from a paid license

①, ② and ③ with the reported ISO, and why that ISO stopped, are not verified: this lab does not have that ISO. A pass with the Evaluation ISO is not taken as a pass with the paid-license ISO.

To reproduce:

1. Check the ISO's image index as in [Check the image index and language](../README.md#check-the-image-index-and-language), and prepare the variable file in `private/`.
2. Run `sh host/make-noprompt-iso.sh <paid-license ISO> <new ISO>`. Exit code 65 (no `efisys_noprompt.bin`) means this approach cannot be used. Record that `El Torito img path : 2 UEFI` is `/efi/microsoft/boot/efisys_noprompt.bin` and that the image lists before and after the split match.
3. As in [Configure the Windows ISO](../README.md#configure-the-windows-iso), point the variable file to the new ISO and its SHA-256, and add `windows_iso_noprompt = true`.
4. For the comparison build from the original ISO, also set `windows_iso_noprompt = true` so that no keys are sent.
5. Build from the original ISO and from the new ISO, one at a time. Record the screen and the reads from `sata0` as in step 4 above.
6. The pass conditions are ①, ② and ③. For comparison, stop the original-ISO build once it is clear that Setup does not start.
7. If a Windows Boot Manager menu appears, keep the screen and record whether it counts down and whether it goes on with no keys. Compare the BCD with the Evaluation values below.

### Others

- Whether a `windows_iso_checksum` that does not match the ISO stops the build before the upload. The build with the variable used the matching value only. To check, change one digit, run the command in step 6, and see whether it stops before the `Uploaded ISO` line.
- Booting with BIOS (SeaBIOS). The processed ISO keeps the BIOS boot entry, but the template uses UEFI only, so this was not tried.
- Processing a Windows 11 ISO.
- Using the ISO without UDF for anything other than Windows Setup.

## BCD of the Evaluation ISO

For comparison with the paid-license ISO, the UEFI BCD of the Evaluation ISO (`efi/microsoft/boot/bcd`) was read with a small read-only script (not in the repository). Element names are from Microsoft's BCD reference ([BcdBootMgrElementTypes](https://learn.microsoft.com/en-us/previous-versions/windows/desktop/bcd/bcdbootmgrelementtypes), [BcdOSLoaderElementTypes](https://learn.microsoft.com/en-us/previous-versions/windows/desktop/bcd/bcdosloaderelementtypes), [BcdLibraryElementTypes](https://learn.microsoft.com/en-us/previous-versions/windows/desktop/bcd/bcdlibraryelementtypes)).

| Object | Element | Value |
|---|---|---|
| Windows Boot Manager | `BcdBootMgrObjectList_DisplayOrder` (`0x24000001`) | Windows Setup only |
| Windows Boot Manager | `BcdBootMgrObject_DefaultObject` (`0x23000003`) | Windows Setup |
| Windows Boot Manager | `BcdBootMgrInteger_Timeout` (`0x25000004`) | 30 (seconds) |
| Windows Boot Manager | `BcdBootMgrBoolean_DisplayBootMenu` (`0x26000020`) | not present |
| Windows Setup | `BcdLibraryString_Description` (`0x12000004`) | `Windows Setup` |
| Windows Setup | `BcdOSLoaderBoolean_EmsEnabled` (`0x260000B0`) | 1 |
| Windows Setup | `BcdOSLoaderBoolean_WinPEMode` (`0x26000022`) | 1 |
| EMS settings (`{0ce4991b-e6b3-4b16-b23c-5e0d9250e5d9}`) | `BcdLibraryBoolean_EmsEnabled` (`0x16000020`) | 1 |

- In the Evaluation ISO too, the Windows Setup entry has EMS enabled. "[EMS Enabled]" on the reported screen does not by itself show that the paid-license BCD differs.
- In the Evaluation ISO, Windows Setup is the only entry shown, and the element that always shows the menu (`DisplayBootMenu`) is absent. With this ISO, the menu did not appear even with key presses (see Results).
- `7z x <ISO> efi/microsoft/boot/bcd` extracts the BCD. A tool that reads registry hives can show its contents (for example `hivexregedit --export` from `libhivex-bin`; not used for this record).

## Not in the records

- Token secrets, build passwords, product keys. Packer does not print the build password, and the artifact line reads `<sensitive>`. `grep -F -f` (the value passed in a file) showed that this record and the repository (outside `private/`) do not contain the token secret.
- Values specific to the test environment (VM IDs, IP addresses, file names and locations). In the outputs they are replaced with `<VM ID>` and the like.
- Contents or keys of non-Evaluation ISOs (none were used here).
