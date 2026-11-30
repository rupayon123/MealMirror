import SwiftUI

// One named asset per action. Labels remain visible at every call site and
// provide the spoken meaning; the sprite itself is decorative.
enum PixelKitchenIconKind: String {
    case camera, photos, history, info, settings, check, adjust, review
    case replay, privacy, medical, details, delete, save
    case foodView, nutritionLabel, addPhoto, removePhoto
    case reviewPendingRecord, reviewSavedRecord
}

struct PixelKitchenIcon: View {
    let kind: PixelKitchenIconKind

    var body: some View {
        Image("Icon-\(kind.rawValue)")
            .resizable()
            .interpolation(.none)
            .scaledToFit()
            .accessibilityHidden(true)
    }
}

struct PixelKitchenIconBadge: View {
    let kind: PixelKitchenIconKind
    var size: CGFloat = 44

    var body: some View {
        PixelKitchenIcon(kind: kind)
            .frame(width: size - 4, height: size - 4)
            .frame(width: size, height: size)
            .shadow(color: CarbInTheme.ink.opacity(0.18), radius: 1, x: 0, y: 2)
            .accessibilityHidden(true)
    }
}

struct PixelKitchenActionLabel: View {
    let title: LocalizedStringKey
    let kind: PixelKitchenIconKind

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            PixelKitchenIconBadge(kind: kind, size: 32)
                .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 6 }
            Text(title)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
