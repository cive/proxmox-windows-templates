# Windows VM templates for Proxmox VE

**English** | [日本語](README.ja.md)

[Packer](https://developer.hashicorp.com/packer) builds a Sysprep-generalized Windows template for Proxmox VE from your own ISO, with the `proxmox-iso` builder. You clone the template with `qm`, the web UI, Terraform or another tool. When a clone gets a static IP (`ipconfig0`) and a password for the built-in Administrator (`cipassword`) through Proxmox Cloud-Init, it waits at that IP for the first WinRM connection (HTTP 5985, NTLM).

The x64 templates cover Windows Server 2025, 2022 and 2019 Datacenter (Desktop Experience), Windows 11 Enterprise, and Windows 10 Enterprise 22H2, LTSC 2021 and LTSC 2019. A Server Core sample is also available for Windows Server 2025 Datacenter. The versions and the environment tested on real hardware are listed in [Test status](docs/test-status.md).

## Quick Start

Use the Japanese x64 Windows Server 2025 ISO from your Visual Studio (VS) subscription to build `tmpl-ws2025`, a Datacenter template with Desktop Experience. This example uses Proxmox VE 9 with `local` for ISO images and `local-lvm` for VM disks.

**To check the settings first**, run this command from the repository root on a Linux host with Packer 1.11 or later and `curl`. It [validates all three profiles](#validate-all-three-profiles) without a Windows ISO or API token. The profiles cover Desktop Experience, Server Core and Windows 11 Enterprise.

```bash
sh host/validate-profiles.sh --samples
```

**Switching from Evaluation?** Keep `private/proxmox.pkrvars.hcl` and start at [Configure the Windows ISO](#configure-the-windows-iso). In the build command, change the second `-var-file` from `windows-server-2025-eval.pkrvars.hcl` to `private/windows-server-2025.pkrvars.hcl`.

### Prepare virtio-win and the API token on Proxmox

1. Check the SHA-256 hash of [virtio-win-0.1.302.iso](https://fedorapeople.org/groups/virt/virtio-win/direct-downloads/archive-virtio/virtio-win-0.1.302-1/virtio-win-0.1.302.iso) against the table in [3. Media](#3-media). In the web UI, go to **local → ISO Images → Upload** and upload the ISO.
2. As root on the node, run only the first command block in [1. API token](#1-api-token). The last command shows the token secret once. You'll need it when you start the build.

### Configure Packer on the Linux host

With [Packer 1.11 or later, `xorriso` and `curl`](#requirements) installed, open Bash in the repository root.

```bash
mkdir -p private
cp -n proxmox.pkrvars.hcl.example private/proxmox.pkrvars.hcl
```

Edit `private/proxmox.pkrvars.hcl` to [match your environment](#values-to-adapt).

- Set `proxmox_url`, `proxmox_node` and `bridge` to your API URL, node name and network bridge.
- Set `build_ip` to an unused address on the Packer host's subnet, outside the DHCP range. Set `build_prefix_length` to that subnet's prefix length.
- Set `cloudbase_init_msi = "media/CloudbaseInitSetup_1_1_9_x64.msi"` to download the MSI into the repository's `media/` directory.

### Configure the Windows ISO

On the Packer host, copy the sample for licensed media from the repository root into the Git-ignored `private/` directory.

```bash
cp -n windows-server-2025.pkrvars.hcl.sample private/windows-server-2025.pkrvars.hcl
chmod 600 private/windows-server-2025.pkrvars.hcl
```

Open **`private/windows-server-2025.pkrvars.hcl`** and choose one setting based on where you keep the ISO.

| Windows ISO location | Line to edit |
|---|---|
| On the Packer host | Set `windows_iso_path = "/srv/packer/media/windows-server-2025.iso"` to the actual absolute path. Each build overwrites any ISO of the same name on Proxmox. |
| Already uploaded to Proxmox | Replace the `windows_iso_path` line with `windows_iso_file = "local:iso/windows-server-2025.iso"` and adjust the file name. A nonempty `windows_iso_path` takes precedence. |

For an ISO on the Packer host, replace `none` in `windows_iso_checksum = "none"` with `sha256:` followed by the ISO's 64-digit SHA-256 hash to verify it before upload.

In the same file, check the image index, language and keys.

- In the [`wiminfo` output](#check-the-image-index-and-language), find the image with `Edition ID` of `ServerDatacenter` and `Installation Type` of `Server`. Set `windows_image_index` to its `Index`. The sample uses `4`, but the order varies by ISO.
- For Japanese media, keep the default `ja-JP`. For English media, uncomment `ui_language = "en-US"`.
- Keep the sample's `setup_product_key` to select the edition. To supply an activation key from your VS subscription, uncomment `product_key` at the end of the private copy and enter the Datacenter key, or [use an environment variable](#supply-an-activation-key). Automatic activation is disabled.

**To boot without key presses**, first make a copy of the ISO on the Packer host. Under UEFI, the copy starts Setup without the "Press any key to boot from CD or DVD" prompt. The script only reads the original ISO. This procedure has been run through a whole build with a copy of the Windows Server 2025 Evaluation ISO. It has not been tried with VS subscription media ([No-prompt boot ISO test](docs/noprompt-iso-test.md)).

```bash
sudo apt install xorriso p7zip-full wimtools
sh host/make-noprompt-iso.sh /srv/packer/media/windows-server-2025.iso /srv/packer/media/windows-server-2025-noprompt.iso
```

The folder that receives the new ISO needs free space of about twice the original ISO. The last line shows the new ISO's SHA-256. In `private/windows-server-2025.pkrvars.hcl`, point `windows_iso_path` and `windows_iso_checksum` to the copy and add `windows_iso_noprompt = true`.

```hcl
windows_iso_path     = "/srv/packer/media/windows-server-2025-noprompt.iso"
windows_iso_checksum = "sha256:<the SHA-256 shown>"
windows_iso_noprompt = true
```

With `windows_iso_noprompt = true`, Packer sends no keys at boot. Set it only for an ISO made by this script. An unmodified ISO does not start Setup, and Packer waits for WinRM until `winrm_timeout` (3 hours by default). For a copy on Proxmox, use `windows_iso_file` as in the table above; the checksum is not used then.

### Build and verify the template

Download the Proxmox plugin and Cloudbase-Init. At the `Token >` prompt, enter the token secret and press Enter. Bash hides your input.

```bash
packer init .
sh host/fetch-cloudbase-init.sh -var-file=private/proxmox.pkrvars.hcl
read -rs -p 'Token > ' PROXMOX_TOKEN && export PROXMOX_TOKEN
```

If the host does not trust the Proxmox API certificate, set `SSL_CERT_FILE` as described in [4. Build](#4-build). Start the build in the same Bash session.

```bash
sh host/build.sh -var-file=private/proxmox.pkrvars.hcl -var-file=private/windows-server-2025.pkrvars.hcl
```

Once the build succeeds, run `qm list` on the Proxmox node and find the VM ID of `tmpl-ws2025`. Use that ID to [clone the template](#5-using-the-template) and set `ipconfig0` and `cipassword` before the clone's first boot. To switch to Server Core, Windows 11 Enterprise or evaluation media, see the table in [4. Build](#4-build).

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
| `max_pending_restarts` | `3` (default) | Maximum extra restarts if Windows still reports a pending restart before Sysprep (integer from 0 to 10). With `0`, the initial restart after Cloudbase-Init installation and the final check still run. |

You can also set the template's VM ID (`vm_id`; by default Proxmox picks the next free one), a resource pool (`proxmox_pool`), the CPU type (`cpu_type`, default `x86-64-v2-AES`), cores, memory and disk size (`cores`, `memory`, `disk_size`), and the language, locales and time zone (`ui_language`, `input_locale`, `system_locale`, `user_locale`, `time_zone`; Japanese and Tokyo by default). For Windows 11, the template can also be built with Smart App Control turned off (`disable_smart_app_control`; the default, `false`, leaves it as it is). Why, and what it costs: [Build details](docs/build.ja.md#スマート-アプリ-コントロール) (Japanese). [variables.pkr.hcl](variables.pkr.hcl) lists every variable with its description.

Also use your own names in:

- step 1's commands: `pve01` (`proxmox_node`) and `local` in `/storage/local` (`iso_storage_pool`);
- the media variable file's `windows_iso_path` (Packer host) or `windows_iso_file` (Proxmox). Edit the copy in `private/` to match the [ISO location](#configure-the-windows-iso).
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
cp -n proxmox.pkrvars.hcl.example private/proxmox.pkrvars.hcl
```

`private/` is Git-ignored. Fill in the copy as described in [Values to adapt](#values-to-adapt), without the token secret.

The values for each Windows media are in a second variable file, which you pass to the build together with the Proxmox file.

| File | Media |
|---|---|
| `windows-server-2025-eval.pkrvars.hcl` | Windows Server 2025 Datacenter (Desktop Experience) Evaluation |
| `windows-server-2022-eval.pkrvars.hcl` | Windows Server 2022 Datacenter (Desktop Experience) Evaluation |
| `windows-server-2019-eval.pkrvars.hcl` | Windows Server 2019 Datacenter (Desktop Experience) Evaluation |
| `windows-11-enterprise-eval.pkrvars.hcl` | Windows 11 Enterprise Evaluation |
| `windows-server-2025.pkrvars.hcl.sample` | Windows Server 2025 Datacenter (Desktop Experience), Visual Studio subscription or volume license media |
| `windows-server-2025-core.pkrvars.hcl.sample` | Windows Server 2025 Datacenter (Server Core), Visual Studio subscription or volume license media |
| `windows-server-2022.pkrvars.hcl.sample` | Windows Server 2022 Datacenter (Desktop Experience), licensed media |
| `windows-server-2019.pkrvars.hcl.sample` | Windows Server 2019 Datacenter (Desktop Experience), licensed media |
| `windows-11-enterprise.pkrvars.hcl.sample` | Windows 11 Enterprise, volume license or Visual Studio subscription (business editions) media |
| `windows-10-enterprise-22h2.pkrvars.hcl.sample` | Windows 10 Enterprise 22H2 (General Availability Channel, build `19045`), licensed media |
| `windows-10-enterprise-ltsc-2021.pkrvars.hcl.sample` | Windows 10 Enterprise LTSC 2021 (21H2, build `19044`), licensed media |
| `windows-10-enterprise-ltsc-2019.pkrvars.hcl.sample` | Windows 10 Enterprise LTSC 2019 (1809, build `17763`), licensed media |

For licensed media, copy the matching sample to `private/` and drop the `.sample` suffix. For evaluation media, place the ISO as described in [3. Media](#3-media) and use the corresponding `-eval.pkrvars.hcl` file as supplied. It selects the evaluation Edition ID and sets both keys to empty strings.

| Variable | Meaning |
|---|---|
| `windows_iso_path` or `windows_iso_file` | The ISO: a path on the Packer host (uploaded at each build), or `<storage>:iso/<file>` on Proxmox. |
| `windows_iso_noprompt` | `true` sends no keys at boot. Set it only for an ISO made by `host/make-noprompt-iso.sh` (default `false`; see the [Quick Start](#configure-the-windows-iso)). |
| `windows_image_index` | Index of the image in `sources/install.wim`. |
| `windows_edition_id`, `windows_installation_type` | The image's Edition ID and installation type (`Server`, `Server Core` or `Client`). The build stops if the installed Windows reports different values. |
| `windows_build_number` | Optional build number to check after installation. |
| `virtio_driver_os` | The virtio-win driver folder: `2k25`, `2k22`, `2k19`, `w11` or `w10`. |
| `template_name` | Name of the template. |
| `setup_product_key`, `product_key` | The key that selects the edition during Setup, and the key kept for activation, such as a MAK. |
| `ui_language` | Display language. Match the media (`en-US` for English media). |

### Check the image index and language

Inspect the ISO with `wiminfo` (on Ubuntu, `sudo apt install wimtools`). Substitute your local ISO path below.

```bash
sudo mount -o loop,ro /srv/packer/media/windows-server-2025.iso /mnt
wiminfo /mnt/sources/install.wim
sudo umount /mnt
```

Find the image that matches the row below for your ISO. Set `windows_image_index` to its `Index` and `ui_language` to a language listed under `Languages`.

| VS subscription ISO | Edition ID | Installation Type |
|---|---|---|
| Windows Server 2025 Datacenter (Desktop Experience) | `ServerDatacenter` | `Server` |
| Windows Server 2025 Datacenter (Server Core) | `ServerDatacenter` | `Server Core` |
| Windows 11 Enterprise (business editions) | `Enterprise` | `Client` |

### Validate all three profiles

First [configure the Proxmox connection](#configure-packer-on-the-linux-host). The following loop creates only the files missing from `private/`.

```bash
for profile in windows-server-2025 windows-server-2025-core windows-11-enterprise; do
  file="$profile.pkrvars.hcl"
  test -e "private/$file" || install -m 600 "$file.sample" "private/$file"
done
```

Check the [ISO location](#configure-the-windows-iso), image index and language in each file. Both Datacenter profiles can use the same ISO if it contains both images. The samples use `windows_image_index` of `4` for Desktop Experience and `3` for Server Core. Check the actual indices with `wiminfo`.

```bash
sh host/validate-profiles.sh --private
```

`--samples` uses temporary copies of the samples. `--private` uses the three files above and `private/proxmox.pkrvars.hcl`. Both modes fetch the plugin and Cloudbase-Init MSI on first use and run `packer validate` with a dummy token. They ignore product keys in environment variables.

Look for `The configuration is valid.` for all three profiles. The samples trigger a warning because the Windows ISO checksum is set to `none`. Check the Windows ISO contents, Proxmox connectivity, permissions and actual builds separately.

### Supply an activation key

If you store an activation key in a file, use only the copy under `private/`. To pass it through `PKR_VAR_product_key`, leave the `product_key` line commented out. Even `product_key = ""` overrides the environment variable.

After setting `PROXMOX_TOKEN`, run the [step 4](#4-build) build command in a subshell to pass the key to just this build.

```bash
(
  read -rs -p 'Product key > ' PKR_VAR_product_key &&
  export PKR_VAR_product_key &&
  sh host/build.sh -var-file=private/proxmox.pkrvars.hcl -var-file=private/windows-server-2025.pkrvars.hcl
)
```

- The template skips automatic activation (`SkipAutoActivation`), so clones start unactivated.
- More on each value, on passing keys and on activation: [Build details](docs/build.ja.md#変数ファイルの詳細) (Japanese).

## 3. Media

Check your VS subscription ISO against the SHA-256 for the version you downloaded. The Windows hashes below apply to evaluation media.

| File | SHA-256 | Where |
|---|---|---|
| `26100.32230.260111-0550.lt_release_svc_refresh_SERVER_EVAL_x64FRE_ja-jp.iso` | `75731fed31aecec01628b787e66e69aa836a79ad446ba57b3a24f5c74ec10331` | Proxmox ISO storage (Windows Server 2025 Evaluation) |
| `26300.9457.260913-1737.26h2_ge_release_svc_refresh_CLIENTENTERPRISEEVAL_OEMRET_x64FRE_ja-jp.iso` | `8fb2cc19c8aee87a688c1cb73e726816c01f0c6ee9a17bb2fb73e4533837e698` | Proxmox ISO storage (Windows 11 Enterprise Evaluation) |
| `virtio-win-0.1.302.iso` | `303f7ae40dad495d6ae474fdc571df58958a4dbc5c37a522d80f9a203867949d` | Proxmox ISO storage |
| `CloudbaseInitSetup_1_1_9_x64.msi` | `ffbf80515a7311ed00800276a6af7aab23b41d7acf13e79ce3d2d56844f638f7` | Packer host (the `cloudbase_init_msi` path) |

- **Windows ISO:** upload it with Upload under the storage's ISO Images in the web UI. The evaluation variable files expect the original file names above (`windows-server-2022-eval.iso` and `windows-server-2019-eval.iso` for Windows Server 2022 and 2019). Packer can also upload an ISO from the Packer host at each build (`windows_iso_path`).
- **virtio-win and Cloudbase-Init** can be placed manually or fetched with the scripts below. Run them on the Packer host after `packer init .`. They download from the URLs pinned in `variables.pkr.hcl` and keep a file only if its SHA-256 matches. They skip the download if a matching file is already in place.

  Only `fetch-virtio-win.sh` requires the `WindowsTemplateMedia` role from [step 1](#1-api-token). Before running it, set `PROXMOX_TOKEN` and, if needed, `SSL_CERT_FILE` as in [step 4](#4-build). Remove the role after the download.

  ```bash
  sh host/fetch-cloudbase-init.sh -var-file=private/proxmox.pkrvars.hcl
  sh host/fetch-virtio-win.sh -var-file=private/proxmox.pkrvars.hcl
  ```

- More on the media, such as downloading with `pvesh` without the extra privilege: [Build details](docs/build.ja.md#メディアの詳細) (Japanese).

## 4. Build

Run the build from the repository root. The first `-var-file` holds the Proxmox settings. To change Windows media, use the corresponding file from [step 2](#2-variable-files) as the second `-var-file`.

| Windows media | Second argument | Template name |
|---|---|---|
| Windows Server 2025 Datacenter (Desktop Experience) | `-var-file=private/windows-server-2025.pkrvars.hcl` | `tmpl-ws2025` |
| Windows Server 2025 Datacenter (Server Core) | `-var-file=private/windows-server-2025-core.pkrvars.hcl` | `tmpl-ws2025-core` |
| Windows 11 Enterprise (VS subscription, business editions) | `-var-file=private/windows-11-enterprise.pkrvars.hcl` | `tmpl-win11` |
| Windows Server 2025 Evaluation | `-var-file=windows-server-2025-eval.pkrvars.hcl` | `tmpl-ws2025-eval` |
| Windows 11 Enterprise Evaluation | `-var-file=windows-11-enterprise-eval.pkrvars.hcl` | `tmpl-win11-eval` |

```bash
packer init .
read -rs PROXMOX_TOKEN && export PROXMOX_TOKEN   # the API token secret; not echoed, not in the shell history
sh host/build.sh -var-file=private/proxmox.pkrvars.hcl -var-file=private/windows-server-2025.pkrvars.hcl
```

- To allow up to five extra restarts for this build, append `-var max_pending_restarts=5` to the `sh host/build.sh` command. The build stops before Sysprep if a flag remains at the final check.
- Run builds one at a time when reusing `build_ip` or uploading the same ISO from the Packer host. For concurrent builds, assign distinct IPs and upload any shared ISO to Proxmox in advance so both builds can use `windows_iso_file`.
- If the Packer host does not trust the Proxmox API certificate, copy `/etc/pve/pve-root-ca.pem` from the node and `export SSL_CERT_FILE=<that file>` first.
- The result is a template named `template_name`, such as `tmpl-ws2025`. Its VM ID is in Packer's output and in `qm list` on the node.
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
| [Ansible sample](docs/examples/ansible/) | A playbook that stops the OOBE page after signing in on Windows 11 clones of earlier templates. How to use it: Troubleshooting |
| [Troubleshooting](TROUBLESHOOTING.md) | Build failures, checks for each symptom of a cloned VM, the hourly shutdown of the evaluation |
| [Test status](docs/test-status.md) | Tested versions and environment, results on real hardware, what is not tested, static tests |
| [Two-clone test](docs/clone-test.md) | Procedure and results of a test with two clones of one template |

## License

This repository is [MIT-licensed](LICENSE). Provide your own Windows media and the applicable license.
