# Builds a generalized Windows template on Proxmox VE whose clones take their
# Administrator password and static address from Proxmox Cloud-Init and then
# wait for a configuration tool on WinRM HTTP 5985 (README.md). The Windows
# version and media settings come from a second -var-file.
packer {
  required_version = ">= 1.11.0"
  required_plugins {
    proxmox = {
      source  = "github.com/hashicorp/proxmox"
      version = "= 1.2.4"
    }
  }
}

# A new random password for every build. Windows Setup gives it to the
# built-in Administrator and Packer logs on with it; nobody else learns it,
# and cloudbase-init replaces it on each clone (Proxmox cipassword).
local "build_password" {
  expression = format("Pwt-%s-Bld", uuidv4())
  sensitive  = true
}

locals {
  setup_cd_label = "PWTSETUP"

  pending_restart_script = "C:\\Windows\\Temp\\pwt-Resolve-PendingRestart.ps1"

  # Client editions (Windows 10/11) stop OOBE on an account page unless the
  # answer file creates a user: HideLocalAccountScreen applies to Windows
  # Server only. Client builds get this local administrator in OOBE, and the
  # last guest provisioner deletes it before Sysprep. Packer still logs on as
  # the built-in Administrator.
  is_client           = var.windows_installation_type == "Client"
  client_oobe_account = "pwtbuild"

  # templatefile() resolves a relative path against this directory, which
  # would double a relative path.root, so every path here is absolute.
  root = abspath(path.root)

  # Settings for the guest scripts, without secrets: the template keeps a copy
  # (C:\Windows\Setup\Scripts\pwt-build.json).
  guest_settings = {
    SchemaVersion               = 1
    BuildAddress                = var.build_ip
    PrefixLength                = var.build_prefix_length
    Gateway                     = var.build_gateway
    BuildWinRMRemoteAddress     = var.build_winrm_remote_address
    BootstrapWinRMRemoteAddress = var.bootstrap_winrm_remote_address
    VirtioWinGtMsiSha256        = var.virtio_win_gt_msi_sha256
    QemuGaMsiSha256             = var.qemu_ga_msi_sha256
    CloudbaseInitMsi            = basename(var.cloudbase_init_msi)
    CloudbaseInitMsiSha256      = var.cloudbase_init_msi_sha256
    EditionId                   = var.windows_edition_id
    InstallationType            = var.windows_installation_type
    WindowsBuildNumber          = var.windows_build_number
    DisableSmartAppControl      = var.disable_smart_app_control
    ClientOobeAccount           = local.is_client ? local.client_oobe_account : ""
  }

  # The Windows media as the template description records it.
  windows_media = var.windows_iso_path == "" ? var.windows_iso_file : format(
    "%s from the Packer host, %s", basename(var.windows_iso_path),
    var.windows_iso_checksum == "none" ? "checksum not checked" : lower(var.windows_iso_checksum)
  )

  # Space presses that answer the Windows CD's "Press any key" prompt, whose
  # timing varies with the host. An ISO made with host/make-noprompt-iso.sh
  # has no such prompt and gets no keys.
  boot_command = var.windows_iso_noprompt ? [] : [
    "<spacebar><wait1s><spacebar><wait1s><spacebar><wait1s><spacebar><wait1s><spacebar><wait1s>",
    "<spacebar><wait1s><spacebar><wait1s><spacebar><wait1s><spacebar><wait1s><spacebar><wait1s>",
    "<spacebar><wait1s><spacebar><wait1s><spacebar><wait1s><spacebar><wait1s><spacebar>",
  ]

  regional = {
    ui_language   = var.ui_language
    input_locale  = var.input_locale
    system_locale = var.system_locale
    user_locale   = var.user_locale
    time_zone     = var.time_zone
  }

  # Windows PE gives the three CD drives letters in no fixed order, so the
  # storage and network drivers are listed for each likely letter.
  driver_paths = flatten([
    for letter in ["D", "E", "F", "G", "H", "I"] : [
      for driver in ["vioscsi", "NetKVM"] : "${letter}:\\${driver}\\${var.virtio_driver_os}\\amd64"
    ]
  ])
}

