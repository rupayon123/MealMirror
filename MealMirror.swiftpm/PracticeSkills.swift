import SwiftUI

/// Practice never observes a meal, a portion size, or a glucose reading.
/// The presence of this one preference means the user chose to remember progress.
@MainActor
final class PracticeProgress: ObservableObject {
    private static let key = "mealmirror.practice.plates.v1"
    private static let skills: Set<String> = ["serving", "label", "compare"]
    static let plates = ["classic", "berry", "sky"]

    private let defaults: UserDefaults
    @Published private(set) var enabled = false
    @Published private(set) var remember = false
    @Published private(set) var done: Set<String> = []
    @Published private(set) var plate = "classic"
    var points: Int { done.count * 5 }

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        guard let saved = defaults.dictionary(forKey: Self.key),
              let flags = saved["done"] as? [String], let style = saved["plate"] as? String
        else { return }
        done = Self.skills.intersection(flags)
        enabled = true
        remember = true
        if unlocked(style) { plate = style }
    }

    func setEnabled(_ value: Bool) {
        enabled = value
        if !value {
            done = []
            plate = "classic"
            setRemember(false)
        }
    }

    func setRemember(_ value: Bool) {
        remember = enabled && value
        if remember { saveIfRequested() }
        else { defaults.removeObject(forKey: Self.key) }
    }

    @discardableResult
    func award(_ key: String) -> Bool {
        guard enabled, Self.skills.contains(key), !done.contains(key) else { return false }
        done.insert(key)
        saveIfRequested()
        return true
    }

    func unlocked(_ style: String) -> Bool {
        guard let needed = Self.plates.firstIndex(of: style) else { return false }
        return done.count >= needed
    }

    func selectPlate(_ style: String) {
        guard enabled, unlocked(style) else { return }
        plate = style
        saveIfRequested()
    }

    private func saveIfRequested() {
        guard remember && enabled else { return }
        defaults.set(["done": done.sorted(), "plate": plate] as [String: Any], forKey: Self.key)
    }
}

// These packages are invented teaching examples. Their numbers never enter a review.
private struct ServingExample: Hashable, Identifiable {
    let id: String
    let name: String
    let serving: String
    let pack: String
    let units: Int
    let groups: Int
    let packFirst: Bool

    static let choices = [
        Self(id: "tofu", name: "Tofu", serving: "3 cubes", pack: "12 cubes", units: 3, groups: 4, packFirst: true),
        Self(id: "roti", name: "Roti", serving: "1 roti", pack: "4 rotis", units: 1, groups: 4, packFirst: false),
        Self(id: "dumplings", name: "Dumplings", serving: "2 dumplings", pack: "8 dumplings", units: 2, groups: 4, packFirst: true),
        Self(id: "tortillas", name: "Tortillas", serving: "2 tortillas", pack: "6 tortillas", units: 2, groups: 3, packFirst: false),
        Self(id: "dal", name: "Dal", serving: "1 cup", pack: "2 cups", units: 1, groups: 2, packFirst: false),
        Self(id: "pita", name: "Pita", serving: "1 pita", pack: "3 pitas", units: 1, groups: 3, packFirst: true)
    ]
}

struct PracticeSkillsView: View {
    let startLabel: () -> Void
    let startPortion: () -> Void
    let showHome: () -> Void

    @EnvironmentObject private var progress: PracticeProgress
    @EnvironmentObject private var localization: LocalizationStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var type
    @State private var path: [Step] = []
    @State private var lastExample: ServingExample?
    @State private var earned = false
    @State private var confirmClear = false
    @AccessibilityFocusState private var focusSummary: Bool

    init(startLabel: @escaping () -> Void, startPortion: @escaping () -> Void, showHome: @escaping () -> Void) {
        self.startLabel = startLabel
        self.startPortion = startPortion
        self.showHome = showHome
    }

    private enum Step: Hashable {
        case foods
        case serving(ServingExample)
        case count(ServingExample)
    }

    private var heading: Font { CarbInTheme.reading(.title2, size: 24, weight: .bold) }
    private var title: Font { CarbInTheme.reading(.headline, size: 18, weight: .bold) }
    private var detail: Font { CarbInTheme.reading(.subheadline, size: 15, weight: .semibold) }

