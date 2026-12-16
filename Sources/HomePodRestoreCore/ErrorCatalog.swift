import Foundation

/// Plain-English explanations for the messages people ask about most.
/// Based on the Troubleshooting section of the homepod-restore guide.
public struct KnownIssue: Identifiable, Hashable, Sendable {
    public enum Severity: Int, Comparable, Sendable {
        /// Looks scary in the log but is expected. Never stops a restore.
        case normal = 0
        /// Worth knowing, restore may still finish.
        case warning = 1
        /// The restore failed because of this.
        case fatal = 2
        public static func < (a: Severity, b: Severity) -> Bool { a.rawValue < b.rawValue }
    }

    public enum Category: String, Sendable {
        case firmware      // wrong/unsigned ipsw, bad download
        case connection    // adapter, cable, orientation, port
        case mac           // Mac-side tools/software
        case hardwareNAND  // likely NAND failure
        case hardwareSoC   // likely A8 SoC failure
        case hardwareOther
        case transient     // just try again
        case informational
    }

    public let id: String
    public let title: String
    public let explanation: String
    public let suggestions: [String]
    public let severity: Severity
    public let category: Category
    /// Case-insensitive substrings; any match triggers the issue.
    public let patterns: [String]

    public var isHardware: Bool {
        category == .hardwareNAND || category == .hardwareSoC || category == .hardwareOther
    }
}

public enum ErrorCatalog {
    public static let reseat = "Unplug power, then unplug USB. Re-seat the adapter so it sits flat, then connect USB first and power last."

