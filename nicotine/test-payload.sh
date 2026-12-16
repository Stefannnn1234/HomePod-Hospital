#!/bin/bash
# test-payload.sh -- build the Nicotine *test* payload: same system, but it runs the bench
# self-test by itself as soon as it has booted (nicotine/overlay/usr/sbin/homepod-selftest).
#
#   bash nicotine/test-payload.sh ~/Downloads/18.3.ipsw ~/nicotine-test-payload
#   QUIET=1 bash nicotine/test-payload.sh ...        no speaker sweep (silent bench)
#
# Import the result in HomePod Hospital (Nicotine tab > Import Nicotine payload...) and boot it
# like any Nicotine payload. With PORTAL_URL=http://... and PORTAL_TOKEN in
# ~/.config/homepod-hospital/portal.env at build time, the pod pushes its report to the repair
# portal by itself once the Mac shares a network (scripts/setup-network.sh start --portal-only).
# scripts/pod-selftest.sh on the Mac shows the result either way, and uploads it if the pod did not.
#
# What is different from a normal payload is only the kernel command line:
#   homepod.selftest   init starts the self-test at the end of boot
#   homepod.nokeep     nothing is restored from, or saved to, the pod's flash: a customer's
#                      pod is left exactly as it arrived
# AirPlay and Bluetooth still start (the test checks the Bluetooth controller), but with no
# settings restored the pod has no WiFi network and nothing of its owner's.
set -e
HERE="$(cd "$(dirname "$0")" && pwd)"
[ $# -ge 2 ] || { sed -n '2,7p' "$0"; exit 2; }
EXTRA="homepod.selftest homepod.nokeep"
[ "${QUIET:-0}" = 1 ] && EXTRA="$EXTRA homepod.selftest.quiet"
export EXTRA_BOOTARGS="${EXTRA_BOOTARGS:+$EXTRA_BOOTARGS }$EXTRA"
echo "[*] Test payload: adding to the kernel command line: $EXTRA_BOOTARGS"

# Auto-push: bake the portal's address and upload token into THIS payload (never into the
# repository). Only a plain http:// address works: the pod has no TLS, and the portal only
# takes reports from its own network anyway. Without it the Mac collects the report
# (scripts/pod-selftest.sh).
PORTAL_ENV="${PORTAL_ENV:-$HOME/.config/homepod-hospital/portal.env}"
val() { [ -f "$PORTAL_ENV" ] && sed -n "s/^$1=//p" "$PORTAL_ENV" | head -1 | sed -e 's/^"//' -e 's/"$//'; }
P_URL="${PORTAL_URL:-$(val PORTAL_URL)}"; P_TOK="${PORTAL_TOKEN:-$(val PORTAL_TOKEN)}"
case "$P_URL" in
http://*)
	if [ -n "$P_TOK" ]; then
		PRIV="$(mktemp -d)"; trap 'rm -rf "$PRIV"' EXIT
		mkdir -p "$PRIV/etc"
		( umask 077; printf 'PORTAL_URL=%s\nPORTAL_TOKEN=%s\nSWEEP_VOLUME=%s\n' "$P_URL" "$P_TOK" "${SWEEP_VOLUME:-50}" > "$PRIV/etc/homepod-selftest.conf" )
		export NICOTINE_EXTRA_OVERLAY="$PRIV"
		echo "[*] This payload will push its report to $P_URL by itself. It holds the upload token: keep it to yourself."
	else
		echo "[!] No PORTAL_TOKEN in $PORTAL_ENV: the pod will not push its report by itself."
	fi ;;
*)	echo "[!] No http:// PORTAL_URL in $PORTAL_ENV: the pod will not push its report by itself." ;;
esac
bash "$HERE/payload-from-ipsw.sh" "$@"
