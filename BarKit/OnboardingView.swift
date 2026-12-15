import AppKit
import SwiftUI

enum OnboardingPage: Int, CaseIterable {
    case welcome, access, practice, ready

    var title: String {
        switch self {
        case .welcome: "Platz für das Wesentliche."
        case .access: "Zugriff auf die Menüleiste"
        case .practice: "Probier den Pfeil aus."
        case .ready: "Alles an seinem Platz."
        }
    }

    var detail: String {
        switch self {
        case .welcome: "Bestimme, welche Apps du in der Menüleiste siehst und welche du bei Bedarf einblendest."
        case .access: "BarKit braucht den Ordner «Preferences» von Control Center, um die Sichtbarkeit deiner Menüleisten-Apps zu ändern. Die Einstellungen bleiben auf diesem Mac."
        case .practice: "Ein Klick blendet Beispielsymbole ein oder aus. Ein Rechtsklick oder ⌃-Klick öffnet das Menü."
        case .ready: "Wähle in den Einstellungen für jede App, wann ihr Symbol in der Menüleiste erscheint."
        }
    }
}

struct OnboardingView: View {
    let controller: AppController
    let page: OnboardingPage
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var completing = false
    @State private var shortcutMonitor: Any?

    private var engine: MenuBarEngine { controller.engine }
    private var shortcut: Shortcut { ShortcutAction.toggle.binding(in: engine.configuration.preferences.shortcuts) }
    private var usesMotion: Bool { engine.configuration.preferences.animations && !reduceMotion }
    private var animation: Animation? { usesMotion ? .smooth(duration: 0.30) : nil }

