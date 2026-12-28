# Cloning and the first connection

**English** | [日本語](clones.ja.md)

This page details [5. Using the template](../README.md#5-using-the-template) and [6. After the first connection](../README.md#6-after-the-first-connection) of the README. The examples use template 9000, the new VM 190 and the address 192.168.56.90. Statements marked "tested" were checked on 2026-12-20 with Proxmox VE 9.3.1 ([Test status](test-status.md)).

## Values to pass when cloning

| Value | Required | Meaning |
|---|---|---|
| `ipconfig0` | yes | Static IP, for example `ip=192.168.56.90/24`. To connect from another subnet, add a gateway, as in `,gw=192.168.56.1`. |
| `cipassword` | yes | Password of the built-in Administrator. It must meet the guest's password policy. |
| `nameserver`, `searchdomain` | no | Without them, the Proxmox node's DNS settings (`/etc/resolv.conf`) are used. |
| `net0` | no | Clones inherit the template's bridge and VLAN. To change them, do so before the first start. |

- Set `cipassword` while the VM's `ostype` is a Windows type (`win11` or `win10`, inherited from the template). With any other `ostype`, Proxmox stores a hash, and Cloudbase-Init sets that hash as the password ([Proxmox VE documentation](https://pve.proxmox.com/pve-docs/chapter-qm.html), Cloud-Init on Windows).
- A clone started without `cipassword` gets a random Administrator password that nobody knows (tested).
- Do not set a user name (`ciuser`, or `username` in Terraform's `user_account`). Cloudbase-Init changes only the built-in Administrator's password; the plugin that creates users is not used.
- A clone without `nameserver` got the DNS server from the node's `/etc/resolv.conf` (tested).
- Without a gateway, Windows keeps the network as Public, and WinRM from the same subnet still works (tested).
- Change `net0` with, for example, `qm set 190 --net0 virtio,bridge=vmbr1,tag=20`. The test environment has only the bridge `vmbr0`, so other bridges and VLANs are not tested. How addresses are assigned with two or more NICs is in item 5 of [Troubleshooting](../TROUBLESHOOTING.md#the-configured-ip-does-not-appear) (not tested either).
- DHCP (`ip=dhcp`) and linked clones are not tested. The tests used static addresses and full clones.
- Windows generates the host name (starting with `WIN-`). It does not match the Proxmox VM name.

## What happens on the first start

1. Windows Setup runs (without OOBE screens) and restarts Windows once.
2. `SetupComplete.cmd` runs `Initialize-Clone.ps1`. It removes any build-only WinRM settings that are left, creates the HTTP 5985 listener and its firewall rule, and finally starts Cloudbase-Init. On Windows 11 it also removes `defaultuser0`, the temporary local administrator (with no password) that OOBE uses: since no user is created in OOBE, Windows does not remove it and it would stay enabled in Administrators. It also clears the registry values that ask for OOBE at the next sign-in. If they stay, "Who's going to use this device?" comes up after signing in at the console (to fix clones of a template from before this step, see [Troubleshooting](../TROUBLESHOOTING.md#an-oobe-account-page-appears-after-signing-in)).
3. Cloudbase-Init sets the Administrator password to `cipassword`, assigns the `ipconfig0` address, and extends the volume. Then the Cloudbase-Init service stops.

So, normally, the first connection works once the address appears. However, Cloudbase-Init goes on and assigns the address even if setting the password failed (behavior read from the Cloudbase-Init 1.1.9 source). If the address appears but the connection fails, see [Troubleshooting](../TROUBLESHOOTING.md#the-credentials-are-rejected).

In the test environment (Windows 11 Enterprise Evaluation template), the address appeared about 90 seconds after the start.

## Cloning with qm

1. On the Proxmox node, as root (over SSH, or Shell in the web UI), clone the template, give the clone a static IP and an initial password, and start it. Run this with Bash; the password is not echoed. `qm list` shows the template's VM ID next to its name (`template_name`, such as `tmpl-ws2025-eval`). The new VM ID must be free: `qm status <ID>` then says the configuration file does not exist.

   ```bash
   (
     set -e
     qm clone 9000 190 --name srv01 --full
     qm set 190 --ipconfig0 ip=192.168.56.90/24
     read -r -s -p 'Initial Administrator password for VM 190: ' PW
     printf '\n'
     qm set 190 --cipassword "$PW"
     unset PW
     qm start 190
   )
   ```

   - Without `--full`, cloning a template makes a linked clone.
   - In the test environment, a full clone of a 64 GiB template took about 50 seconds.
   - You can also set the password under Cloud-Init in the web UI.

2. Wait until the QEMU guest agent, which the template includes, reports the address. A VM status of `running` alone does not show that Windows is ready. Until the agent starts, `qm guest cmd` fails, so the loop below retries every 10 seconds for up to 15 minutes. The VM Summary in Proxmox shows the same address.

   ```bash
   timeout 900 sh -c 'until qm guest cmd 190 network-get-interfaces 2>/dev/null | grep -qF "\"192.168.56.90\""; do sleep 10; done' \
     && echo 'VM 190 reports 192.168.56.90' || echo 'VM 190 did not report 192.168.56.90 within 15 minutes'
   ```

3. Connect from the management host ([Connecting over WinRM](#connecting-over-winrm)).

## Cloning with Terraform

[`docs/examples/terraform/`](examples/terraform/) holds a sample that clones one VM from the template with the [bpg/proxmox](https://registry.terraform.io/providers/bpg/proxmox/latest/docs/resources/virtual_environment_vm) provider. It was run as is with Terraform 1.15.7 and bpg/proxmox 0.127.0.

| File | Contents |
|---|---|
| [`main.tf`](examples/terraform/main.tf) | Makes a full clone of the template and starts it with a static address (`ipconfig0`) and the initial password (`cipassword`). The provider is pinned to 0.127.0 |
| [`clone.tftest.hcl`](examples/terraform/clone.tftest.hcl) | The `terraform test` file. It creates the VM, checks that the guest agent reports the static address, and destroys the VM |
| [`terraform.tfvars.example`](examples/terraform/terraform.tfvars.example) | Example values to change for your environment |
| [`.terraform.lock.hcl`](examples/terraform/.terraform.lock.hcl) | Provider checksums, which `terraform init` checks the downloaded provider against |

### Preparation

1. On the Proxmox node, as root, create a user and a token for Terraform. The Packer token from step 1 of the README cannot clone: it lacks `VM.Clone` and `VM.GuestAgent.Audit`.

   ```sh
   pveum user add terraform@pve
   pveum acl modify / --users terraform@pve --roles PVEVMAdmin,PVEDatastoreUser,PVESDNUser
   pveum user token add terraform@pve clone --privsep 0
   ```

   - These are the privileges used in the test. Granted on `/`, they let the token manage every VM. The minimum privileges are not tested.
   - The `value` that the last command prints is the token secret. It cannot be shown again.

2. On the management host, create the values file. Git ignores `terraform.tfvars` (`.gitignore`).

   ```bash
   cd docs/examples/terraform
   cp terraform.tfvars.example terraform.tfvars
   ```

   | Variable | Example | Meaning |
   |---|---|---|
   | `proxmox_endpoint` | `https://pve01.lab.internal:8006/` | The Proxmox API URL. Unlike Packer's `proxmox_url`, it has no `/api2/json` |
   | `node_name` | `pve01` | The node that holds the template |
   | `template_vm_id` | `9000` | VM ID of the template |
   | `vm_id` | `190` | VM ID for the new VM; it must be free |
   | `vm_name` | `srv01` | The Proxmox VM name. It does not become the Windows host name |
   | `ipv4_address` | `192.168.56.90/24` | Static address with its prefix length |
   | `ipv4_gateway` | `192.168.56.1` | Optional. Set it to connect from other subnets |

   The network device (bridge and VLAN tag) comes from the template's `net0` (tested only with `vmbr0` and no tag).

3. Pass the secrets in environment variables, not in a file. At each `read` line, type the value and press Enter (it is not echoed).

   ```bash
   read -rs PROXMOX_VE_API_TOKEN && export PROXMOX_VE_API_TOKEN     # terraform@pve!clone=<token secret>
   read -rs TF_VAR_admin_password && export TF_VAR_admin_password   # initial Administrator password
   export SSL_CERT_FILE="$HOME/pve-root-ca.pem"                     # if this host does not trust the API certificate
   ```

   For `SSL_CERT_FILE`, copy `/etc/pve/pve-root-ca.pem` (the cluster CA) from the node to this host. With it set, `terraform init` still downloaded the provider (tested on Ubuntu 24.04 in WSL).

### Running

```bash
terraform init
terraform test    # try: create the VM, check the reported address, destroy the VM
terraform apply   # use: create the VM and keep it
```

A passing `terraform test` prints:

```text
clone.tftest.hcl... in progress
  run "clone_reports_static_address"... pass
clone.tftest.hcl... tearing down
clone.tftest.hcl... pass

Success! 1 passed, 0 failed.
```

- `terraform test` creates a VM with the VM ID and address in `terraform.tfvars` and destroys it at the end. Do not run it with the values of a VM that `terraform apply` created. The test keeps no state file.
- `terraform test` checks only that the guest agent reports the static address. Check WinRM and the password with `win_ping` ([Connecting over WinRM](#connecting-over-winrm)) against a VM from `terraform apply`.
- `terraform apply` waits until the guest agent reports the address. When it finishes, `ipv4_addresses` shows the address, and WinRM already accepted connections.
- The state of `terraform apply` (`terraform.tfstate` and `terraform.tfstate.backup`) holds the password in plain text. Git ignores these files, but mind where the state is kept and who can read it, and change the password after the first connection. The Proxmox VM configuration (`/etc/pve/qemu-server/<VM ID>.conf`) also keeps it in plain text.
- Remove the VM with `terraform destroy`.

### Tested

Tested on 2026-12-20 with the Windows 11 Enterprise evaluation template: first with an equivalent configuration that had the values written in, then with this sample as is ([Test status](test-status.md#terraform)).

- `terraform test` passed; creating and destroying the VM took 2 minutes 25 seconds. No VM or disk remained afterwards.
- `terraform apply` finished after 1 minute 32 seconds and after 2 minutes 14 seconds. Both times, `win_ping` with the `cipassword` password passed right afterwards, and another password was rejected.
- With `ipv4_gateway`, the VM's `ipconfig0` took the form `gw=<ipv4_gateway>,ip=<ipv4_address>`, and the Windows default gateway was the `ipv4_gateway` value.
- The template's UEFI (`bios: ovmf`), `ostype: win11`, SCSI controller (`virtio-scsi-single`), Cloud-Init drive (`ide0`) and network device (`virtio`, `bridge=vmbr0`) were kept; the MAC address is new. `terraform plan` and the state show defaults such as `bios = "seabios"` and `scsi_hardware = "virtio-scsi-pci"`, but the created VM keeps the template's settings. `terraform plan` after the apply reported "No changes".
- Without `interface`, the template's `ide0` was used and no second Cloud-Init drive was created. `terraform plan` after the apply also reported "No changes" (tested with the configuration that had the values written in).
- `on_boot` defaults to `true`, so the template's `onboot: 0` became `onboot: 1`. If the VM should not start with the node, add `on_boot = false` to `main.tf`.
- `agent` became `enabled=1,fstrim_cloned_disks=0,type=virtio` (the template has `agent: 1`).
- `terraform destroy` finished in 8 seconds and removed the VM, its disks and the Cloud-Init drive.

## Connecting over WinRM

From a management host that `bootstrap_winrm_remote_address` allows (by default, the clone's subnet), run Ansible's `win_ping` as `Administrator` with the VM's `cipassword`. Ansible needs [its WinRM dependency](https://docs.ansible.com/projects/ansible/latest/os_guide/windows_winrm.html) (`pywinrm` in the same Python environment as Ansible) and the `ansible.windows` collection.

```bash
pipx inject ansible pywinrm      # Ansible installed with pipx; with pip: python3 -m pip install pywinrm
ansible-galaxy collection install ansible.windows
ansible -i '192.168.56.90,' all -m ansible.windows.win_ping -u Administrator --ask-pass \
  -e 'ansible_connection=winrm ansible_port=5985 ansible_winrm_scheme=http ansible_winrm_transport=ntlm ansible_winrm_message_encryption=always'
```

- `--ask-pass` prompts `SSH password:` even for WinRM; enter the clone's `cipassword`.
- A successful [`win_ping`](https://docs.ansible.com/projects/ansible/latest/collections/ansible/windows/win_ping_module.html) prints `SUCCESS` and `"ping": "pong"`, which shows that Ansible ran a Windows module over WinRM, not just that the IP answers.
- Tested versions: ansible-core 2.21.7, pywinrm 0.5.0, ansible.windows 3.9.2.

## WinRM after a restart

The WinRM service starts as Automatic (Delayed Start). In the test environment, after a restart of the VM, the guest agent reported the address after 15 to 22 seconds, but WinRM started 128 seconds after Windows did. Connections in between fail with `ConnectTimeoutError` after waiting 30 seconds. After a restart, wait until port 5985 answers before you connect:

```bash
timeout 600 bash -c 'until timeout 3 bash -c "</dev/tcp/192.168.56.90/5985" 2>/dev/null; do sleep 5; done' \
  && echo '192.168.56.90:5985 accepts connections' || echo '192.168.56.90:5985 did not answer within 10 minutes'
```

In an Ansible playbook, `ansible.builtin.wait_for_connection` can also wait (not tested here). On the first start, WinRM already listens when the address appears, so no wait is needed.

## After the first connection

### Settings for the first connection (temporary)

On each clone's first start, the template prepares the following, all meant for the initial configuration only.

| Item | Setting |
|---|---|
| Account | The built-in `Administrator`, with `cipassword` as its password. |
| WinRM | An HTTP listener on port 5985 with Negotiate (NTLM) authentication and required message encryption. Basic, CredSSP and unencrypted messages are disabled. |
| Firewall | The rule `ProxmoxWindowsTemplates-Bootstrap-WinRM-HTTP-In`, which admits TCP 5985 only from `bootstrap_winrm_remote_address` (by default, the same subnet). |
| Cloudbase-Init | The `cloudbase-init` service stays enabled. When the Cloud-Init values change, it runs again at the next start ([When Cloudbase-Init runs again](#when-cloudbase-init-runs-again)). |
| Proxmox | `cipassword` stays in plain text in the VM configuration (`/etc/pve/qemu-server/<VM ID>.conf`) and on the Cloud-Init drive (`meta_data.json` and `user_data`, which users inside the VM can also read). `qm config` masks it as `**********`. |

**HTTP WinRM on port 5985 is for initial setup only.** NTLM message encryption is required, but this listener is not a substitute for a verified HTTPS management channel. Restrict `bootstrap_winrm_remote_address` to a trusted management source on an isolated network, and do not expose the listener publicly.

### Cleanup before production use

Have your configuration tool do the following, in this order:

1. Set up a safer management path, such as WinRM over HTTPS with certificate authentication, and switch to it.
2. Stop and disable the `cloudbase-init` service.
3. Change the Administrator password.
4. Remove the HTTP 5985 listener and the firewall rule `ProxmoxWindowsTemplates-Bootstrap-WinRM-HTTP-In`.
5. When convenient, for example after the configuration is verified, shut the VM down and remove `cipassword` and the Cloud-Init drive.

After the password change, `cipassword` is no longer used. The Cloud-Init drive is the one marked `cloudinit` in `qm config 190`, `ide0`. Changes made while the VM runs stay pending, and a restart inside Windows does not apply them, so stop the VM first.

```sh
qm shutdown 190
qm set 190 --delete cipassword,ide0
qm start 190
```

After steps 2 and 5 in this order and a new start, `win_ping` still passed with the same password, and Cloudbase-Init stayed disabled and stopped (tested).

Do not remove only `cipassword` while Cloudbase-Init is still enabled and the Cloud-Init drive is attached. Cloudbase-Init runs the password step again at the next start and, with no `admin_pass`, sets a random password. In the test, neither the previous password nor the original `cipassword` worked afterwards.

VMs made only for a test are destroyed instead of cleaned up ([Two-clone test](clone-test.md#clean-up)).

### When Cloudbase-Init runs again

Cloudbase-Init records finished plugins per instance ID and does not run them again for the same ID. Proxmox derives the instance ID from the Cloud-Init user data (which includes the VM name and `cipassword`) and the network settings ([qemu-server `Cloudinit.pm`](https://github.com/proxmox/qemu-server/blob/master/src/PVE/QemuServer/Cloudinit.pm), [Cloudbase-Init `init.py`](https://github.com/cloudbase/cloudbase-init/blob/1.1.9/cloudbaseinit/init.py)). So the password and network steps run again only when the generated data is a combination that this VM has not processed yet.

Results with Cloudbase-Init still enabled and the Cloud-Init drive attached. Each change was made with the VM shut down, then the VM was started.

| Change | Cloudbase-Init | Administrator password afterwards |
|---|---|---|
| None (restart from Proxmox) | does not run again | unchanged |
| `nameserver` set to the node's own DNS server | does not run again (the data does not change) | still the one changed inside Windows |
| Only `cipassword` removed | runs again | random, unknown |
| Then `cipassword` set back to its first value | does not run again (the data equals that of the first start) | still random |
| VM renamed | runs again | `cipassword` |

When it runs again, `cloudbase-init.log` shows `Executing plugin 'SetUserPasswordPlugin'`. Otherwise it shows only the `Skipping password reset, service running as a built-in account: LocalSystem` line that appears at every start ([how to read it](../TROUBLESHOOTING.md#reading-the-guest-from-the-node)).

Once you change the password after the first connection, do not change the Cloud-Init values, including the VM name, until Cloudbase-Init is disabled.
