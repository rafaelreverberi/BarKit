import AppKit
import Darwin

@MainActor
final class MenuBarConnection {
    private struct ProcessStamp: Equatable {
        let pid: pid_t
        let start: TimeInterval
    }

    private static let agentID = "com.apple.MenuBarAgent"
    private static let agentPath = "/System/Library/CoreServices/MenuBarAgent.app/Contents/MacOS/MenuBarAgent"
    private var attemptedRecovery: ProcessStamp?

    enum Failure: AppLocalizedError {
        case agentUnavailable, couldNotSignal, replacementUnavailable

        var message: AppText {
            switch self {
            case .agentUnavailable: AppText("The macOS menu bar process is unavailable.", "Der macOS-Menüleistenprozess ist derzeit nicht erreichbar.")
            case .couldNotSignal: AppText("macOS refused to reload the menu bar.", "macOS hat das Neuladen der Menüleiste abgelehnt.")
            case .replacementUnavailable: AppText("macOS has not restarted the menu bar yet.", "macOS hat die Menüleiste noch nicht neu gestartet.")
            }
        }
    }

    nonisolated static func needsReload(agentStartedAt: TimeInterval?, preferencesStartedAt: TimeInterval?) -> Bool {
        guard let agentStartedAt, let preferencesStartedAt else { return false }
        return preferencesStartedAt > agentStartedAt
    }

    func synchronize(force: Bool) async throws -> Bool {
        guard let agentPID = Self.agentPID else {
            if force { throw Failure.agentUnavailable }
            return false
        }
        let processes = Self.processes()
        guard let agent = processes.first(where: { $0.pid == agentPID && $0.name == "MenuBarAgent" })?.stamp else {
            if force { throw Failure.agentUnavailable }
            return false
        }

        // A restarted session preferences daemon can leave the older agent's observer disconnected.
        if !force {
            let preferences = processes.filter { $0.name == "cfprefsd" }
            guard preferences.count == 1,
                  Self.needsReload(agentStartedAt: agent.start, preferencesStartedAt: preferences.first?.stamp.start),
                  attemptedRecovery != agent else { return false }
        }
        attemptedRecovery = agent

        guard Self.agentPID == agent.pid else { return false }
        guard kill(agent.pid, SIGTERM) == 0 else { throw Failure.couldNotSignal }
        for _ in 0..<30 {
            try await Task.sleep(for: .milliseconds(100))
            if let replacement = Self.agentPID, replacement != agent.pid { return true }
        }
        throw Failure.replacementUnavailable
    }

    private static var agentPID: pid_t? {
        NSRunningApplication.runningApplications(withBundleIdentifier: agentID)
            .first { $0.executableURL?.path == agentPath }?.processIdentifier
    }

    private static func processes() -> [(name: String, pid: pid_t, stamp: ProcessStamp)] {
        var query = [CTL_KERN, KERN_PROC, KERN_PROC_UID, Int32(getuid())]
        var byteCount = 0
        guard sysctl(&query, UInt32(query.count), nil, &byteCount, nil, 0) == 0 else { return [] }
        let stride = MemoryLayout<kinfo_proc>.stride
        var records = [kinfo_proc](repeating: kinfo_proc(), count: byteCount / stride + 32)
        let result = records.withUnsafeMutableBytes { buffer in
            byteCount = buffer.count
            return sysctl(&query, UInt32(query.count), buffer.baseAddress, &byteCount, nil, 0)
        }
        guard result == 0 else { return [] }
        return records.prefix(byteCount / stride).compactMap { record in
            let process = record.kp_proc
            let name = withUnsafeBytes(of: process.p_comm) {
                String(decoding: $0.prefix(while: { $0 != 0 }), as: UTF8.self)
            }
            guard name == "cfprefsd" || name == "MenuBarAgent" else { return nil }
            let start = Double(process.p_starttime.tv_sec) + Double(process.p_starttime.tv_usec) / 1_000_000
            return (name, process.p_pid, ProcessStamp(pid: process.p_pid, start: start))
        }
    }
}
