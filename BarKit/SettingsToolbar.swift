import AppKit

@MainActor
final class SettingsToolbar: NSObject, NSToolbarDelegate {
    private static let sections = NSToolbarItem.Identifier("BarKit.Settings.Sections")
    private static let guide = NSToolbarItem.Identifier("BarKit.Settings.Guide")

    private weak var controller: AppController?
    private let control = NSSegmentedControl()

    init(controller: AppController) {
        self.controller = controller
        super.init()

        let pages = SettingsView.Page.allCases
        control.segmentCount = pages.count
        control.trackingMode = .selectOne
        control.segmentStyle = .automatic
        control.controlSize = .large
        control.setAccessibilityLabel(tr("Settings sections", "Einstellungsbereiche"))
        for (index, page) in pages.enumerated() {
            control.setLabel(page.title, forSegment: index)
            let image = NSImage(systemSymbolName: page.symbol, accessibilityDescription: nil)?
                .withSymbolConfiguration(.init(pointSize: 13, weight: .medium))
            control.setImage(image, forSegment: index)
            control.setToolTip(page.title, forSegment: index)
        }
        control.target = self
        control.action = #selector(selectPage)
        syncSelection()
    }

    func makeToolbar() -> NSToolbar {
        let toolbar = NSToolbar(identifier: "BarKit.Settings")
        toolbar.displayMode = .iconOnly
        toolbar.delegate = self
        toolbar.centeredItemIdentifiers = [Self.sections]
        return toolbar
    }

    func syncSelection() {
        guard let controller,
              let index = SettingsView.Page.allCases.firstIndex(of: controller.settingsPage),
              control.selectedSegment != index else { return }
        control.selectedSegment = index
    }

    @objc private func selectPage() {
        let pages = SettingsView.Page.allCases
        guard pages.indices.contains(control.selectedSegment) else { return }
        controller?.settingsPage = pages[control.selectedSegment]
    }

    func toolbarDefaultItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        [Self.sections, .flexibleSpace, Self.guide]
    }

    func toolbarAllowedItemIdentifiers(_ toolbar: NSToolbar) -> [NSToolbarItem.Identifier] {
        toolbarDefaultItemIdentifiers(toolbar)
    }

    func toolbar(
        _ toolbar: NSToolbar, itemForItemIdentifier identifier: NSToolbarItem.Identifier,
        willBeInsertedIntoToolbar flag: Bool
    ) -> NSToolbarItem? {
        let item = NSToolbarItem(itemIdentifier: identifier)
        switch identifier {
        case Self.sections:
            item.label = tr("Settings sections", "Einstellungsbereiche")
            item.view = control
        case Self.guide:
            item.label = tr("Introduction", "Einführung")
            item.toolTip = tr("Open Introduction", "Einführung öffnen")
            item.image = NSImage(systemSymbolName: "questionmark", accessibilityDescription: tr("Open Introduction", "Einführung öffnen"))
            item.target = controller
            item.action = #selector(AppController.showTour)
        default:
            return nil
        }
        return item
    }
}
