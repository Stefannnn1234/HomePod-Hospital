# nicotine/overlay

Plain files laid over `rootfs-skeleton.tar.gz` by `build-payload.sh` (this README is not copied).
They are here, not in the tarball, so they can be read and diffed.

- `usr/sbin/homepod-selftest`: the bench self-test. `homepod-selftest run | boot | status | result`.
- `www/cgi-bin/selftest.cgi`: the same over the web UI's port (`?action=status`, `?action=result`,
  POST `action=run`).

`build-payload.sh` also adds five lines to the skeleton's `/init` so that a boot with
`homepod.selftest` on the kernel command line starts the test by itself. `test-payload.sh` builds
that payload. See `docs/bench-selftest.md`.
