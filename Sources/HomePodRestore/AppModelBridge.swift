import Foundation
import HomePodRestoreCore

/// Network bridge to a HomePod on the USB cable, so a pod booted into the Nicotine test payload
/// can push its own bench-test report to the repair portal. The work is done by
/// `scripts/setup-network.sh` (bundled by `scripts/build-app.sh`) behind macOS's administrator
/// prompt; the logic and its tests are `NetworkBridge` in the Core.
extension AppModel {
    /// The script inside the app. nil in a build that predates it.
    var networkBridgeScript: URL? { Bundle.main.url(forResource: "setup-network", withExtension: "sh") }
    var hasNetworkBridgeScript: Bool { networkBridgeScript != nil }

    /// Is sharing on, what does the pod say about its bench test, and is
    /// `~/.config/homepod-hospital/portal.env` usable? Needs no privileges.
    func refreshNetworkBridge() {
        Task { [weak self] in
            let forwarding = await AppModel.runBridgeTool("/usr/sbin/sysctl", ["-n", "net.inet.ip.forwarding"])
            let on = NetworkBridge.looksActive(
                stateFileExists: FileManager.default.fileExists(atPath: NetworkBridge.stateFile.path),
                forwarding: forwarding.output)
            let pod = await AppModel.runBridgeTool("/usr/bin/curl", PodSelfTestStatus.curlArguments())
            let test = PodSelfTestStatus.parse(Data(pod.output.utf8))
            let portal = (NetworkBridge.PortalSettings.load() ?? NetworkBridge.PortalSettings(url: "", hasToken: false)).problem
            await MainActor.run {
                guard var st = self?.nicotine else { return }
                st.bridgeOn = on
                st.podSelfTest = test
                st.bridgePortalProblem = portal
                self?.nicotine = st
            }
        }
    }

    /// Start or stop sharing this Mac's network with the pod. macOS asks for an administrator
    /// password: the script loads a firewall (NAT) rule and switches IP forwarding.
    func setNetworkBridge(_ on: Bool) {
        guard nicotine.bridgeBusy == nil else { return }
        guard let script = networkBridgeScript else {
            nicotine.bridgeFailed = true
            nicotine.bridgeMessage = "This build of the app has no network script. Rebuild it with scripts/build-app.sh."
            return
        }
        let bridge = NetworkBridge(script: script, portalOnly: nicotine.bridgePortalOnly)
        let action: NetworkBridge.Action = on ? .start : .stop
        nicotine.bridgeBusy = on ? "Starting…" : "Stopping…"
        nicotine.bridgeMessage = nil
        nicotine.bridgeFailed = false
        appendNicotineLog(on ? "Sharing this Mac's network with the HomePod\(bridge.portalOnly ? " (repair portal only)" : "")."
                             : "Stopping the network share to the HomePod.")
        Task { [weak self] in
            let result = await AppModel.runBridgeTool("/usr/bin/osascript", ["-e", bridge.appleScript(for: action)])
            let outcome = NetworkBridge.outcome(of: action, output: result.output, exitCode: result.status)
            await MainActor.run {
                guard var st = self?.nicotine else { return }
                st.bridgeBusy = nil
                st.bridgeFailed = !outcome.ok
                st.bridgeMessage = outcome.message
                if outcome.ok { st.bridgeOn = on }
                self?.nicotine = st
                self?.appendNicotineLog(outcome.ok ? outcome.message : "Network share: \(outcome.message)")
                self?.refreshNetworkBridge()
            }
        }
    }

    /// Run a short command and collect what it printed (stdout and stderr together).
    static func runBridgeTool(_ path: String, _ arguments: [String]) async -> (status: Int32, output: String) {
        await withCheckedContinuation { continuation in
            DispatchQueue.global(qos: .userInitiated).async {
                let process = Process()
                process.executableURL = URL(fileURLWithPath: path)
                process.arguments = arguments
                let pipe = Pipe()
                process.standardOutput = pipe
                process.standardError = pipe
                do { try process.run() } catch {
                    continuation.resume(returning: (-1, error.localizedDescription))
                    return
                }
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                process.waitUntilExit()
                continuation.resume(returning: (process.terminationStatus, String(data: data, encoding: .utf8) ?? ""))
            }
        }
    }
}
