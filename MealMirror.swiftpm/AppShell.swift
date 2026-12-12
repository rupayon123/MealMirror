import AVFAudio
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
    @StateObject private var progress = PracticeProgress()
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
        // Gate the destination, including its keyboard actions, until the iris is open.
        .disabled(showsAnimatedOpening)
        .allowsHitTesting(!showsAnimatedOpening)
        .accessibilityHidden(showsAnimatedOpening)
        .overlayPreferenceValue(KitchenLandingBounds.self) { destination in
            if showsAnimatedOpening {
                KitchenLaunchOrbit(destination: destination) { finishOpening() }
                    .transition(.identity)
            }
        }
        .onChange(of: scenePhase) { previous, current in
            if current == .background || (previous == .active && current != .active) {
                finishOpening()
            }
        }
        .onChange(of: reduceMotion || voiceOver, initial: true) { _, needsStillOpening in
            if needsStillOpening {
                finishOpening()
            }
        }
        .fullScreenCover(isPresented: $showsWelcomeGuide) {
            OnboardingView(purpose: .replay { showsWelcomeGuide = false })
                .environment(\.kitchenOpeningSettled, true)
        }
        .environmentObject(progress)
    }

    private func finishOpening() {
        guard showsLaunchOrbit else { return }
        // The flying logo and the placed logo share this exact frame at handoff.
        var transaction = Transaction(animation: nil)
        transaction.disablesAnimations = true
        withTransaction(transaction) {
            showsLaunchOrbit = false
            openingSettled = true
        }
    }
}

private struct KitchenLaunchOrbit: View {
    private enum Phase: Equatable {
        case loading
        case capturing
        case closed
        case sparkling
        case revealing
    }

    private static let loadingDuration: Duration = .milliseconds(2500)

    let destination: Anchor<CGRect>?
    let onFinish: () -> Void
    @Environment(\.scenePhase) private var scenePhase
    @State private var phase = Phase.loading
    @State private var closure: CGFloat = 0
    @State private var sweep: CGFloat = 0
    @State private var flight: CGFloat = 0
    @State private var loadingDeadline: ContinuousClock.Instant?
    @State private var orbitInCard = false
    @State private var fallbackOpacity = 1.0
    @State private var click: AVAudioPlayer?
    @State private var pop: AVAudioPlayer?

    private var isCapturing: Bool { phase != .loading }

