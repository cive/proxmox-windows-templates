# Inputs of the Proxmox Windows template build. Nothing secret belongs in a
# .pkrvars.hcl or .sample file of this repository: the API token comes from
# the PROXMOX_TOKEN environment variable, an optional product key from the
# Git-ignored copy of the media file under private/ or from
# PKR_VAR_product_key, and the build password is generated per build
# (windows.pkr.hcl). The samples hold only public KMS client setup keys.

# --- Proxmox VE API -------------------------------------------------------

variable "proxmox_url" {
  type        = string
  default     = env("PROXMOX_URL")
  description = "API endpoint, https://<host>:8006/api2/json."

  validation {
    condition     = can(regex("^https://[^/\\s]+/api2/json$", var.proxmox_url))
    error_message = "Set proxmox_url (or PROXMOX_URL) to https://<host>:8006/api2/json."
  }
}

variable "proxmox_username" {
  type        = string
  default     = env("PROXMOX_USERNAME")
  description = "API token ID, user@realm!token."

  validation {
    condition     = can(regex("^[^@!\\s]+@[^@!\\s]+![A-Za-z][A-Za-z0-9._-]*$", var.proxmox_username))
    error_message = "Set proxmox_username (or PROXMOX_USERNAME) to an API token ID such as packer@pve!windows-template."
  }
}

variable "proxmox_token" {
  type        = string
  default     = env("PROXMOX_TOKEN")
  sensitive   = true
  description = "Secret of the API token. Export PROXMOX_TOKEN; never write it to a file in the repository."

  validation {
    condition     = can(regex("^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$", var.proxmox_token))
    error_message = "Export PROXMOX_TOKEN with the API token secret (a UUID)."
  }
}

variable "proxmox_skip_tls_verify" {
  type        = bool
  default     = false
  description = "Skip verification of the API certificate. Prefer SSL_CERT_FILE with the cluster CA."
}

variable "proxmox_node" {
  type        = string
  description = "Node that builds the template."
}

variable "proxmox_pool" {
  type        = string
  default     = ""
  description = "Optional resource pool of the template."
}

variable "task_timeout" {
  type        = string
  default     = "10m"
  description = "Timeout of each Proxmox task, including the guest shutdown after Sysprep."
}

# --- Storage and network -------------------------------------------------

variable "vm_storage_pool" {
  type        = string
  description = "Storage of the system disk, EFI variables, TPM state, and cloud-init drive (for example local-lvm)."
}

variable "iso_storage_pool" {
  type        = string
  description = "ISO-capable storage that receives the generated setup CD of each build (for example local), and the Windows ISO when windows_iso_path is set."
}

variable "disk_format" {
  type        = string
  default     = "raw"
  description = "raw for LVM-thin, ZFS, or Ceph storage; qcow2 for directory storage."

  validation {
    condition     = contains(["raw", "qcow2"], var.disk_format)
    error_message = "The disk_format must be raw or qcow2."
  }
}

variable "bridge" {
  type        = string
  default     = "vmbr0"
  description = "Bridge of the build VM's only NIC. Its clones keep the same bridge."
}

variable "vlan_tag" {
  type        = string
  default     = ""
  description = "Optional VLAN tag of the NIC."

  validation {
    condition     = var.vlan_tag == "" || can(regex("^[0-9]{1,4}$", var.vlan_tag))
    error_message = "The vlan_tag must be empty or a VLAN number."
  }
}

variable "build_ip" {
  type        = string
  description = "Static IPv4 address of the build VM, outside any DHCP pool. Packer connects to it."

  validation {
    condition     = can(regex("^((25[0-5]|2[0-4][0-9]|1[0-9][0-9]|[1-9]?[0-9])\\.){3}(25[0-5]|2[0-4][0-9]|1[0-9][0-9]|[1-9]?[0-9])$", var.build_ip))
    error_message = "The build_ip must be an IPv4 address."
  }
}

