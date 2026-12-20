# Windows Server 2022 Datacenter Evaluation (Desktop Experience), x64, ja-JP.
# Upload the ISO to Proxmox as windows-server-2022-eval.iso, or change
# windows_iso_file. Verify the image index against your media (README.md).
template_name             = "tmpl-ws2022-eval"
windows_iso_file          = "local:iso/windows-server-2022-eval.iso"
windows_image_index       = 4
windows_edition_id        = "ServerDatacenterEval"
windows_installation_type = "Server"
windows_build_number      = "20348"
virtio_driver_os          = "2k22"

# Evaluation media take no key. These empty values override PKR_VAR_* keys.
setup_product_key = ""
product_key       = ""