    var body: some View {
        let activePhase = scenePhase == .active ? phase : nil

        GeometryReader { available in
            let cardWidth = min(488, max(0, available.size.width - 40))
            let cardHeight = min(496, available.size.height * 0.76)
            let diameter = max(1, min(352, cardWidth - 36, cardHeight - 112))

            ZStack {
                CarbInTheme.canvas.ignoresSafeArea()

                VStack(spacing: 12) {
                    ZStack {
                        PixelRoundedRectangle(cornerRadius: 34)
                            .fill(CarbInTheme.surface)
                            .shadow(color: CarbInTheme.actionShadow.opacity(0.09), radius: 10, y: 6)

                        VStack(spacing: 14) {
                            // LaunchMark is a 112 pt render of the same pot. FoodOrbitRing
                            // shares its badge scale with the first frame. Move the whole orbit as one.
                            GeometryReader { slot in
                                let frame = slot.frame(in: .named("kitchenLaunchStage"))
                                let startScale = 112 / (diameter * FoodOrbitRing.badgeFraction)
                                KitchenLoadingArtwork(diameter: diameter, secondsPerTurn: 12)
                                    .scaleEffect(orbitInCard ? 1 : startScale)
                                    .offset(
                                        x: orbitInCard ? 0 : available.size.width / 2 - frame.midX,
                                        y: orbitInCard ? 0 : available.size.height / 2 - frame.midY
                                    )
                            }
                            .frame(width: diameter, height: diameter)
                            Text("MealMirror")
                                .font(CarbInTheme.brand(.largeTitle, size: 34))
                                .foregroundStyle(CarbInTheme.ink)
                                .lineLimit(1)
                                .minimumScaleFactor(0.55)
                                .opacity(orbitInCard ? 1 : 0)
                        }
                        .padding(.horizontal, 10)
                    }
                    .frame(width: cardWidth, height: cardHeight)
                    .scaleEffect(isCapturing ? 0.955 : 1)

                    loadingProgress
                        .frame(width: min(156, cardWidth), height: 44)
                        .opacity(isCapturing ? 0 : 1)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .contentShape(Rectangle())
            .opacity(phase == .revealing ? 0 : 1)
            .animation(nil, value: phase == .revealing)
            .overlay {
                GeometryReader { lens in
                    let bounds = CGRect(origin: .zero, size: lens.size)
                    let mark = destination.map { lens[$0] } ?? .zero
                    let onScreen = mark.width > 0 && bounds.contains(mark)
                    let side = min(lens.size.width, lens.size.height) * 0.32
                    let fallback = CGRect(x: bounds.midX - side / 2, y: bounds.midY - side / 2,
                                          width: side, height: side)
                    // In short windows the real plate may be below the fold.
                    // Keep the landing visible without scrolling away from the actions.
                    if !onScreen && phase == .revealing {
                        PorcelainPlate(markFraction: 0.60, showsMark: false)
                            .frame(width: side / 0.60, height: side / 0.60)
                            .position(x: bounds.midX, y: bounds.midY + side * 0.025)
                            .opacity(fallbackOpacity)
                    }
                    KitchenShutter(closure: closure, sweep: sweep, snapped: phase == .sparkling)
                    KitchenFlyingMark(progress: flight, area: lens.size, target: onScreen ? mark : fallback)
                        .opacity(onScreen ? 1 : fallbackOpacity)
                }
                .ignoresSafeArea()
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
            .accessibilityHidden(true)
        }
        .coordinateSpace(name: "kitchenLaunchStage")
        .onDisappear {
            click?.stop()
            click = nil
            pop?.stop()
            pop = nil
        }
        .task(id: activePhase) {
            guard let activePhase, !Task.isCancelled else { return }
            do {
                switch activePhase {
                case .loading:
                    let clock = ContinuousClock()
                    let start = clock.now
                    let deadline = start.advanced(by: Self.loadingDuration)
                    loadingDeadline = deadline
                    // Keep the safe-area centre during the system crossfade. Both
                    // the handoff and movement fit inside the original deadline.
                    try await clock.sleep(until: start.advanced(by: .milliseconds(300)))
                    guard !Task.isCancelled, phase == .loading else { return }
                    withAnimation(.easeInOut(duration: 0.30)) { orbitInCard = true }
                    // Prepare during the orbit so decoding does not delay the snap.
                    try await clock.sleep(until: start.advanced(by: .milliseconds(750)))
                    guard !Task.isCancelled, scenePhase == .active else { return }
                    prepareOpeningSounds()
                    try await clock.sleep(until: deadline)
                    guard !Task.isCancelled else { return }
                    beginCapture()
                case .capturing, .revealing:
                    // The animation completions advance these phases, even on a busy device.
                    break
                case .closed:
                    // Reached only once, after the last blade has fully closed.
                    click?.play()
                    withAnimation(.linear(duration: 0.23), completionCriteria: .removed) {
                        sweep = 1
                    } completion: {
                        if phase == .closed { phase = .sparkling }
                    }
                case .sparkling:
                    try await Task.sleep(for: .milliseconds(320))
                    guard !Task.isCancelled, scenePhase == .active else { return }
                    // The star breaks open on the same update that starts the logo flight.
                    pop?.play()
                    phase = .revealing
                    withAnimation(.timingCurve(0.18, 0.76, 0.32, 1, duration: 0.40)) {
                        closure = 0
                    }
                    withAnimation(.easeOut(duration: 0.12).delay(0.56)) { fallbackOpacity = 0 }
                    withAnimation(.linear(duration: 0.68), completionCriteria: .removed) {
                        flight = 1
                    } completion: {
                        if phase == .revealing { onFinish() }
                    }
                }
            } catch {
                // During interruption the root removes the animated opening.
                return
            }
        }
    }

    private var loadingProgress: some View {
        // The track follows the intro clock.
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: loadingDeadline == nil || isCapturing)) { _ in
            ZStack {
                PixelRoundedRectangle(cornerRadius: 4).fill(CarbInTheme.inset)
                PixelRoundedRectangle(cornerRadius: 4)
                    .fill(CarbInTheme.tomatoAction)
                    .scaleEffect(x: elapsedFraction, y: 1, anchor: .leading)
            }
            .padding(2)
            .overlay { PixelRoundedRectangle(cornerRadius: 4).strokeBorder(CarbInTheme.line, lineWidth: 1) }
            .frame(height: 12)
        }
        .accessibilityHidden(true)
    }

    private var elapsedFraction: CGFloat {
        guard let loadingDeadline else { return 0 }
        let remaining = ContinuousClock().now.duration(to: loadingDeadline)
        return CGFloat(min(1, max(0, 1 - remaining / Self.loadingDuration)))
    }

    private func prepareOpeningSounds() {
        // Silent mode and any audio already playing take priority.
        do {
            try AVAudioSession.sharedInstance().setCategory(.ambient)
        } catch {
            return
        }
        // A missing effect must never suppress the other one or block the opening.
        click = preparedEffect("KitchenShutter", volume: 0.72)
        pop = preparedEffect("KitchenPop", volume: 0.46)
    }

    private func preparedEffect(_ name: String, volume: Float) -> AVAudioPlayer? {
        guard let url = Bundle.module.url(forResource: name, withExtension: "wav"),
              let player = try? AVAudioPlayer(contentsOf: url) else { return nil }
        player.volume = volume
        return player.prepareToPlay() ? player : nil
    }

    private func beginCapture() {
        guard phase == .loading, scenePhase == .active else { return }
        withAnimation(.timingCurve(0.58, 0.05, 0.85, 0.52, duration: 0.34), completionCriteria: .removed) {
            phase = .capturing
            closure = 1
        } completion: {
            if phase == .capturing { phase = .closed }
        }
    }
}

// Native shape layers avoid allocating a full-screen drawing surface at the
// very instant of capture. The eight leaves meet at the centre of the lens.
private struct KitchenShutter: View {
    let closure: CGFloat
    let sweep: CGFloat
    let snapped: Bool

