#!/bin/sh
# Downloads the cloudbase-init MSI to the path in cloudbase_init_msi, checked
# against cloudbase_init_msi_sha256 before it is put there. The path, the hash
# and the URL (cloudbase_init_msi_url) come from the variable files of the
# build, read with packer console.
#
# Usage, from the repository root after packer init:
#   sh host/fetch-cloudbase-init.sh -var-file=private/proxmox.pkrvars.hcl
#
# A file already at the path is kept when its hash matches and left alone, with
# an error, when it does not.
set -eu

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

dest=$(setting cloudbase_init_msi "$@")
url=$(setting cloudbase_init_msi_url "$@")
expected=$(setting cloudbase_init_msi_sha256 "$@")

if [ -e "$dest" ]; then
    actual=$(sha256sum <"$dest" | cut -d ' ' -f 1)
    if [ "$actual" = "$expected" ]; then
        echo "$dest is already there and matches cloudbase_init_msi_sha256."
        exit 0
    fi
    echo "$dest is already there, but its SHA-256 is $actual, not $expected. It was left alone: remove it and run this again." >&2
    exit 1
fi

dir=$(dirname -- "$dest")
mkdir -p -- "$dir"
# The download goes to a file next to the destination and is renamed only
# after the hash matched, so the destination never holds a partial file.
part=$(mktemp "$dir/.cloudbase-init.XXXXXXXX")
trap 'rm -f -- "$part"' EXIT
trap 'exit 130' INT
trap 'exit 143' TERM
trap 'exit 129' HUP

echo "Downloading $url"
curl --fail --location --proto '=https' --proto-redir '=https' --silent --show-error \
    --output "$part" "$url"
actual=$(sha256sum <"$part" | cut -d ' ' -f 1)
if [ "$actual" != "$expected" ]; then
    echo "The download has SHA-256 $actual, not $expected (cloudbase_init_msi_sha256). Nothing was kept." >&2
    exit 1
fi
chmod 644 "$part"
mv -f -- "$part" "$dest"
echo "Saved $dest; its SHA-256 matches cloudbase_init_msi_sha256."
