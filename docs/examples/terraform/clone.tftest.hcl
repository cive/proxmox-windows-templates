# Run with `terraform test` in this directory. It creates the VM that
# terraform.tfvars describes, checks that the guest agent reports the static
# address, and destroys the VM. Give it a free VM ID and a free address, not
# those of a VM that terraform apply created. It does not try WinRM or the
# password; docs/clones.md shows how to check them with win_ping.

run "clone_reports_static_address" {
  command = apply

  assert {
    condition     = contains(flatten(output.ipv4_addresses), split("/", var.ipv4_address)[0])
    error_message = "The guest agent did not report ${split("/", var.ipv4_address)[0]}; it reported ${jsonencode(flatten(output.ipv4_addresses))}."
  }
}