variable "build_prefix_length" {
  type        = number
  default     = 24
  description = "Prefix length of build_ip."

  validation {
    condition     = var.build_prefix_length >= 8 && var.build_prefix_length <= 30
    error_message = "The build_prefix_length must be between 8 and 30."
  }
}

variable "build_gateway" {
  type        = string
  default     = ""
  description = "Optional default gateway of the build VM. Leave empty when Packer is on the same subnet; the build needs no Internet access."

  validation {
    condition     = var.build_gateway == "" || can(regex("^((25[0-5]|2[0-4][0-9]|1[0-9][0-9]|[1-9]?[0-9])\\.){3}(25[0-5]|2[0-4][0-9]|1[0-9][0-9]|[1-9]?[0-9])$", var.build_gateway))
    error_message = "The build_gateway must be empty or an IPv4 address."
  }
}

variable "build_winrm_remote_address" {
  type        = string
  default     = "LocalSubnet"
  description = "Remote address of the firewall rule for the build's WinRM HTTPS listener: LocalSubnet, an IPv4 address, or a CIDR such as the Packer host."

  validation {
    condition     = var.build_winrm_remote_address == "LocalSubnet" || can(regex("^([0-9]{1,3}\\.){3}[0-9]{1,3}(/[0-9]{1,2})?$", var.build_winrm_remote_address))
    error_message = "The build_winrm_remote_address must be LocalSubnet, an IPv4 address, or an IPv4 CIDR."
  }
}

variable "bootstrap_winrm_remote_address" {
  type        = string
  default     = "LocalSubnet"
  description = "Remote address allowed to reach each clone's bootstrap WinRM HTTP listener (5985) until the first configuration run replaces it."

  validation {
    condition     = var.bootstrap_winrm_remote_address == "LocalSubnet" || can(regex("^([0-9]{1,3}\\.){3}[0-9]{1,3}(/[0-9]{1,2})?$", var.bootstrap_winrm_remote_address))
    error_message = "The bootstrap_winrm_remote_address must be LocalSubnet, an IPv4 address, or an IPv4 CIDR."
  }
}

# --- Media -----------------------------------------------------------------

variable "windows_iso_file" {
  type        = string
  default     = ""
  description = "Windows installation ISO already on Proxmox storage, <storage>:iso/<file>.iso. Check its SHA-256 when uploading. Not used when windows_iso_path is set."

  validation {
    condition     = var.windows_iso_file == "" || can(regex("^[A-Za-z0-9][A-Za-z0-9_.-]*:iso/[^/\\s]+\\.iso$", var.windows_iso_file))
    error_message = "The windows_iso_file must look like local:iso/<file>.iso."
  }
}

# The proxmox-iso builder uploads an ISO given by iso_url to iso_storage_pool
# under the file's own name. Proxmox replaces a file of that name, and the
# builder deletes only the setup CDs it generated, so the ISO stays there.
variable "windows_iso_path" {
  type        = string
  default     = ""
  description = "Windows installation ISO on the Packer host. Every build uploads it to iso_storage_pool and leaves it there. Takes precedence over windows_iso_file."

  validation {
    condition     = var.windows_iso_path == "" || can(regex("^/[A-Za-z0-9._/-]+\\.iso$", var.windows_iso_path))
    error_message = "The windows_iso_path must be an absolute path of letters, digits, '.', '_', '-' and '/' that ends in .iso."
  }
}

variable "windows_iso_checksum" {
  type        = string
  default     = "none"
  description = "Checksum of windows_iso_path, sha256:<hex> as published on the download page. none skips the check."

  validation {
    condition     = var.windows_iso_checksum == "none" || can(regex("^sha256:[0-9A-Fa-f]{64}$", var.windows_iso_checksum))
    error_message = "The windows_iso_checksum must be none or sha256:<64 hex digits>."
  }
}

# host/make-noprompt-iso.sh copies a Windows ISO so that UEFI firmware starts
# Setup without the "Press any key to boot from CD or DVD" prompt.
variable "windows_iso_noprompt" {
  type        = bool
  default     = false
  description = "true for a Windows ISO made with host/make-noprompt-iso.sh: Packer then sends no keys at boot and boot_wait is not used. An unmodified ISO does not start Setup without the keys."
}

