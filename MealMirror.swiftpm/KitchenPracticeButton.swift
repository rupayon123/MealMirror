import ImageIO
import SwiftUI

/// The pictures preview the actual offline choices. They are one destination,
/// so the illustrations are decorative inside a single, labeled button.
struct KitchenPracticeButton: View {
    let action: () -> Void
    @Environment(\.dynamicTypeSize) private var type

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                if type > .xLarge {
                    PixelKitchenIconBadge(kind: .replay, size: 32)
                } else {
                    HStack(spacing: -17) {
                        ForEach(DemoMeal.library.prefix(3)) { meal in
                            PracticePlate(name: meal.imageName)
                        }
                    }
                    .accessibilityHidden(true)
                }
                Text("Try a practice meal")
                    .font(CarbInTheme.reading(.headline, size: 18, weight: .bold))
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.forward")
                    .font(.body.weight(.bold))
                    .accessibilityHidden(true)
            }
            .foregroundStyle(CarbInTheme.ink)
            .padding(.horizontal, 16)
            .padding(.vertical, 12)
            .frame(maxWidth: .infinity, minHeight: 68)
            .background(CarbInTheme.basilSoft, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityHint("Opens example meals you can use offline.")
    }
}

private struct PracticePlate: View {
    let name: String
    @State private var thumbnail: CGImage?

    var body: some View {
        ZStack {
            Circle().fill(CarbInTheme.surface)
            if let thumbnail {
                Image(decorative: thumbnail, scale: 3)
                    .resizable().scaledToFill()
                    .frame(width: 46, height: 46)
                    .clipShape(Circle())
            } else {
                PixelKitchenIconBadge(kind: .foodView, size: 32)
            }
        }
        .frame(width: 52, height: 52)
        .shadow(color: CarbInTheme.actionShadow.opacity(0.16), radius: 2, y: 2)
        .task(id: name) {
            guard let url = Bundle.module.url(forResource: name, withExtension: "png") else { return }
            let image = await Self.preview(url)
            if !Task.isCancelled { thumbnail = image }
        }
    }

    // Don't decode three full-resolution demo images to draw small previews.
    private nonisolated static func preview(_ url: URL) async -> CGImage? {
        guard !Task.isCancelled, let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: 224
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }
}
