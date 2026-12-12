import SwiftUI

@main
struct CarbInApp: App {
    @AppStorage(KitchenAppearance.key) private var appearance = KitchenAppearance.system
    @StateObject private var localization = LocalizationStore()

    init() {
#if DEBUG
        // UI tests opt into an isolated local-history state. This code is not
        // compiled into Release and never runs for an ordinary app launch.
        if ProcessInfo.processInfo.arguments.contains("-carbin.ui-test.reset-local-data") {
            _ = LocalReviewStore.clear()
        }
#endif
    }

    var body: some Scene {
        WindowGroup {
            CarbInRootView()
                .preferredColorScheme(appearance.scheme)
                .environmentObject(localization)
                .environment(\.locale, localization.language.locale)
                .environment(\.layoutDirection, localization.language.layoutDirection)
        }
    }
}

enum KitchenAppearance: String, CaseIterable {
    case system = "System"
    case light = "Light"
    case dark = "Dark"

    static let key = "mealmirror.appearance"

    var scheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }

    var symbol: String {
        switch self {
        case .system: "circle.lefthalf.filled"
        case .light: "sun.max.fill"
        case .dark: "moon.stars.fill"
        }
    }
}

/// A single preference shared by first use, Home and Settings. The system
/// option removes the window override so it follows the device again.
struct KitchenAppearanceMenu: View {
    let identifier: String
    @AppStorage(KitchenAppearance.key) private var appearance = KitchenAppearance.system
    @EnvironmentObject private var localization: LocalizationStore
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        Menu {
            Picker(localization.text("Appearance"), selection: $appearance) {
                ForEach(KitchenAppearance.allCases, id: \.self) { option in
                    Label(localization.text(option.rawValue), systemImage: option.symbol).tag(option)
                }
            }
        } label: {
            Image(systemName: scheme == .dark ? "moon.stars.fill" : "sun.max.fill")
                .font(.system(size: 23, weight: .bold))
                .foregroundStyle(Color(red: 0.16, green: 0.11, blue: 0.29))
                .frame(width: 46, height: 46)
                .background(CarbInTheme.butter, in: Circle())
                .overlay { Circle().strokeBorder(CarbInTheme.ink, lineWidth: 1.5) }
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(localization.text("Appearance"))
        .accessibilityValue(localization.text(appearance.rawValue))
        .accessibilityIdentifier(identifier)
    }
}

struct KitchenAppearancePicker: View {
    @AppStorage(KitchenAppearance.key) private var appearance = KitchenAppearance.system
    @EnvironmentObject private var localization: LocalizationStore

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) { choices(compact: true) }
                .fixedSize(horizontal: true, vertical: false)
            VStack(spacing: 8) { choices(compact: false) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func choices(compact: Bool) -> some View {
        ForEach(KitchenAppearance.allCases, id: \.self) { option in
            let selected = option == appearance
            Button {
                appearance = option
            } label: {
                HStack(spacing: 6) {
                    Image(systemName: selected ? "checkmark.circle.fill" : option.symbol)
                        .accessibilityHidden(true)
                    Text(verbatim: localization.text(option.rawValue))
                        .fixedSize(horizontal: compact, vertical: true)
                }
                .font(CarbInTheme.reading(.body, size: 16, weight: .bold))
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .frame(maxWidth: compact ? nil : .infinity, minHeight: 48)
                .foregroundStyle(selected ? CarbInTheme.actionInk : CarbInTheme.ink)
                .background(selected ? CarbInTheme.tomatoAction : CarbInTheme.surface, in: RoundedRectangle(cornerRadius: 18))
                .overlay {
                    RoundedRectangle(cornerRadius: 18)
                        .strokeBorder(selected ? CarbInTheme.tomatoRim : CarbInTheme.controlLine, lineWidth: 1.5)
                }
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(selected ? .isSelected : [])
            .accessibilityIdentifier("carbin.settings.appearance." + option.rawValue.lowercased())
        }
    }
}
