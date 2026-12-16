#!/bin/bash
# pod-selftest.sh -- collect the bench self-test report from a HomePod booted into Nicotine
# and file it in the repair portal.
#
#   scripts/pod-selftest.sh               wait for the pod's report, save it, upload it
#   scripts/pod-selftest.sh --run         start a test first (a pod on a normal Nicotine payload;
#                                         the test payload from nicotine/test-payload.sh starts by itself)
#   scripts/pod-selftest.sh --run --quiet ...without the speaker sweep
#   scripts/pod-selftest.sh --no-upload   save the report on this Mac only
#   scripts/pod-selftest.sh --open        open the ticket (or the portal's Tests page) afterwards
#
# Settings, from the environment or from ~/.config/homepod-hospital/portal.env (KEY=value lines):
#   PORTAL_URL    the portal's address on the shop network, e.g. http://192.168.1.20:5050
#                 (shown on the portal's Tests page; the portal refuses reports that arrive
#                 through its public address)
#   PORTAL_TOKEN  the upload token shown on the portal's Tests page
#   POD           the pod's address (default 172.16.42.1, the USB link)
#   REPORT_DIR    where reports are kept (default ~/Documents/HomePod Hospital/Bench tests)
#
# The portal files the report on the ticket whose asset has the pod's serial number. When no
# ticket has it, the report waits on the portal's Tests page to be assigned by hand.
# A test payload built with the portal settings pushes its report by itself once the Mac shares
# a network (scripts/setup-network.sh start --portal-only); this script then only shows it.
# Needs only what macOS ships: bash, curl, python3.
set -u
CONF="${PORTAL_ENV:-$HOME/.config/homepod-hospital/portal.env}"
if [ -f "$CONF" ]; then
	while IFS='=' read -r k v; do
		case "$k" in PORTAL_URL|PORTAL_TOKEN|POD|REPORT_DIR)
			v="${v%\"}"; v="${v#\"}"
			[ -n "${!k:-}" ] || export "$k=$v" ;;      # the environment wins over the file
		esac
	done < "$CONF"
fi
POD="${POD:-172.16.42.1}"
REPORT_DIR="${REPORT_DIR:-$HOME/Documents/HomePod Hospital/Bench tests}"
RUN=0; QUIET=0; UPLOAD=1; OPEN=0
for a in "$@"; do
	case "$a" in
	--run) RUN=1 ;; --quiet) QUIET=1 ;; --no-upload) UPLOAD=0 ;; --open) OPEN=1 ;;
	-h|--help) sed -n '2,20p' "$0"; exit 0 ;;
	*) echo "unknown option: $a (try --help)" >&2; exit 2 ;;
	esac
done
say() { printf '%s\n' "$*"; }
cgi() { curl -s -m 8 "http://$POD/cgi-bin/selftest.cgi?action=$1"; }
field() { python3 -c 'import json,sys
try: print(json.load(sys.stdin).get(sys.argv[1], ""))
except Exception: print("")' "$1"; }

say "Waiting for the pod at $POD ..."
i=0
until curl -s -o /dev/null -m 3 "http://$POD/"; do
	i=$((i+1)); [ $i -ge 90 ] && { say "No answer from $POD after 3 minutes. Is the pod booted into Nicotine and plugged into this Mac?"; exit 1; }
	sleep 2
done

if [ $RUN = 1 ]; then
	BODY="action=run"; [ $QUIET = 1 ] && BODY="$BODY&quiet=1"
	R=$(curl -s -m 8 -X POST -H "Content-Type: application/x-homepod" --data "$BODY" "http://$POD/cgi-bin/selftest.cgi")
	case "$R" in *'"started":true'*) say "Test started." ;; *) say "The pod did not start a test: ${R:-no answer (does this payload have the self-test?)}"; exit 1 ;; esac
	sleep 2
fi

LAST=""; i=0
while :; do
	S=$(cgi status); STATE=$(printf '%s' "$S" | field state); STEP=$(printf '%s' "$S" | field step)
	[ "$STATE" = done ] && break
	if [ "$STATE" = idle ] && [ $i -ge 20 ]; then
		say "The pod is not running a test. Boot the test payload, or run this again with --run."; exit 1
	fi
	[ -z "$STATE" ] && [ $i -ge 20 ] && { say "This Nicotine payload has no self-test (rebuild it from the current repository)."; exit 1; }
	[ -n "$STEP" ] && [ "$STEP" != "$LAST" ] && { say "  ... $STEP"; LAST="$STEP"; }
	i=$((i+1)); [ $i -ge 240 ] && { say "The test did not finish in 8 minutes."; exit 1; }
	sleep 2
