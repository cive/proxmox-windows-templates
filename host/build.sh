#!/bin/sh
# Runs packer build on this folder with a private temporary directory for the
# one build. The Proxmox plugin writes the answer file, which holds the build
# password and any product key in plain text, to a packer_to_cdrom* folder
# under TMPDIR and makes the setup CD (packer<digits>.iso) there. A finished or
# cancelled build removes them; one stopped with -on-error=abort leaves them.
# Here they live in a folder only this user can read, which this script
# removes when packer exits. Killed with SIGKILL, it stays behind: remove
# ${TMPDIR:-/tmp}/pwt-packer.* by hand.
#
# Usage, from the repository root (var file paths are relative to the
# current folder, as with packer build itself):
#   sh host/build.sh -var-file=private/proxmox.pkrvars.hcl -var-file=...
# Every argument goes to packer build, followed by this folder.
set -eu

image=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)

# A proxy set in the environment carries HTTPS to every address that NO_PROXY
# and no_proxy do not list: Packer's Proxmox and WinRM clients (Go) use
# HTTPS_PROXY or https_proxy, and curl in wait-vm-stopped.sh also ALL_PROXY or
# all_proxy. The value is not printed: a proxy URL may hold a password.
if [ -n "${HTTPS_PROXY:-}${https_proxy:-}${ALL_PROXY:-}${all_proxy:-}" ]; then
    echo "Note: a proxy variable (HTTPS_PROXY, https_proxy, ALL_PROXY, or all_proxy) is set. Unless NO_PROXY and no_proxy list the Proxmox host and build_ip, the API calls, the ISO upload, and WinRM to the build VM go through the proxy." >&2
fi

umask 077
work=$(mktemp -d "${TMPDIR:-/tmp}/pwt-packer.XXXXXXXX")
trap 'rm -rf -- "$work"' EXIT
# On Ctrl+C the shell waits for packer to finish its cleanup, then exits
# through the EXIT trap above.
trap 'exit 130' INT
trap 'exit 143' TERM
trap 'exit 129' HUP
TMPDIR=$work
export TMPDIR

status=0
packer build "$@" "$image" || status=$?
exit "$status"
