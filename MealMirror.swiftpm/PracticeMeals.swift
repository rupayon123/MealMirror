import SwiftUI
import MealCore

/// The three exercises use prepared examples. The real photo inspector stays
/// available separately. No Practice number flows into a personal entry.
struct PracticeLanding: View {
    let sampleInspector: () -> Void
    let home: () -> Void
    let review: (DemoMeal, MealAnalysis) -> Void
    @EnvironmentObject private var progress: PracticeProgress
    @EnvironmentObject private var localization: LocalizationStore
    @Environment(\.horizontalSizeClass) private var width
    @Environment(\.dynamicTypeSize) private var type
    @State private var skills = false
    @State private var next: Lesson?
    @State private var lesson: Lesson?
    @State private var finished: (DemoMeal, MealAnalysis)?
    @State private var toHome = false
    @State private var earned = false
    private enum Lesson: Identifiable {
        case slice, portion(DemoMeal)
        var id: String {
            switch self { case .slice: "slice"; case .portion(let meal): meal.id }
        }
    }
    private func t(_ key: String) -> String { localization.text(key) }
    var body: some View {
        let wide = width == .regular && type <= .xLarge
        let layout = wide ? AnyLayout(HStackLayout(alignment: .top, spacing: 24))
                          : AnyLayout(VStackLayout(alignment: .leading, spacing: 20))
        layout {
            VStack(alignment: .leading, spacing: 12) {
                heading("Check one food")
                Button { lesson = .slice } label: {
                    row("Try a sample photo", "Check the toast") {
                        if let image = DemoMealImageLoader.image(named: "breakfast-demo") {
                            Image(uiImage: image).resizable().scaledToFill()
                                .frame(width: 76, height: 76).clipShape(RoundedRectangle(cornerRadius: 16))
                        }
                    }.workbenchSurface(inset: 12, fill: CarbInTheme.basilSoft)
                }
                .accessibilityIdentifier("carbin.meal.trySamplePhoto")
                Button { earned = false; skills = true } label: {
                    row("Practice points", progress.enabled ? t("%lld points", progress.points) : t("Optional")) {
                        PracticeFoodArt(key: "star").frame(width: 50, height: 50)
                    }.workbenchSurface(inset: 12)
                }
                .accessibilityIdentifier("practice.points")
                if earned && progress.enabled {
                    Label(t("+5 practice points"), systemImage: "star.fill")
                        .foregroundStyle(CarbInTheme.basil)
                        .accessibilityIdentifier("practice.earned")
                }
            }.frame(maxWidth: .infinity, alignment: .leading)
            VStack(alignment: .leading, spacing: 12) {
                heading("Change a portion")
                ForEach(DemoMeal.library) { meal in
                    MealChoiceCard(meal: meal, isSelected: false) { lesson = .portion(meal) }
                }
                Text(t("Use a bundled Practice meal to learn the review controls. Practice values are examples, not an analysis of your meal."))
                    .font(CarbInTheme.reading(.footnote, size: 14))
                    .foregroundStyle(CarbInTheme.mutedInk)
                Button(action: sampleInspector) {
                    Label(t("Check food names") + " · " + t("Sample meal photo"), systemImage: "viewfinder")
                        .frame(minHeight: 44)
                }
                .accessibilityIdentifier("practice.inspector")
            }.frame(maxWidth: .infinity, alignment: .leading)
        }
        .buttonStyle(.plain)
        .foregroundStyle(CarbInTheme.ink)
        .sheet(isPresented: $skills, onDismiss: {
            if toHome { toHome = false; home(); return }
            lesson = next
            next = nil
        }) {
            PracticeSkillsView(
                startLabel: { next = .slice; skills = false },
                startPortion: { next = .portion(DemoMeal.library[0]); skills = false },
                showHome: { toHome = true; skills = false }
            )
        }
        .fullScreenCover(item: $lesson, onDismiss: {
            guard let (meal, result) = finished else { return }
            finished = nil
            review(meal, result)
        }) { choice in
            switch choice {
            case .slice:
                KitchenLesson(meal: nil) { _ in
                    earned = progress.award("label")
                    lesson = nil
                }
            case let .portion(meal):
                KitchenLesson(meal: meal) { analysis in
                    if let analysis { finished = (meal, analysis) }
                    lesson = nil
                }
            }
        }
    }
    private func t(_ key: String, _ value: Int) -> String {
        localization.text(key, arguments: Int64(value))
    }
    private func heading(_ key: String) -> some View {
        Text(t(key)).font(CarbInTheme.reading(.title2, size: 23, weight: .bold))
            .accessibilityAddTraits(.isHeader)
    }
    private func row<Art: View>(_ key: String, _ subtitle: String, @ViewBuilder art: () -> Art) -> some View {
        HStack(spacing: 12) {
            if !type.isAccessibilitySize { art().accessibilityHidden(true) }
            VStack(alignment: .leading, spacing: 4) {
                Text(t(key)).font(CarbInTheme.reading(.headline, size: 18, weight: .bold))
                Text(t(subtitle)).font(CarbInTheme.reading(.subheadline, size: 15))
            }.fixedSize(horizontal: false, vertical: true)
             .frame(maxWidth: .infinity, alignment: .leading)
            Image(systemName: "chevron.forward").accessibilityHidden(true)
        }.multilineTextAlignment(.leading)
    }
}

