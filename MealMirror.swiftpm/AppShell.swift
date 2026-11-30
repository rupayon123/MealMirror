import SwiftUI
import OnboardingCore

private struct KitchenOpeningSettled: EnvironmentKey {
    static let defaultValue = true
}

private extension EnvironmentValues {
    var kitchenOpeningSettled: Bool {
        get { self[KitchenOpeningSettled.self] }
        set { self[KitchenOpeningSettled.self] = newValue }
    }
}

struct CarbInRootView: View {
    @AppStorage(OnboardingState.completionKey) private var hasCompletedOnboarding = false
    @State private var initialEntry: InitialMealEntry = .home
    @State private var showsWelcomeGuide = false
    @State private var openingSettled = false
    @State private var showsLaunchOrbit = true
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver

    private var showsAnimatedOpening: Bool {
        showsLaunchOrbit && !reduceMotion && !voiceOver
    }

    var body: some View {
        Group {
            if hasCompletedOnboarding {
                ContentView(initialEntry: initialEntry) { showsWelcomeGuide = true }
            } else {
                OnboardingView(purpose: .firstUse { entry in
                    initialEntry = entry
                    hasCompletedOnboarding = true
                })
            }
        }
        .background(CarbInTheme.canvas.ignoresSafeArea())
        .environment(\.kitchenOpeningSettled, openingSettled)
        .accessibilityHidden(showsAnimatedOpening)
        .overlay {
            if showsAnimatedOpening {
                KitchenLaunchOrbit {
                    finishOpening(animated: true)
                }
                .transition(.opacity)
            }
        }
        .onChange(of: scenePhase) { previous, current in
            if current == .background || (previous == .active && current != .active) {
                finishOpening(animated: false)
            }
        }
        .onChange(of: reduceMotion || voiceOver, initial: true) { _, needsStillOpening in
            if needsStillOpening {
                finishOpening(animated: false)
            }
        }
        .fullScreenCover(isPresented: $showsWelcomeGuide) {
            OnboardingView(purpose: .replay { showsWelcomeGuide = false })
                .environment(\.kitchenOpeningSettled, true)
        }
    }

    private func finishOpening(animated: Bool) {
        guard showsLaunchOrbit else { return }
        let animates = animated && !reduceMotion && !voiceOver
        withAnimation(animates ? .easeOut(duration: 0.24) : nil) {
            showsLaunchOrbit = false
        }
        withAnimation(animates ? .easeOut(duration: 0.46) : nil) {
            openingSettled = true
        }
    }
}

private struct KitchenLaunchOrbit: View {
    let onFinish: () -> Void
    @Environment(\.scenePhase) private var scenePhase
    @EnvironmentObject private var localization: LocalizationStore
    @State private var isCapturing = false

