# Bench self-test: test payload, report, repair portal

Added 2026-12-15. **Nothing here has run on a HomePod yet.** It was built and exercised off the pod
(see "How it was checked"); the first boot on a bench pod is the real test.

## The three parts

1. **On the pod** (`nicotine/overlay/`): `homepod-selftest` runs the checks and writes one JSON report,
   `/run/homepod/selftest.json`, served at `http://172.16.42.1/cgi-bin/selftest.cgi?action=result`.
2. **On the Mac** (`scripts/pod-selftest.sh`): waits for the report over the USB link, saves it under
   `~/Documents/HomePod Hospital/Bench tests/`, and posts it to the repair portal.
3. **In the portal** (RepairDesk, `podtests.py`): files the report on the ticket whose asset has the pod's
   serial number, or holds it on the **Tests** page until it is assigned by hand.

The Mac is in the middle on purpose. The pod's Python has no TLS, the portal is HTTPS, and a tethered pod
is plugged into a Mac anyway. A pod can also post by itself to a plain `http://` portal address on the
local network: put `PORTAL_URL=` and `PORTAL_TOKEN=` in `/etc/homepod-selftest.conf` in the payload.

## Use

    bash nicotine/test-payload.sh ~/Downloads/18.3.ipsw ~/nicotine-test-payload   # once
    # HomePod Hospital > Nicotine > Import Nicotine payload... > boot the pod
    scripts/pod-selftest.sh --open                                                 # per pod