    var body: some View {
        NavigationStack(path: $path) {
            GeometryReader { space in
                let wide = space.size.width >= 620 && type <= .xxLarge
                let layout = wide ? AnyLayout(HStackLayout(alignment: .top, spacing: 28))
                                  : AnyLayout(VStackLayout(spacing: 14))
                ScrollView {
                    practiceContent(wide: wide, layout: layout)
                }
                .id(progress.enabled)
                .background(CarbInTheme.canvas)
            }
            .navigationTitle(localization.text("Practice points"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(localization.text("Close")) { dismiss() }
                        .accessibilityIdentifier("practice.close")
                }
            }
            .navigationDestination(for: Step.self) { step in
                switch step {
                case .foods:
                    foods
                case .serving(let food):
                    ServingExercise(food: food, counting: false, chooseAnother: { path = [.foods] }) {
                        earned = progress.award("serving")
                        lastExample = food
                        path.removeAll()
                    }
                case .count(let food):
                    ServingExercise(food: food, counting: true, chooseAnother: { path = [.foods] }) {
                        path.removeAll()
                    }
                }
            }
            .alert(localization.text("Turn off practice points?"), isPresented: $confirmClear) {
                Button(localization.text("Turn off and clear points"), role: .destructive) {
                    lastExample = nil
                    earned = false
                    progress.setEnabled(false)
                }
                Button(localization.text("Cancel"), role: .cancel) {}
            } message: {
                Text(localization.text("This clears your points and plate style. Your meals and draft stay the same."))
            }
        }
        .font(CarbInTheme.reading(.body, size: 17))
        .foregroundStyle(CarbInTheme.ink)
        .tint(CarbInTheme.navy)
    }

    private func summary(wide: Bool) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            if !type.isAccessibilitySize {
                WelcomePlaceSetting()
                    .frame(height: wide ? 223 : (progress.enabled ? 126 : 158))
            }
            if progress.enabled {
                balanceSummary
                if !type.isAccessibilitySize { platePicker }
            } else if let food = lastExample {
                Text(localization.text("You found the serving size. One serving is %@.", arguments: localization.text(food.serving)))
                    .font(title)
                    .foregroundStyle(CarbInTheme.basil)
                    .accessibilityFocused($focusSummary)
            } else {
                Text(localization.text("Try a skill and get 5 points. Each skill counts once."))
                    .font(title)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .task(id: path.isEmpty) {
            if path.isEmpty && (progress.enabled || lastExample != nil) { focusSummary = true }
        }
    }

    private func practiceContent(wide: Bool, layout: AnyLayout) -> some View {
        return layout {
            summary(wide: wide)
            VStack(spacing: 16) {
                lessons
                if progress.enabled && type.isAccessibilitySize { platePicker }
                if progress.enabled { preferences } else { optIn }
            }
            .frame(maxWidth: .infinity)
        }
        .padding(16)
        .frame(maxWidth: wide ? 830 : 520)
        .frame(maxWidth: .infinity)
    }