    var body: some View {
        GeometryReader { available in
            let diameter = max(1, min(312, available.size.width - 64, available.size.height * 0.49))
            let cardWidth = max(0, available.size.width - 40)
            let cardHeight = available.size.height * 0.68

            ZStack {
                CarbInTheme.canvas.ignoresSafeArea()
                    .onTapGesture(perform: onFinish)
                    .accessibilityHidden(true)

                VStack(spacing: 12) {
                    ZStack {
                        Rectangle()
                            .fill(CarbInTheme.surface)
                            .overlay {
                                PixelCornerFrame(
                                    color: isCapturing ? CarbInTheme.navy : CarbInTheme.line,
                                    inset: isCapturing ? 12 : 0,
                                    arm: 22,
                                    thickness: 3
                                )
                            }
                            .overlay {
                                Rectangle()
                                    .strokeBorder(CarbInTheme.line.opacity(0.36), lineWidth: 5)
                                    .padding(6)
                                    .opacity(isCapturing ? 1 : 0)
                            }

                        VStack(spacing: 14) {
                            KitchenLoadingArtwork(diameter: diameter, secondsPerTurn: 3.8)
                            Text("MealMirror")
                                .font(CarbInTheme.brand(.largeTitle, size: 34))
                                .foregroundStyle(CarbInTheme.ink)
                        }
                    }
                    .frame(width: cardWidth, height: cardHeight)
                    .scaleEffect(isCapturing ? 0.96 : 1)
                    .contentShape(Rectangle())
                    .onTapGesture(perform: onFinish)
                    .accessibilityHidden(true)

                    Button(action: onFinish) {
                        Text(localization.text("Open MealMirror"))
                            .font(CarbInTheme.reading(.body, size: 17, weight: .bold))
                            .foregroundStyle(CarbInTheme.navy)
                            .padding(.horizontal, 16)
                            .frame(minHeight: 44)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("carbin.launch.open")
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .task(id: scenePhase) {
            guard scenePhase == .active else { return }
            await Task.yield()
            do {
                try await Task.sleep(for: .milliseconds(2500))
                // Frame the artwork like a photo without a full-screen flash.
                withAnimation(.easeOut(duration: 0.16)) {
                    isCapturing = true
                }
                try await Task.sleep(for: .milliseconds(220))
            } catch {
                return
            }
            onFinish()
        }
    }
}

// Only the drawing participates in the arrival. Navigation and accessibility
// stay mounted, including if the scene resigns active during the movement.
struct KitchenOpeningMark: View {
    @Environment(\.kitchenOpeningSettled) private var settled
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver

    var body: some View {
        if reduceMotion || voiceOver || scenePhase != .active {
            KitchenPhotoEmblem(progress: 1)
        } else {
            KitchenPhotoEmblem(progress: settled ? 1 : 0)
        }
    }
}

private enum OnboardingLegalSheet: Int, Identifiable {
    case privacy
    case safety

    var id: Int { rawValue }
}

private enum WelcomePurpose {
    case firstUse((InitialMealEntry) -> Void)
    case replay(() -> Void)
}

private struct OnboardingView: View {
    let purpose: WelcomePurpose
    @EnvironmentObject private var localization: LocalizationStore
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var legalSheet: OnboardingLegalSheet?

    var body: some View {
        GeometryReader { available in
            let size = available.size
            let actionsFirst = size.height < 590 || dynamicTypeSize > .xLarge
            let wide = size.width >= 760 && size.height >= 450 && dynamicTypeSize <= .xLarge
            ScrollView {
                VStack(alignment: .leading, spacing: wide ? 24 : 16) {
                    masthead
                    if wide {
                        HStack(alignment: .center, spacing: 32) {
                            placeSetting
                                .frame(width: min(420, size.width * 0.40),
                                       height: min(440, size.height * 0.62))
                            VStack(alignment: .leading, spacing: 18) {
                                invitation
                                entryActions
                                supportingContent
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    } else if actionsFirst {
                        entryActions
                        invitation
                        supportingContent
                        placeSetting.frame(height: 112)
                    } else {
                        placeSetting.frame(height: min(298, max(144, (size.height - 488) * 0.88)))
                        invitation
                        entryActions
                        supportingContent
                    }
                }
                .foregroundStyle(CarbInTheme.ink)
                .padding(.horizontal, wide ? 28 : 18)
                .padding(.vertical, actionsFirst ? 12 : 20)
                .frame(maxWidth: wide ? 980 : 580)
                .frame(minHeight: size.height, alignment: wide ? .center : .top)
                .frame(maxWidth: .infinity)
            }
        }
        .background(CarbInTheme.canvas.ignoresSafeArea())
        .sheet(item: $legalSheet) { destination in
            NavigationStack {
                Group {
                    switch destination {
                    case .privacy: PrivacyPolicyView()
                    case .safety: MedicalSafetyView()
                    }
                }
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Close") { legalSheet = nil }
                            .accessibilityIdentifier("carbin.onboarding.legal.close")
                    }
                }
            }
        }
    }

    @ViewBuilder private var masthead: some View {
        if localization.availableLanguages.count == 1 {
            welcomeTitle
        } else if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 8) {
                welcomeTitle
                languageMenu
            }
        } else {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) {
                    welcomeTitle.fixedSize()
                    Spacer(minLength: 0)
                    languageMenu.fixedSize()
                }
                VStack(alignment: .leading, spacing: 8) {
                    welcomeTitle
                    languageMenu
                }
            }
        }
    }

    private var languageMenu: some View {
        LanguagePickerMenu(accessibilityIdentifier: "carbin.onboarding.language")
    }