    var body: some View {
        ZStack {
            ForEach(0..<8, id: \.self) { index in
                let blade = LensBlade(index: index, closure: closure)
                blade.fill(index.isMultiple(of: 2)
                           ? Color(red: 0.23, green: 0.17, blue: 0.38)
                           : Color(red: 0.15, green: 0.11, blue: 0.27))
                    .overlay {
                        blade.stroke(Color(red: 0.48, green: 0.39, blue: 0.69), lineWidth: 2)
                    }
            }
            ApertureEdge(closure: closure)
                .stroke(CarbInTheme.butter, lineWidth: 3)

            KitchenGoldSweep(progress: sweep, headOnly: false).fill(CarbInTheme.butter)
            KitchenGoldSweep(progress: sweep, headOnly: true).fill(Color(red: 1, green: 0.97, blue: 0.77))

            // A small reflection at the optical centre instead of a full-screen flash.
            ZStack {
                SnapGlint().fill(Color(red: 0.96, green: 0.48, blue: 0.21))
                    .frame(width: 54, height: 66)
                SnapGlint().fill(Color(red: 1, green: 0.88, blue: 0.52))
                    .frame(width: 43, height: 54)
                SnapGlint().fill(.white).frame(width: 22, height: 28)
                SnapGlint().fill(.white).frame(width: 15, height: 15).offset(x: 24, y: -23)
            }
            .scaleEffect(snapped ? 1 : 0.36)
            .opacity(snapped ? 1 : 0)
            .animation(.easeOut(duration: snapped ? 0.072 : 0.075), value: snapped)
        }
        .clipped()
    }
}

// Quantize to a shared grid. Neighboring blades traverse the same seam in reverse.
private struct LensGeometry {
    let center: CGPoint
    let radius: CGFloat
    let amount: CGFloat
    init(_ rect: CGRect, _ closure: CGFloat) {
        center = CGPoint(x: rect.midX, y: rect.midY)
        radius = hypot(rect.width, rect.height) * 0.56
        amount = min(max(closure, 0), 1)
    }
    var pixel: CGFloat { max(3, min(8, radius / 94)) }

