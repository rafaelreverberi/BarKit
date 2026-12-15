import AppKit

/// Observes interaction only while the user has revealed the menu bar group in Smart mode.
@MainActor
final class SmartAutoHideMonitor {
    var onLeave: (() -> Void)?

    private let clock = ContinuousClock()
    private var mouseMonitors: [Any] = []
    private var workspaceObservers: [NSObjectProtocol] = []
    private var pendingDismissal: Task<Void, Never>?
    private var originalWindows: Set<CGWindowID> = []
    private var originalFrontWindow: CGWindowID?
    private var lastMenuInteraction: ContinuousClock.Instant?

    private struct Window {
        let number: CGWindowID
        let owner: pid_t
        let layer: Int32
        let frame: CGRect
    }

    func start() {
        guard mouseMonitors.isEmpty else { return }
        let initialWindows = Self.windows()
        originalWindows = Set(initialWindows.map(\.number))
        let frontApp = NSWorkspace.shared.frontmostApplication?.processIdentifier
        originalFrontWindow = initialWindows.first {
            $0.owner == frontApp && $0.layer == CGWindowLevelForKey(.normalWindow)
        }?.number
        let clicks: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown]
        if let monitor = NSEvent.addGlobalMonitorForEvents(matching: clicks, handler: { [weak self] event in
            let point = event.cgEvent?.location
            MainActor.assumeIsolated { if let point { self?.handleClick(at: point) } }
        }) {
            mouseMonitors.append(monitor)
        }
        if let monitor = NSEvent.addLocalMonitorForEvents(matching: clicks, handler: { [weak self] event in
            if let point = event.cgEvent?.location { self?.handleClick(at: point) }
            return event
        }) {
            mouseMonitors.append(monitor)
        }

        let center = NSWorkspace.shared.notificationCenter
        workspaceObservers.append(center.addObserver(forName: NSWorkspace.didActivateApplicationNotification,
            object: nil, queue: .main) { [weak self] note in
            guard let application = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication else { return }
            let pid = application.processIdentifier
            MainActor.assumeIsolated { self?.handleActivation(of: pid) }
        })
        workspaceObservers.append(center.addObserver(forName: NSWorkspace.activeSpaceDidChangeNotification,
            object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.scheduleDismissal() }
        })
    }

    func stop() {
        pendingDismissal?.cancel()
        pendingDismissal = nil
        for monitor in mouseMonitors { NSEvent.removeMonitor(monitor) }
        mouseMonitors.removeAll()
        for observer in workspaceObservers { NSWorkspace.shared.notificationCenter.removeObserver(observer) }
        workspaceObservers.removeAll()
        originalWindows.removeAll()
        originalFrontWindow = nil
        lastMenuInteraction = nil
    }

    private func handleClick(at point: CGPoint) {
        guard !workspaceObservers.isEmpty else { return }
        let bars = Self.menuBarFrames()
        if bars.contains(where: { $0.contains(point) }) {
            noteMenuInteraction()
            return
        }
        let interactingWithMenu = lastMenuInteraction != nil
        let hit = Self.windows().first {
            $0.frame.contains(point) && ($0.layer == CGWindowLevelForKey(.normalWindow) ||
                (interactingWithMenu && isMenuPanel($0, bars: bars)))
        }
        if let hit {
            if interactingWithMenu, isMenuPanel(hit, bars: bars) {
                noteMenuInteraction()
                return
            }
            if !interactingWithMenu, hit.number == originalFrontWindow { return }
        }
        scheduleDismissal()
    }

    private func noteMenuInteraction() {
        pendingDismissal?.cancel()
        lastMenuInteraction = clock.now
    }

    private func handleActivation(of pid: pid_t) {
        let cameFromMenu = lastMenuInteraction.map { $0.duration(to: clock.now) < .milliseconds(500) } ?? false
        scheduleDismissal(preservingMenusOf: cameFromMenu ? pid : nil)
    }

    private func scheduleDismissal(preservingMenusOf owner: pid_t? = nil) {
        guard !workspaceObservers.isEmpty else { return }
        pendingDismissal?.cancel()
        pendingDismissal = Task { [weak self] in
            // Let the click or activation finish before changing any status items.
            do { try await Task.sleep(for: .milliseconds(180)) } catch { return }
            guard let self, !Task.isCancelled else { return }
            if let owner {
                let bars = Self.menuBarFrames()
                if Self.windows().contains(where: { $0.owner == owner && self.isMenuPanel($0, bars: bars) }) {
                    return
                }
            }
            self.onLeave?()
        }
    }

    private func isMenuPanel(_ window: Window, bars: [CGRect]) -> Bool {
        guard window.frame.width > 30, window.frame.height > 24 else { return false }
        if window.layer == CGWindowLevelForKey(.popUpMenuWindow) ||
            window.layer == CGWindowLevelForKey(.tornOffMenuWindow) { return true }

        // Some status items open small ordinary or floating windows instead of menus.
        guard !originalWindows.contains(window.number), window.frame.width <= 640, window.frame.height <= 760,
              window.layer >= CGWindowLevelForKey(.normalWindow),
              window.layer < CGWindowLevelForKey(.screenSaverWindow) else { return false }
        return bars.contains {
            window.frame.maxX > $0.minX && window.frame.minX < $0.maxX &&
                window.frame.minY >= $0.minY && window.frame.minY <= $0.maxY + 34
        }
    }

    private static func menuBarFrames() -> [CGRect] {
        let thickness = NSStatusBar.system.thickness
        return NSScreen.screens.compactMap { screen in
            let key = NSDeviceDescriptionKey("NSScreenNumber")
            guard let number = screen.deviceDescription[key] as? NSNumber else { return nil }
            let bounds = CGDisplayBounds(number.uint32Value)
            let height = max(thickness, screen.frame.maxY - screen.visibleFrame.maxY)
            return CGRect(x: bounds.minX, y: bounds.minY, width: bounds.width, height: height)
        }
    }

    private static func windows() -> [Window] {
        let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
            as? [[String: Any]] ?? []
        return list.compactMap { item in
            guard let number = item[kCGWindowNumber as String] as? NSNumber,
                  let owner = item[kCGWindowOwnerPID as String] as? NSNumber,
                  let layer = item[kCGWindowLayer as String] as? NSNumber,
                  let bounds = item[kCGWindowBounds as String] as? [String: Any],
                  let frame = CGRect(dictionaryRepresentation: bounds as CFDictionary),
                  (item[kCGWindowAlpha as String] as? NSNumber)?.doubleValue != 0 else { return nil }
            return Window(number: number.uint32Value, owner: owner.int32Value, layer: layer.int32Value, frame: frame)
        }
    }
}