    private var placeSetting: some View {
        WelcomePlaceSetting(isUncovered: legalSheet == nil)
    }

    private var welcomeTitle: some View {
        Text(localization.text("Meet MealMirror"))
            .font(CarbInTheme.display(.largeTitle, size: 34))
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("carbin.onboarding.page.0")
    }

    private var invitation: some View {
        Text(localization.text("Try a meal from our kitchen, or choose a photo of your own."))
            .font(CarbInTheme.reading(.body, size: 17))
            .foregroundStyle(CarbInTheme.mutedInk)
            .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private var entryActions: some View {
        switch purpose {
        case .replay(let finish):
            Button(action: finish) { actionLabel("Done", .check) }
                .buttonStyle(PrimaryActionStyle())
                .accessibilityIdentifier("carbin.onboarding.continue")
        case .firstUse(let enter):
            let hasCamera = CameraAccess.isAvailable
            VStack(alignment: .leading, spacing: 8) {
                if hasCamera {
                    Button { enter(.camera) } label: { actionLabel("Take a photo", .camera) }
                        .buttonStyle(PrimaryActionStyle())
                        .accessibilityIdentifier("carbin.onboarding.camera")
                } else {
                    libraryButton(enter).buttonStyle(PrimaryActionStyle())
                }

                VStack(spacing: 0) {
                    if hasCamera {
                        libraryButton(enter)
                        Divider().padding(.leading, 44)
                    }
                    Button { enter(.practice) } label: {
                        actionLabel("Try a practice meal", .replay)
                    }
                    .accessibilityHint("Opens example meals you can use offline.")
                    .accessibilityIdentifier("carbin.onboarding.practice")
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 16)
                .workbenchSurface(inset: 0)
            }
        }
    }

    private func libraryButton(_ enter: @escaping (InitialMealEntry) -> Void) -> some View {
        Button { enter(.library) } label: { actionLabel("Choose from Photos", .photos) }
            .accessibilityIdentifier("carbin.onboarding.continue")
    }

    private func actionLabel(_ title: LocalizedStringKey, _ icon: PixelKitchenIconKind) -> some View {
        PixelKitchenActionLabel(title: title, kind: icon)
            .font(CarbInTheme.reading(.body, size: 17, weight: .bold))
            .padding(.vertical, 6)
            .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
            .contentShape(Rectangle())
    }

    private var supportingContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(localization.text("Photos can suggest food names. You check carb amounts from a label or a source you trust."))
                .font(CarbInTheme.reading(.body, size: 17))
            Text(localization.text("MealMirror does not recommend insulin doses, corrections, or treatment decisions."))
                .font(CarbInTheme.reading(.subheadline, size: 15))
                .foregroundStyle(CarbInTheme.mutedInk)
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 4) { legalButtons }
            } else {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 16) { legalButtons }
                    VStack(alignment: .leading, spacing: 4) { legalButtons }
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder private var legalButtons: some View {
        legalButton("Privacy", destination: .privacy, identifier: "carbin.onboarding.legal.privacy")
        legalButton("Medical Safety", destination: .safety, identifier: "carbin.onboarding.legal.medical")
    }

    private func legalButton(_ title: LocalizedStringKey, destination: OnboardingLegalSheet,
                             identifier: String) -> some View {
        Button { legalSheet = destination } label: {
            Text(title)
                .font(CarbInTheme.reading(.subheadline, size: 15, weight: .semibold))
                .foregroundStyle(CarbInTheme.navy)
                .frame(minWidth: 44, minHeight: 44, alignment: .leading)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(identifier)
    }
}

