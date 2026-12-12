import SwiftUI
import UIKit

enum CarbInTheme {
    // Pixel Kitchen keeps playful display lettering on Latin scripts and lets
    // iOS shape the other supported scripts with their native system fonts.
    static let canvas = adaptive(light: rgb(0xF4F1FF), dark: rgb(0x171129))
    static let loadingCanvas = adaptive(light: rgb(0xF4F1FF), dark: rgb(0x171129))
    static let surface = adaptive(light: rgb(0xFFFFFF), dark: rgb(0x302545))
    static let ticket = adaptive(light: rgb(0xE7E0FF), dark: rgb(0x382951))
    static let inset = adaptive(light: rgb(0xECE8FF), dark: rgb(0x382E50))
    static let ink = adaptive(light: rgb(0x291C49), dark: rgb(0xFCF8FF))
    @MainActor static func navigationInk(for scheme: ColorScheme) -> Color {
        // A dismissed sheet can leave the toolbar's SwiftUI color-scheme
        // environment out of sync with the window for a scrolled screen.
        // Use the active scene so the title matches the canvas beneath it.
        let style = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first(where: { $0.activationState == .foregroundActive })?
            .windows.first(where: { $0.isKeyWindow })?.traitCollection.userInterfaceStyle
        let isDark = switch style {
        case .dark: true
        case .light: false
        default: scheme == .dark
        }
        let value = isDark ? rgb(0xFCF8FF) : rgb(0x291C49)
        return Color(red: value.0, green: value.1, blue: value.2)
    }
    static let mutedInk = adaptive(light: rgb(0x564D71), dark: rgb(0xD6CDE9))
    static let basil = adaptive(light: rgb(0x126753), dark: rgb(0x85EAC6))
    static let basilAction = adaptive(light: rgb(0x126753), dark: rgb(0x116B57))
    static let basilSoft = adaptive(light: rgb(0xCDF5E7), dark: rgb(0x103F3B))
    static let tomato = adaptive(light: rgb(0xAB164F), dark: rgb(0xFFA1BE))
    static let tomatoAction = adaptive(light: rgb(0xBB1856), dark: rgb(0xB8235D))
    static let tomatoSoft = adaptive(light: rgb(0xFFE1EC), dark: rgb(0x542241))
    static let butter = adaptive(light: rgb(0xFFCF56), dark: rgb(0xFFD577))
    static let navy = adaptive(light: rgb(0x5140A7), dark: rgb(0xC7B6FF))
    static let line = adaptive(light: rgb(0x9180B5), dark: rgb(0x9889B6))
    static let controlLine = adaptive(light: rgb(0x756290), dark: rgb(0xB3A0DB))
    static let tomatoRim = adaptive(light: rgb(0x901346), dark: rgb(0xFF8BB4))
    static let actionShadow = adaptive(light: rgb(0x3C2869), dark: rgb(0x0B0617))
    static let actionInk = Color(red: 1, green: 1, blue: 1)

    @MainActor static var selectedLanguage: AppLanguage = .english

    @MainActor static func brand(_ style: UIFont.TextStyle, size: CGFloat) -> Font {
        let face = UIFont(name: "PixelifySans-Regular_Bold", size: size)
            ?? UIFont.systemFont(ofSize: size, weight: .black)
        return Font(UIFontMetrics(forTextStyle: style).scaledFont(for: face))
    }

    @MainActor static func display(_ style: UIFont.TextStyle, size: CGFloat) -> Font {
        let usesPixelFace: Bool
        switch selectedLanguage {
        case .english, .french, .filipino, .spanish, .portuguese, .hungarian:
            usesPixelFace = true
        default:
            usesPixelFace = false
        }
        if usesPixelFace { return brand(style, size: size) }
        let nativeFace = UIFont.systemFont(ofSize: size, weight: .bold)
        return Font(UIFontMetrics(forTextStyle: style).scaledFont(for: nativeFace))
    }

    @MainActor static func reading(_ style: UIFont.TextStyle, size: CGFloat, weight: UIFont.Weight = .regular) -> Font {
        let usesNunito: Bool
        switch selectedLanguage {
        case .english, .french, .filipino, .spanish, .portuguese, .hungarian:
            usesNunito = true
        default:
            usesNunito = false
        }
        let nunitoName = weight >= .bold ? "Nunito-Bold" : (weight >= .semibold ? "Nunito-SemiBold" : "Nunito-Regular")
        let face = (usesNunito ? UIFont(name: nunitoName, size: size) : nil)
            ?? UIFont.systemFont(ofSize: size, weight: weight)
        return Font(UIFontMetrics(forTextStyle: style).scaledFont(for: face))
    }

