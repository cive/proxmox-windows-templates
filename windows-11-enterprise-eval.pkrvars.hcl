# Windows 11 Enterprise Evaluation, ja-JP evaluation media 26300.9457
# (SHA-256 8fb2cc19...3837e698). This build has passed its evaluation end
# date: Windows shuts down one hour after every boot, so each build and each
# clone must finish its work within that hour. For volume license or Visual
# Studio subscription media, start from windows-11-enterprise.pkrvars.hcl.sample
# instead (README.md).
template_name             = "tmpl-win11-eval"
windows_iso_file          = "local:iso/26300.9457.260913-1737.26h2_ge_release_svc_refresh_CLIENTENTERPRISEEVAL_OEMRET_x64FRE_ja-jp.iso"
windows_image_index       = 1
windows_edition_id        = "EnterpriseEval"
windows_installation_type = "Client"
virtio_driver_os          = "w11"

# Evaluation media take no product key. Set empty here, a PKR_VAR_product_key
# exported for another build cannot reach this one: a var file wins over the
# environment.
setup_product_key = ""
product_key       = ""
