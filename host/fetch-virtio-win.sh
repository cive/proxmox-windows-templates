#!/bin/sh
# Has Proxmox VE download the virtio-win ISO into the storage that
# virtio_iso_file names, through its download-url API ("Download from URL" in
# the web UI). Proxmox VE checks the file against virtio_iso_sha256 before it
# keeps it, and finds a file already there with that hash enough. The URL, the
# hash and the connection come from the variable files of the build, read with
# packer console.
#
# Usage, from the repository root after packer init:
#   sh host/fetch-virtio-win.sh -var-file=private/proxmox.pkrvars.hcl
#
# The token needs Sys.AccessNetwork on /nodes/<node> as well as its build
# roles (README, step 1), and the node needs to reach the URL, through the
# datacenter's http_proxy if one is set. The token secret comes from
# PROXMOX_TOKEN (or PKR_VAR_proxmox_token) and reaches curl on stdin, never on
# a command line.
set -eu

token=${PROXMOX_TOKEN:-${PKR_VAR_proxmox_token:-}}
if [ -z "$token" ]; then
    echo "PROXMOX_TOKEN is not set: export the API token secret first." >&2
    exit 1
fi

image=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)

# packer console prints only the last expression it reads, so this asks for
# one variable at a time. An unset variable comes back as <unknown>.
setting() {
    name=$1
    shift
    if ! value=$(printf 'var.%s\n' "$name" | packer console "$@" "$image"); then
        printf '%s\n' "$value" >&2
        echo "packer console could not read $name from the variable files." >&2
        exit 1
    fi
    case $value in
        '' | '<unknown>')
            echo "$name has no value: pass the variable file that sets it (-var-file=...)." >&2
            exit 1
            ;;
    esac
    printf '%s\n' "$value"
}

api=$(setting proxmox_url "$@")
node=$(setting proxmox_node "$@")
token_id=$(setting proxmox_username "$@")
skip_tls=$(setting proxmox_skip_tls_verify "$@")
volume=$(setting virtio_iso_file "$@")
url=$(setting virtio_iso_url "$@")
sha256=$(setting virtio_iso_sha256 "$@")

storage=${volume%%:iso/*}
filename=${volume#*:iso/}
case $filename in
    *[!A-Za-z0-9_.-]*)
        echo "Name the file in virtio_iso_file with letters, digits and _.- only: Proxmox VE would save any other name changed." >&2
        exit 1
        ;;
esac

set -- --silent --show-error --max-time 30 --config -
if [ "$skip_tls" = "true" ]; then
    set -- "$@" --insecure
elif [ -n "${SSL_CERT_FILE:-}" ]; then
    set -- "$@" --cacert "$SSL_CERT_FILE"
fi

body=$(mktemp)
trap 'rm -f -- "$body"' EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
trap 'exit 129' HUP

# Prints the last lines of the task log from $body. The response does not end
# in a newline, which sed would otherwise carry over to the last line.
log_tail() {
    { tr '{' '\n' <"$body"; echo; } | sed -n 's/.*"t" *: *"\([^"]*\)".*/\1/p' | tail -n 3
}

echo "Asking Proxmox VE ($node) to download $url into $volume."
code=$(printf 'header = "Authorization: PVEAPIToken=%s=%s"\n' "$token_id" "$token" |
    curl "$@" --output "$body" --write-out '%{http_code}' \
        --data-urlencode content=iso \
        --data-urlencode "filename=$filename" \
        --data-urlencode "url=$url" \
        --data-urlencode "checksum=$sha256" \
        --data-urlencode checksum-algorithm=sha256 \
        "$api/nodes/$node/storage/$storage/download-url") || code=000
case $code in
    200) ;;
    000)
        echo "Could not connect to the Proxmox API at $api (curl says why above). For a certificate error, set SSL_CERT_FILE to the cluster CA (/etc/pve/pve-root-ca.pem on the node), as for the build." >&2
        exit 1
        ;;
    401)
        echo "The Proxmox API refused the token (HTTP 401)." >&2
        exit 1
        ;;
    403)
        echo "The token may not do this (HTTP 403): it needs Sys.AccessNetwork on /nodes/$node and Datastore.AllocateTemplate on /storage/$storage (README, step 1)." >&2
        exit 1
        ;;
    *)
        echo "Proxmox VE refused the request (HTTP $code):" >&2
        cat "$body" >&2
        echo >&2
        exit 1
        ;;
esac
upid=$(sed -n 's/.*"data" *: *"\(UPID:[^"]*\)".*/\1/p' "$body")
if [ -z "$upid" ]; then
    echo "Proxmox VE did not return a task for the download." >&2
    exit 1
fi
trap 'echo "Stopped waiting. The download goes on in Proxmox VE as task $upid." >&2; exit 130' INT

# The ISO is close to 1 GB; wait up to an hour and say so every minute.
deadline=$(($(date +%s) + 3600))
note=$(($(date +%s) + 60))
while :; do
    sleep 5
    code=$(printf 'header = "Authorization: PVEAPIToken=%s=%s"\n' "$token_id" "$token" |
        curl "$@" --output "$body" --write-out '%{http_code}' \
            "$api/nodes/$node/tasks/$upid/status") || code=000
    if [ "$code" = 200 ] && grep -q '"status" *: *"stopped"' "$body"; then
        break
    fi
    now=$(date +%s)
    if [ "$now" -ge "$deadline" ]; then
        echo "Gave up waiting after an hour. The download goes on in Proxmox VE as task $upid." >&2
        exit 1
    fi
    if [ "$now" -ge "$note" ]; then
        echo "Still downloading..."
        note=$((now + 60))
    fi
done
result=$(sed -n 's/.*"exitstatus" *: *"\([^"]*\)".*/\1/p' "$body")

code=$(printf 'header = "Authorization: PVEAPIToken=%s=%s"\n' "$token_id" "$token" |
    curl "$@" --output "$body" --write-out '%{http_code}' \
        "$api/nodes/$node/tasks/$upid/log?limit=500") || code=000
if [ "$code" != 200 ]; then
    : >"$body"
fi

if [ "$result" = OK ]; then
    log_tail
    echo "$volume is on Proxmox VE and matches virtio_iso_sha256."
    exit 0
fi
log_tail >&2
echo "The download failed: ${result:-unknown result} (task $upid)." >&2
exit 1
