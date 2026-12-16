#!/usr/bin/env bash
# build-payload.sh — assemble a bootable Nicotine payload from this kit plus the
# two Apple-derived inputs the kit does NOT ship (they are not redistributable):
#
#   --firmware <dir>   Broadcom WiFi/BT firmware, laid out as lib/firmware/brcm/*
#                      (the files in firmware-manifest.txt). Extracted from the
#                      18.3 audioOS root filesystem — the same one HomePod
#                      Hospital already downloads and unpacks for a restore.
#   --adt <file>       Apple's raw device tree for B238a (DeviceTree.b238aap.bin),
#                      extracted from the audioOS OTA (the same OTA the release
#                      boot-loader builder downloads).
#   --audio <dir>      optional: apac.img (Apple's Dolby Atmos decoder) and xtc.bin
#                      (the HomePod's virtual-surround filters), made from the 18.3
#                      root filesystem by tools/audio_parts.py. With --rootfs they are
#                      made here. Without them the payload works; it does not offer
#                      Atmos, and surround channels are played unfiltered.
#
# Everything else — kernel, m1n1, the HomePod device-tree blob, the trust cache,
# the IMG4 manifest, and the whole Nicotine userspace — is in this kit and is
# redistributable (GPL / MIT / the project's own code). No cross-compiler is
# needed: python3 (standard library only — the packer, tools/pack.py, has no pip deps).
#
#   ./build-payload.sh --firmware <dir> --adt <file> --out <payload-dir>
#
# Output: <payload-dir>/img4/{RestoreKernelCache_m1n1-linux,RestoreDeviceTree_b238aap,
# RestoreTrustCache}.img4 and a MANIFEST — a complete Nicotine payload.
set -euo pipefail
HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd -P)"

FW=""; ROOTFS=""; ADT=""; DTIM4P=""; OUT=""; WIFISRC=""; AUDIO=""
BOOTARGS="${BOOTARGS:-earlycon console=ttySAC0,115200 loglevel=8 pd_ignore_unused clk_ignore_unused rdinit=/init isolcpus=1 irqaffinity=0}"
# EXTRA_BOOTARGS adds to the default instead of replacing it (nicotine/test-payload.sh: homepod.selftest).
BOOTARGS="$BOOTARGS${EXTRA_BOOTARGS:+ $EXTRA_BOOTARGS}"
while [ $# -gt 0 ]; do
	case "$1" in
		--firmware) FW="$2"; shift 2 ;;              # a ready lib/firmware/brcm dir
		--rootfs) ROOTFS="$2"; shift 2 ;;            # an unpacked audioOS rootfs to extract firmware from
		--wifi-src) WIFISRC="$2"; shift 2 ;;         # Apple-layout WiFi folder (default: fetched from audioOS 11.2.5)
		--adt) ADT="$2"; shift 2 ;;                  # Apple's raw B238a device tree
		--audio) AUDIO="$2"; shift 2 ;;              # a folder with apac.img and/or xtc.bin (tools/audio_parts.py)
		--devicetree-im4p) DTIM4P="$2"; shift 2 ;;   # the OTA's DeviceTree im4p, to unwrap
		--out) OUT="$2"; shift 2 ;;
		*) echo "unknown option: $1" >&2; exit 2 ;;
	esac
done
[ -n "$OUT" ] || { echo "--out <payload-dir> is required."; exit 2; }
command -v python3 >/dev/null || { echo "python3 not found."; exit 1; }
WORK0="$(mktemp -d)"; trap 'rm -rf "$WORK0"' EXIT
# firmware: a ready dir, or extracted from a root filesystem by content.
if [ -z "$FW" ]; then
	[ -n "$ROOTFS" ] && [ -d "$ROOTFS" ] || { echo "give --firmware <dir> or --rootfs <audioOS rootfs>."; exit 2; }
	FW="$WORK0/firmware"
	# WiFi: the launch firmware (13.45.26) from Apple's audioOS 11.2.5 update, the
	# version the driver was brought up against. Bluetooth: from the rootfs given.
	if [ -z "$WIFISRC" ]; then
		WIFISRC="$WORK0/wifi-src"
		if ! python3 -I "$HERE/tools/fetch_launch_wifi.py" "$WIFISRC"; then
			echo "[!] Could not fetch the launch WiFi firmware from Apple (no network?)."
			echo "    Falling back to the firmware in the root filesystem: WiFi will NOT work on the pod."
			WIFISRC="$ROOTFS/usr/share/firmware/wifi"
		fi
	fi
	python3 -I "$HERE/tools/extract_wifi.py" "$ROOTFS" "$FW" "$HERE/firmware-manifest.txt" "$WIFISRC" || exit 1
