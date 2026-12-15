import AppKit
@preconcurrency import ApplicationServices

struct MenuBarApp: Identifiable, Equatable {
    let id: String
    let name: String
    let allowed: Bool
    let url: URL
    let running: Bool
    let positions: [Position]
}

enum MenuBarBackendError: Error {
    case appUnavailable
}

@MainActor
protocol MenuBarBackend {
    var authorized: Bool { get }
    func scan(includePositions: Bool) async throws -> [MenuBarApp]
    func setAllowed(_ allowed: Bool, for id: String) async throws
}

@MainActor
enum MenuBarInventory {
    static func isOrdinary(id: String, url: URL) -> Bool {
        let identifier = id.lowercased()
        let resolved = url.resolvingSymlinksInPath().standardizedFileURL
        return !identifier.hasPrefix("com.apple.") && identifier != Bundle.main.bundleIdentifier?.lowercased() &&
            !["/System/", "/usr/", "/Library/Apple/"].contains(where: resolved.path.hasPrefix) &&
            !resolved.pathComponents.contains(where: { $0 == ".Trash" || $0 == ".Trashes" }) &&
            resolved.pathExtension == "app"
    }

    static func isInstalled(id: String, url: URL) -> Bool {
        isOrdinary(id: id, url: url) && FileManager.default.fileExists(atPath: url.path) &&
            Bundle(url: url)?.bundleIdentifier == id
    }

    private static func hasReadAccess(to id: String) -> Bool {
        if #available(macOS 27.3, *) {
            let options = [kAXTrustedCheckOptionTargetBundleIdentifier as String: id]
            return AXIsProcessTrustedWithOptions(options as CFDictionary)
        }
        return AXIsProcessTrusted()
    }

    static func positions(for app: NSRunningApplication?) -> [Position] {
        guard let app, let id = app.bundleIdentifier, hasReadAccess(to: id) else { return [] }
        let application = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(application, 0.05)
        guard let value = AX.value(application, "AXExtrasMenuBar"),
              CFGetTypeID(value) == AXUIElementGetTypeID() else { return [] }
        let element = unsafeDowncast(value, to: AXUIElement.self)
        return AX.children(element).compactMap { item in
            guard let value = AX.value(item, "AXPosition"), CFGetTypeID(value) == AXValueGetTypeID() else { return nil }
            var point = CGPoint.zero
            guard AXValueGetValue(unsafeDowncast(value, to: AXValue.self), .cgPoint, &point),
                  point.x.isFinite, point.y.isFinite else { return nil }
            var display: CGDirectDisplayID = 0
            var count: UInt32 = 0
            CGGetDisplaysWithPoint(point, 1, &display, &count)
            guard count > 0 else { return nil }
            return Position(display: display, x: point.x, y: point.y)
        }
    }
}

@MainActor
private enum AX {
    static func value(_ element: AXUIElement, _ attribute: String) -> CFTypeRef? {
        var result: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, attribute as CFString, &result) == .success else { return nil }
        return result
    }
    static func children(_ element: AXUIElement) -> [AXUIElement] {
        value(element, "AXChildren") as? [AXUIElement] ?? []
    }
}