    var body: some View {
        ZStack {
            VStack(spacing: 10) {
                header
                ScrollView {
                    VStack(spacing: 18) {
                        OnboardingArtwork(controller: controller, page: page)
                        introduction
                        pageAction
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 9)
                    .id(page)
                    .transition(.opacity.combined(with: .offset(y: usesMotion ? 7 : 0)))
                }
                .scrollIndicators(.hidden)
                .defaultScrollAnchor(.center, for: .alignment)
                footer
            }
            .padding(.horizontal, 34)
            .padding(.top, 6)
            .padding(.bottom, 23)
            .opacity(completing ? 0 : 1)
            .scaleEffect(completing ? 0.98 : 1)
            .allowsHitTesting(!completing)
            .accessibilityHidden(completing)

            if completing {
                OnboardingFinish()
                    .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            GeometryReader { proxy in
                Image("ProBlack")
                    .resizable()
                    .scaledToFill()
                    .frame(width: proxy.size.width, height: proxy.size.height)
                    .clipped()
                    .overlay {
                        LinearGradient(stops: [
                            .init(color: .black.opacity(0.22), location: 0),
                            .init(color: .black.opacity(0.05), location: 0.30),
                            .init(color: .black.opacity(0.38), location: 1)
                        ], startPoint: .top, endPoint: .bottom)
                    }
            }
            .ignoresSafeArea()
            .accessibilityHidden(true)
        }
        .environment(\.colorScheme, .dark)
        .animation(animation, value: page)
        .task(id: completing) {
            guard completing else { return }
            do { try await Task.sleep(for: .milliseconds(1150)) }
            catch { return }
            withAnimation(.easeInOut(duration: 0.28)) { controller.dismissTour(completed: true) }
        }
        .onAppear(perform: syncShortcutMonitor)
        .onChange(of: page) { _, _ in syncShortcutMonitor() }
        .onDisappear(perform: stopShortcutMonitor)
    }

    private var header: some View {
        HStack(spacing: 5) {
            Image("BrandMark").resizable().scaledToFit().frame(width: 34, height: 34)
                .accessibilityHidden(true)
            Text("BarKit").font(.system(size: 15, weight: .semibold))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var introduction: some View {
        VStack(spacing: 8) {
            Text(page.title)
                .font(.system(size: 38, weight: .semibold))
                .tracking(-1.6)
                .accessibilityAddTraits(.isHeader)

            Text(page.detail)
                .font(.system(size: 15))
                .foregroundStyle(.white.opacity(0.79))
                .lineSpacing(2)
                .frame(maxWidth: 440)
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .shadow(color: .black.opacity(0.72), radius: 6, y: 1)
    }

    @ViewBuilder private var pageAction: some View {
        switch page {
        case .welcome:
            EmptyView()
        case .access:
            accessControls
        case .practice:
            HStack(spacing: 8) {
                Image(systemName: controller.testedPreview ? "checkmark.circle.fill" : "keyboard")
                    .foregroundStyle(controller.testedPreview ? Color.green : .secondary)
                    .accessibilityHidden(true)
                Text(controller.testedPreview ? "Vorschau ausprobiert" : "Alternativ mit")
                Text(shortcut.title)
                    .font(.system(.caption, design: .monospaced, weight: .medium))
                    .padding(.horizontal, 7).padding(.vertical, 5)
                    .glassEffect(.clear, in: .rect(cornerRadius: 6))
                    .accessibilityLabel("Tastenkombination: \(shortcut.title)")
            }
            .font(.callout)
            .foregroundStyle(.white.opacity(0.82))
        case .ready:
            if engine.configuration.preferences.menuItemStyle != .arrow {
                Button("Menüleistenpfeil anzeigen", systemImage: "chevron.backward") {
                    engine.updatePreferences { $0.menuItemStyle = .arrow }
                }
                .buttonStyle(.glass(.clear))
                .disabled(!engine.storageReady)
            } else {
                Label("Menüleistenpfeil aktiv", systemImage: "checkmark.circle.fill")
                    .font(.callout)
                    .foregroundStyle(.white.opacity(0.82))
            }
        }
    }

    private var accessControls: some View {
        VStack(spacing: 8) {
            if engine.trusted {
                Label("Ordnerzugriff erteilt", systemImage: "checkmark.circle.fill")
                    .foregroundStyle(Color(red: 0.59, green: 0.91, blue: 0.73))
                    .font(.callout.weight(.medium))
            } else {
                Text("Wähle «Preferences» und klicke auf «Ordner freigeben».")
                    .font(.callout)
                    .foregroundStyle(.white.opacity(0.79))
            }

            Button(action: controller.openAccessSettings) {
                Label(engine.trusted ? "Ordner erneut auswählen …" : "Ordner auswählen …", systemImage: "folder")
                    .foregroundStyle(.white)
            }
            .buttonStyle(.glass(.clear))
            .buttonBorderShape(.capsule)
            .controlSize(.large)

            if let error = controller.accessError {
                Label(error, systemImage: "exclamationmark.circle")
                    .font(.callout)
                    .foregroundStyle(.orange)
                    .multilineTextAlignment(.center)
                    .textSelection(.enabled)
            }
        }
    }

    private var footer: some View {
        ZStack {
            HStack(spacing: 6) {
                ForEach(OnboardingPage.allCases, id: \.rawValue) { step in
                    Capsule()
                        .fill(.white.opacity(step == page ? 0.94 : 0.32))
                        .frame(width: step == page ? 18 : 5, height: 5)
                }
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Schritt \(page.rawValue + 1) von \(OnboardingPage.allCases.count)")

            GlassEffectContainer(spacing: 10) {
                HStack {
                    if let previous = OnboardingPage(rawValue: page.rawValue - 1) {
                        Button {
                            controller.setTourPage(previous)
                        } label: {
                            Label("Zurück", systemImage: "chevron.left")
                                .labelStyle(.iconOnly)
                                .foregroundStyle(.white)
                        }
                        .buttonStyle(.glass(.clear))
                        .buttonBorderShape(.circle)
                        .help("Zurück")
                    }

                    Spacer()
                    Button(action: advance) {
                        HStack(spacing: 9) {
                            Text(continueTitle)
                            Image(systemName: page == .ready ? "checkmark" : "arrow.right")
                                .accessibilityHidden(true)
                        }
                        .fontWeight(.semibold)
                        .foregroundStyle(.white)
                        .padding(.horizontal, 9)
                    }
                    .buttonStyle(.glass(.clear))
                    .buttonBorderShape(.capsule)
                    .keyboardShortcut(.defaultAction)
                }
                .controlSize(.extraLarge)
            }
        }
    }

    private var continueTitle: String {
        switch page {
        case .welcome: "Loslegen"
        case .access: engine.trusted ? "Weiter" : "Ohne Freigabe weiter"
        case .practice: "Weiter"
        case .ready: "Zu den Einstellungen"
        }
    }

    private func advance() {
        if let next = OnboardingPage(rawValue: page.rawValue + 1) {
            controller.setTourPage(next)
        } else if usesMotion {
            withAnimation(.easeInOut(duration: 0.34)) { completing = true }
        } else {
            controller.dismissTour(completed: true)
        }
    }

    private func syncShortcutMonitor() {
        stopShortcutMonitor()
        guard page == .practice else { return }
        shortcutMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard controller.isPracticingShortcut,
                  let pressed = HotkeyManager.shortcut(for: event),
                  pressed.conflicts(with: shortcut) else { return event }
            if !event.isARepeat { controller.togglePreview() }
            return nil
        }
    }

    private func stopShortcutMonitor() {
        if let shortcutMonitor { NSEvent.removeMonitor(shortcutMonitor) }
        shortcutMonitor = nil
    }
}

private struct OnboardingFinish: View {
    @State private var expanded = false

    var body: some View {
        VStack(spacing: 24) {
            ZStack {
                Circle()
                    .strokeBorder(.white.opacity(expanded ? 0 : 0.7), lineWidth: 1)
                    .frame(width: 106, height: 106)
                    .scaleEffect(expanded ? 2.05 : 0.8)
                Circle()
                    .strokeBorder(.white.opacity(expanded ? 0 : 0.53), lineWidth: 1)
                    .frame(width: 106, height: 106)
                    .scaleEffect(expanded ? 1.62 : 0.8)
                Image(systemName: "checkmark")
                    .font(.system(size: 40, weight: .medium))
                    .frame(width: 106, height: 106)
                    .glassEffect(.clear, in: .circle)
                    .scaleEffect(expanded ? 1 : 0.8)
            }
            .accessibilityHidden(true)
            Text("Bereit.")
                .font(.system(size: 34, weight: .semibold))
        }
        .onAppear {
            withAnimation(.easeOut(duration: 0.86)) { expanded = true }
        }
    }
}