    private static func rgb(_ value: UInt32) -> (CGFloat, CGFloat, CGFloat) {
        (CGFloat((value >> 16) & 0xFF) / 255, CGFloat((value >> 8) & 0xFF) / 255, CGFloat(value & 0xFF) / 255)
    }

    // Compatibility names used by the existing feature code.
    static let elevatedSurface = inset
    static let moss = basil
    static let mossSoft = basilSoft
    static let terracotta = tomato
    static let amber = butter
    static let pine = basil
    static let oat = inset

    static func adaptive(light: (CGFloat, CGFloat, CGFloat), dark: (CGFloat, CGFloat, CGFloat)) -> Color {
        Color(
            uiColor: UIColor { traits in
                let value = traits.userInterfaceStyle == .dark ? dark : light
                return UIColor(red: value.0, green: value.1, blue: value.2, alpha: 1)
            }
        )
    }
}

// Smaller steps near the tangents soften the corners without smoothing away the sprite grid.
enum PixelSurfaceTier {
    static let panel: CGFloat = 24
    static let card: CGFloat = 18
    static let field: CGFloat = 15
    static let chip: CGFloat = 12
}

struct PixelRoundedRectangle: InsettableShape {
    var cornerRadius: CGFloat = PixelSurfaceTier.panel
    private var insetAmount: CGFloat = 0

    init(cornerRadius: CGFloat = PixelSurfaceTier.panel) { self.cornerRadius = cornerRadius }

    func inset(by amount: CGFloat) -> Self {
        var copy = self
        copy.insetAmount += amount
        return copy
    }

    func path(in rect: CGRect) -> Path {
        let box = rect.insetBy(dx: insetAmount, dy: insetAmount)
        guard box.width > 0, box.height > 0 else { return Path() }
        let radius = min(max(0, cornerRadius - insetAmount), min(box.width, box.height) / 2)
        // Walk one quarter of a 12-unit pixel circle, then rotate it at each corner.
        // Keeping the turns in one closed path also keeps strokeBorder continuous.
        let unit = radius / 12
        let a = 4 * unit, b = 7 * unit, c = 9 * unit
        let d = 10 * unit, e = 11 * unit
        let corner: [(CGFloat, CGFloat)] = [
            (0, 0), (a, 0), (a, unit), (b, unit), (b, 2 * unit), (c, 2 * unit),
            (c, 3 * unit), (d, 3 * unit), (d, 5 * unit), (e, 5 * unit),
            (e, 8 * unit), (radius, 8 * unit), (radius, radius)
        ]
        return Path { path in
            path.move(to: CGPoint(x: box.midX, y: box.minY))
            for (x, y) in corner {
                path.addLine(to: CGPoint(x: box.maxX - radius + x, y: box.minY + y))
            }
            for (x, y) in corner {
                path.addLine(to: CGPoint(x: box.maxX - y, y: box.maxY - radius + x))
            }
            for (x, y) in corner {
                path.addLine(to: CGPoint(x: box.minX + radius - x, y: box.maxY - y))
            }
            for (x, y) in corner {
                path.addLine(to: CGPoint(x: box.minX + y, y: box.minY + radius - x))
            }
            path.closeSubpath()
        }
    }
}

// Keep reading surfaces quiet. Pixel identity comes from the original icons,
// stepped edges and purposeful accents, rather than a full-screen dot texture.
struct CountertopBackdrop: View {
    var body: some View {
        CarbInTheme.canvas
            .ignoresSafeArea()
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

struct CheckerboardSurface: View {
    var body: some View {
        CarbInTheme.ticket
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }
}

struct RainbowPhotoFrame: ViewModifier {
    var isActive = true
    func body(content: Content) -> some View {
        content
            .clipShape(PixelRoundedRectangle(cornerRadius: PixelSurfaceTier.card))
            .padding(isActive ? 4 : 0)
            .background(CarbInTheme.surface)
            .overlay {
                if isActive {
                    PixelCornerFrame(color: CarbInTheme.navy, inset: 0, arm: 13, thickness: 3)
                }
            }
    }
}

struct PrimaryActionStyle: ButtonStyle {
    var isEnabled = true

    func makeBody(configuration: Configuration) -> some View {
        configuration.label.modifier(KitchenActionFace(
            primary: true, requestedEnabled: isEnabled, pressed: configuration.isPressed
        ))
    }
}

struct SecondaryActionStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label.modifier(KitchenActionFace(
            primary: false, requestedEnabled: true, pressed: configuration.isPressed
        ))
    }
}

