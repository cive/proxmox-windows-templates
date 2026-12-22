#!/bin/sh
# Makes a copy of a Windows installation ISO whose UEFI boot entry is
# efi/microsoft/boot/efisys_noprompt.bin, so that UEFI firmware starts Windows
# Setup without the "Press any key to boot from CD or DVD" prompt and the
# build needs no key presses. Runs on Ubuntu without Windows or the ADK:
#
#   sudo apt install xorriso p7zip-full wimtools
#   sh host/make-noprompt-iso.sh <original.iso> <new.iso>
#
# The original ISO is only read. Windows Setup, its answer file handling, the
# editions in install.wim and the licensing stay as they are: the script
# copies every file (install.wim as split parts when it is 4 GiB or larger)
# and changes only the boot entries.
#
# xorriso writes ISO 9660 with Joliet and Rock Ridge, not UDF: the copy has no
# UDF file system, unlike the original. ISO 9660 keeps a file in one piece only
# below 4 GiB, so a larger sources/install.wim is split with wimlib into
# sources/install.swm, install2.swm, ... (Windows Setup reads split images in
# sources). Its images are not changed; the script prints them before and
# after.
set -eu

usage() {
    echo "usage: sh host/make-noprompt-iso.sh <original.iso> <new.iso>" >&2
    exit 64
}
[ "$#" -eq 2 ] || usage
src=$1
dest=$2
noprompt=efi/microsoft/boot/efisys_noprompt.bin
# wimlib splits by MiB; parts stay well below the 4 GiB limit of ISO 9660.
part_mib=3800

for tool in 7z xorriso; do
    command -v "$tool" >/dev/null 2>&1 || {
        echo "$tool is missing: sudo apt install xorriso p7zip-full wimtools" >&2
        exit 69
    }
done
[ -f "$src" ] && [ -r "$src" ] || { echo "Cannot read $src." >&2; exit 66; }
[ ! -e "$dest" ] || { echo "$dest exists; give a new file name." >&2; exit 73; }

listing=$(7z l -slt -- "$src") || { echo "7z cannot read $src as an ISO." >&2; exit 65; }
size_of() {
    printf '%s\n' "$listing" | awk -F ' = ' -v want="$1" '
        $1 == "Path" { path = $2 }
        $1 == "Size" && tolower(path) == want { print $2; exit }'
}

if [ -z "$(size_of "$noprompt")" ]; then
    echo "$src has no $noprompt; this ISO cannot boot without the prompt this way. Nothing was written." >&2
    exit 65
fi
bios=boot/etfsboot.com
[ -n "$(size_of "$bios")" ] || bios=
wim_size=$(size_of sources/install.wim)
if [ -n "$wim_size" ] && [ "$wim_size" -ge 4294967296 ]; then
    command -v wimlib-imagex >/dev/null 2>&1 || {
        echo "sources/install.wim is $wim_size bytes, too large for ISO 9660 in one piece, and wimlib-imagex is missing: sudo apt install wimtools" >&2
        exit 69
    }
fi
volume=$(printf '%s\n' "$listing" | awk -F ': ' '/LogicalVolumeId:/ { print $2; exit }')
[ -n "$volume" ] || volume=WINDOWS

work=$(mktemp -d "$(dirname -- "$dest")/.noprompt-iso.XXXXXXXX")
trap 'rm -rf -- "$work" "$dest.part"' EXIT
trap 'exit 130' INT TERM

echo "Extracting $src (read only)."
7z x -y -bso0 -bsp0 -o"$work/tree" -- "$src"
if [ -n "$wim_size" ] && [ "$wim_size" -ge 4294967296 ]; then
    echo "Images in sources/install.wim:"
    wimlib-imagex info "$work/tree/sources/install.wim" | grep -E '^(Index|Name|Edition ID|Installation Type|Image Count)'
    echo "Splitting sources/install.wim ($wim_size bytes) into parts of $part_mib MiB."
    wimlib-imagex split "$work/tree/sources/install.wim" "$work/tree/sources/install.swm" "$part_mib"
    rm -f -- "$work/tree/sources/install.wim"
    echo "Images in sources/install.swm:"
    wimlib-imagex info "$work/tree/sources/install.swm" | grep -E '^(Index|Name|Edition ID|Installation Type|Image Count)'
fi

echo "Writing $dest as ISO 9660 with Joliet and Rock Ridge; unlike the original, it has no UDF file system (UEFI boot entry: $noprompt${bios:+; BIOS boot entry: $bios})."
set -- -as mkisofs -iso-level 3 -J -joliet-long -r -V "$volume"
if [ -n "$bios" ]; then
    set -- "$@" -b "$bios" -no-emul-boot -boot-load-size 8 -eltorito-alt-boot
fi
set -- "$@" -e "$noprompt" -no-emul-boot -o "$dest.part" "$work/tree"
xorriso "$@" 2>&1 | grep -v -E '^xorriso : UPDATE' || true
[ -s "$dest.part" ] || { echo "xorriso wrote nothing." >&2; exit 70; }

# The UEFI entry must be the no-prompt image, byte for byte.
mkdir "$work/boot"
xorriso -osirrox on -indev "$dest.part" -extract_boot_images "$work/boot/" >/dev/null 2>&1
efi_image=$(ls "$work/boot/"*uefi* 2>/dev/null | head -n 1)
if [ -z "$efi_image" ] || ! cmp -s -n "$(wc -c <"$work/tree/$noprompt")" "$efi_image" "$work/tree/$noprompt"; then
    rm -f -- "$dest.part"
    echo "The new ISO's UEFI boot entry is not $noprompt." >&2
    exit 70
fi
mv -- "$dest.part" "$dest"
xorriso -indev "$dest" -report_el_torito plain 2>/dev/null | grep -E '^El Torito'
echo "SHA-256 of the original: $(sha256sum <"$src" | cut -d ' ' -f 1)"
echo "SHA-256 of $dest: $(sha256sum <"$dest" | cut -d ' ' -f 1)"