    private func point(_ index: Int, turn: CGFloat, reach: CGFloat) -> CGPoint {
        let angle = (CGFloat(index % 8) + turn - 0.64 * amount) * .pi / 4
        let length = radius * reach / pixel
        return CGPoint(x: center.x + (cos(angle) * length).rounded() * pixel,
                       y: center.y + (sin(angle) * length).rounded() * pixel)
    }

    func tip(_ index: Int) -> CGPoint { point(index, turn: 0, reach: 1 - amount) }
    func rim(_ index: Int) -> CGPoint { point(index, turn: 0.72, reach: 1.55) }

    // Fill whole grid cells along one axis at a time, including at diagonal edges.
    func steps(from a: CGPoint, to b: CGPoint) -> [CGPoint] {
        let dx = ((b.x - a.x) / pixel).rounded()
        let dy = ((b.y - a.y) / pixel).rounded()
        let count = Int(max(abs(dx), abs(dy)))
        guard count > 0 else { return [a] }
        var vertices = [a]
        var previous = a
        for i in 1...count {
            let t = CGFloat(i) / CGFloat(count)
            let next = CGPoint(x: a.x + (t * dx).rounded() * pixel,
                               y: a.y + (t * dy).rounded() * pixel)
            if previous.x != next.x && previous.y != next.y {
                vertices.append(CGPoint(x: next.x, y: previous.y))
            }
            vertices.append(next)
            previous = next
        }
        return vertices
    }

    func seam(_ i: Int) -> [CGPoint] {
        let bend = point(i, turn: 0.20, reach: 1.23 - 0.55 * amount)
        return steps(from: tip(i), to: bend) + steps(from: bend, to: rim(i)).dropFirst()
    }
}

// Each beam follows the same pixel steps as one of the eight closed blades.
// Normalize the visible portion of each seam so all eight meet together.
private struct KitchenGoldSweep: Shape {
    var progress: CGFloat
    let headOnly: Bool
    var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    func path(in rect: CGRect) -> Path {
        var result = Path()
        guard progress > 0, progress < 1 else { return result }
        let lens = LensGeometry(rect, 1)
        let cell = lens.pixel
        let bounds = rect.insetBy(dx: -cell, dy: -cell)
        for i in 0..<8 {
            let pixels = lens.seam(i).prefix(while: bounds.contains)
            guard pixels.count > 1 else { continue }
            let length = CGFloat(pixels.count - 1)
            let head = Int(((1 - progress) * length).rounded())
            let tail = headOnly ? min(head + 1, pixels.count - 1)
                : min(Int(((1 - progress) * 1.95 * length).rounded()), pixels.count - 1)
            let width = headOnly ? cell * 1.38 : cell * 1.02
            for point in pixels[head...max(head, tail)] {
                result.addRect(CGRect(x: point.x - width / 2, y: point.y - width / 2,
                                      width: width, height: width))
            }
        }
        return result
    }
}

// Use the placed mark as the destination, even when the plate is in a side column.
private struct KitchenLandingBounds: PreferenceKey {
    static var defaultValue: Anchor<CGRect>? { nil }
    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
        value = nextValue() ?? value
    }
}

private struct KitchenDropPose {
    let position: CGPoint
    let side: CGFloat

    init(progress: CGFloat, area: CGSize, target: CGRect) {
        let t = min(1, max(0, progress))
        let x = area.width / 2, y = area.height / 2
        let size = min(target.width, target.height)
        let peakSize = min(148, min(area.width, area.height) * 0.32, size * 1.16)
        let travel = min(1, t / 0.59)
        let rise = 1 - pow(1 - travel, 2)
        let horizontal = travel * travel * (3 - 2 * travel)
        let clearance = min(70, max(0, target.midY - size / 2 - 8), size * 0.55)
        let apex = target.midY - clearance
        let fall = min(1, max(0, (t - 0.59) / 0.26))
        let bounce = max(0, (t - 0.85) / 0.15)
        let rebound = sin(.pi * bounce) * min(6, size * 0.05)
        position = CGPoint(x: x + (target.midX - x) * horizontal,
                           y: y + (apex - y) * rise + clearance * fall * fall - rebound)
        let pop = min(1, t / 0.27)
        let growth = 1 - pow(1 - pop, 3)
        let settle = min(1, max(0, (t - 0.27) / 0.58))
        side = peakSize * growth * (1 - settle) + size * settle
    }
}