private struct KitchenActionFace: ViewModifier {
    let primary: Bool
    let requestedEnabled: Bool
    let pressed: Bool
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        let enabled = requestedEnabled && isEnabled
        let down = enabled && pressed
        let face = PixelRoundedRectangle(cornerRadius: PixelSurfaceTier.card)
        let ink = primary ? CarbInTheme.actionInk : CarbInTheme.ink
        let fill = primary ? CarbInTheme.tomatoAction : CarbInTheme.surface
        let rim = primary && enabled ? CarbInTheme.tomatoRim : CarbInTheme.controlLine
        let thickness: CGFloat = contrast == .increased ? 2.5 : 1.5
        let lift: CGFloat = primary ? 3 : 2

        content
            .font(CarbInTheme.reading(.headline, size: 17, weight: .bold))
            .foregroundStyle(enabled ? ink : CarbInTheme.mutedInk)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.vertical, primary ? 12 : 8)
            .frame(maxWidth: .infinity, minHeight: primary ? 54 : 52)
            .padding(.horizontal, 18)
            .background {
                face.fill(enabled ? fill : CarbInTheme.inset)
                    .shadow(color: CarbInTheme.actionShadow.opacity(primary ? 0.25 : 0.14),
                            radius: 0, y: enabled && !down ? lift : 0)
                if down {
                    face.fill(primary ? Color.black.opacity(0.12) : CarbInTheme.inset)
                } else if enabled {
                    face.inset(by: thickness)
                        .strokeBorder(
                            LinearGradient(colors: [.white.opacity(0.32), .clear],
                                           startPoint: .top, endPoint: .center),
                            lineWidth: 1
                        )
                }
                face.strokeBorder(contrast == .increased ? CarbInTheme.ink : rim, lineWidth: thickness)
            }
            .contentShape(Rectangle())
            .offset(y: down && !reduceMotion ? 1 : 0)
            .animation(reduceMotion ? nil : .easeOut(duration: 0.12), value: down)
    }
}

struct CompactActionStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(CarbInTheme.reading(.subheadline, size: 15, weight: .bold))
            .foregroundStyle(isEnabled ? CarbInTheme.navy : CarbInTheme.mutedInk)
            .padding(.horizontal, 10)
            .padding(.vertical, 4)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(isEnabled && configuration.isPressed ? CarbInTheme.inset : Color.clear,
                        in: PixelRoundedRectangle(cornerRadius: PixelSurfaceTier.chip))
            .contentShape(Rectangle())
    }
}

// Two independently accessible controls share one surface. The separator
// belongs to the tray, never to either icon or its tappable label.
struct PixelPhotoSourceTray<First: View, Second: View>: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let first: First
    let second: Second

    init(@ViewBuilder first: () -> First, @ViewBuilder second: () -> Second) {
        self.first = first()
        self.second = second()
    }

    var body: some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                verticalChoices
            } else {
                ViewThatFits(in: .horizontal) {
                    horizontalChoices
                    verticalChoices
                }
            }
        }
        .frame(maxWidth: .infinity)
        .background {
            PixelRoundedRectangle(cornerRadius: PixelSurfaceTier.panel)
                .fill(CarbInTheme.surface)
                .shadow(color: CarbInTheme.actionShadow.opacity(0.16), radius: 1, y: 2)
        }
        .overlay {
            PixelRoundedRectangle(cornerRadius: PixelSurfaceTier.panel)
                .strokeBorder(CarbInTheme.controlLine, lineWidth: 1.5)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    private var horizontalChoices: some View {
        HStack(spacing: 0) {
            first.frame(maxWidth: .infinity)
            second.frame(maxWidth: .infinity)
        }
        .overlay {
            CarbInTheme.line.opacity(0.35)
                .frame(width: 1)
                .padding(.vertical, 12)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
        }
    }

    private var verticalChoices: some View {
        VStack(spacing: 0) {
            first.frame(maxWidth: .infinity)
            CarbInTheme.line.opacity(0.35)
                .frame(height: 1)
                .padding(.horizontal, 14)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            second.frame(maxWidth: .infinity)
        }
    }
}