    private var balanceSummary: some View {
        return VStack(alignment: .leading, spacing: 8) {
            let layout: AnyLayout = type > .xxLarge ? AnyLayout(VStackLayout(alignment: .leading))
                                        : AnyLayout(HStackLayout())
            layout {
                Text(localization.text("%lld points", arguments: Int64(progress.points)))
                    .font(heading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(progress.done.isEmpty ? localization.text("3 skills")
                     : localization.text("Level %lld", arguments: Int64(progress.done.count)))
                    .foregroundStyle(CarbInTheme.navy)
                    .font(detail)
            }
            HStack(spacing: 5) {
                ForEach(0..<3, id: \.self) { index in
                    let cell = PixelRoundedRectangle(cornerRadius: 3)
                    cell.fill(index < progress.done.count ? CarbInTheme.butter : CarbInTheme.inset)
                        .overlay(cell.strokeBorder(CarbInTheme.controlLine))
                        .frame(height: 10)
                }
            }
            .accessibilityHidden(true)
            Text(rewardLine).font(detail)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(localization.text("%lld points", arguments: Int64(progress.points)))
        .accessibilityValue(balanceDetail)
        .accessibilityFocused($focusSummary)
        .accessibilityIdentifier("practice.balance")
    }

    private func plateButton(_ style: String) -> some View {
        let active = style == progress.plate
        let locked = !progress.unlocked(style)
        let name: String = style == "berry" ? "Berry" : (style == "sky" ? "Sky" : "Classic")
        let needed: Int64 = style == "berry" ? 5 : 10
        let state: String = locked ? localization.text("%lld points", arguments: needed)
                           : localization.text(active ? "In use" : "Choose")
        return Button {
            earned = false
            progress.selectPlate(style)
        } label: {
            plateLabel(style, name: name, state: state, active: active, locked: locked)
        }
        .buttonStyle(.plain)
        .disabled(locked)
        .accessibilityLabel(localization.text(name))
        .accessibilityValue(locked ? localization.text("Unlock at %@", arguments: state) : state)
        .accessibilityAddTraits(active ? .isSelected : [])
        .accessibilityIdentifier("practice.plate.\(style)")
    }

    private func plateLabel(_ style: String, name: String, state: String, active: Bool, locked: Bool) -> some View {
        let border: CGFloat = active ? 2 : 1
        return VStack(spacing: 4) {
            PorcelainPlate(plateStyle: style)
                .frame(width: 52, height: 52)
                .accessibilityHidden(true)
            Text(localization.text(name)).font(CarbInTheme.reading(.headline, size: 16, weight: .bold))
            HStack(spacing: 3) {
                if active || locked {
                    Image(systemName: locked ? "lock.fill" : "checkmark").accessibilityHidden(true)
                }
                Text(state)
            }
            .font(CarbInTheme.reading(.caption1, size: 13, weight: .bold))
        }
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity)
        .padding(.vertical, 10)
        .foregroundStyle(active ? CarbInTheme.basil : CarbInTheme.ink)
        .background(active ? CarbInTheme.basilSoft : CarbInTheme.surface,
                    in: PixelRoundedRectangle(cornerRadius: 16))
        .overlay(PixelRoundedRectangle(cornerRadius: 16)
            .strokeBorder(active ? CarbInTheme.basil : CarbInTheme.controlLine, lineWidth: border))
    }

    private var balanceDetail: String {
        let level = progress.done.isEmpty ? localization.text("3 skills")
                  : localization.text("Level %lld", arguments: Int64(progress.done.count))
        return [level, rewardLine].joined(separator: ". ")
    }

    private var rewardLine: String {
        if earned { return localization.text("You found the serving size. +5 points!") }
        switch progress.done.count {
        case 1: return localization.text("Berry is yours. One more skill unlocks Sky.")
        case 2: return localization.text("Sky is yours. Choose any plate.")
        case 3: return localization.text("You tried all three skills!")
        default: return localization.text("Try a skill to unlock the Berry plate.")
        }
    }

    private var platePicker: some View {
        let layout = type > .xLarge ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 8))
        return layout {
            ForEach(PracticeProgress.plates, id: \.self) { style in
                plateButton(style)
            }
        }
    }

    private var lessons: some View {
        VStack(spacing: 0) {
            if let food = lastExample {
                lesson(localization.text("Try next · %@", arguments: localization.text(food.name)),
                       localization.text("How many servings in the pack?"), "practice.count") {
                    PracticeFoodArt(key: food.id)
                } action: {
                    earned = false
                    path.append(.count(food))
                }
                Divider()
            }
            lesson(localization.text("Find a serving size"), subtitle("serving", "Pick a food you know."),
                   "practice.foods") {
                PracticeFoodArt(key: lastExample?.id ?? "tofu")
            } action: {
                earned = false
                path.append(.foods)
            }
            Divider()
            lesson(localization.text("Check a label"), subtitle("label", "Find the carbs for one slice."),
                   "practice.label") {
                PixelKitchenIcon(kind: .nutritionLabel)
            } action: { startLabel() }
            Divider()
            lesson(localization.text("Compare portions"), subtitle("compare", "Try two sizes. Any order."),
                   "practice.compare") {
                PixelKitchenIcon(kind: .adjust)
            } action: { startPortion() }
        }
        .padding(.horizontal, 14)
        .workbenchSurface(inset: 0)
    }

    private func subtitle(_ key: String, _ task: String) -> String {
        localization.text(progress.done.contains(key) ? "Done · 5 points earned" : task)
    }

    private func lesson<Art: View>(_ name: String, _ text: String, _ id: String,
                                   @ViewBuilder icon: () -> Art, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 12) {
                icon().frame(width: 32, height: 32).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 2) {
                    Text(name).font(title)
                    Text(text).font(detail).foregroundStyle(CarbInTheme.mutedInk)
                }
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(systemName: "chevron.forward").font(.body.bold()).accessibilityHidden(true)
            }
            .padding(.vertical, 11)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(id)
    }

    @ViewBuilder private var optIn: some View {
        Text(localization.text("All foods belong. Points are for practice only. You can try everything with points off."))
            .font(detail)
        Button {
            progress.setEnabled(true)
        } label: {
            HStack {
                PracticeFoodArt(key: "star").frame(width: 26, height: 26).accessibilityHidden(true)
                Text(localization.text("Turn on practice points"))
            }
        }
        .buttonStyle(PrimaryActionStyle())
        .accessibilityIdentifier("practice.enable")
        Button(localization.text("Keep points off")) { dismiss() }.frame(minHeight: 44)
    }

    @ViewBuilder private var preferences: some View {
        Button(localization.text("See my plate on Home"), action: showHome)
            .buttonStyle(SecondaryActionStyle())
            .accessibilityIdentifier("practice.home")
        VStack(alignment: .leading, spacing: 4) {
            Toggle(localization.text("Remember my points here"),
                   isOn: Binding(get: { progress.remember }, set: { progress.setRemember($0) }))
                .font(title)
                .tint(CarbInTheme.basilAction)
                .accessibilityIdentifier("practice.remember")
            Text(localization.text(progress.remember
                ? "Only skills and your plate are saved on this device."
                : "Off · Points clear when the app closes."))
                .font(detail)
                .foregroundStyle(CarbInTheme.mutedInk)
        }
        Button(localization.text("Turn off points")) { confirmClear = true }
            .frame(minHeight: 44)
            .accessibilityIdentifier("practice.disable")
    }

    private var foods: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 15) {
                Text(localization.text("Pick a food you know")).font(heading).accessibilityAddTraits(.isHeader)
                Text(localization.text("Which example would you like to try?"))
                LazyVGrid(columns: [GridItem(.adaptive(minimum: type > .xLarge ? 250 : 130), spacing: 12)], spacing: 14) {
                    ForEach(ServingExample.choices) { food in
                        Button {
                            path.append(.serving(food))
                        } label: {
                            VStack(spacing: 6) {
                                PracticeFoodArt(key: food.id).frame(width: 48, height: 48).accessibilityHidden(true)
                                Text(localization.text(food.name))
                            }
                        }
                        .buttonStyle(SecondaryActionStyle())
                        .accessibilityIdentifier("practice.food.\(food.id)")
                    }
                }
                Text(localization.text("Any choice works. These are made-up packages."))
                    .font(detail)
                    .foregroundStyle(CarbInTheme.mutedInk)
                Button(localization.text("Skip this practice")) { path.removeAll() }
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .padding(16)
            .frame(maxWidth: 550)
            .frame(maxWidth: .infinity)
        }
        .background(CarbInTheme.canvas)
        .navigationTitle(localization.text("Practice foods"))
        .navigationBarTitleDisplayMode(.inline)
    }
}