private struct KitchenFlyingMark: View, Animatable {
    nonisolated var progress: CGFloat
    let area: CGSize
    let target: CGRect
    @Environment(\.colorScheme) private var scheme

    nonisolated var animatableData: CGFloat {
        get { progress }
        set { progress = newValue }
    }

    var body: some View {
        let pose = KitchenDropPose(progress: progress, area: area, target: target)
        ZStack(alignment: .topLeading) {
            if progress > 0 && progress < 0.38 {
                let burst = progress / 0.38
                let radius = (0.43 + burst * 0.67) * min(112, min(area.width, area.height) * 0.29)
                ForEach(0..<8, id: \.self) { i in
                    let angle = (CGFloat(i) + 0.5) * .pi / 4
                    let size = (i.isMultiple(of: 2) ? 15.0 : 9.0) * sin(.pi * burst)
                    SnapGlint().fill(CarbInTheme.butter)
                        .frame(width: size, height: size)
                        .position(x: area.width / 2 + cos(angle) * radius,
                                  y: area.height / 2 + sin(angle) * radius)
                }
            }
            KitchenPotArtwork()
                .frame(width: target.width, height: target.height)
                .scaleEffect(pose.side / max(1, target.width))
                .brightness(scheme == .dark ? -0.14 : 0)
                .position(pose.position)
        }
        .frame(width: area.width, height: area.height)
        .accessibilityHidden(true)
    }
}

private struct LensBlade: Shape {
    let index: Int
    var closure: CGFloat
    var animatableData: CGFloat {
        get { closure }
        set { closure = newValue }
    }

    func path(in rect: CGRect) -> Path {
        let lens = LensGeometry(rect, closure)
        var path = Path()
        path.move(to: lens.tip(index))
        for p in lens.steps(from: lens.tip(index), to: lens.tip(index + 1)) { path.addLine(to: p) }
        for p in lens.seam(index + 1) { path.addLine(to: p) }
        path.addLine(to: lens.rim(index))
        for p in lens.seam(index).reversed() { path.addLine(to: p) }
        path.closeSubpath()
        return path
    }
}

private struct ApertureEdge: Shape {
    var closure: CGFloat
    var animatableData: CGFloat {
        get { closure }
        set { closure = newValue }
    }
    func path(in rect: CGRect) -> Path {
        let lens = LensGeometry(rect, closure)
        var path = Path()
        path.move(to: lens.tip(0))
        for i in 0..<8 {
            for p in lens.steps(from: lens.tip(i), to: lens.tip(i + 1)) { path.addLine(to: p) }
        }
        path.closeSubpath()
        return path
    }
}