done

mkdir -p "$REPORT_DIR" || exit 1
TMP="$REPORT_DIR/.incoming.$$.json"
cgi result > "$TMP"
NAME=$(python3 - "$TMP" <<'PY'
import json, re, sys, time
try:
    r = json.load(open(sys.argv[1]))
    assert isinstance(r.get("tests"), list)
except Exception:
    sys.exit(1)
sn = re.sub(r"[^A-Za-z0-9]", "", str((r.get("identity") or {}).get("serial") or "")) or "no-serial"
print("%s %s.json" % (sn, time.strftime("%Y-%m-%d %H%M%S")))
PY
) || { say "The pod's report could not be read."; rm -f "$TMP"; exit 1; }
FILE="$REPORT_DIR/$NAME"
mv "$TMP" "$FILE"
python3 - "$FILE" <<'PY'
import json, sys
r = json.load(open(sys.argv[1])); c = r.get("counts", {})
print("\nSerial %s: %s  (%s)" % ((r.get("identity") or {}).get("serial") or "not read", str(r.get("verdict", "?")).upper(),
      ", ".join("%s %s" % (c[k], k) for k in ("pass", "fail", "warn", "skip") if c.get(k))))
for t in r["tests"]:
    if isinstance(t, dict) and t.get("status") in ("fail", "warn"):
        print("  %-4s %s: %s" % (t["status"], t.get("name"), t.get("detail", "")))
if r.get("operator_check"): print("  " + r["operator_check"])
PY
say "Saved: $FILE"

[ $UPLOAD = 1 ] || exit 0
# Did the pod file it by itself?
PODUP=$(cgi status | python3 -c 'import json,sys
try:
    u = json.load(sys.stdin).get("upload") or {}
    print("%s|%s|%s|%s" % (u.get("state", ""), u.get("ticket", ""), u.get("path", ""), u.get("detail", "")))
except Exception: print("|||")')
case "$PODUP" in
uploaded\|*)
	T=$(printf '%s' "$PODUP" | cut -d'|' -f2); P=$(printf '%s' "$PODUP" | cut -d'|' -f3)
	[ -n "$T" ] && say "The pod filed it itself, on ticket $T." || say "The pod filed it itself. No ticket has this serial: it is waiting on the Tests page."
	URL="${PORTAL_URL:+${PORTAL_URL%/}$P}"
	[ $OPEN = 1 ] && [ -n "$URL" ] && command -v open >/dev/null 2>&1 && open "$URL"
	exit 0 ;;
waiting\|*|failed\|*|refused\|*)
	say "The pod has not filed it itself ($(printf '%s' "$PODUP" | cut -d'|' -f4)). Uploading from this Mac instead." ;;
esac
if [ -z "${PORTAL_URL:-}" ] || [ -z "${PORTAL_TOKEN:-}" ]; then
	say "Not uploaded: set PORTAL_URL and PORTAL_TOKEN (see --help). The report is saved above."; exit 3
fi
# the token goes to curl on stdin, not on its command line
RESP=$(printf 'header = "Authorization: Bearer %s"\n' "$PORTAL_TOKEN" | curl -s -m 30 --config - \
	-H "Content-Type: application/json" --data-binary @"$FILE" "${PORTAL_URL%/}/api/pod-tests")
OK=$(printf '%s' "$RESP" | field ok)
if [ "$OK" != True ]; then
	say "The portal did not take the report: $(printf '%s' "$RESP" | field error)${RESP:+ }[$(printf '%s' "$RESP" | head -c 200)]"; exit 4
fi
# links are built from PORTAL_URL: behind a tunnel the portal may not know its public address
TICKET=$(printf '%s' "$RESP" | field ticket)
if [ "$(printf '%s' "$RESP" | field matched)" = True ]; then
	URL="${PORTAL_URL%/}$(printf '%s' "$RESP" | field ticket_path)"
	say "Filed on ticket $TICKET: $URL"
else
	URL="${PORTAL_URL%/}$(printf '%s' "$RESP" | field tests_path)"
	say "No ticket has this serial. The report is waiting on the Tests page: $URL"
fi
[ $OPEN = 1 ] && [ -n "$URL" ] && command -v open >/dev/null 2>&1 && open "$URL"
exit 0