    public static let all: [KnownIssue] = [
        // ---- Normal noise -------------------------------------------------
        KnownIssue(id: "noise.reverseproxy",
                   title: "Lots of \"ReverseProxy\" / \"No data to read\" messages",
                   explanation: "These repeat for 10–15 minutes during every restore. They're normal — the HomePod is busy installing.",
                   suggestions: ["Leave everything connected and wait."],
                   severity: .normal, category: .informational,
                   patterns: ["ReverseProxy[", "No data to read (timeout)"]),
        KnownIssue(id: "noise.ampctl",
                   title: "\"ampctl failure\"",
                   explanation: "The restore asked the amplifier controller (Nitrogen) something and got no answer. Most restores log this and finish anyway. It only matters if this restore then fails, or this HomePod keeps failing at the amplifier firmware step.",
                   suggestions: [
                    "Keep waiting — if the restore finishes, ignore it.",
                    "If the restore fails after this more than once on the same HomePod, treat it as hardware: check the main ribbon cable between the logic board and the amplifier for torn traces or a half-seated connector. A partly torn ribbon caused exactly this on a bench pod.",
                   ],
                   severity: .normal, category: .informational,
                   patterns: ["ampctl failure"]),
        KnownIssue(id: "noise.ramrod",
                   title: "\"RamrodErrorDomain\"",
                   explanation: "The restore software running on the HomePod reported an error for one step. On its own that doesn't mean the restore failed: what matters is whether it carries on. The words after it name the step.",
                   suggestions: ["Keep waiting. If the restore stops, the last RamrodErrorDomain line says which step it stopped at."],
                   severity: .normal, category: .informational,
                   patterns: ["RamrodErrorDomain"]),

        // ---- Firmware / signing ---------------------------------------------
        KnownIssue(id: "fw.notEligible",
                   title: "Apple won't sign this firmware",
                   explanation: "Apple only allows certain HomePod software versions to be installed. This file is either no longer signed, or the restore tool on this Mac is the wrong version.",
                   suggestions: [
                    "Use the recommended firmware from the Firmware tab (re-download it if it's old).",
                    "Open Setup and make sure every tool shows a green check. Run \"Install / Repair tools\" if idevicerestore has a warning.",
                   ],
                   severity: .fatal, category: .firmware,
                   patterns: ["isn't eligible for the requested build", "Unable to get SHSH blobs", "Unable to send iBEC", "This device isn't eligible"]),
        KnownIssue(id: "fw.extract",
                   title: "The firmware file couldn't be opened",
                   explanation: "The .ipsw file is damaged, incomplete, or your Mac ran out of disk space while unpacking it.",
                   suggestions: ["Free up at least 10 GB of disk space.", "Delete the firmware in the Firmware tab and download it again."],
                   severity: .fatal, category: .firmware,
                   patterns: ["Unable to extract filesystem", "Unable to extract", "ERROR: Unable to open IPSW", "not a valid IPSW", "Unable to read BuildManifest"]),
        KnownIssue(id: "fw.digest",
                   title: "This firmware isn't the file Apple signed",
                   explanation: "Every object in an .ipsw is listed in its BuildManifest.plist with a digest. One of them doesn't match, which means the file has been changed since Apple built it — a patched boot loader looks completely normal otherwise, so the app checks and refuses rather than installing it.",
                   suggestions: [
                    "Delete this firmware in the Firmware tab and download it again.",
                    "If you built it yourself, build it again from an .ipsw or OTA downloaded straight from Apple.",
                    "If a second download fails the same check, whoever you got it from didn't give you Apple's file.",
                   ],
                   severity: .fatal, category: .firmware,
                   patterns: ["is not the file Apple signed", "doesn't match Apple's build manifest"]),
        KnownIssue(id: "fw.verify",
                   title: "The installed software failed verification",
                   explanation: "Data got corrupted on the way to the HomePod. This is usually a flaky USB connection or cable.",
                   suggestions: [reseat, "Try a different USB cable or port (avoid unpowered hubs).", "Try again."],
                   severity: .fatal, category: .connection,
                   patterns: ["Status: Verification Error"]),

        KnownIssue(id: "fw.mixedBuild",
                   title: "These boot files come from different builds",
                   explanation: "A HomePod's boot ROM remembers the signing manifest of the first boot file it checks and makes every later stage match it. Files from two different builds (or signed with two different tickets) are rejected by the hardware itself, before any software can report an error — the HomePod just looks dead. Nothing was written.",
                   suggestions: [
                    "Use one complete set from one build: the boot loaders, device tree, kernel and SEP firmware all have to come from the same firmware.",
                    "Download the recommended firmware in the Firmware tab and use that, rather than a hand-assembled .ipsw.",
                    "If you built this .ipsw yourself, build it again from a single OTA.",
                   ],
                   severity: .fatal, category: .firmware,
                   // No log patterns on purpose: the hardware rejects a mixed set
                   // silently, so there is nothing to match. BootSetConsistency
                   // raises this issue from its preflight instead.
                   patterns: []),

        // ---- Transient ------------------------------------------------------
        KnownIssue(id: "transient.nitrogen",
                   title: "Nitrogen firmware flash failed",
                   explanation: "The restore couldn't update the amplifier controller (Nitrogen). Once is often a hiccup that goes away on a second try. The same HomePod failing here again is hardware: the logic board can't talk to the amplifier.",
                   suggestions: [
                    reseat,
                    "Start the restore again from the beginning.",
                    "If it fails here again: open the HomePod and check the main ribbon cable between the logic board and the amplifier for torn traces or a half-seated connector (a partly torn ribbon caused exactly this on a bench pod). Then suspect the amplifier board.",
                   ],
                   severity: .fatal, category: .transient,
                   patterns: ["failure when attempting to flash the nitrogen firmware"]),

        // ---- Hardware ---------------------------------------------------------
        KnownIssue(id: "hw.nand",
                   title: "Possible storage (NAND) failure",
                   explanation: "The HomePod's storage chip didn't respond. This usually means the NAND has failed or is badly degraded.",
                   suggestions: [
                    "Try once more after restarting your Mac to rule out a fluke.",
                    "Open the Health Check tab to see what this HomePod can still do — diagnostics, SSH, and Linux may still work.",
                    "If it happens again, the HomePod needs a board-level repair — Nic's Fix can help.",
                   ],
                   severity: .fatal, category: .hardwareNAND,
                   patterns: ["Waiting on NAND", "Timeout waiting for NVRAM Service", "Status: Disk Failure", "Status: Failed to mount filesystems",
                              "NAND_UNC", "GEB detected failure"]),
        KnownIssue(id: "nand.unformatted",
                   title: "Storage reports that it isn't formatted",
                   explanation: "Expected on a blank or newly fitted storage chip, and early in an erase restore, before the restore formats it. It is only a problem if the restore then fails at the storage steps.",
                   suggestions: ["Let the restore continue.", "If it then fails with a disk or mount error, see the storage failure entry."],
                   severity: .warning, category: .informational,
                   patterns: ["kIOReturnUnformattedMedia"]),
        KnownIssue(id: "restore.fdr",
                   title: "Couldn't recover the factory data (FDR)",
                   explanation: "The restore asks Apple's servers, through this Mac, for the factory data that belongs to this HomePod's identity. It didn't get it. Not yet seen on a HomePod at the bench, so the causes below are the general ones.",
                   suggestions: [
                    "Check that this Mac is online and not behind a filter that blocks Apple's servers, then try again.",
                    "If the storage chip was replaced or the HomePod's identity (SysCfg) is blank or doesn't match the board, that is the likely cause: see the SysCfg tools.",
                   ],
                   severity: .fatal, category: .hardwareOther,
                   patterns: ["Failed to recover FDR data"]),
        KnownIssue(id: "restore.unhandledStatus",
                   title: "The HomePod reported a status the restore tool has no name for",
                   explanation: "The number comes from Apple's restore software on the HomePod. idevicerestore only names a handful (6 disk failure, 14 fail, 27 mount, 50 and 51 SEP firmware, 53 factory data). The device's own log above this line usually says what failed.",
                   suggestions: ["Read the lines just above for the step that failed.", "Save the log with Export Support Report before retrying."],
                   severity: .warning, category: .informational,
                   patterns: ["Unhandled status message"]),
        KnownIssue(id: "hw.soc",
                   title: "The HomePod didn't start the restore software",
                   explanation: "The HomePod accepted the first stage but never came back. This can be a bad USB connection, but if it keeps happening it points to an A8 processor (SoC) failure.",
                   suggestions: [
                    "Check that the HomePod is right side up. Upside down it goes back to DFU at every restart, so it never comes back in recovery mode.",
                    "If this HomePod was set to always start in DFU (Nicotine's startup setting), turn that off first: it has the same effect.",
                    reseat,
                    "Restart your Mac and try again.",
                    "If it keeps failing at the same spot with all of that ruled out, the logic board likely needs repair.",
                   ],
                   severity: .fatal, category: .hardwareSoC,
                   patterns: ["Possibly invalid iBEC", "Possibly invalid iBSS", "Device failed to enter restore mode", "did not reconnect in recovery mode"]),
        KnownIssue(id: "hw.sep",
                   title: "Secure Enclave firmware failed to load",
                   explanation: "The HomePod's security chip (SEP) rejected its firmware. If this happens every time, the SEP is dead — normal HomePod software can't be installed, but diagnostics, SSH, and Linux still work.",
                   suggestions: [
                    "Try the restore one more time to rule out a fluke.",
                    "If it keeps failing: open the Health Check tab to see what this HomePod can still do.",
                    "Boot Factory DIAGS or an SSH ramdisk for diagnostics.",
                   ],
                   severity: .fatal, category: .hardwareOther,
                   // Not "load_sep_os": that is a restore checkpoint every restore logs when it
                   // starts and again when it completes. BoardHealth looks at whether it completed.
                   patterns: ["Failed to load SEP Firmware", "SEP ROM boot panic"]),

        // ---- Connection --------------------------------------------------------
        KnownIssue(id: "conn.pwn",
                   title: "Couldn't unlock the HomePod",
                   explanation: "The HomePod didn't respond to the unlock step. Most of the time this is the adapter or cable; occasionally it's a hardware fault.",
                   suggestions: [
                    "Make sure the adapter sits flat on the port (clean off old adhesive).",
                    "Put it in DFU mode again: adapter and USB connected, upside down, then power. Once it shows up in DFU mode, turn it right-side up and start again.",
                    "Connect USB first, then power. Order matters.",
                    "Try a different USB port directly on your Mac (no hubs) and a different cable.",
                    "Restart your Mac and try again.",
                   ],
                   severity: .fatal, category: .connection,
                   patterns: ["gaster: pwn failed", "Unable to pwn", "No device found"]),
        KnownIssue(id: "conn.lost",
                   title: "The HomePod disconnected",
                   explanation: "USB connection to the HomePod was lost during the restore.",
                   suggestions: [reseat, "Don't touch the HomePod, adapter or cable while restoring.", "Try again."],
                   severity: .fatal, category: .connection,
                   patterns: ["Device disconnected", "Unable to connect to device", "Unable to open device", "ERROR: Unable to discover device mode"]),

        // ---- Mac -------------------------------------------------------------
        KnownIssue(id: "mac.usbmuxd",
                   title: "Your Mac's device service isn't responding",
                   explanation: "macOS talks to the HomePod through a background service (usbmuxd).",
                   suggestions: ["Restart your Mac, then try again."],
                   severity: .warning, category: .mac,
                   patterns: ["make sure that usbmuxd is running"]),
        KnownIssue(id: "mac.irecvinit",
                   title: "idevicerestore build error (irecv_init)",
                   explanation: "A compile error from building idevicerestore with newer libirecovery.",
                   suggestions: ["Open Setup → Install / Repair tools. The installer applies the fix from the guide automatically."],
                   severity: .fatal, category: .mac,
                   patterns: ["irecv_init"]),
    ]

    /// Every issue whose pattern appears in `line`.
    public static func matches(in line: String) -> [KnownIssue] {
        all.filter { issue in issue.patterns.contains { line.range(of: $0, options: .caseInsensitive) != nil } }
    }

    public static func issue(id: String) -> KnownIssue? { all.first { $0.id == id } }
}