`~/.config/homepod-hospital/portal.env` holds `PORTAL_URL=` and `PORTAL_TOKEN=` (the token is made on the
portal's Tests page). `QUIET=1 bash nicotine/test-payload.sh ...` builds a payload that plays no sound.
On a normal Nicotine payload built from this repository, `scripts/pod-selftest.sh --run` starts a test by hand.

The test payload differs from a normal one only in its kernel command line: `homepod.selftest` (init starts
the test) and `homepod.nokeep` (nothing is restored from or saved to the pod's flash).

## What is checked

| area | check | how | fails when |
|---|---|---|---|
| Identity | serial, chip ID, board, WiFi and Bluetooth addresses | device tree, `homepod-ecid`, `homepod-id` | no serial came up (blank SysCfg, or the flash is not answering) |
| Boot | iBoot's boot record in the power chip | `homepod-pmu status --json` | warns on a non-zero error or failure counter |
| Boot | kernel log | `dmesg` | warns on oops, panic, SError |
| System | memory, cores, I2C buses the kernel brought up, pin setup, SoC temperatures | `/proc`, `/sys`, `homepod-i2c-pins` | warns below 850 MB, not 2 cores, under 3 buses, 85 C |
| Wi-Fi | chip present | `wlan0` appears within 40 s | never appears |
| Wi-Fi | sees networks | `iw dev wlan0 scan` (count and strongest signal only; no names kept) | warns on zero |
| Bluetooth | controller | `hci0` appears within 45 s, has an address | never appears |
| Top panel | lights and touch service, keep-alive | `homepod-glow status`, `peppy-keepalive status` | warns when not running |
| Storage | flash answers | `asp*` block devices exist (sizes only) | none exist |
| Storage | settings area | `homepod-keep status` | information only |
| Audio | amplifier service, controller version, telemetry, fault events | amplifier daemon `/status` | no init, no version reply, any fault event |
| Audio | speaker sweep | the daemon's own `/test-all`: 1 s per driver, -20 dBFS, woofer at 150 Hz then tweeters at 700 to 1300 Hz | the controller reports a fault, or the sweep does not finish |

It never scans an I2C bus (the web UI's Devices page says why) and never writes to the flash.

## What it cannot tell you yet

- **Whether a driver made sound.** The sweep passes when the amplifier controller reports no fault. Nicotine
  cannot record from the microphones yet, so the pod cannot hear itself. Listen to the eight tones; the
  portal's result page has a notes box for what you heard.
- **Microphones, the light ring's LEDs, touch.** No automatic check. See the roadmap.
- **Flash wear or bad blocks.** Only that the flash answers.

## How it was checked

- `homepod-selftest` was run on Linux against a stand-in `/proc`, `/sys` and device tree, with the **real**
  `opt/audio/homepod-audio.py` from the skeleton in its `--dry-run` mode. The sweep stopped the service
  instance, started its own, ran `/test-all` to the end and shut the amplifiers down.
- `build-payload.sh`'s new step was run on the real skeleton: files in place, init hooked once, `sh -n` clean.
- `scripts/pod-selftest.sh` was run against a stand-in pod and a copy of the real portal code: one report
  filed on a ticket by serial, one left on the Tests page, a wrong token refused.

## Added later on 2026-12-15: the pod files its own report

Still **not run on a HomePod**. Same off-pod checks as above, plus the ones named here.

### Auto-push

    # once: ~/.config/homepod-hospital/portal.env
    PORTAL_URL=http://<the portal Mac's address on the shop network>:5050     # shown on the portal's Tests page
    PORTAL_TOKEN=<made on the portal's Tests page>

    bash nicotine/test-payload.sh ~/Downloads/18.3.ipsw ~/nicotine-test-payload   # bakes both into THIS payload
    scripts/setup-network.sh start --portal-only                                  # per bench session; asks for sudo
    # boot pods with the test payload: each files its own report. scripts/pod-selftest.sh shows it.
    scripts/setup-network.sh stop

- The pod posts to the portal itself and retries every 10 s for 45 minutes, so the bridge can be started
  before or after the pod boots. `selftest.cgi?action=status` shows `upload.state`
  (`waiting`, `uploaded`, `refused`, `failed`, `off`).
- `--portal-only` loads a NAT rule for one destination. A pod under test can reach the portal and nothing
  else. Plain `start` is the old behaviour (whole internet).
- The address must be numeric: the pod cannot look names up through the bridge. Give the portal Mac a fixed
  address on the router.
- The payload holds the upload token in `/etc/homepod-selftest.conf`. Do not hand that payload to anyone.
  If it gets out, press **Replace token** on the Tests page and rebuild.

### The same thing from HomePod Hospital

Nicotine tab, card **Network for the HomePod**: "Share network with the HomePod" / "Stop sharing". It runs
the same `scripts/setup-network.sh` (bundled into the app by `scripts/build-app.sh`), so the terminal
commands above and the button are interchangeable and either one can undo the other.

- macOS asks for an administrator password each time: the script loads a firewall rule and switches IP
  forwarding. Nothing is installed and nothing stays after "Stop sharing" or a restart of the Mac.
- "Repair portal only" is on by default (the script's `--portal-only`). Switch it off before starting to
  give the pod the whole internet, as the old script did.
- The card shows the pod's own word on its test: running (with the step), the verdict, and whether the
  report was filed and on which ticket. It re-reads that every 10 seconds while sharing is on.
- It reads `~/.config/homepod-hospital/portal.env` and says what is wrong with it (no address, an
  `https://` address, a name where a number is needed, no token). It never shows or stores the token.
- Because the app runs the script as root, the script no longer runs its note in `/tmp` as shell and no
  longer writes through whatever is already at that path; it reads one line of text.

What was checked, and what was not: the logic (`NetworkBridge.swift`: the command and its quoting, reading
portal.env, reading the script's and macOS's answers, the pod's status) is compiled and unit-tested on
Linux. `AppModelBridge.swift` is compiled against the real Core with a stand-in for the app model. The
script's start and stop were run with stand-ins for `pfctl`, `sysctl` and `ifconfig`. **Not checked:** the
card itself (SwiftUI does not build off a Mac; it is syntax-checked), the administrator prompt, and the
real firewall rule. The first build and the first press of the button on the Mac are the test.

### Who can post a result

Two locks, in this order:

1. **Only the shop's own network.** The portal answers 404 to `/api/pod-tests` for anything that arrives
   through the Cloudflare tunnel (it comes from the tunnel program on the same machine, a loopback address,
   and carries Cloudflare's headers, which a sender cannot strip), through any other proxy, or from a public
   address. From outside, the address does not exist. This does what a second, unexposed port would do,
   without a second listener to keep alive.
2. **The upload token.** For everything else on the local network.

So `PORTAL_URL` is the portal's local address for the Mac script too. `https://portal.nicsfix.com` no longer
accepts reports, by design.

### Sound: two more steps after the eight tones

- **Frequency sweeps.** `20 Hz to 20 kHz` over 18 s, then a slow `20 Hz to 500 Hz` over 14 s, at -12 dBFS,
  through the normal playback chain (all drivers, the usual processing and limiters) at `SWEEP_VOLUME`
  percent (default 50, at most 70; `SWEEP_VOLUME=60 bash nicotine/test-payload.sh ...`). This is for ears:
  buzzes, rattles, a seal that leaks at one pitch. The files are made on the pod and played with
  `homepod-chime`, the boot-sound player. Checked off the pod: the real `homepod-chime --check` accepts both.
- The earlier one-driver-at-a-time step is unchanged.

### Microphones: what is and is not there

- **There:** one byte is read from each of the two microphone converters (I2C bus 1, `0x35` and `0x3b`).
  Both answering is a pass. It says the converters are alive and reachable, nothing about the capsules.
  **Unverified on a pod**, so a miss is a warning, not a failure.
- **Not there: recording.** Nicotine has no capture path. I found nothing in the notes that says which serial audio
  port the converters feed or how they are set up, and reading a clock-gated block on this chip panics it. That
  cannot be written blind. The report says "not tested" rather than pretending.
- The slot is ready: if `/usr/sbin/homepod-mic-capture --selftest` exists and prints `{"ok": true, ...}`,
  the self-test runs it and files the result under Microphones.
- Bring-up needs a bench pod, in this order: (1) under audioOS or DIAGS, dump which audio port carries the
  microphone data and the converters' register values; (2) under Nicotine, set the converters up the same
  way and enable that port's receive side; (3) read the receive FIFO while a tone plays; (4) turn that into
  `homepod-mic-capture`. Then each driver tone gets a level per microphone, and the sweep gets a response
  curve.

### Also added

Symbol lights blink (`homepod-glow icontest`: watch the + and -), USB link speed to the Mac (a slow link
points at the cable or the debug-port contacts), motion and light sensor readings when the kernel exposes them.
