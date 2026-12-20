#!/bin/sh
# Runs on the Packer host as the last provisioner (shell-local). Waits until
# the VM being built has shut itself down: Invoke-TemplateSysprep.ps1 does that
# only after Sysprep succeeded. Sysprep removes the network adapter while it
# runs, so this asks the Proxmox API rather than the guest.
#
# windows.pkr.hcl sets PWT_PROXMOX_URL, PWT_PROXMOX_NODE, PWT_PROXMOX_TOKEN_ID,
# PWT_VM_ID, PWT_TIMEOUT_SECONDS, and PWT_SKIP_TLS_VERIFY. The token secret
# comes from PROXMOX_TOKEN (or PKR_VAR_proxmox_token) in Packer's environment
# and reaches curl on stdin, never on a command line.
set -eu

token=${PROXMOX_TOKEN:-${PKR_VAR_proxmox_token:-}}
if [ -z "$token" ]; then
    echo "PROXMOX_TOKEN is not set: export the API token secret before running packer build." >&2
    exit 1
fi

set -- --silent --show-error --max-time 20 --config -
if [ "$PWT_SKIP_TLS_VERIFY" = "true" ]; then
    set -- "$@" --insecure
elif [ -n "${SSL_CERT_FILE:-}" ]; then
    set -- "$@" --cacert "$SSL_CERT_FILE"
fi

url="$PWT_PROXMOX_URL/nodes/$PWT_PROXMOX_NODE/qemu/$PWT_VM_ID/status/current"
body=$(mktemp)
trap 'rm -f "$body"' EXIT
deadline=$(($(date +%s) + PWT_TIMEOUT_SECONDS))
status=unknown
echo "Waiting up to $((PWT_TIMEOUT_SECONDS / 60)) minutes for VM $PWT_VM_ID to shut down after Sysprep."
while :; do
    code=$(printf 'header = "Authorization: PVEAPIToken=%s=%s"\n' "$PWT_PROXMOX_TOKEN_ID" "$token" |
        curl "$@" --output "$body" --write-out '%{http_code}' "$url") || code=000
    case $code in
        200)
            status=$(sed -n 's/.*"status" *: *"\([a-z]*\)".*/\1/p' "$body")
            if [ "$status" = stopped ]; then
                echo "VM $PWT_VM_ID has shut down."
                exit 0
            fi
            ;;
        401 | 403)
            echo "The Proxmox API refused the token (HTTP $code)." >&2
            exit 1
            ;;
    esac
    if [ "$(date +%s)" -ge "$deadline" ]; then
        echo "VM $PWT_VM_ID did not shut down in time (last HTTP status $code, VM status ${status:-unknown})." >&2
        printf '%s\n' 'Sysprep probably failed: read C:\Windows\Setup\Scripts\Invoke-TemplateSysprep.log in the VM (packer build -on-error=abort keeps it).' >&2
        exit 1
    fi
    sleep 15
done