private struct KitchenLesson: View {
    let meal: DemoMeal?
    let finish: (MealAnalysis?) -> Void
    @EnvironmentObject private var progress: PracticeProgress
    @EnvironmentObject private var localization: LocalizationStore
    @Environment(\.dynamicTypeSize) private var type
    @Environment(\.dismiss) private var dismiss
    @State private var pins: [MealPin]
    @State private var showPins = false
    @State private var showPhoto = false
    @State private var step = 0
    @State private var choseToast = false
    @State private var grams = ""
    @State private var confirmed = false
    @State private var revealHelp = false
    @State private var size: PortionAdjustment = .usual
    @State private var compared = false
    @State private var earned = false
    @FocusState private var editing: Bool
    @AccessibilityFocusState private var headerFocus: Bool

    init(meal: DemoMeal?, finish: @escaping (MealAnalysis?) -> Void) {
        self.meal = meal
        self.finish = finish
        _pins = State(initialValue: meal == nil ? [MealPin(name: "Toast", x: 0.25, y: 0.36)] : [])
    }
    private var key: String {
        switch meal?.id { case "grain-bowl": "grain"; case "biryani": "rice"; default: "breakfast" }
    }
    private var picture: UIImage? { DemoMealImageLoader.image(named: meal?.imageName ?? "breakfast-demo") }
    private var headline: Font { CarbInTheme.reading(.title2, size: 24, weight: .bold) }
    private func t(_ key: String) -> String { localization.text(key) }
    private func back() {
        editing = false
        if step == 0 { dismiss() } else { step -= 1 }
    }