fi
[ -d "$FW" ] || { echo "firmware dir not found: $FW"; exit 2; }
# the Atmos decoder and the surround filters: given, or made from the same root filesystem
if [ -z "$AUDIO" ] && [ -n "$ROOTFS" ] && [ -d "$ROOTFS" ]; then
	AUDIO="$WORK0/audio"
	echo "[*] Taking the Atmos decoder and the surround filters from the root filesystem (about a minute)"
	python3 -I "$HERE/tools/audio_parts.py" "$ROOTFS" "$AUDIO" "$HERE/audio-manifest.txt" || true
fi
# device tree: a raw ADT, or unwrapped from the OTA's DeviceTree im4p.
if [ -z "$ADT" ]; then
	[ -n "$DTIM4P" ] && [ -f "$DTIM4P" ] || { echo "give --adt <raw> or --devicetree-im4p <file>."; exit 2; }
	ADT="$WORK0/DeviceTree.bin"
	python3 -I "$HERE/tools/pack.py" --unwrap "$DTIM4P" "$ADT" || { echo "could not unwrap the device tree."; exit 1; }
fi
[ -f "$ADT" ] || { echo "device tree not found: $ADT"; exit 2; }

WORK="$(mktemp -d)"
echo "[*] Unpacking the Nicotine root filesystem"
mkdir -p "$WORK/rootfs"
tar xzf "$HERE/rootfs-skeleton.tar.gz" -C "$WORK/rootfs"

echo "[*] Adding the Broadcom firmware from $FW"
rm -rf "$WORK/rootfs/lib/firmware/brcm"
mkdir -p "$WORK/rootfs/lib/firmware"
cp -R "$FW" "$WORK/rootfs/lib/firmware/brcm"

# Apple's two audio parts, if the build has them (never part of the skeleton)
mkdir -p "$WORK/rootfs/usr/lib/nicotine"
rm -f "$WORK/rootfs/usr/lib/nicotine/apac.img" "$WORK/rootfs/usr/lib/nicotine/xtc.bin"
ATMOS=no
if [ -n "$AUDIO" ] && [ -f "$AUDIO/apac.img" ]; then
	install -m 0644 "$AUDIO/apac.img" "$WORK/rootfs/usr/lib/nicotine/apac.img"; ATMOS=yes
fi
if [ -n "$AUDIO" ] && [ -f "$AUDIO/xtc.bin" ]; then
	install -m 0644 "$AUDIO/xtc.bin" "$WORK/rootfs/usr/lib/nicotine/xtc.bin"
else
	echo "[!] No surround filters: surround and height channels will be played unfiltered."
fi
[ "$ATMOS" = yes ] && echo "[+] Dolby Atmos decoding is in this payload" || echo "[!] No Atmos decoder: this payload will not offer Dolby Atmos."

# Files this repository adds on top of the skeleton (nicotine/overlay/: the bench self-test).
if [ -d "$HERE/overlay" ]; then
	echo "[*] Adding nicotine/overlay"
	cp -R "$HERE/overlay/." "$WORK/rootfs/"
	rm -f "$WORK/rootfs/README.md"
	find "$WORK/rootfs/usr/sbin" "$WORK/rootfs/www" -name __pycache__ -prune -exec rm -rf {} + 2>/dev/null
	chmod 0755 "$WORK/rootfs/usr/sbin/homepod-selftest" "$WORK/rootfs/www/cgi-bin/selftest.cgi" 2>/dev/null
	# The skeleton's init predates the self-test: start it at the end of boot when the kernel
	# command line asks for it (homepod.selftest in BOOTARGS, see nicotine/test-payload.sh).
	if ! grep -q homepod-selftest "$WORK/rootfs/init"; then
		python3 -I - "$WORK/rootfs/init" <<'PY' || echo "[!] could not hook the self-test into init: it will not start by itself at boot"