private struct ServingExercise: View {
    let food: ServingExample
    let counting: Bool
    let chooseAnother: () -> Void
    let finish: () -> Void

    @EnvironmentObject private var localization: LocalizationStore
    @Environment(\.dynamicTypeSize) private var type
    @State private var hint = false
    @State private var solved = false
    @AccessibilityFocusState private var focusFeedback: Bool

    private var serving: String { localization.text(food.serving) }
    private var pack: String { localization.text(food.pack) }
    private var title: Font { CarbInTheme.reading(.headline, size: 18, weight: .bold) }
    private var detail: Font { CarbInTheme.reading(.subheadline, size: 15, weight: .semibold) }

    var body: some View {
        GeometryReader { geometry in
            let wide = geometry.size.width >= 620 && type <= .xxLarge
            let layout = wide ? AnyLayout(HStackLayout(alignment: .top, spacing: 24))
                              : AnyLayout(VStackLayout(spacing: 20))
            ScrollViewReader { reader in
                ScrollView {
                    layout {
                        receipt
                        VStack(alignment: .leading, spacing: 14) {
                            Text(localization.text(counting ? "How many servings?" : "What’s one serving?"))
                                .font(CarbInTheme.reading(.title2, size: 24, weight: .bold))
                                .accessibilityAddTraits(.isHeader)
                            Text(counting
                                 ? localization.text("One serving is %@. How many servings are in the whole pack?", arguments: serving)
                                 : localization.text("Find “Serving size” on this label."))
                            if hint || solved {
                                feedback.id("feedback")
                            }
                            if solved {
                                Button(localization.text("Done"), action: finish)
                                    .buttonStyle(PrimaryActionStyle())
                                    .accessibilityIdentifier("practice.count.done")
                            } else {
                                answers
                            }
                            if !counting {
                                Text(localization.text("The serving size tells you what the label covers. You decide how much you eat."))
                                    .font(detail)
                                    .foregroundStyle(CarbInTheme.mutedInk)
                            }
                            Button(localization.text("Choose another food"), action: chooseAnother)
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .accessibilityIdentifier("practice.another")
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .padding(16)
                    .frame(maxWidth: wide ? 830 : 510)
                    .frame(maxWidth: .infinity)
                }
                .onChange(of: hint) { _, show in
                    if show { reader.scrollTo("feedback") }
                }
                .onChange(of: solved) { _, show in
                    if show {
                        reader.scrollTo("feedback")
                        focusFeedback = true
                    }
                }
            }
            .background(CarbInTheme.canvas)
        }
        .navigationTitle(localization.text("Practice label"))
        .navigationBarTitleDisplayMode(.inline)
    }

    private var receipt: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                PracticeFoodArt(key: food.id).frame(width: 46, height: 46)
                Text(localization.text("%@ · Practice label", arguments: localization.text(food.name)))
                    .font(title)
                    .accessibilityAddTraits(.isHeader)
            }
            Rectangle().fill(CarbInTheme.ink).frame(height: 3).accessibilityHidden(true)
            line(localization.text("In the pack"), pack)
            Divider()
            line(localization.text("Serving size"), serving)
            Text(localization.text("Made-up example. Your label may be different."))
                .font(detail)
                .foregroundStyle(CarbInTheme.mutedInk)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .mealTicket()
    }

