import SwiftUI

struct OnboardingArtwork: View {
    let controller: AppController
    let page: OnboardingPage
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Group {
            switch page {
            case .welcome:
                Image("BrandMark")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 154, height: 154)
                    .shadow(color: .black.opacity(0.8), radius: 24, y: 12)
                    .accessibilityHidden(true)
            case .access:
                Image(systemName: "folder.fill")
                    .symbolRenderingMode(.hierarchical)
                    .font(.system(size: 49, weight: .medium))
                    .frame(width: 110, height: 110)
                    .glassEffect(.clear, in: .rect(cornerRadius: 30))
                    .accessibilityHidden(true)
            case .practice:
                menuPreview
            case .ready:
                rulesPreview
                    .accessibilityElement(children: .combine)
            }
        }
        .frame(minHeight: page == .welcome ? 154 : 113)
    }

    private var menuPreview: some View {
        HStack(spacing: 0) {
            HStack(spacing: 12) {
                Image(systemName: "apple.logo")
                Text("BarKit").fontWeight(.semibold)
            }
            .accessibilityHidden(true)

            Spacer(minLength: 30)

            HStack(spacing: 13) {
                if controller.previewRevealed {
                    Image(systemName: "timer")
                    Image(systemName: "waveform")
                }
            }
            .transition(.opacity)
            .accessibilityHidden(true)

            Button(action: controller.togglePreview) {
                Image(systemName: AppController.menuChevron(revealed: controller.previewRevealed))
                    .font(.system(size: 11, weight: .semibold))
                    .frame(width: 28, height: 32)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 5)
            .accessibilityLabel(controller.previewRevealed ? tr("Hide sample icons", "Beispielsymbole ausblenden") : tr("Show sample icons", "Beispielsymbole einblenden"))
            .accessibilityHint(tr("Right-click or Control-click to open the preview menu.", "Mit Rechtsklick oder Control-Klick öffnest du das Vorschaumenü."))
            .contextMenu {
                Button(controller.previewRevealed ? tr("Hide Icons", "Symbole ausblenden") : tr("Show Icons", "Symbole einblenden"),
                       systemImage: controller.previewRevealed ? "eye.slash" : "eye",
                       action: controller.togglePreview)
                Divider()
                Button(tr("Reset Preview", "Vorschau zurücksetzen"), systemImage: "arrow.counterclockwise", action: controller.resetPreview)
            }

            HStack(spacing: 10) {
                Image(systemName: "wifi")
                Image(systemName: "battery.100")
            }
            .accessibilityHidden(true)
        }
        .font(.system(size: 13, weight: .medium))
        .foregroundStyle(.white)
        .padding(.horizontal, 15)
        .frame(width: 340, height: 42)
        .glassEffect(.clear, in: .rect(cornerRadius: 12))
        .animation(controller.engine.configuration.preferences.animations && !reduceMotion
                   ? .smooth(duration: 0.24) : nil, value: controller.previewRevealed)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(tr("Menu bar preview", "Menüleisten-Vorschau"))
    }

    private var rulesPreview: some View {
        HStack(spacing: 8) {
            rule(.always, symbol: "eye")
            rule(.toggle, symbol: "chevron.left.chevron.right")
            rule(.hidden, symbol: "eye.slash")
        }
        .padding(10)
        .glassEffect(.clear, in: .rect(cornerRadius: 20))
    }

    private func rule(_ visibility: Visibility, symbol: String) -> some View {
        VStack(spacing: 7) {
            Image(systemName: symbol)
                .font(.system(size: 18, weight: .medium))
                .accessibilityHidden(true)
            Text(visibility.title)
                .font(.caption.weight(.medium))
        }
        .frame(width: 122, height: 62)
    }
}
