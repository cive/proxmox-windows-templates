# Clones one VM from a template built by this repository and gives it a static
# address (ipconfig0) and the built-in Administrator's password (cipassword)
# through Cloud-Init. How to run it and what was tested: docs/clones.md
# (Japanese: docs/clones.ja.md).
#
# Secrets come from the environment, not from terraform.tfvars:
#   PROXMOX_VE_API_TOKEN    <user>@<realm>!<token name>=<secret>
#   TF_VAR_admin_password   the Administrator password
# The password still ends up in plain text in the Terraform state.

terraform {
  required_version = ">= 1.6.0"

  required_providers {
    proxmox = {
      source  = "bpg/proxmox"
      version = "0.127.0"
    }
  }
}

# If this host does not trust the API certificate, set SSL_CERT_FILE to the
# cluster CA (/etc/pve/pve-root-ca.pem on the node).
provider "proxmox" {
  endpoint = var.proxmox_endpoint
}

variable "proxmox_endpoint" {
  description = "Proxmox VE API URL without /api2/json, such as https://pve01.lab.internal:8006/."
  type        = string
}

variable "node_name" {
  description = "Proxmox VE node that holds the template."
  type        = string
}

variable "template_vm_id" {
  description = "VM ID of the template."
  type        = number
}

variable "vm_id" {
  description = "VM ID for the new VM. It must be free."
  type        = number
}

variable "vm_name" {
  description = "Proxmox VE name for the new VM. Windows picks its own host name."
  type        = string
}

variable "ipv4_address" {
  description = "Static address with its prefix length, such as 192.168.56.90/24."
  type        = string

  validation {
    condition     = can(cidrnetmask(var.ipv4_address))
    error_message = "Give an IPv4 address with its prefix length, such as 192.168.56.90/24."
  }
}

variable "ipv4_gateway" {
  description = "Default gateway, needed to connect from other subnets. Null leaves it out."
  type        = string
  default     = null
}

variable "admin_password" {
  description = "Password for the built-in Administrator. It must meet the Windows password policy."
  type        = string
  sensitive   = true
}

resource "proxmox_virtual_environment_vm" "clone" {
  node_name = var.node_name
  vm_id     = var.vm_id
  name      = var.vm_name

  clone {
    vm_id = var.template_vm_id
    full  = true
  }

  # With the agent enabled and started (default true), apply waits until the
  # guest agent reports the VM's addresses.
  agent {
    enabled = true
  }

  # The network device, with its bridge and VLAN tag, comes from the template.

  initialization {
    interface = "ide0" # the template's Cloud-Init drive
    ip_config {
      ipv4 {
        address = var.ipv4_address
        gateway = var.ipv4_gateway
      }
    }
    user_account {
      password = var.admin_password
    }
  }
}

output "ipv4_addresses" {
  description = "IPv4 addresses that the guest agent reports, one list per network interface."
  value       = proxmox_virtual_environment_vm.clone.ipv4_addresses
}