variable "virtio_iso_file" {
  type        = string
  default     = "local:iso/virtio-win-0.1.302.iso"
  description = "virtio-win ISO on Proxmox storage. Its two MSIs are checked against the hashes below inside the guest."

  validation {
    condition     = can(regex("^[A-Za-z0-9][A-Za-z0-9_.-]*:iso/[^/\\s]+\\.iso$", var.virtio_iso_file))
    error_message = "The virtio_iso_file must look like local:iso/<file>.iso."
  }
}

variable "virtio_iso_url" {
  type        = string
  default     = "https://fedorapeople.org/groups/virt/virtio-win/direct-downloads/archive-virtio/virtio-win-0.1.302-1/virtio-win-0.1.302.iso"
  description = "Where host/fetch-virtio-win.sh has Proxmox VE download virtio_iso_file from."

  validation {
    condition     = can(regex("^https://[^\\s]+$", var.virtio_iso_url))
    error_message = "The virtio_iso_url must be an https:// URL."
  }
}

variable "virtio_iso_sha256" {
  type        = string
  default     = "303f7ae40dad495d6ae474fdc571df58958a4dbc5c37a522d80f9a203867949d"
  description = "SHA-256 of the virtio-win ISO (0.1.302), recorded from a download over HTTPS because the distributor publishes none. Proxmox VE checks it when host/fetch-virtio-win.sh has it download the ISO."

  validation {
    condition     = can(regex("^[0-9a-f]{64}$", var.virtio_iso_sha256))
    error_message = "The virtio_iso_sha256 must be 64 lower-case hex digits."
  }
}

variable "virtio_win_gt_msi_sha256" {
  type        = string
  default     = "4f4388468a7ac5286bd1f1924ef02e7281a60a600390a7cfcfd55809efc0889f"
  description = "SHA-256 of virtio-win-gt-x64.msi in the virtio-win ISO (0.1.302)."

  validation {
    condition     = can(regex("^[0-9a-f]{64}$", var.virtio_win_gt_msi_sha256))
    error_message = "The virtio_win_gt_msi_sha256 must be 64 lower-case hex digits."
  }
}

variable "qemu_ga_msi_sha256" {
  type        = string
  default     = "19dcf8abc30f70c2eb6e87282601fd0476e4e0b19936f63d9c80be30db0796ed"
  description = "SHA-256 of guest-agent\\qemu-ga-x86_64.msi in the virtio-win ISO (0.1.302)."

  validation {
    condition     = can(regex("^[0-9a-f]{64}$", var.qemu_ga_msi_sha256))
    error_message = "The qemu_ga_msi_sha256 must be 64 lower-case hex digits."
  }
}

variable "cloudbase_init_msi" {
  type        = string
  description = "Path on the Packer host of CloudbaseInitSetup_1_1_9_x64.msi. It is copied to the setup CD."

  validation {
    condition     = can(regex("\\.msi$", var.cloudbase_init_msi))
    error_message = "The cloudbase_init_msi must be the path of the cloudbase-init MSI."
  }
}

variable "cloudbase_init_msi_sha256" {
  type        = string
  default     = "ffbf80515a7311ed00800276a6af7aab23b41d7acf13e79ce3d2d56844f638f7"
  description = "SHA-256 of the cloudbase-init MSI (1.1.9 x64, as published on its GitHub release)."

  validation {
    condition     = can(regex("^[0-9a-f]{64}$", var.cloudbase_init_msi_sha256))
    error_message = "The cloudbase_init_msi_sha256 must be 64 lower-case hex digits."
  }
}