// An overhead place setting. The cloth, cutlery and printed pot stay still while
// the painted rim turns. Only the rim participates in the animation.
private struct WelcomePlaceSetting: View {
    let isUncovered: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.accessibilityVoiceOverEnabled) private var voiceOver
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            let diameter = min(size.height * 0.86, size.width * 0.59)
            ZStack {
                WelcomeTableLinen(diameter: diameter)
                ZStack {
                    WelcomeDish()
                        .fill(CarbInTheme.actionShadow.opacity(0.20), style: FillStyle(antialiased: false))
                        .offset(y: max(2, diameter * 0.025))
                    WelcomeDish()
                        .fill(CarbInTheme.line, style: FillStyle(antialiased: false))
                    WelcomeDish()
                        .fill(CarbInTheme.surface, style: FillStyle(antialiased: false))
                        .padding(diameter * 0.012)
                    WelcomeDish()
                        .fill(CarbInTheme.ticket, style: FillStyle(antialiased: false))
                        .padding(diameter * 0.108)
                    WelcomeDish()
                        .fill(CarbInTheme.surface, style: FillStyle(antialiased: false))
                        .padding(diameter * 0.124)
                    if isUncovered && scenePhase == .active && !reduceMotion && !voiceOver {
                        TurningWelcomeRim()
                    } else {
                        WelcomeRim()
                    }
                    // Preserve the existing steam and viewfinder entrance inside the dish.
                    KitchenOpeningMark()
                        .frame(width: diameter * 0.73, height: diameter * 0.73)
                }
                .frame(width: diameter, height: diameter)
            }
            .frame(width: size.width, height: size.height)
        }
        .clipShape(PixelRoundedRectangle(cornerRadius: 18))
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

// Horizontal scan lines give the ceramic a continuous, stepped circumference.
private struct WelcomeDish: Shape {
    func path(in rect: CGRect) -> Path {
        let unit = min(rect.width, rect.height) / 64
        var dish = Path()
        for row in 0..<64 {
            let y = CGFloat(row) + 0.5 - 32
            let span = (32 * 32 - y * y).squareRoot().rounded()
            dish.addRect(CGRect(x: rect.midX - span * unit,
                                y: rect.midY + (CGFloat(row) - 32) * unit,
                                width: 2 * span * unit, height: unit))
        }
        return dish
    }
}

private struct WelcomeRim: View {
    var body: some View {
        Canvas { context, size in
            let side = min(size.width, size.height)
            context.translateBy(x: size.width / 2, y: size.height / 2)
            context.scaleBy(x: side / 100, y: side / 100)
            // Two blue brushmarks and one ochre accent repeat around the china.
            for group in 0..<4 {
                var brush = context
                brush.rotate(by: .degrees(Double(group) * 90 - 18))
                func band(_ start: Double, _ end: Double, color: Color, width: CGFloat) {
                    var path = Path()
                    path.addArc(center: .zero, radius: 44, startAngle: .degrees(start),
                                endAngle: .degrees(end), clockwise: false)
                    brush.stroke(path, with: .color(color), lineWidth: width)
                }
                band(0, 33, color: CarbInTheme.navy, width: 2.5)
                band(40, 50, color: CarbInTheme.basil, width: 2.5)
                band(57, 66, color: CarbInTheme.butter, width: 3.5)
            }
        }
    }
}

private struct TurningWelcomeRim: View {
    @State private var turning = false

    var body: some View {
        WelcomeRim()
            .rotationEffect(.degrees(turning ? 360 : 0))
            .onAppear {
                withAnimation(.linear(duration: 14).repeatForever(autoreverses: false)) {
                    turning = true
                }
            }
    }
}

private struct WelcomeTableLinen: View {
    let diameter: CGFloat

    var body: some View {
        Canvas { context, size in
            let bounds = CGRect(origin: .zero, size: size)
            context.fill(Path(bounds), with: .color(CarbInTheme.basilSoft))
            let thread = max(1, (diameter / 90).rounded())
            // Woven selvedges anchor the far ends of the cloth.
            for inset in [CGFloat(5), 8] {
                for x in [inset * thread, size.width - (inset + 1) * thread] {
                    context.fill(Path(CGRect(x: x, y: 0, width: thread, height: size.height)),
                                 with: .color(CarbInTheme.basil.opacity(inset == 5 ? 0.38 : 0.19)))
                }
            }
            for isFork in [true, false] {
                let unit = diameter / 72
                var tool = context
                tool.translateBy(x: size.width / 2 + (isFork ? -1 : 1) * diameter * 0.68,
                                 y: size.height / 2)
                tool.scaleBy(x: unit, y: unit)
                drawUtensil(isFork: isFork, in: tool)
            }
        }
    }

