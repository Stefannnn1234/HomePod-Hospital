# podlog — watch and filter a HomePod's device log

A single-file Python tool (standard library only) that wraps
`pymobiledevice3 syslog live` for a 1st-gen HomePod, and reads back a saved
`.logarchive` or a saved text capture.

    ./podlog                                    # live, "quiet" profile
    ./podlog --profile boot --profile storage   # live, two profiles at once
    ./podlog -p kernel -m 'apfs|disk0'          # ad-hoc filters (regex)
    ./podlog --archive ~/homepod/multipod/route2/bootN.logarchive --profile boot
    ./podlog --text setup-live.txt --since -10m
    ./podlog --list-profiles
    ./podlog -p softwareupdated --save-profile msu-only
    ./podlog --help

Put it on your PATH if you like:

    ln -s "$PWD/podlog" /usr/local/bin/podlog

## How it talks to the pod

`podlog` prefers **pymobiledevice3 as a Python library**
(`OsTraceService(lockdown).syslog()`), because then the process name, library,
subsystem, category, level and message arrive as separate fields and nothing has
to be scraped out of formatted text. If the library is not importable it falls
back to running the `pymobiledevice3` CLI and parsing its `syslog live` output
(the format is
`2026-11-25 20:08:39.542385 SoundBoard{CoreBrightness}[68] <DEBUG>: message`).
The header line it prints at startup says which path it took. `--cli` forces the
CLI path.

A `.logarchive` is read through Apple's own `log show --archive … --style compact
--info --debug`, i.e. the same text the `bootarchive*.txt` dumps in
`multipod/route2` contain, so `--text` and `--archive` understand each other's
output.

## Filtering, and why it cannot lose a line

* Filters: `-p/--process`, `-s/--subsystem` (also matches the emitting library,
  `{CoreBrightness}` / `(apfs)`), `-c/--category`, `-m/--message`, each with an
  upper-case negative form (`-P`, `-S`, `-C`, `-M`), repeatable. Patterns are
  case-insensitive regexes; `--fixed` makes them plain text.
* Include rules are OR-ed ("show me these"); exclude rules then drop what is
  left. `-l/--level` hides anything below a level.
* **A highlighted line is never dropped by a filter** (unless you pass
  `--strict`). Highlighted means: panic / watchdog, abort or assertion, AMFI or
  codesigning or sandbox denial, launchd boot task, APFS mount or snapshot,
  MSU / softwareupdate / UpdateBrain, or any error or fault. A filter that
  quietly swallowed the one line explaining a failure would be worse than no
  filter.
* Everything that arrives is also written **unfiltered** to
  `~/Library/Logs/HomePod Hospital/podlog/<date>-<kind>.log`. The path is printed
  at startup and again at exit; `--raw-file` moves it, `--no-raw` turns it off.
* While it runs it reports how much is being hidden and by what
  (`--stats-every SECS`, `0` to silence), and prints a summary at the end.

## Profiles

Built-in sets, derived from what is actually in the captures in
`~/homepod/multipod/route2` (boot12/13/14/15.logarchive, 1.3–1.6 M lines each,
and `setup-live.txt`, 394 k lines of `syslog live` from a booted pod) — not from
guesswork:

| profile    | what it does |
|------------|--------------|
| `quiet`    | drops the display/brightness/accelerometer firehose — `SoundBoard{MiniDisplay}` 31 %, `SoundBoard{CoreBrightness}` 19 %, `{CoreMotion}` and the `PMRD:` kernel spam: about 55 % of a live stream. Applied by default when you give no filter. |
| `focus`    | `quiet` plus the iCloud / IDS / HomeKit / Siri chatter (`identityservicesd`, `geod`, `homed`, `apsd`, `medialibraryd`, `cloudd`, `TrustedPeersHelper`, …), the loudest processes in the boot archives. |
| `boot`     | boot diagnosis: `kernel`, `launchd`, `runningboardd`, `UserEventAgent`, `configd`, `powerd`, `watchdogd`, `keybagd`, `containermanagerd`, `mobileactivationd`, `DumpPanic`, `ReportCrash`. |
| `restore`  | `softwareupdated`, the MobileSoftwareUpdate / UpdateBrain / CleanupPreparePath services, `NRDUpdated`, `mobileassetd`, StreamingUnzip, activation, APFS container work. |
| `storage`  | NAND and filesystem: `(apfs)`, `(RTBuddy)` (ANS), `disk0`, `fsck`, mounts. |
| `wireless` | Wi-Fi/BT/mDNS/AirPlay: `wifid`, `mDNSResponder`, `bluetoothd`, `(IO80211Family)`, `(AppleBCMWLANCore)`, `(corecapture)`, AWDL/RAOP messages. |
| `audio`    | `mediaserverd`, `(AudioToolbox)`, `(PuffinPlugin)`, `(AppleARMIISAudio)`, `AirMusic`. |
| `trouble`  | only the highlighted lines. About 2 % of a boot archive. |

Your own profiles live in
`~/Library/Application Support/HomePod Hospital/LogProfiles/*.json` — the same
folder the Log Viewer in HomePod Hospital reads and writes, so a profile saved in
either place shows up in the other. `--save-profile NAME` writes the filters from
the current command line; `--show-profile NAME` prints one as JSON; a saved
profile may shadow a built-in of the same name.

## When the pod is not there

Device disconnects are the normal case while a pod is restoring or rebooting, so
live mode reconnects by itself (1 s, doubling to 10 s) and says what it is
waiting for. `--no-reconnect` stops instead. If something is actually wrong it
says which and what to run, rather than a traceback:

* nothing attached → check the cable, `pymobiledevice3 usbmux list`
* attached but not paired → `pymobiledevice3 lockdown pair`
* `usbmuxd` not answering → replug; DFU and the SSH ramdisk do not speak
  lockdown, only a booted audioOS does
* log service refuses → usual early in boot, it keeps retrying

## Time windows

`--since` / `--until` take `2026-11-25 20:07:00`, `20:07:00` (today) or a
relative `-10m`, `-2h30m`. `--follow` tails a `--text` file; live mode follows by
nature.