variable "cloudbase_init_msi_url" {
  type        = string
  default     = "https://github.com/cloudbase/cloudbase-init/releases/download/1.1.9/CloudbaseInitSetup_1_1_9_x64.msi"
  description = "Where host/fetch-cloudbase-init.sh downloads cloudbase_init_msi from (the 1.1.9 GitHub release)."

  validation {
    condition     = can(regex("^https://[^\\s]+$", var.cloudbase_init_msi_url))
    error_message = "The cloudbase_init_msi_url must be an https:// URL."
  }
}

# --- Windows image ----------------------------------------------------------

variable "template_name" {
  type        = string
  description = "Name of the resulting template."

  validation {
    condition     = can(regex("^[a-z0-9]([a-z0-9-]{0,61}[a-z0-9])?$", var.template_name))
    error_message = "The template_name must be a DNS label (lower case, digits, hyphens)."
  }
}

variable "vm_id" {
  type        = number
  default     = 0
  description = "VMID of the template; 0 lets Proxmox choose the next free one."
}

variable "windows_image_index" {
  type        = number
  description = "Index of the image in sources\\install.wim (dism /Get-WimInfo or wiminfo)."

  validation {
    condition     = floor(var.windows_image_index) == var.windows_image_index && var.windows_image_index >= 1 && var.windows_image_index <= 32
    error_message = "The windows_image_index must be a whole number between 1 and 32."
  }
}

variable "windows_edition_id" {
  type        = string
  description = "EditionID the installed image must report, for example ServerDatacenterEval or EnterpriseEval. Guards against a wrong index."

  validation {
    condition     = can(regex("^[A-Za-z]+$", var.windows_edition_id))
    error_message = "The windows_edition_id must be an EditionID such as ServerDatacenter."
  }
}

variable "windows_installation_type" {
  type        = string
  description = "InstallationType the installed image must report: Server (Desktop Experience), Server Core, or Client."

  validation {
    condition     = contains(["Server", "Server Core", "Client"], var.windows_installation_type)
    error_message = "The windows_installation_type must be Server, Server Core, or Client."
  }
}

variable "windows_build_number" {
  type        = string
  default     = ""
  description = "Expected Windows CurrentBuildNumber without the update revision. Empty skips the comparison."

  validation {
    condition     = var.windows_build_number == "" || can(regex("^[1-9][0-9]*$", var.windows_build_number))
    error_message = "The windows_build_number must be empty or a base build number such as 20348."
  }
}

variable "virtio_driver_os" {
  type        = string
  description = "Folder of the virtio-win drivers for this Windows version: 2k19, 2k22, 2k25, w10, or w11."

  validation {
    condition     = contains(["2k19", "2k22", "2k25", "w10", "w11"], var.virtio_driver_os)
    error_message = "The virtio_driver_os must be 2k19, 2k22, 2k25, w10, or w11."
  }
}

# Windows takes a product key in two answer file settings (Microsoft
# unattend reference): Microsoft-Windows-Setup UserData ProductKey Key
# (windowsPE) picks the edition to install, and Microsoft-Windows-Shell-Setup
# ProductKey (specialize) is the key used for activation. The two may differ,
# and a MAK must be given in the second.
variable "setup_product_key" {
  type        = string
  default     = ""
  sensitive   = true
  description = "Key Windows Setup uses to install the edition (UserData ProductKey, windowsPE). The public KMS client setup key of the edition is enough. Empty: product_key is used; both empty suits evaluation media."

  validation {
    condition     = var.setup_product_key == "" || can(regex("^([A-Z0-9]{5}-){4}[A-Z0-9]{5}$", var.setup_product_key))
    error_message = "The setup_product_key must be empty or five groups of five characters."
  }
}

variable "product_key" {
  type        = string
  default     = ""
  sensitive   = true
  description = "Key the template keeps for activation, for example a MAK (Shell-Setup ProductKey, specialize). Leave empty for evaluation media."

  validation {
    condition     = var.product_key == "" || can(regex("^([A-Z0-9]{5}-){4}[A-Z0-9]{5}$", var.product_key))
    error_message = "The product_key must be empty or five groups of five characters."
  }
}

