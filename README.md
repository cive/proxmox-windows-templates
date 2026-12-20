# Windows VM templates for Proxmox VE

**English** | [日本語](README.ja.md)

**TL;DR:** Build a Sysprep-generalized Windows template from your own ISO with Packer. Clone it, set a static IP and an initial password through Proxmox Cloud-Init, then connect with Ansible without opening the Windows console.

**QEMU Guest Agent is preinstalled and enabled.** Check the clone’s actual guest IP in the Proxmox VM Summary or through the Proxmox API. Cloudbase-Init applies the configured address inside Windows; the guest agent reports it back to Proxmox.

## What has been tested

The [recorded tests](README.ja.md#確認状況) used Proxmox VE **9.3.1** nested in Hyper-V, with Packer 1.15.4 and the Proxmox plugin 1.2.4. Windows Server 2025 Datacenter Evaluation (Desktop Experience, build 26100.32230) and Windows 11 Enterprise Evaluation (build 26300.9457), both with Japanese x64 media, were built, cloned, and reached through the initial WinRM connection. In that lab, the clone’s static IP appeared in Proxmox about 90 seconds after boot.

Windows Server 2019/2022, Windows 10 Enterprise, and non-evaluation media have configuration samples but have not been verified end to end. Terraform cloning has not been tested. A full Ansible Active Directory deployment was tested with an earlier template revision, not the current one.

## Quick start: Windows Server 2025 Evaluation

### 1. Prepare the build

You need Proxmox VE 9 with VM and ISO storage, a dedicated [Packer API token](README.ja.md#1-api-トークン), and a Linux Packer host with Packer 1.11 or later, `xorriso`, and `curl`. Use an isolated lab network: the Packer host needs to reach the Proxmox API and the build VM on TCP 5986 (same subnet by default). Reserve an unused build IP outside DHCP.

From the repository root:

```bash
mkdir -p private
cp proxmox.pkrvars.hcl.example private/proxmox.pkrvars.hcl
```

Edit the copy with your Proxmox API URL, token ID, node, storage, bridge, build IP, and Cloudbase-Init MSI path. Keep the token secret out of the file and trust the Proxmox API certificate on the build host. See [the example variables](proxmox.pkrvars.hcl.example) and [build prerequisites](README.ja.md#始める前に確かめること).

For this path, upload the Windows Server 2025 Datacenter Evaluation ISO to the Proxmox ISO store. The [checked-in profile](windows-server-2025-eval.pkrvars.hcl) targets the Japanese x64 `26100.32230` image, index 4, on `local` under its original filename. If your media or storage differs, use a private copy of the profile and confirm the image index, edition, installation type, and UI language before building. Desktop Experience is required; Server Core is not supported.

Put `virtio-win-0.1.302.iso` in the ISO store matching `virtio_iso_file`. The repository documents [the media and checksums](README.ja.md#必要なもの) and [how to stage them](README.ja.md#2-メディアの配置). The Cloudbase-Init helper below fetches and verifies version 1.1.9 on the Packer host.

### 2. Build the template

```bash
packer init .
sh host/fetch-cloudbase-init.sh -var-file=private/proxmox.pkrvars.hcl

(
  read -r -s -p 'Proxmox API token secret: ' PROXMOX_TOKEN || exit 1
  printf '\n'
  export PROXMOX_TOKEN
  sh host/build.sh \
    -var-file=private/proxmox.pkrvars.hcl \
    -var-file=windows-server-2025-eval.pkrvars.hcl
)
```

The build installs Windows, VirtIO drivers, QEMU Guest Agent and Cloudbase-Init, then runs Sysprep and creates a Proxmox template. The build wrapper keeps Packer’s temporary answer files in a private directory.

### 3. Clone and confirm the guest IP

On the Proxmox node, replace the example template ID, new VM ID, node name and address with your own. Use the template ID printed by Packer and a free VM ID and IP. Run the example with Bash; keep the initial password unique to this clone.

```bash
(
  set -e
  qm clone 9000 190 --name srv01 --full
  qm set 190 --ipconfig0 ip=192.168.56.90/24
  read -r -s -p 'Temporary clone Administrator password: ' PW
  printf '\n'
  qm set 190 --cipassword "$PW"
  unset PW
  qm start 190
)
```

After Windows finishes its first boot, check the assigned address in the VM Summary or query the guest agent on the Proxmox node:

```bash
pvesh get /nodes/pve01/qemu/190/agent/network-get-interfaces --output-format json-pretty
```

Look for the fixed IP in the returned interfaces. A hypervisor status of `running` alone does not show that Windows is ready.

### 4. Check the initial Ansible connection

On a management host on the allowed subnet, install [Ansible’s WinRM dependency](https://docs.ansible.com/projects/ansible/latest/os_guide/windows_winrm.html) (`pywinrm` in the same Python environment as Ansible) and the `ansible.windows` collection. Use the guest IP above and enter the temporary password at the prompt:

```bash
ansible-galaxy collection install ansible.windows
ansible -i '192.168.56.90,' all -m ansible.windows.win_ping \
  -u Administrator --ask-pass \
  -e 'ansible_connection=winrm ansible_port=5985 ansible_winrm_scheme=http ansible_winrm_transport=ntlm ansible_winrm_message_encryption=always'
```

A successful [`win_ping`](https://docs.ansible.com/projects/ansible/latest/collections/ansible/windows/win_ping_module.html) returns `pong`, which shows that Ansible can execute a Windows module over WinRM, not just reach the IP.

### 5. Remove the bootstrap access

**HTTP WinRM on port 5985 is for initial setup only.** NTLM message encryption is required, but this listener is not a substitute for a verified HTTPS management channel. Restrict `bootstrap_winrm_remote_address` to a trusted management source on an isolated network. Do not expose the listener publicly.

1. Set up and verify your permanent management path, such as WinRM over HTTPS with a trusted certificate, before closing the bootstrap path.
2. Stop and disable the `cloudbase-init` service **before** rotating the local Administrator password. A changed Cloud-Init record can otherwise cause it to reapply the initial password.
3. Rotate the password; remove the HTTP 5985 listener and the `ProxmoxWindowsTemplates-Bootstrap-WinRM-HTTP-In` firewall rule.
4. Clear `cipassword` and detach the Cloud-Init drive once it is no longer needed. Confirm which drive is Cloud-Init and wait for the VM to stop before detaching it. The temporary password is stored in plaintext in the VM configuration and on the Cloud-Init drive. See [the cleanup instructions](README.ja.md#6-最初の接続のあとにすること).

For other editions, licensing, or troubleshooting, see the [full Japanese guide](README.ja.md). The project is [MIT-licensed](LICENSE); provide your own Windows media and applicable license.