    var body: some View {
        NavigationStack {
            GeometryReader { geo in
                let wide = geo.size.width >= 740 && type <= .xLarge
                let layout = wide ? AnyLayout(HStackLayout(alignment: .top, spacing: 26))
                                  : AnyLayout(VStackLayout(spacing: 14))
                ScrollViewReader { reader in
                    ScrollView {
                        layout {
                            if let picture, !editing {
                                photo(picture, wide: wide)
                            }
                            VStack(alignment: .leading, spacing: 14) {
                                if let meal { portions(meal) }
                                else { oneSlice }
                            }.frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .frame(maxWidth: wide ? 970 : 510).padding(16)
                        .frame(maxWidth: .infinity).id("lesson-start")
                    }
                    .scrollDismissesKeyboard(.interactively)
                    .onChange(of: step) { _, _ in
                        reader.scrollTo("lesson-start", anchor: .top)
                        headerFocus = true
                    }
                }
            }
            .foregroundStyle(CarbInTheme.ink)
            .font(CarbInTheme.reading(.body, size: 17))
            .background(CarbInTheme.canvas.ignoresSafeArea())
            .navigationTitle(t(meal == nil ? "Practice photo" : "Practice meal"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button(action: back) { Label(t("Back"), systemImage: "chevron.backward") }
                        .accessibilityIdentifier("lesson.back")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    KitchenAppearanceMenu(identifier: "lesson.appearance")
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button(t("Done")) { editing = false }
                }
            }
            .sheet(isPresented: $showPins) {
                if let picture { PhotoPinsView(image: picture, sample: key, pins: $pins, apply: { _ in }) }
            }
            .fullScreenCover(isPresented: $showPhoto) {
                if let picture { LabelInspectionView(image: picture, title: "Sample meal photo") }
            }
        }
    }

    private func photo(_ image: UIImage, wide: Bool) -> some View {
        VStack(spacing: 10) {
            Button { showPhoto = true } label: {
                Color.clear.frame(height: wide ? 352 : (type.isAccessibilitySize || (meal == nil && step == 1) ? 112 : 203))
                    .overlay { Image(uiImage: image).resizable().scaledToFill() }
                    .clipShape(RoundedRectangle(cornerRadius: 22))
                    .overlay(alignment: .bottomLeading) {
                        if meal == nil {
                            Text(t("1 slice")).font(.headline).foregroundStyle(Color.black)
                                .padding(9).background(Color.yellow, in: Capsule()).padding(16)
                        }
                    }
                    .overlay(alignment: .bottomTrailing) {
                        Image(systemName: "plus.magnifyingglass").font(.title3)
                            .padding(10).background(CarbInTheme.surface, in: Circle()).padding(12)
                    }
            }.buttonStyle(.plain).accessibilityLabel(t("Sample meal photo"))
            Button { showPins = true } label: {
                Label(t(pins.isEmpty ? "Point out foods" : "Point out more foods"), systemImage: "plus")
                    .frame(minHeight: 44)
            }
            .buttonStyle(CompactActionStyle())
            .accessibilityIdentifier("practice.pin." + key)
            if !pins.isEmpty && (meal != nil || pins.count > 1 || pins.first?.name != "Toast") {
                Text(verbatim: pins.map { t($0.name) }.joined(separator: " · "))
                    .font(.subheadline.bold()).fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("practice.marked")
            }
        }.frame(maxWidth: .infinity)
    }

    @ViewBuilder private var oneSlice: some View {
        HStack {
            ForEach(0..<3, id: \.self) { number in
                if number > 0 { Spacer(minLength: 3) }
                HStack(spacing: 5) {
                    Text(number < step ? "✓" : String(number + 1))
                        .font(.caption.bold())
                        .frame(width: 26, height: 26)
                        .foregroundStyle(number == step ? Color.white : CarbInTheme.ink)
                        .background(number == step ? Color(red: 0.67, green: 0.06, blue: 0.31) : CarbInTheme.basilSoft, in: Circle())
                    if !type.isAccessibilitySize || number == step {
                        Text(t(["Name", "Carbs", "Review"][number])).font(.footnote.bold())
                    }
                }.accessibilityElement(children: .combine)
                 .accessibilityAddTraits(number == step ? .isSelected : [])
            }
        }
        Text(t(["Check the toast", "How many carbs?", "Just the toast"][step]))
            .font(headline).accessibilityAddTraits(.isHeader).accessibilityFocused($headerFocus)
        if step == 0 {
            Text(t("The practice clue says bread. Choose Toast for this slice."))
            Button {
                choseToast = true
            } label: {
                Label(t(choseToast ? "Toast" : "Choose Toast"), systemImage: choseToast ? "checkmark.circle.fill" : "circle")
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .workbenchSurface(inset: 14, fill: choseToast ? CarbInTheme.basilSoft : CarbInTheme.surface)
            }.buttonStyle(.plain)
                .accessibilityAddTraits(choseToast ? .isSelected : [])
                .accessibilityIdentifier("toast.choose")
            if choseToast {
                Button(t("Read the label")) { step = 1 }
                    .buttonStyle(PrimaryActionStyle()).accessibilityIdentifier("toast.next")
            }
        } else if step == 1 {
            VStack(alignment: .leading, spacing: 10) {
                Label(t("Example toast label"), systemImage: "doc.plaintext").font(.headline)
                Divider()
                LabeledContent(t("Serving size"), value: t("1 slice"))
                LabeledContent(t("Total carbs"), value: "8 g").foregroundStyle(Color.black)
                    .bold().padding(7).background(CarbInTheme.butter, in: RoundedRectangle(cornerRadius: 8))
                Text(t("Made-up label for this exercise.")).font(.footnote)
            }.workbenchSurface(inset: 14)
            Text(t("Carbs in one slice")).font(.headline)
            HStack {
                TextField("", text: $grams)
                    .keyboardType(.decimalPad)
                    .focused($editing)
                    .accessibilityLabel(t("Carbs in one slice"))
                    .accessibilityIdentifier("toast.grams")
                    .onChange(of: grams) { _, _ in
                        confirmed = false
                        revealHelp = false
                    }
                    .onSubmit { editing = false }
                Text("g").bold()
            }.pixelInputField()
            Toggle(t("I checked the example label."), isOn: $confirmed)
                .tint(CarbInTheme.basil)
                .accessibilityIdentifier("toast.confirm")
            if revealHelp {
                Text(t("Look at Total carbs for one slice. Type that number and check the label."))
                    .foregroundStyle(CarbInTheme.terracotta).font(.headline)
                    .accessibilityIdentifier("toast.retry")
            }
            Button(t("Review amount")) {
                editing = false
                guard confirmed, CheckedAmountNumberFormat().parse(grams) == 8 else {
                    revealHelp = true
                    return
                }
                revealHelp = false
                step = 2
            }.buttonStyle(PrimaryActionStyle()).accessibilityIdentifier("toast.review")
        } else {
            Text(t("The rest of the plate isn’t included."))
            VStack(alignment: .leading, spacing: 12) {
                Label(t("Toast") + " · " + t("1 slice"), systemImage: "checkmark.circle.fill").bold()
                Text(localization.text("%@ carbohydrates", arguments: "8 g"))
                    .font(CarbInTheme.reading(.title1, size: 30, weight: .bold))
                    .foregroundStyle(CarbInTheme.basil)
                Divider()
                Label(t("Example toast label"), systemImage: "doc.plaintext")
            }
            .workbenchSurface(fill: CarbInTheme.basilSoft)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("toast.total")
            Text(t("This photo exercise stays out of History.")).font(.subheadline)
            Button(t("Finish practice")) { finish(nil) }
                .buttonStyle(PrimaryActionStyle()).accessibilityIdentifier("toast.finish")
            Button(t("Edit amount")) { confirmed = false; step = 1 }.buttonStyle(CompactActionStyle())
        }
        if step != 2 {
            Button(t("Close")) { dismiss() }.buttonStyle(CompactActionStyle())
        }
    }

    @ViewBuilder private func portions(_ demo: DemoMeal) -> some View {
        let result = adjusted(demo)
        Text(t(demo.name)).font(headline).accessibilityAddTraits(.isHeader)
            .accessibilityFocused($headerFocus)
        if let first = result.components.first, let range = result.overallRange {
            if step == 0 {
                Text(t("Change a portion")).font(.subheadline)
                Text(t(first.name)).font(.headline)
                let layout = type > .xLarge ? AnyLayout(VStackLayout(spacing: 6)) : AnyLayout(HStackLayout(spacing: 6))
                layout {
                    ForEach(PortionAdjustment.allCases) { choice in
                        Button {
                            if size != choice { compared = true }
                            size = choice
                        } label: {
                            Text(t(choice.title))
                                .font(CarbInTheme.reading(.subheadline, size: 15, weight: .bold))
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: .infinity, minHeight: 46)
                                .background(size == choice ? CarbInTheme.basilSoft : CarbInTheme.surface,
                                            in: RoundedRectangle(cornerRadius: 13))
                                .overlay {
                                    if size == choice {
                                        RoundedRectangle(cornerRadius: 13).strokeBorder(CarbInTheme.basil, lineWidth: 2)
                                    }
                                }
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(size == choice ? .isSelected : [])
                        .accessibilityIdentifier("portion." + choice.rawValue)
                    }
                }
            }
            VStack(alignment: .leading, spacing: 12) {
                Text(t("Practice meal total")).font(.headline)
                Text(localization.text("%@ carbohydrates", arguments: localization.carbohydrateRange(range)))
                    .font(CarbInTheme.reading(.title1, size: 28, weight: .bold))
                    .foregroundStyle(CarbInTheme.basil).monospacedDigit()
                    .accessibilityIdentifier("portion.total")
                ForEach(Array(result.components.prefix(step == 0 ? 1 : result.components.count))) { item in
                    Divider()
                    LabeledContent(t(item.name), value: localization.carbohydrateRange(item.carbohydrates))
                        .accessibilityElement(children: .combine)
                }
            }.workbenchSurface(fill: CarbInTheme.basilSoft)
            if earned { Label(t("+5 practice points"), systemImage: "star.fill").bold() }
            Text(t("This example range belongs to the practice meal, not your plate.")).font(.subheadline)
            if step == 0 {
                Button(t("See how it adds up")) {
                    if compared { earned = progress.award("compare") }
                    step = 1
                }.buttonStyle(PrimaryActionStyle()).accessibilityIdentifier("portion.breakdown")
            } else {
                Button(t("Review before saving")) { finish(result) }
                    .buttonStyle(PrimaryActionStyle()).accessibilityIdentifier("portion.review")
                Button(t("Finish practice")) { dismiss() }
                    .buttonStyle(SecondaryActionStyle()).accessibilityIdentifier("portion.finish")
            }
        }
    }

    private func adjusted(_ demo: DemoMeal) -> MealAnalysis {
        var result = demo.analysis(description: t(demo.prompt), referenceItemPresent: false)
        if !result.components.isEmpty { result.components[0].portion = size }
        return result
    }
}