struct PixelPhotoChoiceLabel: View {
    let title: LocalizedStringKey
    let kind: PixelKitchenIconKind

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            PixelKitchenIcon(kind: kind)
                .frame(width: 32, height: 32)
                .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 6 }
            Text(title)
                .font(CarbInTheme.reading(.body, size: 17, weight: .semibold))
                .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(CarbInTheme.ink)
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, minHeight: 56)
        .padding(.horizontal, 18)
        .contentShape(Rectangle())
    }
}

struct MealPlateGraphic: View {
    var showsPen = false

    var body: some View {
        MealMirrorBadge()
            .accessibilityHidden(true)
    }
}

/// Keep the original cream steam legible on the ivory plate. Derive the edge
/// from the image's alpha, so the outline follows the same steps at any size.
struct KitchenPotArtwork: View {
    @Environment(\.colorSchemeContrast) private var contrast

    var body: some View {
        Image("CurryMarkCutout")
            .resizable()
            .interpolation(.none)
            .scaledToFit()
            .background {
                Canvas { context, size in
                    let side = min(size.width, size.height)
                    guard side > 0 else { return }
                    let width = max(0.8, side * (contrast == .increased ? 0.014 : 0.010))
                    let silhouette = context.resolve(Image("CurryMarkCutout").interpolation(.none))
                    // Normalized windows stop where the lid begins on this asset.
                    var steam = Path()
                    for (left, bottom) in [(0.30, 0.234), (0.438, 0.167), (0.58, 0.234)] {
                        steam.addRect(CGRect(x: side * left, y: 0, width: side * 0.113, height: side * bottom))
                    }
                    context.clip(to: steam)
                    context.addFilter(.alphaThreshold(min: 0.52, color: Color(red: 0.23, green: 0.15, blue: 0.32)))
                    context.drawLayer { layer in
                        let box = CGRect(origin: .zero, size: size)
                        for x in [-width, 0, width] {
                            for y in [-width, 0, width] where x != 0 || y != 0 {
                                layer.draw(silhouette, in: box.offsetBy(dx: x, dy: y))
                            }
                        }
                    }
                }
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
    }
}

struct MealMirrorBadge: View {
    var showsStars = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var steamIsBright = false

    var body: some View {
        GeometryReader { geometry in
            let side = min(geometry.size.width, geometry.size.height)
            ZStack {
                Canvas { context, size in
                    let pixel = max(7, side / 14)
                    for row in 0...Int(ceil(size.height / pixel)) {
                        for column in 0...Int(ceil(size.width / pixel)) {
                            let color = (row + column).isMultiple(of: 2)
                                ? Color(red: 1, green: 0.88, blue: 0.48)
                                : Color(red: 1, green: 0.77, blue: 0.28)
                            context.fill(
                                Path(CGRect(x: CGFloat(column) * pixel, y: CGFloat(row) * pixel, width: pixel, height: pixel)),
                                with: .color(color)
                            )
                        }
                    }
                }
                .clipShape(Circle())
                .overlay { Circle().stroke(CarbInTheme.line, lineWidth: max(2, side * 0.025)) }
                .shadow(color: CarbInTheme.ink.opacity(0.26), radius: 0, x: 0, y: max(2, side * 0.025))
                .frame(width: side * 0.94, height: side * 0.94)

                KitchenPotArtwork()
                    .frame(width: side, height: side)

                if side >= 120 {
                    SteamPixelHighlight()
                        .frame(width: side, height: side)
                        .opacity(reduceMotion ? 0.5 : (steamIsBright ? 0.72 : 0.25))
                        .animation(
                            reduceMotion ? nil : .easeInOut(duration: 2.8).repeatForever(autoreverses: true),
                            value: steamIsBright
                        )
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }

                if showsStars && side >= 100 {
                    PixelStar()
                        .frame(width: side * 0.075, height: side * 0.075)
                        .offset(x: -side * 0.42, y: -side * 0.35)
                    PixelStar()
                        .frame(width: side * 0.055, height: side * 0.055)
                        .offset(x: side * 0.42, y: -side * 0.25)
                }
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
        }
        .accessibilityHidden(true)
        .onAppear { steamIsBright = !reduceMotion }
        .onChange(of: reduceMotion) { _, newValue in steamIsBright = !newValue }
    }
}

private struct SteamPixelHighlight: View {
    // These small glints sit inside the three steam wisps of CurryMarkCutout.
    // Keeping them square preserves the original pixel art at large badge sizes.
    private let pixels: [(CGFloat, CGFloat, CGFloat)] = [
        (0.357, 0.102, 0.013), (0.370, 0.153, 0.011),
        (0.495, 0.040, 0.014), (0.485, 0.121, 0.011),
        (0.628, 0.126, 0.013), (0.615, 0.188, 0.011)
    ]

