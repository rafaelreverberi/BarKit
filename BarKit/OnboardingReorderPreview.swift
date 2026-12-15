import SwiftUI

struct OnboardingReorderPreview: View {
    @Binding var icons: [SampleIcon]
    @Binding var hasReordered: Bool
    let animation: Animation?

    enum SampleIcon: String, CaseIterable {
        case timer, waveform, wifi, battery = "battery.100"

        var title: String {
            switch self {
            case .timer: tr("Timer", "Timer")
            case .waveform: tr("Audio", "Audio")
            case .wifi: tr("Wi-Fi", "WLAN")
            case .battery: tr("Battery", "Batterie")
            }
        }
    }

    private struct Drag {
        let icon: SampleIcon
        let offset: CGFloat
    }

    private let slotWidth: CGFloat = 42
    @GestureState private var drag: Drag?

    var body: some View {
        HStack {
            HStack(spacing: 12) {
                Image(systemName: "apple.logo")
                Text("BarKit").fontWeight(.semibold)
            }
            .accessibilityHidden(true)

            Spacer()

            HStack(spacing: 0) {
                ForEach(icons, id: \.self) { icon in
                    iconView(icon)
                }
            }
        }
        .font(.system(size: 13, weight: .medium))
        .foregroundStyle(.white)
        .padding(.horizontal, 15)
        .frame(width: 340, height: 42)
        .glassEffect(.clear, in: .rect(cornerRadius: 12))
        .accessibilityElement(children: .contain)
        .accessibilityLabel(tr("Reorder menu bar icons preview", "Vorschau zum Anordnen der Menüleistensymbole"))
    }

    private func iconView(_ icon: SampleIcon) -> some View {
        let index = icons.firstIndex(of: icon) ?? 0
        let isDragging = drag?.icon == icon
        return Image(systemName: icon.rawValue)
            .frame(width: slotWidth, height: 32)
            .background(.white.opacity(isDragging ? 0.18 : 0.06), in: .capsule.inset(by: 3))
            .contentShape(.rect)
            .gesture(
                DragGesture(minimumDistance: 4, coordinateSpace: .global)
                    .modifiers(.command)
                    .updating($drag) { value, state, _ in
                        state = Drag(icon: icon, offset: value.translation.width)
                    }
                    .onEnded { value in
                        move(icon, by: Int((value.translation.width / slotWidth).rounded()))
                    }
            )
            .offset(x: isDragging ? drag?.offset ?? 0 : 0)
            .zIndex(isDragging ? 1 : 0)
            .accessibilityLabel(icon.title)
            .accessibilityValue(tr("Position \(index + 1) of \(icons.count)", "Position \(index + 1) von \(icons.count)"))
            .accessibilityHint(tr("Hold Command and drag the icon to move it.", "Halte die Befehlstaste gedrückt und ziehe das Symbol."))
            .accessibilityAction(named: Text(tr("Move Left", "Nach links verschieben"))) { move(icon, by: -1) }
            .accessibilityAction(named: Text(tr("Move Right", "Nach rechts verschieben"))) { move(icon, by: 1) }
    }

    private func move(_ icon: SampleIcon, by distance: Int) {
        guard let from = icons.firstIndex(of: icon) else { return }
        let to = min(max(from + distance, 0), icons.count - 1)
        guard from != to else { return }

        withAnimation(animation) {
            icons.remove(at: from)
            icons.insert(icon, at: to)
            hasReordered = true
        }
    }
}
