import AppKit
import SwiftUI

enum OnboardingPage: Int, CaseIterable {
    case welcome, access, practice, ready

    var title: String {
        switch self {
        case .welcome: tr("Room for what matters.", "Platz für das Wesentliche.")
        case .access: tr("Access your menu bar", "Zugriff auf die Menüleiste")
        case .practice: tr("Try the arrow.", "Probier den Pfeil aus.")
        case .ready: tr("Everything in its place.", "Alles an seinem Platz.")
        }
    }

    var detail: String {
        switch self {
        case .welcome: tr("Choose which apps appear in your menu bar and which you reveal when you need them.", "Bestimme, welche Apps du in der Menüleiste siehst und welche du bei Bedarf einblendest.")
        case .access: tr("BarKit needs access to the Control Center Preferences folder to change menu bar app visibility. Your settings stay on this Mac.", "BarKit braucht den Ordner «Preferences» von Control Center, um die Sichtbarkeit deiner Menüleisten-Apps zu ändern. Die Einstellungen bleiben auf diesem Mac.")
        case .practice: tr("Click to show or hide the sample icons. Right-click or Control-click to open the menu.", "Ein Klick blendet Beispielsymbole ein oder aus. Ein Rechtsklick oder ⌃-Klick öffnet das Menü.")
        case .ready: tr("Choose when each app's icon appears in your menu bar in Settings.", "Wähle in den Einstellungen für jede App, wann ihr Symbol in der Menüleiste erscheint.")
        }
    }
}

struct OnboardingView: View {
    let controller: AppController
    let page: OnboardingPage
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var completing = false
    @State private var shortcutMonitor: Any?
    @State private var isArranging = false
    @State private var hasOpenedArrangement = false
    @State private var hasReordered = false
    @State private var previewIcons = OnboardingReorderPreview.SampleIcon.allCases

    private var showsArrangement: Bool { page == .practice && isArranging }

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
                        if showsArrangement {
                            OnboardingReorderPreview(icons: $previewIcons, hasReordered: $hasReordered, animation: animation)
                                .frame(minHeight: 113)
                        } else {
                            OnboardingArtwork(controller: controller, page: page)
                        }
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
        .animation(animation, value: isArranging)
        .task(id: page == .practice && controller.testedPreview && !hasOpenedArrangement) {
            guard page == .practice, controller.testedPreview, !hasOpenedArrangement else { return }
            do { try await Task.sleep(for: .milliseconds(850)) }
            catch { return }
            showArrangement()
        }
        .task(id: completing) {
            guard completing else { return }
            do { try await Task.sleep(for: .milliseconds(1150)) }
            catch { return }
            withAnimation(.easeInOut(duration: 0.28)) { controller.dismissTour(completed: true) }
        }
        .onAppear(perform: syncShortcutMonitor)
        .onChange(of: page) { _, next in
            if next == .welcome || next == .access {
                isArranging = false
                hasOpenedArrangement = false
                hasReordered = false
                previewIcons = OnboardingReorderPreview.SampleIcon.allCases
                controller.resetPreview()
            }
            syncShortcutMonitor()
        }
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
            Text(showsArrangement ? tr("Now try to arrange the icons.", "Ordne jetzt die Symbole an.") : page.title)
                .font(.system(size: 38, weight: .semibold))
                .tracking(-1.6)
                .accessibilityAddTraits(.isHeader)

            Text(showsArrangement
                 ? tr("Hold ⌘ Command, then click and drag an icon to a new spot in the menu bar.",
                      "Halte ⌘ gedrückt, klicke auf ein Symbol und ziehe es an eine neue Stelle in der Menüleiste.")
                 : page.detail)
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
        case .practice where showsArrangement:
            Label(hasReordered ? tr("Icons rearranged", "Symbole neu angeordnet") : tr("⌘ + Drag", "⌘ + Ziehen"),
                  systemImage: hasReordered ? "checkmark.circle.fill" : "cursorarrow.motionlines")
                .font(.callout)
                .foregroundStyle(hasReordered ? Color.green : .white.opacity(0.82))
        case .practice:
            HStack(spacing: 8) {
                Image(systemName: controller.testedPreview ? "checkmark.circle.fill" : "keyboard")
                    .foregroundStyle(controller.testedPreview ? Color.green : .secondary)
                    .accessibilityHidden(true)
                Text(controller.testedPreview ? tr("Preview tried", "Vorschau ausprobiert") : tr("Or press", "Alternativ mit"))
                Text(shortcut.title)
                    .font(.system(.caption, design: .monospaced, weight: .medium))
                    .padding(.horizontal, 7).padding(.vertical, 5)
                    .glassEffect(.clear, in: .rect(cornerRadius: 6))
                    .accessibilityLabel(tr("Shortcut: \(shortcut.title)", "Tastenkombination: \(shortcut.title)"))
            }
            .font(.callout)
            .foregroundStyle(.white.opacity(0.82))
        case .ready:
            EmptyView()
        }
    }

    private var accessControls: some View {
        VStack(spacing: 8) {
            if engine.trusted {
                Label(tr("Folder access granted", "Ordnerzugriff erteilt"), systemImage: "checkmark.circle.fill")
                    .foregroundStyle(Color(red: 0.59, green: 0.91, blue: 0.73))
                    .font(.callout.weight(.medium))
            } else {
                Text(tr("Select Preferences and click Grant Folder Access.", "Wähle «Preferences» und klicke auf «Ordner freigeben»."))
                    .font(.callout)
                    .foregroundStyle(.white.opacity(0.79))
            }

            Button(action: controller.openAccessSettings) {
                Label(engine.trusted ? tr("Choose Folder Again…", "Ordner erneut auswählen …") : tr("Choose Folder…", "Ordner auswählen …"), systemImage: "folder")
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
            .accessibilityLabel(tr("Step \(page.rawValue + 1) of \(OnboardingPage.allCases.count)", "Schritt \(page.rawValue + 1) von \(OnboardingPage.allCases.count)"))

            GlassEffectContainer(spacing: 10) {
                HStack {
                    if let previous = OnboardingPage(rawValue: page.rawValue - 1) {
                        Button {
                            if showsArrangement { isArranging = false }
                            else { controller.setTourPage(previous) }
                        } label: {
                            Label(tr("Back", "Zurück"), systemImage: "chevron.left")
                                .labelStyle(.iconOnly)
                                .foregroundStyle(.white)
                        }
                        .buttonStyle(.glass(.clear))
                        .buttonBorderShape(.circle)
                        .help(tr("Back", "Zurück"))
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
        case .welcome: tr("Get Started", "Loslegen")
        case .access: engine.trusted ? tr("Continue", "Weiter") : tr("Continue Without Access", "Ohne Freigabe weiter")
        case .practice: tr("Continue", "Weiter")
        case .ready: tr("Open Settings", "Zu den Einstellungen")
        }
    }

    private func showArrangement() {
        hasOpenedArrangement = true
        isArranging = true
    }

    private func advance() {
        if page == .practice && !showsArrangement {
            showArrangement()
        } else if let next = OnboardingPage(rawValue: page.rawValue + 1) {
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
            Text(tr("Ready.", "Bereit."))
                .font(.system(size: 34, weight: .semibold))
        }
        .onAppear {
            withAnimation(.easeOut(duration: 0.86)) { expanded = true }
        }
    }
}