    private func line(_ label: String, _ amount: String) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack {
                Text(label).fixedSize()
                Spacer(minLength: 10)
                Text(amount).fixedSize()
            }
            VStack(alignment: .leading, spacing: 3) {
                Text(label).font(detail)
                Text(amount)
            }
        }
        .font(title)
        .accessibilityElement(children: .combine)
    }

    private var answers: some View {
        let layout = type > .xLarge ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: 10))
        return layout {
            if counting {
                ForEach(2...4, id: \.self) { number in
                    Button {
                        if number == food.groups { solved = true }
                        else { hint = true; focusFeedback = true }
                    } label: {
                        Text(number, format: .number)
                    }
                    .accessibilityLabel(localization.text("%lld servings", arguments: Int64(number)))
                    .accessibilityIdentifier("practice.count.\(number)")
                }
            } else {
                ForEach(food.packFirst ? [false, true] : [true, false], id: \.self) { correct in
                    Button(correct ? serving : pack) {
                        if correct { finish() }
                        else { hint = true; focusFeedback = true }
                    }
                    .accessibilityIdentifier(correct ? "practice.serving.correct" : "practice.serving.pack")
                }
            }
        }
        .buttonStyle(SecondaryActionStyle())
    }

    private var feedback: some View {
        VStack(alignment: .leading, spacing: 10) {
            if counting {
                // One mark per unit, one tray per serving. The full-food sprites
                // show stacks, so they cannot be reused as single-unit counters.
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 98), spacing: 8)], spacing: 8) {
                    ForEach(0..<food.groups, id: \.self) { _ in
                        HStack(spacing: 3) {
                            ForEach(0..<food.units, id: \.self) { _ in
                                PracticeUnit(key: food.id).frame(width: 24, height: 24)
                            }
                        }
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(CarbInTheme.surface, in: PixelRoundedRectangle(cornerRadius: 10))
                        .overlay(PixelRoundedRectangle(cornerRadius: 10).strokeBorder(CarbInTheme.controlLine))
                    }
                }
                .accessibilityHidden(true)
            }
            if solved {
                Text(localization.text("%lld servings of %@ make %@.", arguments: Int64(food.groups), serving, pack))
                    .font(title)
                Text(localization.text("That’s the whole pack. How much you eat is up to you."))
            } else if counting {
                Text(localization.text("Count groups of %@ until you get to %@. Try again.", arguments: serving, pack))
                // A nonvisual learner can count the same groups as a sighted learner.
                Text(Array(repeating: serving, count: food.groups).joined(separator: " · "))
                    .font(detail)
            } else {
                Text(localization.text("That’s the whole pack. Look at the line that says “Serving size”. Try again."))
            }
        }
        .font(detail)
        .frame(maxWidth: .infinity, alignment: .leading)
        .workbenchSurface(inset: 14, fill: solved ? CarbInTheme.basilSoft : CarbInTheme.ticket)
        .accessibilityElement(children: .combine)
        .accessibilityFocused($focusFeedback)
        .accessibilityIdentifier(solved ? "practice.count.success" : "practice.hint")
    }
}

