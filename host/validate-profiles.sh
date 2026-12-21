#!/bin/sh
# Validate the three Visual Studio subscription profiles without contacting
# Proxmox. Packer init and the MSI download may need Internet access.
set -eu

case "$#:${1:-}" in
    1:--samples | 1:--private) mode=$1 ;;
    *) echo "Usage: sh host/validate-profiles.sh --samples | --private" >&2; exit 2 ;;
esac

cd -- "$(dirname -- "$0")/.."
set -- windows-server-2025 windows-server-2025-core windows-11-enterprise

# A single activation key cannot be assumed to match all three profiles.
unset PKR_VAR_product_key PKR_VAR_setup_product_key PKR_VAR_proxmox_token
export PROXMOX_TOKEN=00000000-0000-0000-0000-000000000000

if [ "$mode" = --samples ]; then
    # Packer needs a .hcl suffix. Keep sample settings out of private/.
    dir=$(mktemp -d "${TMPDIR:-/tmp}/pwt-validate.XXXXXXXX")
    trap 'rm -rf -- "$dir"' EXIT
    sed 's|/srv/packer/media/|media/|' proxmox.pkrvars.hcl.example > "$dir/proxmox.pkrvars.hcl"
    for profile in "$@"; do
        cp "$profile.pkrvars.hcl.sample" "$dir/$profile.pkrvars.hcl"
    done
else
    dir=private
    for profile in proxmox "$@"; do
        if [ ! -r "$dir/$profile.pkrvars.hcl" ]; then
            echo "Cannot read $dir/$profile.pkrvars.hcl. Prepare the variable files as described in the README." >&2
            exit 1
        fi
    done
fi

packer init .
sh host/fetch-cloudbase-init.sh -var-file="$dir/proxmox.pkrvars.hcl"
status=0
for profile in "$@"; do
    echo "Validating $profile ($mode)"
    if ! packer validate -var-file="$dir/proxmox.pkrvars.hcl" -var-file="$dir/$profile.pkrvars.hcl" .; then
        echo "Validation failed for $profile." >&2
        status=1
    fi
done
exit "$status"