private struct SnapGlint: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let dx = rect.width / 11, dy = rect.height / 11
        for (row, inset) in [5, 5, 4, 4, 2, 0, 2, 4, 4, 5, 5].enumerated() {
            path.addRect(CGRect(x: rect.minX + CGFloat(inset) * dx,
                                y: rect.minY + CGFloat(row) * dy,
                                width: CGFloat(11 - 2 * inset) * dx, height: dy))
        }
        return path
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
        let still = reduceMotion || voiceOver || scenePhase != .active || settled
        KitchenPotArtwork()
            .opacity(still ? 1 : 0)
            .anchorPreference(key: KitchenLandingBounds.self, value: .bounds) { $0 }
            .accessibilityHidden(true)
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
            let actionsFirst = size.height < 570 || dynamicTypeSize > .xLarge
            let wide = size.width >= 760 && size.height >= 450 && dynamicTypeSize <= .xLarge
            ScrollView {
                VStack(alignment: .leading, spacing: wide ? 24 : 14) {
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
                        supportingContent
                        placeSetting.frame(height: 112)
                    } else {
                        placeSetting.frame(height: min(262, max(112, (size.height - 534) * 0.80)))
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

    private var masthead: some View {
        HStack(alignment: .center, spacing: 12) {
            welcomeTitle
                .frame(maxWidth: .infinity, alignment: .leading)
            openingTools.fixedSize()
        }
    }

    private var openingTools: some View {
        HStack(spacing: 10) {
            if localization.availableLanguages.count > 1 {
                LanguagePickerMenu(accessibilityIdentifier: "carbin.onboarding.language", iconOnly: true)
            }
            KitchenAppearanceMenu(identifier: "carbin.onboarding.appearance")
        }
    }

    private var placeSetting: some View {
        WelcomePlaceSetting()
    }

    private var welcomeTitle: some View {
        Text(localization.text("Meet MealMirror"))
            .font(CarbInTheme.display(.largeTitle, size: 34))
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("carbin.onboarding.page.0")
    }

    private var invitation: some View {
        Text(localization.text("What’s on your plate?"))
            .font(CarbInTheme.reading(.title2, size: 23, weight: .bold))
            .foregroundStyle(CarbInTheme.ink)
            .accessibilityAddTraits(.isHeader)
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
            VStack(alignment: .leading, spacing: 13) {
                if hasCamera {
                    Button { enter(.camera) } label: { actionLabel("Take a photo", .camera) }
                        .buttonStyle(PrimaryActionStyle())
                        .accessibilityIdentifier("carbin.onboarding.camera")
                } else {
                    libraryButton(enter).buttonStyle(PrimaryActionStyle())
                }

                if hasCamera {
                    libraryButton(enter).buttonStyle(SecondaryActionStyle())
                }
                Button { enter(.name) } label: { actionLabel("Type a food name", .details) }
                    .buttonStyle(SecondaryActionStyle())
                    .accessibilityIdentifier("carbin.onboarding.name")
                KitchenPracticeButton { enter(.practice) }
                    .accessibilityIdentifier("carbin.onboarding.practice")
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
            .frame(maxWidth: .infinity, minHeight: 36, alignment: .center)
            .contentShape(Rectangle())
    }

    private var supportingContent: some View {
        VStack(alignment: .leading, spacing: 12) {
            KitchenPhotoGuidance()
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 4) { legalButtons }
            } else {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 22) { legalButtons }.frame(maxWidth: .infinity)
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

// The plate, fork, and spoon use the same scale and baseline in every layout.
// Only the original pot makes an entrance. The table stays still.
struct WelcomePlaceSetting: View {
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        GeometryReader { proxy in
            let size = proxy.size
            let diameter = min(size.width * 0.59, size.height * 0.86)
            let dark = scheme == .dark
            ZStack {
                LinearGradient(colors: dark
                    ? [Color(red: 0.10, green: 0.32, blue: 0.31), Color(red: 0.06, green: 0.21, blue: 0.25)]
                    : [Color(red: 0.85, green: 0.98, blue: 0.93), Color(red: 0.62, green: 0.89, blue: 0.82)],
                    startPoint: .topLeading, endPoint: .bottomTrailing)
                HStack(spacing: diameter * 0.105) {
                    PlaceUtensil(fork: true)
                        .frame(width: diameter * 0.15, height: diameter * 0.75)
                    PorcelainPlate()
                        .frame(width: diameter, height: diameter)
                    PlaceUtensil(fork: false)
                        .frame(width: diameter * 0.15, height: diameter * 0.75)
                }
                .environment(\.layoutDirection, .leftToRight)
            }
            .clipShape(RoundedRectangle(cornerRadius: min(32, diameter * 0.17), style: .continuous))
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

struct PorcelainPlate: View {
    var markFraction: CGFloat = 0.60
    var showsMark = true
    var plateStyle: String? = nil
    @EnvironmentObject private var progress: PracticeProgress
    @Environment(\.colorScheme) private var scheme
    var body: some View {
        GeometryReader { proxy in
            let side = min(proxy.size.width, proxy.size.height)
            ZStack {
                Canvas { context, size in
                    // Integer scan lines keep every change of direction on the sprite grid.
                    // The miniature has a wider clear well for Home's larger mark.
                    let small = side < 76
                    let half = small ? 28 : 40
                    let unit = min(size.width, size.height) / CGFloat(2 * half)
                    context.scaleBy(x: unit, y: unit)
                    let crisp = FillStyle(antialiased: false)
                    func disk(_ radius: Int, _ dy: Int, _ color: Color) {
                        var path = Path()
                        for row in -radius..<radius {
                            let y = CGFloat(row) + 0.5
                            let dx = (CGFloat(radius * radius) - y * y).squareRoot().rounded()
                            path.addRect(CGRect(x: CGFloat(half) - dx, y: CGFloat(half + dy + row),
                                                width: dx * 2, height: 1))
                        }
                        context.fill(path, with: .color(color), style: crisp)
                    }
                    // A low foot, white lip, cobalt stripe and inset porcelain well.
                    disk(half, 0, Tableware.ink)
                    disk(half - 1, 0, Tableware.shade)
                    disk(half - 2, -1, Tableware.foam)
                    disk(half - 3, -1, Tableware.cobalt)
                    disk(half - 5, -1, .white)
                    if !small {
                        disk(32, -1, Tableware.mist)
                        disk(30, 0, Tableware.foam)
                        // Two broken reflections follow the upper left of the glaze.
                        var glints = Path()
                        glints.addRect(CGRect(x: 22, y: 7, width: 3, height: 1))
                        glints.addRect(CGRect(x: 25, y: 6, width: 2, height: 1))
                        glints.addRect(CGRect(x: 17, y: 10, width: 2, height: 1))
                        context.fill(glints, with: .color(Tableware.glint), style: crisp)
                    }
                }
                .shadow(color: CarbInTheme.actionShadow.opacity(0.24), radius: side * 0.04, y: side * 0.03)
                PracticeRim(style: plateStyle ?? progress.plate)
                    .accessibilityHidden(true)
                    .allowsHitTesting(false)
                if showsMark {
                    KitchenOpeningMark()
                        .frame(width: side * markFraction, height: side * markFraction)
                        .offset(y: -side * 0.015)
                }
            }
            .brightness(scheme == .dark ? -0.14 : 0)
        }
    }
}

private enum Tableware {
    static let ink = Color(red: 0.20, green: 0.14, blue: 0.32)
    static let shade = Color(red: 0.49, green: 0.53, blue: 0.75)
    static let mist = Color(red: 0.76, green: 0.81, blue: 0.94)
    static let foam = Color(red: 0.98, green: 0.98, blue: 1.00)
    static let cobalt = Color(red: 0.33, green: 0.25, blue: 0.66)
    static let enamel = Color(red: 0.55, green: 0.46, blue: 0.87)
    static let glint = Color(red: 0.72, green: 0.69, blue: 1.00)
}

private struct PlaceUtensil: View {
    let fork: Bool
    @Environment(\.colorScheme) private var scheme

    // Each tuple gives a run of identical rows in an 18 × 90 sprite.
    // Four equal tines leave two clear cells between each pair.
    private static let forkHead: [(Int, String)] = [
        (1,  ".k....k....k....k."),
        (1,  "kkk..kkk..kkk..kkk"),
        (15, "kwk..kwk..kwk..kwk"),
        (1,  "kwkkkkwkkkkwkkkkwk"),
        (1,  "kwwmmwwmmwwmmwwmsk"),
        (3,  "kwwmmmmmmmmmmmmssk"),
        (1,  "kwwmmmmmmmmmmmsssk"),
        (1,  ".kwwmmmmmmmmmsssk."),
        (1,  ".kmwwmmmmmmmssssk."),
        (1,  "..kmmwwmmmmssssk.."),
        (1,  "...kmmmmmmssssk..."),
        (1,  "....kkmmmssskk...."),
        (2,  "......kwmmsk......")
    ]
    private static let spoonHead: [(Int, String)] = [
        (1,  "......kkkkkk......"),
        (1,  "....kkwwwwmmkk...."),
        (1,  "...kwwwwwwmmmmk..."),
        (1,  "..kwwwmmmmmmsmsk.."),
        (2,  "..kwwmmssssssmsk.."),
        (2,  ".kwwmmsssssmmmmsk."),
        (2,  ".kwmmsssmmmmmmmsk."),
        (3,  "kwmmsssmmmmmmmmmsk"),
        (4,  "kwmmssmmmmmmwwwmsk"),
        (3,  "kwmmmmmmmmmwwwwmsk"),
        (2,  "kwmmmmmmmmwwwwmmsk"),
        (2,  ".kwmmmmmwwwwwmmsk."),
        (1,  ".kwwmmwwwwwwmmssk."),
        (1,  "..kwwwwwwwmmmssk.."),
        (1,  "...kwwwwmmmsssk..."),
        (1,  "....kkmmmssskk...."),
        (2,  "......kwmmsk......")
    ]
    private static let handle: [(Int, String)] = [
        (13, ".......kwsk......."),
        (1,  "......kkkkkk......"),
        (1,  ".....kggggcck....."),
        (2,  ".....kgccccck....."),
        (1,  ".....kkkkkkkk....."),
        (1,  ".....kwbbbbok....."),
        (1,  ".....kbbbbbok....."),
        (1,  ".....kkkkkkkk....."),
        (2,  ".....kggcccck....."),
        (20, ".....kgccccdk....."),
        (2,  ".....kcccccdk....."),
        (8,  "....kcgccccddk...."),
        (4,  "....kccccccddk...."),
        (1,  "....kcccccdddk...."),
        (1,  ".....kddddddk....."),
        (1,  "......kkkkkk......")
    ]

    var body: some View {
        Canvas { context, size in
            let unit = min(size.width / 18, size.height / 90)
            context.translateBy(x: (size.width - 18 * unit) / 2, y: (size.height - 90 * unit) / 2)
            context.scaleBy(x: unit, y: unit)
            let rows = (fork ? Self.forkHead : Self.spoonHead) + Self.handle
            let palette: [(Character, Color)] = [
                ("k", Tableware.ink), ("w", .white), ("m", Tableware.mist), ("s", Tableware.shade),
                ("g", Tableware.glint), ("c", scheme == .dark ? Tableware.enamel : Tableware.cobalt),
                ("d", Color(red: 0.25, green: 0.18, blue: 0.50)),
                ("b", CarbInTheme.butter), ("o", Color(red: 0.87, green: 0.48, blue: 0.20))
            ]
            var paths: [Character: Path] = [:]
            var y = 0
            for (count, row) in rows {
                for (x, cell) in row.enumerated() where cell != "." {
                    let rect = CGRect(x: CGFloat(x), y: CGFloat(y), width: 1, height: CGFloat(count))
                    paths[cell, default: Path()].addRect(rect)
                }
                y += count
            }
            for (symbol, color) in palette {
                if let path = paths[symbol] {
                    context.fill(path, with: .color(color), style: FillStyle(antialiased: false))
                }
            }
        }
        .brightness(scheme == .dark ? -0.07 : 0)
        .shadow(color: CarbInTheme.actionShadow.opacity(0.20), radius: 1.5, y: 2)
    }
}

/// The same two promises on first use and when returning to a new meal.
struct KitchenPhotoGuidance: View {
    @EnvironmentObject private var localization: LocalizationStore

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label {
                Text(localization.text("Photos can suggest food names. You check carb amounts from a label or a source you trust."))
                    .font(CarbInTheme.reading(.body, size: 16, weight: .semibold))
            } icon: {
                PixelKitchenIcon(kind: .nutritionLabel).frame(width: 26, height: 26)
            }
            Divider()
            Label {
                Text(localization.text("MealMirror does not recommend insulin doses, corrections, or treatment decisions."))
                    .font(CarbInTheme.reading(.subheadline, size: 15))
                    .foregroundStyle(CarbInTheme.mutedInk)
            } icon: {
                PixelKitchenIcon(kind: .medical).frame(width: 26, height: 26)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(CarbInTheme.surface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .fixedSize(horizontal: false, vertical: true)
    }
}