    var body: some View {
        Canvas { context, size in
            let side = min(size.width, size.height)
            for (x, y, width) in pixels {
                context.fill(
                    Path(CGRect(x: x * side, y: y * side, width: width * side, height: width * side)),
                    with: .color(.white)
                )
            }
        }
    }
}

private struct PixelStar: View {
    var body: some View {
        GeometryReader { geometry in
            let unit = geometry.size.width / 5
            ZStack {
                Rectangle().fill(CarbInTheme.line)
                    .frame(width: unit * 1.8, height: geometry.size.height)
                Rectangle().fill(CarbInTheme.line)
                    .frame(width: geometry.size.width, height: unit * 1.8)
                Rectangle().fill(CarbInTheme.surface)
                    .frame(width: unit, height: geometry.size.height)
                Rectangle().fill(CarbInTheme.surface)
                    .frame(width: geometry.size.width, height: unit)
            }
            .frame(width: geometry.size.width, height: geometry.size.height)
        }
        .accessibilityHidden(true)
    }
}

private enum PixelFoodKind: Int, CaseIterable {
    case tomato, rice, broccoli, toast, fish, watermelon, carrot, egg

    // Hand-plotted 12 × 12 sprites. Each food stays upright as its plate moves.
    var rows: [String] {
        switch self {
        case .toast:
            ["...kkkkkk...", ".kkoOOOOokk.", "koowwwwwwook", "kOwwhhhhhwwk",
             "kOwhhhhhhhwk", ".kowhhYYhok.", ".kOwhhYyhok.", ".kOwhhhhwok.",
             ".kOwhhhhwok.", ".kOwwwwwook.", ".kooooooook.", "..kkkkkkkk.."]
        case .watermelon:
            [".....kk.....", "....krrk....", "...krrrrk...", "..krrkrrrk..",
             ".krrrrrrkrk.", "krrkrrrrrrrk", "krrrrrkrrrrk", "kwhrrrrrrhwk",
             ".kGwwwwwwGk.", "..kgGGGGgk..", "...kggggk...", "....kkkk...."]
        case .tomato:
            ["....gGGg....", "...ggGGgg...", "...kggggk...", "..krrrrrrk..",
             ".kRrRrrrrRk.", ".kRrhrrrrRk.", "kRrhhrrrrrRk", "kRrrrrrrrrRk",
             ".kRrrrrrrRk.", ".kRrrrrrrRk.", "..kRRRRRRk..", "...kkkkkk..."]
        case .carrot:
            ["...g.g.g....", "..gGgGgGg...", "...gGGGg....", "....gGg.....",
             "...kkkkkk...", "..kOoOoOok..", "..koooooOk..", "...kooooOk..",
             "....koooOk..", ".....kooOk..", "......kook..", ".......kk..."]
        case .broccoli:
            ["...kk..kk...", "..kGgkkGgk..", ".kGgGGgGGgk.", "kGgGGgGGGgGk",
             "kggGGGGGGggk", ".kggGGGGggk.", "..kkgGGgkk..", "...kggggk...",
             "....kttk....", "...kttttk...", "...kttttk...", "....kkkk...."]
        case .rice:
            [".....kkkk...", "...kkwwwwkk.", "..kwwWwwWwwk", ".kwwwwwwwwk.",
             "kwwWwwwWwwwk", ".kkkkkkkkkk.", ".kbbbbbbbbk.", "..kBbbbbBk..",
             "...kBBBBk...", "....kkkk....", "............", "............"]
        case .egg:
            ["............", "..kkk.......", ".kwwWkkk....", "kwwwwwwwkk..",
             "kwwwyyywwwk.", "kwwyYYYywwk.", ".kwwYhYywwk.", "..kwwyyywwwk",
             "...kwwwwwwk.", "....kkkkkk..", "............", "............"]
        case .fish:
            [".....kk...kk", "....kUUk.kUk", "..kkUuUUkkUk", ".kUUuuuuUUk.",
            "kUekUuuuuUUk", "kUuuUuuuuUUk", ".kUUuuuuUUk.", "..kkUuUUkkUk",
             "....kUUk.kUk", ".....kk...kk", "............", "............"]
        }
    }
}

private struct PixelFoodGlyph: View {
    let kind: PixelFoodKind

