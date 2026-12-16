#!/bin/sh
# selftest.cgi -- the bench self-test (front end for /usr/sbin/homepod-selftest).
#   GET  ?action=status          {"ok":true,"state":"idle|running|done","step":"..","verdict":"..",
#                                 "upload":{"state":"off|waiting|uploaded|refused|failed",..}}
#   POST action=upload           send the last report to the portal again (keeps trying)
#   GET  ?action=result          the last report as written by homepod-selftest (JSON), or ok:false
#   POST action=run[&quiet=1]    start a run in the background (quiet: no speaker sweep)
# The Mac collects the report from here and files it in the repair portal
# (scripts/pod-selftest.sh in the HomePod Hospital repository).
case "$0" in */*) HERE=${0%/*} ;; *) HERE=. ;; esac
. "$HERE/hplib.sh"
ST=/usr/sbin/homepod-selftest
RUN=${RUN:-/run/homepod}
read_request
ACTION=$(param action)

case "$ACTION" in
result)
	json_head
	if [ -s "$RUN/selftest.json" ]; then cat "$RUN/selftest.json"; echo
	else echo '{"ok":false,"error":"no report yet"}'; fi
	;;
run)
	need_post		# POST with the web UI's own content type, like every other action that does something
	json_head
	if grep -q '"state": *"running"' "$RUN/selftest.state" 2>/dev/null; then
		echo '{"ok":false,"error":"a test is already running"}'; exit 0
	fi
	Q=""; [ "$(param quiet)" = 1 ] && Q="--quiet"
	( setsid "$ST" run $Q >/var/log/homepod-selftest.log 2>&1 </dev/null & ) >/dev/null 2>&1
	echo '{"ok":true,"started":true}'
	;;
upload)
	need_post
	json_head
	( setsid "$ST" upload >/dev/null 2>&1 </dev/null & ) >/dev/null 2>&1
	echo '{"ok":true,"started":true}'
	;;
*)
	json_head
	if [ -s "$RUN/selftest.state" ]; then
		printf '{"ok":true,'
		[ -s "$RUN/selftest.upload" ] && { printf '"upload":'; cat "$RUN/selftest.upload"; printf ','; }
		sed 's/^{//' "$RUN/selftest.state"; echo
	else
		echo '{"ok":true,"state":"idle"}'
	fi
	;;
esac