import sys
p = sys.argv[1]
s = open(p, encoding="utf-8").read()
anchor = "# ---- UART shell ----\n"
hook = ("# Bench self-test (nicotine/overlay): runs once, by itself, on a test boot.\n"
        "if cmdline_has homepod.selftest && [ -x /usr/sbin/homepod-selftest ]; then\n"
        "    ( setsid /usr/sbin/homepod-selftest boot >/var/log/homepod-selftest.log 2>&1 </dev/null & )\n"
        "    log \"self-test: running (homepod-selftest status, or /cgi-bin/selftest.cgi?action=result)\"\n"
        "fi\n\n")
if s.count(anchor) != 1:
    sys.exit(1)
open(p, "w", encoding="utf-8").write(s.replace(anchor, hook + anchor))
PY
	fi
fi

# Private files that must never be in the repository (nicotine/test-payload.sh puts the repair
# portal's address and upload token here, in etc/homepod-selftest.conf).
if [ -n "${NICOTINE_EXTRA_OVERLAY:-}" ] && [ -d "$NICOTINE_EXTRA_OVERLAY" ]; then
	echo "[*] Adding private files from $NICOTINE_EXTRA_OVERLAY"
	cp -R "$NICOTINE_EXTRA_OVERLAY/." "$WORK/rootfs/"
fi

echo "[*] Building the initramfs"
# /dev/null and /dev/console ship as pre-built cpio entries (prebuilt/devnodes.cpio:
# newc headers with no trailer) so a non-root build never needs mknod. They are
# prepended to the rootfs entries to make ONE cpio archive in ONE gzip stream.
# (m1n1 only accepts a single gzip-compressed initramfs payload.)
( cat "$HERE/prebuilt/devnodes.cpio"; cd "$WORK/rootfs" && find . | cpio -o --format=newc -R 0:0 2>/dev/null ) | gzip -9 > "$WORK/initramfs.gz"

echo "[*] Packing the IMG4 payload"
MK="python3 -I $HERE/tools/pack.py"
IM4M="$HERE/prebuilt/0x7000.im4m"
mkdir -p "$OUT/img4"
# m1n1 + chosen bootargs + DTB + kernel + initramfs, in that order (what iBoot's bootx consumes).
cat "$HERE/prebuilt/m1n1-idevice.macho" <(printf 'chosen.bootargs=%s\n' "$BOOTARGS") \
	"$HERE/prebuilt/t7000-b238a.dtb" "$HERE/prebuilt/Image.gz" "$WORK/initramfs.gz" > "$WORK/m1n1-linux.macho"
$MK "$WORK/m1n1-linux.macho" "$OUT/img4/RestoreKernelCache_m1n1-linux.img4" rkrn "$IM4M" --lzss --extra "$HERE/prebuilt/monitor-stub.macho"
$MK "$ADT" "$OUT/img4/RestoreDeviceTree_b238aap.img4" rdtr "$IM4M"
$MK "$HERE/prebuilt/empty_trustcache.bin" "$OUT/img4/RestoreTrustCache.img4" rtsc "$IM4M"

# The Mac-side settings script (save/restore WiFi, name, pairings, sound).
install -m 0755 "$HERE/homepod-config.sh" "$OUT/homepod-config.sh"

echo "[*] Writing MANIFEST"
{
	echo "nicotine-payload 1"
	echo "variant=public"
	echo "build=$(grep '^VERSION_ID=' "$WORK/rootfs/etc/os-release" 2>/dev/null | head -n 1 | cut -d= -f2 | tr -d '"')"
	echo "created=$(date -u +%Y-%m-%dT%H:%M:%SZ)"
	for f in img4/RestoreKernelCache_m1n1-linux.img4 img4/RestoreDeviceTree_b238aap.img4 img4/RestoreTrustCache.img4 homepod-config.sh; do
		( cd "$OUT" && shasum -a 256 "$f" 2>/dev/null || sha256sum "$f" )
	done
} > "$OUT/MANIFEST"
echo "[+] Done. Payload in $OUT"
( cd "$OUT" && ls -la img4 )