local "autounattend" {
  expression = templatefile("${local.root}/answer/autounattend.xml.pkrtpl", merge(local.regional, {
    administrator_password = local.build_password
    is_client              = local.is_client
    client_oobe_account    = local.client_oobe_account
    setup_product_key      = var.setup_product_key != "" ? var.setup_product_key : var.product_key
    product_key            = var.product_key
    image_index            = var.windows_image_index
    driver_paths           = local.driver_paths
  }))
  sensitive = true
}

source "proxmox-iso" "windows" {
  proxmox_url              = var.proxmox_url
  username                 = var.proxmox_username
  token                    = var.proxmox_token
  insecure_skip_tls_verify = var.proxmox_skip_tls_verify
  node                     = var.proxmox_node
  pool                     = var.proxmox_pool
  task_timeout             = var.task_timeout

  vm_id         = var.vm_id
  vm_name       = var.template_name
  template_name = var.template_name
  template_description = join("\n", [
    "Windows template from proxmox-windows-templates",
    "",
    "- Built: ${formatdate("YYYY-MM-DD hh:mm ZZZ", timestamp())}",
    "- Windows: ${local.windows_media}, image ${var.windows_image_index} (${var.windows_edition_id})",
    "- Drivers and QEMU guest agent: ${var.virtio_iso_file}",
    "- cloudbase-init: ${basename(var.cloudbase_init_msi)}",
    "- Clone bootstrap: Administrator password from cipassword, IPv4 from ipconfig0, WinRM HTTP 5985 (NTLM) from ${var.bootstrap_winrm_remote_address}",
  ])
  tags = "proxmox-windows-templates;windows"

  # Proxmox groups Server 2019 with Windows 10 and Server 2022/2025 with
  # Windows 11. Both use configdrive2 for cloudbase-init.
  os                 = contains(["2k19", "w10"], var.virtio_driver_os) ? "win10" : "win11"
  machine            = "q35"
  bios               = "ovmf"
  cpu_type           = var.cpu_type
  sockets            = 1
  cores              = var.cores
  memory             = var.memory
  ballooning_minimum = 0
  qemu_agent         = true
  scsi_controller    = "virtio-scsi-single"

  efi_config {
    efi_storage_pool  = var.vm_storage_pool
    efi_type          = "4m"
    pre_enrolled_keys = true
  }

  tpm_config {
    tpm_storage_pool = var.vm_storage_pool
    tpm_version      = "v2.0"
  }

  disks {
    type         = "scsi"
    storage_pool = var.vm_storage_pool
    disk_size    = var.disk_size
    format       = var.disk_format
    io_thread    = true
    discard      = true
    ssd          = true
  }

  network_adapters {
    model    = "virtio"
    bridge   = var.bridge
    vlan_tag = var.vlan_tag
    firewall = false
  }

  # The empty disk comes first, so the firmware falls through to the Windows
  # CD once and boots the installed system afterwards.
  boot         = "order=scsi0;sata0"
  boot_wait    = var.boot_wait
  boot_command = local.boot_command

  # The Windows ISO is either on Proxmox storage already (windows_iso_file) or
  # a file on the Packer host (windows_iso_path) that is uploaded first.
  boot_iso {
    type             = "sata"
    index            = "0"
    iso_file         = var.windows_iso_path == "" ? var.windows_iso_file : null
    iso_url          = var.windows_iso_path == "" ? null : var.windows_iso_path
    iso_checksum     = var.windows_iso_path == "" ? null : var.windows_iso_checksum
    iso_storage_pool = var.windows_iso_path == "" ? null : var.iso_storage_pool
    unmount          = true
  }

  additional_iso_files {
    type     = "sata"
    index    = "1"
    iso_file = var.virtio_iso_file
    unmount  = true
  }

  # Packer builds this CD for one build, uploads it to iso_storage_pool, and
  # deletes it again after the build, also when the build fails.
  additional_iso_files {
    type             = "sata"
    index            = "2"
    iso_storage_pool = var.iso_storage_pool
    unmount          = true
    cd_label         = local.setup_cd_label
    cd_files = [
      "${local.root}/scripts",
      var.cloudbase_init_msi,
    ]
    cd_content = {
      "autounattend.xml"   = local.autounattend
      "pwt-build.json"     = jsonencode(local.guest_settings)
      "unattend-clone.xml" = templatefile("${local.root}/answer/unattend-clone.xml.pkrtpl", local.regional)
    }
  }

  # Clones get the cloud-init drive that carries cipassword and ipconfig0.
  cloud_init              = true
  cloud_init_storage_pool = var.vm_storage_pool
  cloud_init_disk_type    = "ide"

  # Packer's WinRM client authenticates with NTLM but cannot encrypt messages,
  # so the build uses a temporary HTTPS listener (Initialize-PackerBuild.ps1).
  # Its certificate is self-signed inside the guest; nothing can pin it.
  communicator            = "winrm"
  winrm_host              = var.build_ip
  winrm_port              = 5986
  winrm_use_ssl           = true
  winrm_insecure          = true
  winrm_use_ntlm          = true
  winrm_username          = "Administrator"
  winrm_password          = local.build_password
  winrm_timeout           = var.winrm_timeout
  pause_before_connecting = "1m"
}