    var body: some View {
        Canvas { context, size in
            let rows = kind.rows
            let pixel = min(size.width, size.height) / 12
            for (y, row) in rows.enumerated() {
                for (x, symbol) in row.enumerated() where symbol != "." {
                    context.fill(
                        Path(CGRect(x: CGFloat(x) * pixel, y: CGFloat(y) * pixel, width: pixel, height: pixel)),
                        with: .color(color(for: symbol))
                    )
                }
            }
        }
        .accessibilityHidden(true)
    }

    private func color(for symbol: Character) -> Color {
        switch symbol {
        case "k": Color(red: 0.196, green: 0.118, blue: 0.165)
        case "g": Color(red: 0.094, green: 0.459, blue: 0.247)
        case "G": Color(red: 0.333, green: 0.733, blue: 0.369)
        case "r": Color(red: 0.902, green: 0.271, blue: 0.306)
        case "R": Color(red: 0.686, green: 0.184, blue: 0.227)
        case "h": Color(red: 1.000, green: 0.969, blue: 0.769)
        case "o": Color(red: 0.961, green: 0.498, blue: 0.161)
        case "O": Color(red: 1.000, green: 0.682, blue: 0.243)
        case "t": Color(red: 0.573, green: 0.733, blue: 0.388)
        case "w": Color(red: 1.000, green: 0.980, blue: 0.898)
        case "W": Color(red: 0.871, green: 0.820, blue: 0.686)
        case "b": Color(red: 0.886, green: 0.361, blue: 0.353)
        case "B": Color(red: 0.616, green: 0.216, blue: 0.255)
        case "y": Color(red: 0.929, green: 0.620, blue: 0.125)
        case "Y": Color(red: 1.000, green: 0.796, blue: 0.243)
        case "u": Color(red: 0.196, green: 0.510, blue: 0.651)
        case "U": Color(red: 0.380, green: 0.725, blue: 0.780)
        case "e": Color(red: 1.000, green: 1.000, blue: 1.000)
        default: .clear
        }
    }
}

// A fixed, two-tone stepped track lets the food move without rotating the pixel grid.
private struct KitchenOrbitTrack: Shape {
    func path(in rect: CGRect) -> Path {
        let radius = min(rect.width, rect.height) / 2
        let step = radius / 32
        var path = Path()
        path.move(to: CGPoint(x: rect.midX, y: rect.minY))
        for quarter in 0..<4 {
            func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
                switch quarter {
                case 0: CGPoint(x: rect.midX + x, y: rect.midY - y)
                case 1: CGPoint(x: rect.midX + y, y: rect.midY + x)
                case 2: CGPoint(x: rect.midX - x, y: rect.midY + y)
                default: CGPoint(x: rect.midX - y, y: rect.midY - x)
                }
            }
            var previous = radius
            for column in 1...32 {
                let x = CGFloat(column)
                let y = (1024 - x * x).squareRoot().rounded() * step
                guard y != previous else { continue }
                let edge = x * step
                path.addLine(to: point(edge, previous))
                path.addLine(to: point(edge, y))
                previous = y
            }
            path.addLine(to: point(radius, 0))
        }
        path.closeSubpath()
        return path
    }
}

// A hand-stepped plate keeps the icon's dark outline readable against either theme.
private struct PixelFoodPlate: Shape {
    func path(in rect: CGRect) -> Path {
        let unit = min(rect.width, rect.height) / 20
        var path = Path()
        for (row, inset) in [6, 4, 3, 2, 1, 1, 0, 0, 0, 0].enumerated() {
            for y in [row, 19 - row] {
                path.addRect(CGRect(x: rect.minX + CGFloat(inset) * unit,
                                    y: rect.minY + CGFloat(y) * unit,
                                    width: CGFloat(20 - 2 * inset) * unit, height: unit))
            }
        }
        return path
    }
}

struct FoodOrbitRing: View {
    // The lower corners of the M need clearance as each sprite crosses them.
    static let badgeFraction: CGFloat = 0.55
    var diameter: CGFloat = 286
    var secondsPerTurn: Double = 14
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isRotating = false