private struct PracticeUnit: View {
    let key: String
    var body: some View {
        Canvas { context, size in
            context.scaleBy(x: size.width / 16, y: size.height / 16)
            let ink = Color(red: 0.22, green: 0.12, blue: 0.30)
            let dough = Color(red: 1, green: 0.88, blue: 0.62)
            func pixels(_ x: CGFloat, _ y: CGFloat, _ w: CGFloat, _ h: CGFloat, _ color: Color) {
                let rectangle = Path(CGRect(x: x, y: y, width: w, height: h))
                context.fill(rectangle, with: .color(color), style: FillStyle(antialiased: false))
            }
            switch key {
            case "tofu":
                pixels(4, 1, 8, 13, ink); pixels(1, 3, 14, 10, ink); pixels(0, 4, 16, 8, ink)
                pixels(1, 4, 14, 8, dough); pixels(4, 2, 8, 5, .white); pixels(2, 4, 12, 2, .white)
                pixels(8, 7, 7, 5, CarbInTheme.butter); pixels(7, 7, 2, 7, ink)
            case "dal":
                pixels(1, 2, 11, 12, ink); pixels(12, 4, 4, 7, ink); pixels(12, 6, 2, 3, .white)
                pixels(3, 4, 7, 8, Color(red: 0.35, green: 0.76, blue: 0.88)); pixels(4, 5, 2, 4, .white)
            case "dumplings":
                pixels(5, 2, 6, 12, ink); pixels(3, 4, 10, 10, ink); pixels(1, 6, 14, 7, ink)
                pixels(3, 7, 10, 5, dough); pixels(5, 4, 6, 5, dough)
                pixels(5, 5, 2, 3, .white); pixels(9, 5, 2, 3, .white); pixels(3, 9, 10, 2, .white)
            default:
                pixels(4, 1, 8, 14, ink); pixels(2, 3, 12, 10, ink); pixels(0, 5, 16, 6, ink)
                pixels(4, 3, 8, 10, dough); pixels(2, 5, 12, 6, dough)
                let toast = Color(red: 0.71, green: 0.36, blue: 0.20)
                pixels(4, 6, 2, 2, toast); pixels(8, 9, 3, 2, toast); pixels(9, 4, 2, 2, toast)
            }
        }
    }
}
