# Windows VM templates for Proxmox VE

**English** | [日本語](README.ja.md)

[Packer](https://developer.hashicorp.com/packer) builds a Sysprep-generalized Windows template for Proxmox VE from your own ISO, with the `proxmox-iso` builder. You clone the template with `qm`, the web UI, Terraform or another tool. When a clone gets a static IP (`ipconfig0`) and a password for the built-in Administrator (`cipassword`) through Proxmox Cloud-Init, it waits at that IP for the first WinRM connection (HTTP 5985, NTLM).

Supported: Windows Server 2025, 2022 and 2019 Datacenter (Desktop Experience), Windows 11 Enterprise, and Windows 10 Enterprise 22H2, LTSC 2021 and LTSC 2019, all x64. The versions and the environment tested on real hardware are listed in [Test status](docs/test-status.md).

## TL;DR

1. **Proxmox node**, as root: create the Packer role, user and API token ([1. API token](#1-api-token)).
2. **Packer host**, in the repository root: copy `proxmox.pkrvars.hcl.example` to `private/proxmox.pkrvars.hcl` and fill in your values ([Values to adapt](#values-to-adapt)).
3. **Media and build**, on the Packer host: put the Windows ISO in the Proxmox ISO storage ([3. Media](#3-media)), then run:

   ```bash
   packer init .
   sh host/fetch-cloudbase-init.sh -var-file=private/proxmox.pkrvars.hcl
   read -rs PROXMOX_TOKEN && export PROXMOX_TOKEN   # the API token secret
   sh host/fetch-virtio-win.sh -var-file=private/proxmox.pkrvars.hcl   # needs the media role; or upload the ISO yourself
   sh host/build.sh -var-file=private/proxmox.pkrvars.hcl -var-file=windows-server-2025-eval.pkrvars.hcl
   ```

What to pass when you clone the template, and what a clone provides, is in [5. Using the template](#5-using-the-template).

## Values to adapt

Set these in `private/proxmox.pkrvars.hcl`. The examples come from `proxmox.pkrvars.hcl.example`.

| Variable | Example | What to set |
|---|---|---|
| `proxmox_url` | `https://pve01.lab.internal:8006/api2/json` | The Proxmox API URL. If the Packer host does not trust the API certificate, also set `SSL_CERT_FILE` ([4. Build](#4-build)). |
| `proxmox_username` | `packer@pve!windows-template` | The token ID from step 1. |
| `proxmox_node` | `pve01` | The Proxmox node that builds the template. |
| `vm_storage_pool` | `local-lvm` | Storage for the template's disks. For directory storage, also set `disk_format = "qcow2"`. |
| `iso_storage_pool` | `local` | File-based storage that allows ISO images. Each build uploads its setup CD there. |
| `virtio_iso_file` | `local:iso/virtio-win-0.1.302.iso` | Location of the virtio-win ISO, `<storage>:iso/<file>`. |
| `bridge`, `vlan_tag` | `vmbr0`, none | Bridge and VLAN tag of the build VM's NIC. Use a bridge that exists on the node (the node's System > Network in the web UI). The template and its clones inherit this NIC; to change it per clone, see [5. Using the template](#5-using-the-template). |
| `build_ip`, `build_prefix_length` | `192.168.56.50`, `24` | Static IP used only during the build: unused on that bridge's network and outside any DHCP range. Builds that run at the same time need different addresses. |
| `build_gateway`, `build_winrm_remote_address` | none, `LocalSubnet` | Only when the Packer host is on another subnet than `build_ip`: a gateway, and the Packer host's address or CIDR for the build's WinRM (5986). |
| `bootstrap_winrm_remote_address` | `LocalSubnet` (default) | Source allowed to reach a clone's WinRM (5985). It is written into the template, so it cannot differ per clone before the first connection. Decide it before the build: the address or CIDR of the host that runs Ansible or another tool. |
| `cloudbase_init_msi` | `/srv/packer/media/CloudbaseInitSetup_1_1_9_x64.msi` | Path of the Cloudbase-Init MSI on the Packer host. |

You can also set the template's VM ID (`vm_id`; by default Proxmox picks the next free one), a resource pool (`proxmox_pool`), the CPU type (`cpu_type`, default `x86-64-v2-AES`), cores, memory and disk size (`cores`, `memory`, `disk_size`), and the language, locales and time zone (`ui_language`, `input_locale`, `system_locale`, `user_locale`, `time_zone`; Japanese and Tokyo by default). For Windows 11, the template can also be built with Smart App Control turned off (`disable_smart_app_control`; the default, `false`, leaves it as it is). Why, and what it costs: [Build details](docs/build.ja.md#スマート-アプリ-コントロール) (Japanese). [variables.pkr.hcl](variables.pkr.hcl) lists every variable with its description.

Also use your own names in:

- step 1's commands: `pve01` (`proxmox_node`) and `local` in `/storage/local` (`iso_storage_pool`);
- the media variable file's `windows_iso_file`. The evaluation files point to `local:iso/...`; for other storage or file names, copy the file to `private/` and change it ([2. Variable files](#2-variable-files));
- each clone's IP, password, gateway and DNS ([5. Using the template](#5-using-the-template)).

## Requirements

- Proxmox VE 9, with root access on the node for step 1.
- A Linux Packer host, such as Ubuntu Server:
  - Packer 1.11 or later. `packer init` installs the Proxmox plugin 1.2.4.
  - `xorriso` (it builds the setup CD) and `curl`: `sudo apt install xorriso curl`.
- A Windows ISO (evaluation, volume license, or Visual Studio subscription media), the virtio-win 0.1.302 ISO, and the Cloudbase-Init 1.1.9 MSI ([3. Media](#3-media)).
- A static IPv4 address for the build VM (`build_ip`). The build needs no Internet access.

## 1. API token

On the Proxmox node, as root. Replace `pve01` and `local` with your node name and ISO storage (`iso_storage_pool`). The token secret is shown once, by the last command. Do not write it to a file; put it in the `PROXMOX_TOKEN` environment variable for each build.

```sh
pveum role add WindowsTemplatePacker --privs "Datastore.AllocateSpace Datastore.AllocateTemplate Datastore.Audit SDN.Use Sys.Audit VM.Allocate VM.Audit VM.Config.CDROM VM.Config.CPU VM.Config.Cloudinit VM.Config.Disk VM.Config.HWType VM.Config.Memory VM.Config.Network VM.Config.Options VM.Console VM.PowerMgmt"
pveum role add WindowsTemplatePackerIso --privs "Datastore.Allocate Datastore.AllocateTemplate Datastore.Audit"
pveum user add packer@pve --comment "Packer: proxmox-windows-templates"
pveum acl modify / --users packer@pve --roles WindowsTemplatePacker
pveum acl modify /storage/local --users packer@pve --roles WindowsTemplatePackerIso
pveum user token add packer@pve windows-template --privsep 0
```

- If VM disks go to the same storage as the ISOs (`vm_storage_pool` equals `iso_storage_pool`), add `Datastore.AllocateSpace` to `WindowsTemplatePackerIso`.
- This token can neither clone VMs nor query the guest agent. Use another token for Terraform or other cloning tools.
- Why each privilege is needed: [Build details](docs/build.ja.md#api-トークンの権限) (Japanese).

Only if `host/fetch-virtio-win.sh` should make Proxmox download the virtio-win ISO, also run the following. `Sys.AccessNetwork` lets the token make the node fetch any URL, so remove it after the download. You do not need it if you upload the ISO yourself.

```sh
pveum role add WindowsTemplateMedia --privs "Sys.AccessNetwork"
pveum acl modify /nodes/pve01 --users packer@pve --roles WindowsTemplatePacker,WindowsTemplateMedia
# after the download:
pveum acl delete /nodes/pve01 --users packer@pve --roles WindowsTemplateMedia
```

## 2. Variable files

```bash
mkdir -p private
cp proxmox.pkrvars.hcl.example private/proxmox.pkrvars.hcl
```

`private/` is Git-ignored. Fill in the copy as described in [Values to adapt](#values-to-adapt), without the token secret.

The values for each Windows media are in a second variable file, which you pass to the build together with the Proxmox file.

| File | Media |
|---|---|
| `windows-server-2025-eval.pkrvars.hcl` | Windows Server 2025 Datacenter (Desktop Experience) Evaluation |
| `windows-server-2022-eval.pkrvars.hcl` | Windows Server 2022 Datacenter (Desktop Experience) Evaluation |
| `windows-server-2019-eval.pkrvars.hcl` | Windows Server 2019 Datacenter (Desktop Experience) Evaluation |
| `windows-11-enterprise-eval.pkrvars.hcl` | Windows 11 Enterprise Evaluation |
| `windows-server-2025.pkrvars.hcl.sample` | Windows Server 2025 Datacenter (Desktop Experience), licensed media |
| `windows-server-2022.pkrvars.hcl.sample` | Windows Server 2022 Datacenter (Desktop Experience), licensed media |
| `windows-server-2019.pkrvars.hcl.sample` | Windows Server 2019 Datacenter (Desktop Experience), licensed media |
| `windows-11-enterprise.pkrvars.hcl.sample` | Windows 11 Enterprise, volume license or Visual Studio subscription (business editions) media |
| `windows-10-enterprise-22h2.pkrvars.hcl.sample` | Windows 10 Enterprise 22H2 (General Availability Channel, build `19045`), licensed media |
| `windows-10-enterprise-ltsc-2021.pkrvars.hcl.sample` | Windows 10 Enterprise LTSC 2021 (21H2, build `19044`), licensed media |
| `windows-10-enterprise-ltsc-2019.pkrvars.hcl.sample` | Windows 10 Enterprise LTSC 2019 (1809, build `17763`), licensed media |

The evaluation files work as they are, once the ISO is in place under the expected name ([3. Media](#3-media)). For other media, copy the `.sample` to `private/` and set the ISO location and the product key.

```bash
cp windows-server-2025.pkrvars.hcl.sample private/windows-server-2025.pkrvars.hcl
chmod 600 private/windows-server-2025.pkrvars.hcl   # it will hold a key: readable by you only
```

| Variable | Meaning |
|---|---|
| `windows_iso_path` or `windows_iso_file` | The ISO: a path on the Packer host (uploaded at each build), or `<storage>:iso/<file>` on Proxmox. |
| `windows_image_index` | Index of the image in `sources/install.wim`. |
| `windows_edition_id`, `windows_installation_type` | The image's Edition ID and installation type (`Server` or `Client`). The build stops if the installed Windows reports others. |
| `windows_build_number` | Optional build number to check after installation. |
| `virtio_driver_os` | The virtio-win driver folder: `2k25`, `2k22`, `2k19`, `w11` or `w10`. |
| `template_name` | Name of the template. |
| `setup_product_key`, `product_key` | The key that selects the edition during Setup, and the key kept for activation, such as a MAK. |
| `ui_language` | Display language. Match the media (`en-US` for English media). |

- The image index, Edition ID, installation type and language differ between media. Check them with `wiminfo` before the build:

  ```bash
  sudo mount -o loop,ro /srv/packer/media/windows-11-enterprise.iso /mnt
  wiminfo /mnt/sources/install.wim   # Index, Edition ID, Installation Type and Languages of each image
  sudo umount /mnt
  ```

- Write keys only in files under `private/`, or pass them in `PKR_VAR_product_key`. A key in a checked-in variable file makes `tests/test_template.py` fail.
- The template skips automatic activation (`SkipAutoActivation`), so clones start unactivated.
- More on each value, on passing keys and on activation: [Build details](docs/build.ja.md#変数ファイルの詳細) (Japanese).

## 3. Media

| File | SHA-256 | Where |
|---|---|---|
| `26100.32230.260111-0550.lt_release_svc_refresh_SERVER_EVAL_x64FRE_ja-jp.iso` | `75731fed31aecec01628b787e66e69aa836a79ad446ba57b3a24f5c74ec10331` | Proxmox ISO storage (Windows Server 2025 Evaluation) |
| `26300.9457.260913-1737.26h2_ge_release_svc_refresh_CLIENTENTERPRISEEVAL_OEMRET_x64FRE_ja-jp.iso` | `8fb2cc19c8aee87a688c1cb73e726816c01f0c6ee9a17bb2fb73e4533837e698` | Proxmox ISO storage (Windows 11 Enterprise Evaluation) |
| `virtio-win-0.1.302.iso` | `303f7ae40dad495d6ae474fdc571df58958a4dbc5c37a522d80f9a203867949d` | Proxmox ISO storage |
| `CloudbaseInitSetup_1_1_9_x64.msi` | `ffbf80515a7311ed00800276a6af7aab23b41d7acf13e79ce3d2d56844f638f7` | Packer host (the `cloudbase_init_msi` path) |

- **Windows ISO:** upload it with Upload under the storage's ISO Images in the web UI. The evaluation variable files expect the original file names above (`windows-server-2022-eval.iso` and `windows-server-2019-eval.iso` for Windows Server 2022 and 2019). Packer can also upload an ISO from the Packer host at each build (`windows_iso_path`).
- **virtio-win and Cloudbase-Init:** the two scripts in the TL;DR download from the URLs pinned in `variables.pkr.hcl` and keep a file only if its SHA-256 matches. A file already in place with the right hash is kept without a download. You can also place both files yourself.
- More on the media, such as downloading with `pvesh` without the extra privilege: [Build details](docs/build.ja.md#メディアの詳細) (Japanese).

## 4. Build

From the repository root:

```bash
packer init .
read -rs PROXMOX_TOKEN && export PROXMOX_TOKEN   # the API token secret; not echoed, not in the shell history
sh host/build.sh -var-file=private/proxmox.pkrvars.hcl -var-file=windows-server-2025-eval.pkrvars.hcl
```

- For another version, swap the second variable file, for example `-var-file=windows-11-enterprise-eval.pkrvars.hcl`. Two builds at the same time need different addresses, such as `-var build_ip=192.168.56.51`.
- If the Packer host does not trust the Proxmox API certificate, copy `/etc/pve/pve-root-ca.pem` from the node and `export SSL_CERT_FILE=<that file>` first.
- The result is a template named `template_name`, such as `tmpl-ws2025-eval`. Its VM ID is in Packer's output and in `qm list` on the node.
- A Windows 11 Enterprise Evaluation past its evaluation period powers off about an hour after each start, so the build must finish before that ([Evaluation shuts down every hour](TROUBLESHOOTING.md#evaluation-shuts-down-every-hour)).
- Checks before a build, what happens during a build, and how to keep a failed VM for inspection are in [Build details](docs/build.ja.md) (Japanese). Symptoms and what to check are in [Troubleshooting](TROUBLESHOOTING.md#build).

## 5. Using the template

Clone the template, then set the Cloud-Init values before the clone's first start.

| Value | Required | Meaning |
|---|---|---|
| `ipconfig0` | yes | Static IP, for example `ip=192.168.56.90/24`. To connect from another subnet, add a gateway, as in `,gw=192.168.56.1`. |
| `cipassword` | yes | Password of the built-in Administrator. It must meet the guest's password policy. |
| `nameserver`, `searchdomain` | no | Without them, the Proxmox node's DNS settings (`/etc/resolv.conf`) are used. |
| `net0` | no | Clones inherit the template's bridge and VLAN. To change them, do so before the first start, for example `qm set 190 --net0 virtio,bridge=vmbr1,tag=20`. |

On its first start, a clone:

- has Cloudbase-Init set the Administrator password to `cipassword` and assign the `ipconfig0` address. The QEMU guest agent reports the address to Proxmox (VM Summary, `qm guest cmd <VM ID> network-get-interfaces`).
- already listens on WinRM HTTP 5985 when the address appears, for `Administrator` over NTLM with message encryption, from `bootstrap_winrm_remote_address` only. After a restart of the VM, WinRM opens about two minutes after the address appears.
- gets a host name generated by Windows, which does not match the Proxmox VM name.

With `qm`, as root on the node (template 9000, new VM 190):

```bash
qm clone 9000 190 --name srv01 --full
qm set 190 --ipconfig0 ip=192.168.56.90/24
read -rs PW && qm set 190 --cipassword "$PW"; unset PW   # type the password and press Enter (not echoed)
qm start 190
```

With the Terraform provider [bpg/proxmox](https://registry.terraform.io/providers/bpg/proxmox/latest/docs/resources/virtual_environment_vm):

```hcl
resource "proxmox_virtual_environment_vm" "srv01" {
  node_name = "pve01"
  name      = "srv01"

  clone {
    vm_id = 9000
    full  = true
  }

  agent {
    enabled = true
  }

  initialization {
    interface = "ide0" # the template's Cloud-Init drive
    ip_config {
      ipv4 {
        address = "192.168.56.90/24"
      }
    }
    user_account {
      password = var.admin_password # kept in plain text in the Terraform state
    }
  }
}
```

The complete configuration, with the provider settings and variables, is in [docs/examples/terraform](docs/examples/terraform/). Running `terraform test` there checks a clone up to the reported address.

To check the connection from the management host (Ansible, `pywinrm` in the same Python environment, and the `ansible.windows` collection):

```bash
ansible -i '192.168.56.90,' all -m ansible.windows.win_ping -u Administrator --ask-pass \
  -e 'ansible_connection=winrm ansible_port=5985 ansible_winrm_scheme=http ansible_winrm_transport=ntlm ansible_winrm_message_encryption=always'
```

`--ask-pass` prompts `SSH password:` even for WinRM; enter the clone's `cipassword`. `SUCCESS` with `"ping": "pong"` means the connection works.

How to wait for the address, how to run the Terraform sample with its notes (token privileges, the `on_boot` default, the state), and notes on the Cloud-Init values are in [Cloning and the first connection](docs/clones.md). If something fails, see [Troubleshooting](TROUBLESHOOTING.md#cloned-vms).

## 6. After the first connection

The settings for the first connection (Administrator with `cipassword`, the HTTP 5985 listener, and Cloudbase-Init still enabled) are temporary. **HTTP WinRM on port 5985 is for initial setup only:** NTLM message encryption is required, but the listener is not a substitute for a verified HTTPS management channel. Restrict `bootstrap_winrm_remote_address` to a trusted management source and do not expose the listener publicly.

Before production use, have your configuration tool clean up in this order:

1. Set up a safer management path, such as WinRM over HTTPS with certificate authentication, and switch to it.
2. Stop and disable the `cloudbase-init` service.
3. Change the Administrator password.
4. Remove the HTTP 5985 listener and the firewall rule `ProxmoxWindowsTemplates-Bootstrap-WinRM-HTTP-In`.
5. Shut the VM down, then remove `cipassword` and the Cloud-Init drive, for example `qm set 190 --delete cipassword,ide0`.

If the Cloud-Init values, including the VM name, change before step 2 and the VM starts again, Cloudbase-Init runs the password step again and resets the Administrator password to `cipassword`. If only `cipassword` was removed, the password becomes a random one that nobody knows. See [Cloning and the first connection](docs/clones.md#after-the-first-connection) for details.

## More documentation

| Document | Contents |
|---|---|
| [Build details](docs/build.ja.md) (Japanese) | What the template contains, why the token needs each privilege, media and variable files in detail, product keys, checks before a build, what happens during a build |
| [Cloning and the first connection](docs/clones.md) | Cloning with `qm` and Terraform, waiting for the address and WinRM, notes on the Cloud-Init values, cleanup after the first connection |
| [Terraform sample](docs/examples/terraform/) | A configuration that clones one VM from the template, and a `terraform test` that checks it. How to use it: Cloning and the first connection |
| [Troubleshooting](TROUBLESHOOTING.md) | Build failures, checks for each symptom of a cloned VM, the hourly shutdown of the evaluation |
| [Test status](docs/test-status.md) | Tested versions and environment, results on real hardware, what is not tested, static tests |
| [Two-clone test](docs/clone-test.md) | Procedure and results of a test with two clones of one template |

## License

This repository is [MIT-licensed](LICENSE). Provide your own Windows media and the applicable license.