    var body: some View {
        let side = max(1, diameter)
        let radius = side * 0.424
        let token = side * 0.134
        let ring = radius * 2
        ZStack {
            KitchenOrbitTrack()
                .stroke(CarbInTheme.navy, lineWidth: max(2, side * 0.021))
                .overlay {
                    KitchenOrbitTrack()
                        .stroke(Color(red: 0.70, green: 0.64, blue: 0.98), lineWidth: max(1, side * 0.010))
                }
                .frame(width: ring, height: ring)

            MealMirrorBadge(showsStars: false)
                .frame(width: side * Self.badgeFraction, height: side * Self.badgeFraction)

            ZStack {
                ForEach(PixelFoodKind.allCases, id: \.rawValue) { food in
                    let angle = Double(food.rawValue) * 2 * Double.pi / Double(PixelFoodKind.allCases.count) - .pi / 2
                    PixelFoodGlyph(kind: food)
                        .frame(width: token * 0.68, height: token * 0.68)
                        .frame(width: token, height: token)
                        .background {
                            ZStack {
                                PixelFoodPlate().fill(Color(red: 0.24, green: 0.16, blue: 0.46))
                                PixelFoodPlate().fill(Color(red: 0.78, green: 0.72, blue: 1))
                                    .padding(token * 0.055)
                                PixelFoodPlate().fill(CarbInTheme.actionInk)
                                    .padding(token * 0.074)
                                    .offset(y: -token * 0.027)
                            }
                        }
                        .rotationEffect(.degrees(isRotating && !reduceMotion ? -360 : 0))
                        .offset(x: CGFloat(cos(angle)) * radius, y: CGFloat(sin(angle)) * radius)
                }
            }
            .frame(width: side, height: side)
            .rotationEffect(.degrees(isRotating && !reduceMotion ? 360 : 0))
            .animation(reduceMotion ? nil : .linear(duration: secondsPerTurn).repeatForever(autoreverses: false), value: isRotating)
        }
        .frame(width: side, height: side)
        .onAppear { isRotating = !reduceMotion }
        .onChange(of: reduceMotion) { _, newValue in isRotating = !newValue }
        .accessibilityHidden(true)
    }
}

struct KitchenLoadingArtwork: View {
    let diameter: CGFloat
    var secondsPerTurn: Double = 14

    var body: some View {
        FoodOrbitRing(diameter: diameter, secondsPerTurn: secondsPerTurn)
            .frame(width: diameter, height: diameter)
            .accessibilityHidden(true)
    }
}

struct PixelCornerFrame: View {
    var color: Color = CarbInTheme.tomato
    var inset: CGFloat = 10
    var arm: CGFloat = 16
    var thickness: CGFloat = 3

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 0) {
                pixelCorner
                Spacer(minLength: 0)
                pixelCorner.rotationEffect(.degrees(90))
            }
            Spacer(minLength: 0)
            HStack(spacing: 0) {
                pixelCorner.rotationEffect(.degrees(270))
                Spacer(minLength: 0)
                pixelCorner.rotationEffect(.degrees(180))
            }
        }
        .padding(inset)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private var pixelCorner: some View {
        ZStack(alignment: .topLeading) {
            Rectangle().fill(color).frame(width: arm, height: thickness)
            Rectangle().fill(color).frame(width: thickness, height: arm)
        }
    }
}

struct PixelDivider: View {
    var color: Color = CarbInTheme.tomato

    var body: some View {
        HStack(spacing: 3) {
            ForEach(0..<15, id: \.self) { index in
                Rectangle()
                    .fill(index.isMultiple(of: 4) ? color : CarbInTheme.line.opacity(0.55))
                    .frame(width: index.isMultiple(of: 4) ? 11 : 5, height: 3)
            }
        }
        .frame(maxWidth: 210, alignment: .leading)
        .accessibilityHidden(true)
    }
}

struct StepRail: View {
    let current: Int
    @EnvironmentObject private var localization: LocalizationStore

    private let icons: [PixelKitchenIconKind] = [.camera, .details, .review]