    private func drawUtensil(isFork: Bool, in context: GraphicsContext) {
        var silhouette = Path()
        silhouette.addRect(CGRect(x: -1.5, y: -7, width: 3, height: 31))
        silhouette.addRect(CGRect(x: -2.5, y: 9, width: 5, height: 14))
        if isFork {
            silhouette.addRect(CGRect(x: -4, y: -16, width: 8, height: 7))
            silhouette.addRect(CGRect(x: -3, y: -10, width: 6, height: 4))
            for x in [-4, -1, 2] {
                silhouette.addRect(CGRect(x: CGFloat(x), y: -25, width: 2, height: 10))
            }
        } else {
            silhouette.addRect(CGRect(x: -2.5, y: -25, width: 5, height: 18))
            silhouette.addRect(CGRect(x: -4.5, y: -23, width: 9, height: 14))
            silhouette.addRect(CGRect(x: -5.5, y: -20, width: 11, height: 8))
        }
        var shadow = context
        shadow.translateBy(x: 1, y: 1)
        shadow.fill(silhouette, with: .color(CarbInTheme.actionShadow.opacity(0.22)))
        context.fill(silhouette, with: .color(CarbInTheme.navy))
        let glint = CGRect(x: isFork ? -3 : -3.5, y: isFork ? -15 : -21,
                           width: isFork ? 5 : 2, height: isFork ? 2 : 8)
        context.fill(Path(glint), with: .color(CarbInTheme.line))
        context.fill(Path(CGRect(x: -1.5, y: 11, width: 1.5, height: 10)),
                     with: .color(CarbInTheme.butter))
    }
}

private struct KitchenPhotoEmblem: View {
    let progress: CGFloat

    var body: some View {
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height)
            ZStack {
                Canvas { context, size in
                    // A 64-unit sprite sheet keeps the stepped corners and steam proportional.
                    let unit = min(size.width, size.height) / 64
                    context.scaleBy(x: unit, y: unit)
                    let bracket = Path { path in
                        path.addRect(CGRect(x: 0, y: 3, width: 2, height: 8))
                        path.addRect(CGRect(x: 2, y: 1, width: 2, height: 3))
                        path.addRect(CGRect(x: 4, y: 0, width: 8, height: 2))
                    }
                    for corner in [CGPoint(x: -1, y: -1), CGPoint(x: 1, y: -1),
                                   CGPoint(x: -1, y: 1), CGPoint(x: 1, y: 1)] {
                        var draw = context
                        draw.translateBy(x: 32 + corner.x * 28,
                                         y: 34 + corner.y * 24)
                        draw.scaleBy(x: -corner.x, y: -corner.y)
                        draw.fill(bracket, with: .color(CarbInTheme.navy))
                    }

                }
                .scaleEffect(0.86 + 0.14 * progress)
                .opacity(0.52 + 0.48 * Double(progress))
                Canvas { context, size in
                    let unit = min(size.width, size.height) / 64
                    context.scaleBy(x: unit, y: unit)
                    // The release button sits on the shoulder above the right-hand bracket.
                    context.fill(Path(CGRect(x: 47, y: 7, width: 8, height: 3)),
                                 with: .color(CarbInTheme.line))
                    context.fill(Path(CGRect(x: 48, y: 6, width: 6, height: 2)),
                                 with: .color(CarbInTheme.butter))

                }
                Canvas { context, size in
                    let unit = min(size.width, size.height) / 64
                    context.scaleBy(x: unit, y: unit)
                    let steam = Path { path in
                        path.addRect(CGRect(x: 0, y: 0, width: 2, height: 3))
                        path.addRect(CGRect(x: 1, y: 3, width: 2, height: 2))
                        path.addRect(CGRect(x: 0, y: 5, width: 2, height: 2))
                    }
                    for origin in [CGPoint(x: 27, y: 6), CGPoint(x: 34, y: 3)] {
                        var draw = context
                        draw.translateBy(x: origin.x, y: origin.y)
                        draw.fill(steam, with: .color(CarbInTheme.line))
                    }
                }
                .offset(y: side * 0.065 * (1 - progress))
                Image("CurryMarkCutout")
                    .resizable()
                    .interpolation(.none)
                    .scaledToFit()
                    .frame(width: side * 0.69, height: side * 0.69)
                    .offset(y: side * 0.045)
            }
            .frame(width: side, height: side)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