build {
  name    = "windows"
  sources = ["source.proxmox-iso.windows"]

  provisioner "powershell" {
    script = "${local.root}/scripts/Install-CloudbaseInit.ps1"
  }

  # Driver and agent installers may leave a restart pending, which Sysprep
  # refuses.
  provisioner "windows-restart" {
    restart_timeout = "30m"
  }

  # Packer reconnects over WinRM between rounds. The guest checks the flags
  # each time and requests a restart only when one is still pending.
  provisioner "file" {
    source      = "${local.root}/scripts/Resolve-PendingRestart.ps1"
    destination = replace(local.pending_restart_script, "\\", "/")
  }

  dynamic "provisioner" {
    for_each = range(var.max_pending_restarts)
    labels   = ["windows-restart"]
    content {
      restart_command = "powershell.exe -NoProfile -ExecutionPolicy Bypass -File ${local.pending_restart_script} -Mode Restart -MaxRestarts ${var.max_pending_restarts}"
      restart_timeout = "30m"
    }
  }

  # Always report remaining flags and fail before Sysprep, even at limit 0.
  provisioner "powershell" {
    script = "${local.root}/scripts/Assert-WindowsBuild.ps1"
  }

  # Starts Sysprep in a scheduled task and returns: Sysprep /generalize
  # removes the network adapter, so the guest shuts itself down when Sysprep
  # succeeds, and the Packer host waits for that through the Proxmox API.
  # The plugin then converts the stopped VM into a template.
  provisioner "powershell" {
    script = "${local.root}/scripts/Complete-WindowsTemplate.ps1"
  }

  # The token secret stays out of these variables (shell-local puts them on
  # a command line); the script reads PROXMOX_TOKEN from the environment.
  provisioner "shell-local" {
    script          = "${local.root}/host/wait-vm-stopped.sh"
    execute_command = ["/bin/sh", "-c", "{{.Vars}} /bin/sh '{{.Script}}'"]
    environment_vars = [
      "PWT_PROXMOX_URL=${var.proxmox_url}",
      "PWT_PROXMOX_NODE=${var.proxmox_node}",
      "PWT_PROXMOX_TOKEN_ID=${var.proxmox_username}",
      "PWT_VM_ID=${build.ID}",
      "PWT_TIMEOUT_SECONDS=${var.sysprep_timeout_minutes * 60}",
      "PWT_SKIP_TLS_VERIFY=${var.proxmox_skip_tls_verify}",
    ]
  }
}