    var body: some View {
        HStack(spacing: 8) {
            ForEach(icons.indices, id: \.self) { index in
                let step = index + 1
                HStack(spacing: 4) {
                    PixelKitchenIcon(kind: step < current ? .check : icons[index])
                        .frame(width: 24, height: 24)
                    Rectangle()
                        .fill(step <= current ? CarbInTheme.basil : CarbInTheme.line)
                        .frame(height: step == current ? 4 : 2)
                }
                .accessibilityHidden(true)
            }
            Text(verbatim: "\(current)/3")
                .font(CarbInTheme.reading(.caption1, size: 14, weight: .bold))
                .foregroundStyle(CarbInTheme.ink)
                .fixedSize()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(localization.text(["STEP 1 OF 3", "STEP 2 OF 3", "STEP 3 OF 3"][max(0, min(current - 1, 2))]))
    }
}

struct SafetyRail: View {
    let title: LocalizedStringKey
    let detail: LocalizedStringKey
    var symbol = "exclamationmark.shield.fill"

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol)
                .foregroundStyle(CarbInTheme.mutedInk)
                .frame(width: 24, height: 24)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(CarbInTheme.display(.subheadline, size: 15))
                    .foregroundStyle(CarbInTheme.ink)
                Text(detail)
                    .font(CarbInTheme.reading(.footnote, size: 13))
                    .foregroundStyle(CarbInTheme.mutedInk)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(.vertical, 12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .overlay(alignment: .top) {
            Rectangle().fill(CarbInTheme.line.opacity(0.55)).frame(height: 1)
                .allowsHitTesting(false)
        }
    }
}

private struct KitchenNavigationTitle: ViewModifier {
    let title: LocalizedStringKey
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.colorScheme) private var colorScheme

    func body(content: Content) -> some View {
        content.navigationTitle(title)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Text(title)
                        // Every screen also has a full-size heading in its body.
                        // Keep the compact navigation cue readable at AX sizes.
                        .font(dynamicTypeSize.isAccessibilitySize
                            ? .system(size: 18, weight: .bold)
                            : CarbInTheme.display(.headline, size: 18))
                        .foregroundStyle(CarbInTheme.navigationInk(for: colorScheme))
                        .lineLimit(dynamicTypeSize.isAccessibilitySize ? 1 : 2)
                        .minimumScaleFactor(0.8)
                }
            }
            .toolbarBackground(CarbInTheme.canvas, for: .navigationBar)
            .toolbarBackground(.visible, for: .navigationBar)
    }
}

private struct KitchenInputSurface: ViewModifier {
    @Environment(\.isFocused) private var focused
    @Environment(\.colorSchemeContrast) private var contrast

    func body(content: Content) -> some View {
        let outline = PixelRoundedRectangle(cornerRadius: PixelSurfaceTier.field)
        content
            .padding(.horizontal, 12)
            .padding(.vertical, 12)
            .frame(minHeight: 52)
            .background(focused ? CarbInTheme.surface : CarbInTheme.ticket, in: outline)
            .overlay {
                outline.strokeBorder(focused ? CarbInTheme.navy : CarbInTheme.controlLine,
                                     lineWidth: focused || contrast == .increased ? 2.5 : 1.5)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
    }
}

extension View {
    func rainbowPhotoFrame(isActive: Bool = true) -> some View {
        modifier(RainbowPhotoFrame(isActive: isActive))
    }

    func kitchenNavigationTitle(_ title: LocalizedStringKey) -> some View {
        modifier(KitchenNavigationTitle(title: title))
    }

    func workbenchSurface(inset: CGFloat = 18, fill: Color = CarbInTheme.surface) -> some View {
        let panel = PixelRoundedRectangle(cornerRadius: PixelSurfaceTier.panel)
        return self.padding(inset)
            .background {
                panel.fill(fill)
                    .shadow(color: CarbInTheme.actionShadow.opacity(0.10), radius: 3, y: 2)
            }
            .overlay {
                panel.strokeBorder(CarbInTheme.line.opacity(0.40), lineWidth: 1)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
    }

    func mealTicket(inset: CGFloat = 18) -> some View {
        self.workbenchSurface(inset: inset)
    }

    func insetControlGroup(inset: CGFloat = 14) -> some View {
        self.padding(inset)
            .background(CarbInTheme.ticket, in: PixelRoundedRectangle(cornerRadius: PixelSurfaceTier.field))
            .overlay {
                PixelRoundedRectangle(cornerRadius: PixelSurfaceTier.field)
                    .strokeBorder(CarbInTheme.controlLine, lineWidth: 1.5)
                    .allowsHitTesting(false)
                    .accessibilityHidden(true)
            }
    }

    func pixelInputField() -> some View {
        modifier(KitchenInputSurface())
    }

    func mirrorCard(inset: CGFloat = 18) -> some View {
        mealTicket(inset: inset)
    }

    func pixelCorners(color: Color = CarbInTheme.tomato, inset: CGFloat = 10) -> some View {
        overlay { PixelCornerFrame(color: color, inset: inset) }
    }
}
