import SwiftUI

struct BarKitWindowView: View {
    let controller: AppController

    var body: some View {
        ZStack {
            SettingsView(controller: controller)
                .opacity(controller.tourPage == nil ? 1 : 0)
                .allowsHitTesting(controller.tourPage == nil)
                .accessibilityHidden(controller.tourPage != nil)

            if let page = controller.tourPage {
                OnboardingView(controller: controller, page: page)
            }
        }
        .environment(\.locale, controller.language.locale)
        .id(controller.language)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}