variable "cpu_type" {
  type        = string
  default     = "x86-64-v2-AES"
  description = "Proxmox CPU type. Windows 11 24H2 and later need at least x86-64-v2."
}

variable "cores" {
  type    = number
  default = 4
}

variable "memory" {
  type        = number
  default     = 8192
  description = "Memory in MiB during the build. Clones can use another size."
}

variable "disk_size" {
  type        = string
  default     = "64G"
  description = "System disk size. Windows 11 needs at least 64 GB."
}

# Smart App Control (Windows 11, evaluation mode after a new installation) has
# Microsoft Defender ask its cloud service about each new unsigned program
# before the program starts. Where a clone's DNS server does not answer, the
# start waits until the name lookup times out, and so does the QEMU guest
# agent's first command (docs/test-status.md). Turning it off removes that
# protection from the template and its clones, so it is never the default.
variable "disable_smart_app_control" {
  type        = bool
  default     = false
  description = "Turn Smart App Control off in the template before Sysprep (VerifiedAndReputablePolicyState = 0), so that clones start with it off. Windows without that value is left unchanged, and the build log says so."
}

# --- Regional settings (Windows Setup and OOBE of every clone) -------------

variable "ui_language" {
  type    = string
  default = "ja-JP"

  validation {
    condition     = can(regex("^[a-z]{2,3}-[A-Za-z0-9-]+$", var.ui_language))
    error_message = "The ui_language must be a language tag such as ja-JP."
  }
}

variable "input_locale" {
  type    = string
  default = "0411:00000411"

  validation {
    condition     = can(regex("^[0-9A-Fa-f]{4}:[0-9A-Fa-f{}-]+(;[0-9A-Fa-f]{4}:[0-9A-Fa-f{}-]+)*$", var.input_locale))
    error_message = "The input_locale must be a list of <language>:<keyboard> identifiers."
  }
}

variable "system_locale" {
  type    = string
  default = "ja-JP"

  validation {
    condition     = can(regex("^[a-z]{2,3}-[A-Za-z0-9-]+$", var.system_locale))
    error_message = "The system_locale must be a language tag such as ja-JP."
  }
}

variable "user_locale" {
  type    = string
  default = "ja-JP"

  validation {
    condition     = can(regex("^[a-z]{2,3}-[A-Za-z0-9-]+$", var.user_locale))
    error_message = "The user_locale must be a language tag such as ja-JP."
  }
}

variable "time_zone" {
  type    = string
  default = "Tokyo Standard Time"

  validation {
    condition     = can(regex("^[A-Za-z0-9 ().+-]+$", var.time_zone))
    error_message = "The time_zone must be a Windows time zone name such as Tokyo Standard Time."
  }
}

# --- Timing -------------------------------------------------------------------

variable "boot_wait" {
  type        = string
  default     = "3s"
  description = "Delay before the key presses that answer 'Press any key to boot from CD or DVD'. Not used when windows_iso_noprompt is true."
}

variable "winrm_timeout" {
  type        = string
  default     = "3h"
  description = "How long Packer waits for Windows Setup to finish and WinRM to answer."
}

variable "max_pending_restarts" {
  type        = number
  default     = 3
  description = "Maximum extra restarts if Windows still reports a pending restart before Sysprep. Zero keeps the initial restart and the final check only."

  validation {
    condition     = var.max_pending_restarts >= 0 && var.max_pending_restarts <= 10 && floor(var.max_pending_restarts) == var.max_pending_restarts
    error_message = "The value of max_pending_restarts must be a whole number from 0 to 10."
  }
}

variable "sysprep_timeout_minutes" {
  type        = number
  default     = 60
  description = "How long the Packer host waits for the VM to shut itself down after Sysprep."

  validation {
    condition     = var.sysprep_timeout_minutes >= 5 && var.sysprep_timeout_minutes <= 240 && floor(var.sysprep_timeout_minutes) == var.sysprep_timeout_minutes
    error_message = "The sysprep_timeout_minutes must be a whole number from 5 to 240."
  }
}
