# Windows Server 2025 Datacenter Evaluation (Desktop Experience), ja-JP
# evaluation media 26100.32230 (SHA-256 75731fed...0ec10331). For volume
# license or Visual Studio subscription media, start from
# windows-server-2025.pkrvars.hcl.sample instead (README.md).
template_name             = "tmpl-ws2025-eval"
windows_iso_file          = "local:iso/26100.32230.260111-0550.lt_release_svc_refresh_SERVER_EVAL_x64FRE_ja-jp.iso"
windows_image_index       = 4
windows_edition_id        = "ServerDatacenterEval"
windows_installation_type = "Server"
virtio_driver_os          = "2k25"

# Evaluation media take no product key. Set empty here, a PKR_VAR_product_key
# exported for another build cannot reach this one: a var file wins over the
# environment.
setup_product_key = ""
product_key       = ""
