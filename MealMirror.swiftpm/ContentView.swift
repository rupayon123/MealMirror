import PhotosUI
import SwiftUI
import UIKit
import MealCore
import NavigationCore

private enum InitialPhotoSource {
    case none
    case camera
    case library
}

private enum MealPhotoRole {
    case food
    case label
}

private struct MealPhoto: Identifiable {
    let id = UUID()
    let image: UIImage
    let role: MealPhotoRole
}

/// Retain the exact inputs of the existing review; never infer item identity
/// from a matching food name when returning from an edited capture screen.
private struct ReviewInputSnapshot {
    let meal: DemoMeal
    let description: String
    let referenceItemPresent: Bool
    let photos: [MealPhoto]
    let source: MealInputSource
    let showsPhotoInput: Bool

    func matches(_ other: Self) -> Bool {
        meal.id == other.meal.id && description == other.description
            && referenceItemPresent == other.referenceItemPresent && source == other.source
            && photos.map(\.id) == other.photos.map(\.id)
    }
}

private struct SavedSessionReview {
    let analysis: MealAnalysis
    let names: PhotoNameReview
    let inputs: ReviewInputSnapshot
}

/// Match the persisted payload, not transient photo/OCR/name-only state.
private struct ReviewSavePayload: Equatable {
    struct Item: Equatable {
        let name: String
        let nameTreatment: MealTextTreatment
        let source: String
        let sourceTreatment: MealTextTreatment
        let portion: PortionAdjustment
        let allowsPortionAdjustment: Bool
        let carbohydrates: CarbRange

        init(_ component: MealComponent) {
            name = component.name
            nameTreatment = component.nameTreatment
            source = component.signal
            sourceTreatment = component.signalTreatment
            portion = component.portion
            allowsPortionAdjustment = component.allowsPortionAdjustment
            carbohydrates = component.carbohydrates
        }
    }

    let mealName: String
    let nameTreatment: MealTextTreatment
    let source: MealInputSource
    let referenceItemPresent: Bool
    let range: CarbRange?
    let items: [Item]
    let checkedItems: [CheckedMealItem]

    init(_ analysis: MealAnalysis) {
        let description = analysis.description.trimmingCharacters(in: .whitespacesAndNewlines)
        let usesDescription = analysis.source != .demo && !description.isEmpty
        let imageSource = analysis.source == .personalPhoto || analysis.source == .labelOnly
        mealName = usesDescription ? description : imageSource ? "Your meal review" : analysis.title
        nameTreatment = usesDescription ? .verbatimUser : .localizedCatalog
        source = analysis.source
        referenceItemPresent = analysis.referenceItemPresent
        range = analysis.overallRange
        items = analysis.componentsEligibleForNewSave.map(Item.init)
        checkedItems = analysis.checkedItems
    }
}

/// The root meal session owns identity and success across Review reconstruction.
private struct ReviewSaveIntent {
    private(set) var id = UUID()
    private(set) var payload: ReviewSavePayload?
    private(set) var saved = false

    mutating func observe(_ current: ReviewSavePayload) {
        guard payload != current else { return }
        id = UUID()
        payload = current
        saved = false
    }

    mutating func recordSuccess(id completedID: UUID, payload completedPayload: ReviewSavePayload) {
        guard id == completedID, payload == completedPayload else { return }
        saved = true
    }
}

enum InitialMealEntry: Equatable {
    case home
    case camera
    case library
    case practice
}

struct ContentView: View {
    let onReplayOnboarding: () -> Void

    init(initialEntry: InitialMealEntry = .home, onReplayOnboarding: @escaping () -> Void = {}) {
        self.onReplayOnboarding = onReplayOnboarding
        _navigation = State(initialValue: AppNavigationState(path: initialEntry == .home ? [] : [.addMeal]))
        _startsWithPractice = State(initialValue: initialEntry == .practice)
        _showsPhotoInput = State(initialValue: initialEntry != .practice)
        switch initialEntry {
        case .camera: _initialPhotoSource = State(initialValue: .camera)
        case .library: _initialPhotoSource = State(initialValue: .library)
        case .home, .practice: _initialPhotoSource = State(initialValue: .none)
        }
    }

    @State private var navigation = AppNavigationState()
    @State private var selectedMeal = DemoMeal.library[0]
    @State private var mealDescription = ""
    @State private var referenceItemPresent = false
    @State private var mealPhotos: [MealPhoto] = []
    @State private var inputSource: MealInputSource = .manual
    @State private var analysis = MealAnalysis.empty()
    @State private var reviewSaveIntent = ReviewSaveIntent()
    @State private var photoNameReview = PhotoNameReview()
    @State private var reviewInputSnapshot: ReviewInputSnapshot?
    @State private var savedSessionReview: SavedSessionReview?
    private struct NewMealRequest {
        let source: InitialPhotoSource
        let prefersDescription: Bool
        let prefersPractice: Bool
    }
    @State private var pendingNewMeal: NewMealRequest?
    @State private var showNewMealAlert = false
    @State private var showDiscardMealAlert = false
    @State private var initialPhotoSource: InitialPhotoSource = .none
    @State private var showsPhotoInput = true
    @State private var startsWithPractice = false
    @EnvironmentObject private var localization: LocalizationStore
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        NavigationStack(path: $navigation.path) {
            HomeView(
                onStart: { beginMealReview(photoSource: .none, prefersDescription: true) },
                onCamera: { beginMealReview(photoSource: .camera) },
                onLibrary: { beginMealReview(photoSource: .library) },
                onPractice: openPractice,
                onHowItWorks: { navigation.open(.howItWorks) },
                onHistory: { navigation.open(.privacy) },
                onSettings: { navigation.open(.settings) },
                hasUnsavedMeal: hasUnsavedMeal,
                onResumeMeal: resumeMealDraft,
                onDiscardMeal: { showDiscardMealAlert = true }
            )
            .navigationTitle(localization.text("Close"))
            .navigationDestination(for: AppRoute.self) { route in
                switch route {
                case .addMeal:
                    AddMealView(
                        selectedMeal: $selectedMeal,
                        mealDescription: $mealDescription,
                        referenceItemPresent: $referenceItemPresent,
                        mealPhotos: $mealPhotos,
                        inputSource: $inputSource,
                        showsPhotoInput: $showsPhotoInput,
                        startsWithPractice: startsWithPractice,
                        initialPhotoSource: initialPhotoSource,
                        onInitialPhotoSourceConsumed: { initialPhotoSource = .none },
                        hasExistingReview: reviewInputSnapshot != nil,
                        onKeepExistingReview: keepExistingReview,
                        onSelectMeal: selectMeal,
                        onAnalyze: { newAnalysis in
                            analysis = newAnalysis
                            reviewSaveIntent = ReviewSaveIntent()
                            reviewSaveIntent.observe(ReviewSavePayload(newAnalysis))
                            photoNameReview = PhotoNameReview()
                            savedSessionReview = nil
                            reviewInputSnapshot = currentReviewInputs
                            navigation.showEstimate()
                        }
                    )
                case .estimate:
                    EstimateView(
                        analysis: reviewAnalysisBinding,
                        photoNameReview: $photoNameReview,
                        fallbackMeal: selectedMeal,
                        selectedPhoto: mealPhotos.first(where: { $0.role == .food })?.image,
                        labelImage: mealPhotos.first(where: { $0.role == .label })?.image,
                        onReview: {
                            reviewSaveIntent.observe(ReviewSavePayload(analysis))
                            navigation.showFinalReview()
                        },
                        onDoneForNow: { navigation.resetToHome() }
                    )
                case .review:
                    ReviewView(
                        analysis: reviewAnalysisBinding,
                        saveIntent: $reviewSaveIntent,
                        selectedPhoto: mealPhotos.first(where: { $0.role == .food })?.image,
                        nameOnlyFoods: photoNameReview.userFoods,
                        onSaved: {
                            savedSessionReview = SavedSessionReview(
                                analysis: analysis, names: photoNameReview, inputs: currentReviewInputs
                            )
                        },
                        onStartAnother: resetExperience
                    )
                case .howItWorks:
                    HowItWorksView(
                        onReplayOnboarding: onReplayOnboarding,
                        onPractice: openPractice
                    )
                case .privacy:
                    PrivacyView()
                case .settings:
                    SettingsView(
                        onHowItWorks: { navigation.open(.howItWorks) },
                        onPrivacyPolicy: { navigation.open(.privacyPolicy) },
                        onLocalPrivacy: { navigation.open(.privacy) },
                        onMedicalSafety: { navigation.open(.medicalSafety) },
                        onReplayOnboarding: onReplayOnboarding
                    )
                case .privacyPolicy:
                    PrivacyPolicyView()
                case .medicalSafety:
                    MedicalSafetyView()
                }
            }
        }
        .tint(CarbInTheme.moss)
        .toolbarBackground(CarbInTheme.canvas, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .toolbarColorScheme(colorScheme, for: .navigationBar)
        .alert("Start a different meal?", isPresented: $showNewMealAlert) {
            Button("Cancel", role: .cancel) { pendingNewMeal = nil }
            Button("Resume meal") {
                pendingNewMeal = nil
                resumeMealDraft()
            }
            Button("Start over", role: .destructive) {
                guard let request = pendingNewMeal else { return }
                pendingNewMeal = nil
                startMealReview(request)
            }
        } message: {
            Text("Starting over clears this unsaved meal, including its photos and amounts.")
        }
        .alert("Discard this unsaved meal?", isPresented: $showDiscardMealAlert) {
            Button("Cancel", role: .cancel) {}
            Button("Discard meal", role: .destructive) { clearMealDraft() }
        } message: {
            Text("Only this unsaved meal is cleared. Saved reviews stay unchanged.")
        }
        .onChange(of: localization.language) { oldLanguage, _ in
            guard inputSource == .demo else { return }
            let oldPrompt = LocalizationCatalog.shared.text(selectedMeal.prompt, language: oldLanguage)
            if mealDescription == selectedMeal.prompt || mealDescription == oldPrompt {
                mealDescription = localization.text(selectedMeal.prompt)
            }
        }
        .onChange(of: navigation.path) { oldPath, newPath in
            guard newPath.isEmpty, oldPath.contains(where: isMealFlowRoute) else { return }
            if !hasUnsavedMeal { clearMealDraft() }
        }

    }

    private func openPractice() {
        beginMealReview(photoSource: .none, prefersDescription: true, prefersPractice: true)
    }

    private func selectMeal(_ meal: DemoMeal) {
        selectedMeal = meal
        mealDescription = localization.text(meal.prompt)
        mealPhotos = []
        inputSource = .demo
        showsPhotoInput = false
    }

    private func beginMealReview(photoSource: InitialPhotoSource, prefersDescription: Bool = false, prefersPractice: Bool = false) {
        let request = NewMealRequest(source: photoSource, prefersDescription: prefersDescription, prefersPractice: prefersPractice)
        guard !hasUnsavedMeal else {
            pendingNewMeal = request
            showNewMealAlert = true
            return
        }
        startMealReview(request)
    }

    private func startMealReview(_ request: NewMealRequest) {
        clearMealDraft()
        initialPhotoSource = request.source
        showsPhotoInput = !request.prefersDescription
        startsWithPractice = request.prefersPractice
        navigation.beginMealReview()
    }

    private var reviewAnalysisBinding: Binding<MealAnalysis> {
        Binding(
            get: { analysis },
            set: { updated in
                // Observe every persisted-payload transition, including while
                // Review is absent and changes that later return to old values.
                reviewSaveIntent.observe(ReviewSavePayload(updated))
                analysis = updated
            }
        )
    }

    private var currentReviewInputs: ReviewInputSnapshot {
        ReviewInputSnapshot(meal: selectedMeal, description: mealDescription,
                            referenceItemPresent: referenceItemPresent, photos: mealPhotos,
                            source: inputSource, showsPhotoInput: showsPhotoInput)
    }

    private var hasUnsavedMeal: Bool {
        guard reviewInputSnapshot != nil || !mealPhotos.isEmpty
                || !mealDescription.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
        guard let saved = savedSessionReview else { return true }
        guard reviewSaveIntent.saved,
              reviewSaveIntent.payload == ReviewSavePayload(analysis) else { return true }
        return saved.analysis != analysis || saved.names != photoNameReview
            || !saved.inputs.matches(currentReviewInputs)
    }

    private func resumeMealDraft() {
        guard hasUnsavedMeal else { return }
        // An exact input match can resume the review without restoring anything.
        // Pending capture edits instead resume Add meal, preserving BOTH drafts
        // and its existing Keep editing / Keep earlier review / Start over choice.
        if let snapshot = reviewInputSnapshot, snapshot.matches(currentReviewInputs) {
            navigation.path = [.addMeal, .estimate]
        } else {
            navigation.path = [.addMeal]
        }
    }

    private func clearMealDraft() {
        initialPhotoSource = .none
        showsPhotoInput = true
        startsWithPractice = false
        selectedMeal = DemoMeal.library[0]
        mealDescription = ""
        referenceItemPresent = false
        mealPhotos = []
        inputSource = .manual
        analysis = .empty()
        reviewSaveIntent = ReviewSaveIntent()
        photoNameReview = PhotoNameReview()
        reviewInputSnapshot = nil
        savedSessionReview = nil
        pendingNewMeal = nil
    }

    private func keepExistingReview() {
        guard let snapshot = reviewInputSnapshot else { return }
        selectedMeal = snapshot.meal
        mealDescription = snapshot.description
        referenceItemPresent = snapshot.referenceItemPresent
        mealPhotos = snapshot.photos
        inputSource = snapshot.source
        showsPhotoInput = snapshot.showsPhotoInput
        navigation.showEstimate()
    }

    private func resetExperience() {
        clearMealDraft()
        navigation.resetToHome()
    }

    private func isMealFlowRoute(_ route: AppRoute) -> Bool {
        switch route {
        case .addMeal, .estimate, .review:
            true
        case .howItWorks, .privacy, .settings, .privacyPolicy, .medicalSafety:
            false
        }
    }
}

private enum HistoryState {
    case loading
    case loaded([SavedReview])
    case unreadable

    static func read() -> Self {
        do {
            return .loaded(try LocalReviewStore.readStoredReviews())
        } catch {
            return .unreadable
        }
    }
}

private struct HomeView: View {
    let onStart: () -> Void
    let onCamera: () -> Void
    let onLibrary: () -> Void
    let onPractice: () -> Void
    let onHowItWorks: () -> Void
    let onHistory: () -> Void
    let onSettings: () -> Void
    let hasUnsavedMeal: Bool
    let onResumeMeal: () -> Void
    let onDiscardMeal: () -> Void

    @State private var historyState = HistoryState.loading
    @AccessibilityFocusState private var historyFocused: Bool
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @EnvironmentObject private var localization: LocalizationStore

    var body: some View {
        ScreenScroll(maxWidth: 1080) {
            VStack(alignment: .leading, spacing: 18) {
                AppHeader(onSettings: onSettings)
                if hasUnsavedMeal {
                    unsavedMealTicket
                } else {
                    homeHero
                }
                if horizontalSizeClass == .regular && !dynamicTypeSize.isAccessibilitySize {
                    HStack(alignment: .top, spacing: 16) {
                        mealActions
                        supportTickets
                    }
                } else {
                    mealActions
                    supportTickets
                }

                Label {
                    Text("MealMirror does not recommend insulin doses, corrections, or treatment decisions.")
                        .fixedSize(horizontal: false, vertical: true)
                } icon: {
                    PixelKitchenIcon(kind: .medical).frame(width: 22, height: 22)
                }
                .font(CarbInTheme.reading(.footnote, size: 14))
                .foregroundStyle(CarbInTheme.mutedInk)
                .padding(.top, 4)
            }
        }
        .toolbar(.hidden, for: .navigationBar)
        .onAppear { historyState = .read() }
    }

    private var homeHero: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .center, spacing: 14) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("What’s on your plate?")
                        .font(CarbInTheme.display(.title1, size: 28))
                        .foregroundStyle(CarbInTheme.ink)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityAddTraits(.isHeader)
                    if !dynamicTypeSize.isAccessibilitySize {
                        Text("Start with a photo or a few words. Add context when a picture leaves questions.")
                            .font(CarbInTheme.reading(.body, size: 16))
                            .foregroundStyle(CarbInTheme.mutedInk)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if !dynamicTypeSize.isAccessibilitySize {
                    Image("MMObject_camera")
                        .resizable().interpolation(.none).scaledToFit()
                        .padding(6)
                        .frame(width: 74, height: 74)
                        .overlay { PixelCornerFrame(color: CarbInTheme.navy, inset: 1, arm: 10, thickness: 2) }
                        .accessibilityHidden(true)
                }
            }
            if CameraAccess.isAvailable {
                cameraAction.buttonStyle(PrimaryActionStyle())
            } else {
                libraryAction.buttonStyle(PrimaryActionStyle())
            }
        }
        .padding(16)
        .background(CarbInTheme.surface, in: PixelRoundedRectangle(cornerRadius: PixelSurfaceTier.panel))
        .overlay(alignment: .topLeading) {
            Rectangle().fill(CarbInTheme.tomato).frame(width: 36, height: 4)
                .padding(.leading, 16)
                .accessibilityHidden(true)
        }
    }

    private var unsavedMealTicket: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Unsaved meal")
                .font(CarbInTheme.reading(.headline, size: 18, weight: .bold))
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("carbin.home.unsavedMeal")
            Text("Not saved. Closing the app may clear this meal.")
                .font(CarbInTheme.reading(.body, size: 17))
                .fixedSize(horizontal: false, vertical: true)
            Button(action: onResumeMeal) {
                PixelKitchenActionLabel(title: "Resume meal", kind: .replay)
                    .font(.headline)
            }
            .buttonStyle(PrimaryActionStyle())
            .accessibilityIdentifier("carbin.home.resumeMeal")
            Button("Discard meal", action: onDiscardMeal)
                .buttonStyle(CompactActionStyle())
                .accessibilityIdentifier("carbin.home.discardMeal")
        }
        .mealTicket()
    }

    private var mealActions: some View {
        VStack(alignment: .leading, spacing: 12) {
            if hasUnsavedMeal {
                Text("Start a different meal")
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
            }

            VStack(spacing: 0) {
                if hasUnsavedMeal && CameraAccess.isAvailable {
                    cameraAction
                    Divider()
                }
                if hasUnsavedMeal || CameraAccess.isAvailable {
                    libraryAction
                    Divider()
                }
                homeAction("Describe a meal", kind: .details, action: onStart)
                    .accessibilityIdentifier("carbin.home.estimate")
                Divider()
                homeAction("Try a practice meal", kind: .replay, action: onPractice)
                    .accessibilityIdentifier("carbin.home.practice")
            }
            .buttonStyle(.plain)
            .padding(.horizontal, 6)
        }
    }

    private var cameraAction: some View {
        homeAction("Take a photo", kind: .camera, action: onCamera)
            .accessibilityIdentifier("carbin.home.camera")
    }

    private var libraryAction: some View {
        homeAction("Choose from Photos", kind: .photos, action: onLibrary)
            .accessibilityIdentifier("carbin.home.library")
    }

    private func homeAction(_ title: LocalizedStringKey, kind: PixelKitchenIconKind, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            PixelKitchenActionLabel(title: title, kind: kind)
                .font(.headline)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .contentShape(Rectangle())
        }
    }

    private var supportTickets: some View {
        VStack(spacing: 0) {
            howItWorksTicket
            Divider().overlay(CarbInTheme.line.opacity(0.35)).padding(.horizontal, 14)
            historyTicket
            if case .unreadable = historyState {
                Button {
                    historyState = .read()
                    historyFocused = true
                } label: {
                    Label("Try again", systemImage: "arrow.clockwise")
                }
                .buttonStyle(CompactActionStyle())
                .accessibilityIdentifier("carbin.home.history.retry")
                .padding(.horizontal, 14)
                .padding(.bottom, 12)
            }
        }
        .background(CarbInTheme.ticket, in: PixelRoundedRectangle(cornerRadius: PixelSurfaceTier.field))
    }

    private var howItWorksTicket: some View {
        Button(action: onHowItWorks) {
            HStack(spacing: 12) {
                PixelKitchenIconBadge(kind: .info, size: 32)
                    .accessibilityHidden(true)
                Text("How it works")
                    .font(CarbInTheme.display(.headline, size: 18))
                    .foregroundStyle(CarbInTheme.ink)
                Spacer(minLength: 4)
                Image(systemName: "chevron.forward")
                    .foregroundStyle(CarbInTheme.ink)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: 54)
            .padding(14)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("carbin.home.how")
    }

    private var historyTicket: some View {
        Button(action: onHistory) {
            HStack(spacing: 12) {
                PixelKitchenIconBadge(kind: .history, size: 32)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text("Local review history")
                        .font(CarbInTheme.display(.headline, size: 18))
                        .foregroundStyle(CarbInTheme.ink)
                    if let historySummary {
                        Text(historySummary)
                            .font(CarbInTheme.reading(.subheadline, size: 14, weight: .semibold))
                            .foregroundStyle(CarbInTheme.mutedInk)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                Spacer(minLength: 4)
                Image(systemName: "chevron.forward")
                    .foregroundStyle(CarbInTheme.ink)
                    .accessibilityHidden(true)
            }
            .frame(maxWidth: .infinity, minHeight: 54, alignment: .leading)
            .padding(14)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityFocused($historyFocused)
        .accessibilityIdentifier("carbin.home.history")
    }

    private var historySummary: String? {
        switch historyState {
        case .loading: nil
        case .unreadable: localization.text("History couldn’t be read")
        case .loaded(let reviews) where reviews.isEmpty: localization.text("No saved reviews yet")
        case .loaded(let reviews) where reviews.count == 1: localization.text("1 local review is saved on this device.")
        case .loaded(let reviews): localization.text("%lld local reviews are saved on this device.", arguments: Int64(reviews.count))
        }
    }
}

private struct AppHeader: View {
    let onSettings: () -> Void

    @EnvironmentObject private var localization: LocalizationStore
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            brand
                .frame(maxWidth: .infinity, alignment: .leading)
            settingsButton
        }
    }

    private var brand: some View {
        HStack(spacing: 12) {
            KitchenOpeningMark()
                .frame(width: 60, height: 60)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 0) {
                Text("MealMirror")
                    .font(dynamicTypeSize.isAccessibilitySize
                        ? CarbInTheme.brand(.headline, size: 16)
                        : CarbInTheme.brand(.title2, size: 22))
                    .foregroundStyle(CarbInTheme.ink)
                    .lineLimit(1)
                    .minimumScaleFactor(0.85)

            }
        }
    }

    private var settingsButton: some View {
        Button(action: onSettings) {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 6) {
                    PixelKitchenIconBadge(kind: .settings, size: 44)
                    Text("Settings")
                        .font(CarbInTheme.display(.subheadline, size: 15))
                }
                PixelKitchenIconBadge(kind: .settings)
                    .frame(width: 44, height: 44)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .foregroundStyle(CarbInTheme.moss)
        .accessibilityLabel(localization.text("Settings, language, privacy, and safety"))
        .accessibilityIdentifier("carbin.home.settings")
    }
}

private struct MealJourneyHeading: View {
    let title: LocalizedStringKey
    let symbol: String

    var body: some View {
        Label(title, systemImage: symbol)
            .font(.title2.bold())
            .foregroundStyle(CarbInTheme.ink)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
    }
}

private struct AddMealView: View {
    @Binding var selectedMeal: DemoMeal
    @Binding var mealDescription: String
    @Binding var referenceItemPresent: Bool
    @Binding var mealPhotos: [MealPhoto]
    @Binding var inputSource: MealInputSource
    @Binding var showsPhotoInput: Bool

    let startsWithPractice: Bool
    let initialPhotoSource: InitialPhotoSource
    let onInitialPhotoSourceConsumed: () -> Void
    let hasExistingReview: Bool
    let onKeepExistingReview: () -> Void
    let onSelectMeal: (DemoMeal) -> Void
    let onAnalyze: (MealAnalysis) -> Void

    @State private var foodPickerItems: [PhotosPickerItem] = []
    @State private var labelPickerItems: [PhotosPickerItem] = []
    @State private var isAnalyzing = false
    @State private var isPreparingPhoto = false
    @State private var photoLoadError: String?
    @State private var photoLoadToken = UUID()
    @State private var photoLoadTask: Task<Void, Never>?
    @State private var showCamera = false
    @State private var showPhotoPicker = false
    @State private var showLabelPicker = false
    @State private var retryPhotoRole: MealPhotoRole = .food
    @State private var showMealDetails = false
    @AccessibilityFocusState private var focusedPhotoSection: MealPhotoRole?
    @AccessibilityFocusState private var practiceHeadingFocused: Bool
    @State private var showAdditionalPhotos = false
    @State private var showCheckedEntry = false
    @State private var pendingCheckedAnalysis: MealAnalysis?
    @State private var showLabelInspection = false
    @State private var cameraRole: MealPhotoRole = .food
    @State private var cameraError: String?
    @State private var analysisTask: Task<Void, Never>?
    @State private var analysisRunID = UUID()
    private enum ReviewReplacementAction {
        case analyze, checkedEntry, practice(DemoMeal)
    }
    @State private var pendingReviewReplacement: ReviewReplacementAction?
    @State private var showReviewReplacementAlert = false
    @FocusState private var isMealDescriptionFocused: Bool
    @Environment(\.scenePhase) private var scenePhase
    @EnvironmentObject private var localization: LocalizationStore
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var foodPhotos: [MealPhoto] { mealPhotos.filter { $0.role == .food } }
    private var labelPhoto: MealPhoto? { mealPhotos.first { $0.role == .label } }
    private var selectedPhoto: UIImage? { foodPhotos.first?.image }
    private var remainingFoodSlots: Int { max(0, 3 - foodPhotos.count) }

    private var entryScaffold: some View {
        ScrollViewReader { reader in
            ScreenScroll(maxWidth: 1080) {
                entryContent(reader)
            }
        }
        .accessibilityHidden(isAnalyzing)
        .overlay {
            if isAnalyzing {
                GeometryReader { geometry in
                    let diameter = min(dynamicTypeSize.isAccessibilitySize ? 210 : 286, geometry.size.width - 48)
                    ScrollView {
                        VStack(spacing: 17) {
                            Text(localization.text("Inspecting on this device…"))
                                .font(CarbInTheme.display(.title2, size: 24))
                                .multilineTextAlignment(.center)
                                .foregroundStyle(CarbInTheme.ink)
                                .accessibilityAddTraits(.isHeader)
                            Button(localization.text("Cancel"), action: cancelPendingAnalysis)
                                .buttonStyle(SecondaryActionStyle())
                                .accessibilityHint(localization.text("Keep editing"))
                                .accessibilityIdentifier("carbin.meal.cancelAnalysis")
                            KitchenLoadingArtwork(diameter: diameter)
                                .accessibilityHidden(true)
                            Text(localization.text("A clearer view of your meal"))
                                .font(CarbInTheme.reading(.subheadline, size: 15, weight: .bold))
                                .multilineTextAlignment(.center)
                                .foregroundStyle(CarbInTheme.ink)
                        }
                        .padding(20)
                        .frame(maxWidth: .infinity)
                        .frame(minHeight: geometry.size.height)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(CarbInTheme.loadingCanvas.ignoresSafeArea())
                .transition(reduceMotion ? .identity : .opacity)
                .accessibilityElement(children: .contain)
            }
        }
        .kitchenNavigationTitle("Add a meal")
        .photosPicker(
            isPresented: $showPhotoPicker,
            selection: $foodPickerItems,
            maxSelectionCount: max(1, remainingFoodSlots),
            selectionBehavior: .ordered,
            matching: .images
        )
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(CarbInTheme.canvas, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button("Done") {
                    isMealDescriptionFocused = false
                }
                .accessibilityIdentifier("carbin.meal.keyboard.done")
            }
        }
    }

    private var entryWithObservers: some View {
        entryScaffold
        .onChange(of: showPhotoPicker) { wasPresented, isPresented in
            if wasPresented && !isPresented { focusedPhotoSection = .food }
        }
        .onChange(of: showLabelPicker) { wasPresented, isPresented in
            if wasPresented && !isPresented { focusedPhotoSection = .label }
        }
        .onChange(of: foodPickerItems) { _, items in
            guard !items.isEmpty else { return }
            retryPhotoRole = .food
            loadSelectedPhotos(items, role: .food)
        }
        .onChange(of: labelPickerItems) { _, items in
            guard !items.isEmpty else { return }
            retryPhotoRole = .label
            loadSelectedPhotos(items, role: .label)
        }
        .onChange(of: mealDescription) { _, newDescription in
            guard inputSource == .demo else { return }
            let practicePrompt = localization.text(selectedMeal.prompt)
            if newDescription != practicePrompt && newDescription != selectedMeal.prompt {
                inputSource = .manual
            }
        }
        .onChange(of: inputSource) { _, newSource in
            if newSource == .demo { showsPhotoInput = false }
        }
    }

    var body: some View {
        entryWithObservers
        .alert("Couldn’t use that photo", isPresented: Binding(
            get: { photoLoadError != nil },
            set: { if !$0 { photoLoadError = nil } }
        )) {
            Button(localization.text("Choose a photo on this device")) { reopenLibrary(for: retryPhotoRole) }
            Button(localization.text("Describe a meal"), action: describeMealAfterError)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(LocalizedStringKey(photoLoadError ?? ""))
        }
        .alert("Replace this review?", isPresented: $showReviewReplacementAlert) {
            Button("Keep editing", role: .cancel) {
                pendingReviewReplacement = nil
            }
            Button("Keep earlier review") {
                pendingReviewReplacement = nil
                cancelPendingAnalysis()
                invalidatePendingPhotoLoad()
                foodPickerItems = []
                labelPickerItems = []
                onKeepExistingReview()
            }
            Button("Start over", role: .destructive) {
                guard let action = pendingReviewReplacement else { return }
                pendingReviewReplacement = nil
                performReviewReplacement(action)
            }
        } message: {
            Text("Keep the earlier review to undo these changes. Start over to replace its foods and amounts.")
        }
        .alert("Camera unavailable", isPresented: Binding(
            get: { cameraError != nil },
            set: { if !$0 { cameraError = nil } }
        )) {
            Button(localization.text("Choose from Photos")) { reopenLibrary(for: cameraRole) }
            Button(localization.text("Describe a meal"), action: describeMealAfterError)
            Button("Open Settings") {
                if let url = URL(string: UIApplication.openSettingsURLString) {
                    UIApplication.shared.open(url)
                }
                cameraError = nil
            }
            Button("Not Now", role: .cancel) {
                cameraError = nil
            }
        } message: {
            Text(LocalizedStringKey(cameraError ?? ""))
        }
        .fullScreenCover(isPresented: $showCamera, onDismiss: {
            focusedPhotoSection = cameraRole
        }) {
            CameraCapture(
                onCapture: { image in
                    retryPhotoRole = cameraRole
                    prepareCapturedPhoto(image)
                },
                onCancel: {
                    showCamera = false
                },
                onFailure: {
                    showCamera = false
                    cameraError = "The camera did not return a photo. Try again or choose a photo from your library."
                }
            )
            .ignoresSafeArea()
        }
        .fullScreenCover(isPresented: $showLabelInspection) {
            if let image = labelPhoto?.image { LabelInspectionView(image: image) }
        }
        .sheet(isPresented: $showCheckedEntry, onDismiss: {
            guard let pending = pendingCheckedAnalysis else { return }
            pendingCheckedAnalysis = nil
            onAnalyze(pending)
        }) {
            CheckedAmountEntrySheet(labelImage: labelPhoto?.image,
                                    locale: localization.language.locale,
                                    onConfirm: prepareCheckedAnalysis)
        }
        .onDisappear {
            cancelPendingAnalysis()
            invalidatePendingPhotoLoad()
        }
        .background {
            if scenePhase == .active, initialPhotoSource != .none {
                MealEntryPresentationAnchor {
                    let source = initialPhotoSource
                    guard scenePhase == .active, source != .none else { return }
                    onInitialPhotoSourceConsumed()
                    switch source {
                    case .camera: openCamera(for: .food)
                    case .library: showPhotoPicker = true
                    case .none: break
                    }
                }
                .frame(width: 0, height: 0)
                .allowsHitTesting(false)
                .accessibilityHidden(true)
            }
        }
    }

    private var showsPracticeFirst: Bool {
        startsWithPractice && mealPhotos.isEmpty
            && (inputSource == .demo || mealDescription.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }

    private func entryContent(_ reader: ScrollViewProxy) -> some View {
        VStack(alignment: .leading, spacing: 24) {
            if inputSource == .demo {
                StepRail(current: 1)
            } else {
                MealJourneyHeading(title: "1. Show your meal", symbol: "camera")
            }
            if showsPracticeFirst { practiceShelf }
            inputWorkbench(reader)
                .photosPicker(isPresented: $showLabelPicker, selection: $labelPickerItems,
                              maxSelectionCount: 1, matching: .images)
            analyzeAction
            photoInspectionNote
            if inputSource != .demo && !isLabelOnlyEntry {
                Button { requestReviewReplacement(.checkedEntry) } label: {
                    Label("Check an amount", systemImage: "square.and.pencil")
                }
                .buttonStyle(SecondaryActionStyle())
                .disabled(isPreparingPhoto)
                .accessibilityIdentifier("carbin.meal.checkedAmount")
            }
            DisclosureGroup {
                referenceToggle
            } label: {
                Text("Reference note")
                    .font(CarbInTheme.reading(.subheadline, size: 15, weight: .semibold))
            }
            if !showsPracticeFirst { practiceShelf }
        }
        .disabled(isAnalyzing)
    }

    @ViewBuilder
    private func inputWorkbench(_ reader: ScrollViewProxy) -> some View {
        if horizontalSizeClass == .regular && !dynamicTypeSize.isAccessibilitySize {
            HStack(alignment: .top, spacing: 18) {
                photoWorkbench
                if selectedPhoto != nil { optionalDescription } else { descriptionWorkbench }
            }
        } else {
            entryIndex(reader)
            if showsPhotoInput {
                photoWorkbench
                if selectedPhoto != nil { optionalDescription }
            } else {
                descriptionWorkbench
            }
        }
    }

    private var optionalDescription: some View {
        DisclosureGroup(isExpanded: $showMealDetails) {
            descriptionWorkbench
        } label: {
            Text("Meal details (optional)")
                .font(CarbInTheme.reading(.subheadline, size: 15, weight: .semibold))
                .accessibilityIdentifier("carbin.meal.optionalDescription")
        }
    }

    @ViewBuilder
    private var photoInspectionNote: some View {
        if inputSource == .personalPhoto && !foodPhotos.isEmpty {
            Label("Food names only. Check each name against your photo; no carbohydrate amount comes from these clues.", systemImage: "cpu")
                .font(CarbInTheme.reading(.footnote, size: 13))
                .foregroundStyle(CarbInTheme.mutedInk)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func entryIndex(_ reader: ScrollViewProxy) -> some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 0))
        return layout {
            indexAction("Photo", kind: .camera, selected: showsPhotoInput) {
                isMealDescriptionFocused = false
                showsPhotoInput = true
            }
            indexAction("Describe a meal", kind: .details, selected: !showsPhotoInput) {
                showsPhotoInput = false
            }
            indexAction("Optional Practice", kind: .replay, selected: false) {
                isMealDescriptionFocused = false
                reader.scrollTo("carbin.meal.practiceShelf", anchor: .top)
                practiceHeadingFocused = true
            }
        }
        .background(CarbInTheme.surface)
        .overlay(alignment: .bottom) {
            Rectangle().fill(CarbInTheme.line).frame(height: 1).allowsHitTesting(false)
        }
    }

    private func indexAction(_ title: LocalizedStringKey, kind: PixelKitchenIconKind, selected: Bool,
                             action: @escaping () -> Void) -> some View {
        let stacked = !dynamicTypeSize.isAccessibilitySize
        let labelLayout = stacked
            ? AnyLayout(VStackLayout(spacing: 5))
            : AnyLayout(HStackLayout(spacing: 12))
        return Button(action: action) {
            labelLayout {
                PixelKitchenIcon(kind: kind)
                    .frame(width: 28, height: 28)
                Text(title)
                    .font(CarbInTheme.reading(.subheadline, size: 15, weight: selected ? .bold : .semibold))
                    .multilineTextAlignment(stacked ? .center : .leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 48, alignment: stacked ? .center : .leading)
            .foregroundStyle(CarbInTheme.ink)
            .background(selected ? CarbInTheme.basilSoft : Color.clear)
            .overlay(alignment: stacked ? .top : .leading) {
                if selected {
                    Rectangle()
                        .fill(CarbInTheme.basil)
                        .frame(width: stacked ? nil : 3, height: stacked ? 3 : nil)
                        .accessibilityHidden(true)
                        .allowsHitTesting(false)
                }
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? [.isSelected] : [])
    }

    private var descriptionWorkbench: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label {
                Text(LocalizedStringKey(inputSource == .demo ? "Practice meal description" : inputSource == .personalPhoto ? "What can you identify?" : "What’s on your plate?"))
                    .font(CarbInTheme.display(.title3, size: 19))
                    .foregroundStyle(CarbInTheme.ink)
                    .fixedSize(horizontal: false, vertical: true)
            } icon: {
                PixelKitchenIcon(kind: .details).frame(width: 28, height: 28)
            }
            .accessibilityAddTraits(.isHeader)

            TextEditor(text: $mealDescription)
                .font(CarbInTheme.reading(.body, size: 17))
                .foregroundStyle(CarbInTheme.ink)
                .focused($isMealDescriptionFocused)
                .frame(minHeight: 150)
                .padding(10)
                .scrollContentBackground(.hidden)
                .background(CarbInTheme.ticket, in: PixelRoundedRectangle(cornerRadius: PixelSurfaceTier.field))
                .overlay {
                    PixelRoundedRectangle(cornerRadius: PixelSurfaceTier.field)
                        .strokeBorder(CarbInTheme.basil, lineWidth: isMealDescriptionFocused ? 2 : 1)
                }
                .overlay(alignment: .topLeading) {
                    if mealDescription.isEmpty {
                        Text("Meal description")
                            .font(CarbInTheme.reading(.body, size: 17))
                            .foregroundStyle(CarbInTheme.mutedInk)
                            .padding(.horizontal, 15)
                            .padding(.vertical, 18)
                            .allowsHitTesting(false)
                            .accessibilityHidden(true)
                    }
                }
                .accessibilityLabel("Meal description")
                .accessibilityHint("Describe ingredients and any details the photo does not show.")
                .accessibilityIdentifier("carbin.meal.description")

            descriptionHelp

            if selectedPhoto == nil && mealDescription.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                Label("Choose a photo or name one food to continue.", systemImage: "info.circle")
                    .font(CarbInTheme.reading(.footnote, size: 13))
                    .foregroundStyle(CarbInTheme.mutedInk)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var descriptionHelp: some View {
        Text(LocalizedStringKey(inputSource == .demo ? "This Practice meal starts with a prepared description. Editing it switches back to your own meal." : "Use the food names you use at home."))
            .font(CarbInTheme.reading(.footnote, size: 13))
            .foregroundStyle(CarbInTheme.mutedInk)
    }

    private var photoWorkbench: some View {
        VStack(alignment: .leading, spacing: 12) {
            slotHeading(.food, count: foodPhotos.count, capacity: 3)

            if inputSource == .demo {
                PhotoPreview(
                    meal: selectedMeal,
                    selectedPhoto: nil,
                    source: inputSource,
                    aspectRatio: 1.6,
                    emptyState: .mealEntry
                )
                mealPhotoActions
            } else if let firstPhoto = foodPhotos.first {
                selectedPhotoCard(firstPhoto, prominent: true)

                DisclosureGroup(isExpanded: $showAdditionalPhotos) {
                    mealPhotoActions
                    ForEach(Array(foodPhotos.dropFirst())) { photo in
                        selectedPhotoCard(photo)
                    }
                } label: {
                    Text("More photos (optional)")
                        .font(CarbInTheme.reading(.subheadline, size: 15, weight: .semibold))
                        .accessibilityIdentifier("carbin.meal.morePhotos")
                }
            } else {
                mealPhotoActions
            }

            Divider().overlay(CarbInTheme.line).padding(.vertical, 4)
            slotHeading(.label, count: labelPhoto == nil ? 0 : 1, capacity: 1)

            if let labelPhoto {
                selectedPhotoCard(labelPhoto, prominent: foodPhotos.isEmpty)
                if isLabelOnlyEntry {
                    Button { requestReviewReplacement(.analyze) } label: {
                        Label(localization.text("Read label text"), systemImage: "text.viewfinder")
                    }
                    .buttonStyle(CompactActionStyle())
                    .disabled(!canBuildLocalReview)
                    .accessibilityIdentifier("carbin.meal.analyze")
                }
                Text("A label photo can help you check a carb amount. MealMirror does not fill it in for you.")
                    .font(CarbInTheme.reading(.footnote, size: 13))
                    .foregroundStyle(CarbInTheme.mutedInk)
                    .fixedSize(horizontal: false, vertical: true)
            } else {
                labelPhotoActions
            }

            if isPreparingPhoto {
                HStack(spacing: 8) {
                    ProgressView()
                        .tint(CarbInTheme.basil)
                    Text("Preparing your photo on this device…")
                        .font(CarbInTheme.reading(.footnote, size: 13, weight: .medium))
                        .foregroundStyle(CarbInTheme.basil)
                }
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Preparing selected photo on this device")
                Button(localization.text("Cancel photo import")) {
                    invalidatePendingPhotoLoad()
                    foodPickerItems = []
                    labelPickerItems = []
                }
                .buttonStyle(CompactActionStyle())
                .accessibilityIdentifier("carbin.meal.cancelImport")
            }

            Text("Photos stay out of history")
                .font(.footnote)
                .foregroundStyle(CarbInTheme.mutedInk)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func slotHeading(_ role: MealPhotoRole, count: Int, capacity: Int) -> some View {
        let isFood = role == .food
        let countText = localizedSlotCount(count, total: capacity)
        return HStack(alignment: .top, spacing: 12) {
            PixelKitchenIcon(kind: isFood ? .foodView : .nutritionLabel)
                .frame(width: 36, height: 36)
            Text(localization.text(isFood ? "Meal photos" : "Nutrition label"))
                .font(CarbInTheme.display(.headline, size: 18))
                .fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 4)
            Text(verbatim: countText)
                .font(CarbInTheme.reading(.subheadline, size: 15, weight: .bold).monospacedDigit())
                .foregroundStyle(isFood ? CarbInTheme.moss : CarbInTheme.navy)
                .fixedSize()
        }
        .foregroundStyle(CarbInTheme.ink)
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: localization.text(isFood ? "Photo" : "Nutrition label") + ", " + countText))
        .accessibilityAddTraits(.isHeader)
        .accessibilityFocused($focusedPhotoSection, equals: role)
    }

    private func selectedPhotoCard(_ photo: MealPhoto, prominent: Bool = false) -> some View {
        let foodNumber = photo.role == .food
            ? foodPhotos.firstIndex(where: { $0.id == photo.id }).map { $0 + 1 }
            : nil
        let numberedRole = foodNumber.map {
            localization.text("Photo") + " " + localizedNumber($0)
        } ?? localization.text("Nutrition label")
        let selectedRole = foodNumber.map {
            localization.text("Selected meal photo") + " " + localizedNumber($0)
        } ?? localization.text("Selected nutrition label photo")

        return VStack(alignment: .leading, spacing: 5) {
            if photo.role == .label {
                Button { showLabelInspection = true } label: {
                    VStack(alignment: .leading, spacing: 5) {
                        photoThumbnail(photo, prominent: prominent)
                        Label("View full label", systemImage: "arrow.up.left.and.arrow.down.right")
                            .font(CarbInTheme.reading(.footnote, size: 13, weight: .semibold))
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(localization.text("Nutrition label") + ", " + localization.text("View full label"))
                .accessibilityIdentifier("carbin.meal.viewLabel")
            } else {
                photoThumbnail(photo, prominent: prominent)
            }

            Label {
                Text(verbatim: numberedRole)
                    .fixedSize(horizontal: false, vertical: true)
            } icon: {
                PixelKitchenIcon(kind: photo.role == .food ? .foodView : .nutritionLabel)
                    .frame(width: 24, height: 24)
            }
            .font(CarbInTheme.reading(.footnote, size: 12))
            .foregroundStyle(CarbInTheme.ink)

            Button {
                removePhoto(photo.id)
            } label: {
                Text("Remove selected photo")
                    .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            }
            .foregroundStyle(CarbInTheme.tomato)
            .accessibilityIdentifier("carbin.meal.removePhoto.\(photo.id)")
        }
        .frame(width: prominent || dynamicTypeSize.isAccessibilitySize ? nil : 136, alignment: .leading)
        .frame(maxWidth: prominent || dynamicTypeSize.isAccessibilitySize ? .infinity : nil, alignment: .leading)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(selectedRole)
    }

    private func photoThumbnail(_ photo: MealPhoto, prominent: Bool = false) -> some View {
        GeometryReader { geometry in
            if photo.role == .label || prominent {
                Image(uiImage: photo.image)
                    .resizable()
                    .scaledToFit()
                    .frame(width: geometry.size.width, height: geometry.size.height)
                    .background(CarbInTheme.surface)
                    .clipped()
            } else {
                Image(uiImage: photo.image)
                    .resizable()
                    .scaledToFill()
                    .frame(width: geometry.size.width, height: geometry.size.height)
                    .clipped()
            }
        }
        .frame(height: prominent ? 240 : dynamicTypeSize.isAccessibilitySize ? 136 : 96)
        .clipShape(PixelRoundedRectangle(cornerRadius: 9))
        .overlay {
            PixelRoundedRectangle(cornerRadius: 9)
                .strokeBorder(photo.role == .food ? CarbInTheme.moss : CarbInTheme.navy, lineWidth: 2)
                .allowsHitTesting(false)
        }
        .accessibilityHidden(true)
    }

    private func localizedNumber(_ value: Int) -> String {
        let number = value.formatted(.number.locale(localization.language.locale))
        return localization.language.isRightToLeft ? "\u{2068}\(number)\u{2069}" : number
    }

    private func localizedSlotCount(_ count: Int, total: Int) -> String {
        let counts = "\(count.formatted(.number.locale(localization.language.locale)))/\(total.formatted(.number.locale(localization.language.locale)))"
        return localization.language.isRightToLeft ? "\u{2068}\(counts)\u{2069}" : counts
    }

    private var referenceToggle: some View {
        Toggle(isOn: $referenceItemPresent) {
            VStack(alignment: .leading, spacing: 4) {
                Text("I added a reference item")
                    .font(CarbInTheme.display(.headline, size: 16))
                    .foregroundStyle(CarbInTheme.ink)
                Text("Recorded for your own portion review. It does not change the carbohydrate range.")
                    .font(CarbInTheme.reading(.footnote, size: 13))
                    .foregroundStyle(CarbInTheme.mutedInk)
            }
        }
        .tint(CarbInTheme.basil)
        .accessibilityIdentifier("carbin.meal.reference")
    }

    private var practiceShelf: some View {
        VStack(alignment: .leading, spacing: 12) {
            PixelKitchenActionLabel(title: "Optional Practice", kind: .replay)
                .font(CarbInTheme.display(.headline, size: 18))
                .foregroundStyle(CarbInTheme.ink)
                .accessibilityAddTraits(.isHeader)
                .accessibilityFocused($practiceHeadingFocused)
            if !(showsPracticeFirst && dynamicTypeSize.isAccessibilitySize) { practiceHelp }
            VStack(spacing: 0) {
                ForEach(DemoMeal.library) { meal in
                    Divider().overlay(CarbInTheme.line)
                    MealChoiceCard(
                        meal: meal,
                        isSelected: inputSource == .demo && selectedMeal.id == meal.id,
                        action: { selectDemo(meal) }
                    )
                }
            }
            if showsPracticeFirst && dynamicTypeSize.isAccessibilitySize { practiceHelp }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .id("carbin.meal.practiceShelf")
    }

    private var practiceHelp: some View {
        Text("Use a bundled Practice meal to learn the review controls. Practice values are examples, not an analysis of your meal.")
            .font(CarbInTheme.reading(.footnote, size: 13))
            .foregroundStyle(CarbInTheme.mutedInk)
            .fixedSize(horizontal: false, vertical: true)
    }

    private var isLabelOnlyEntry: Bool { selectedPhoto == nil && labelPhoto != nil }

    private var nextActionTitle: String {
        if isAnalyzing { return "Inspecting on this device…" }
        if isLabelOnlyEntry { return "Check an amount" }
        if selectedPhoto != nil { return "Check food names" }
        return "Continue"
    }

    private var analyzeAction: some View {
        Button { requestReviewReplacement(isLabelOnlyEntry ? .checkedEntry : .analyze) } label: {
            HStack(spacing: 10) {
                if isAnalyzing {
                    ProgressView().tint(CarbInTheme.surface)
                } else {
                    PixelKitchenIcon(kind: isLabelOnlyEntry ? .nutritionLabel : .check)
                        .frame(width: 30, height: 30)
                }
                Text(localization.text(nextActionTitle))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .buttonStyle(PrimaryActionStyle(isEnabled: canBuildLocalReview))
        .disabled(!canBuildLocalReview)
        .accessibilityValue(Text(LocalizedStringKey(isAnalyzing ? "Analysis in progress" : isPreparingPhoto ? "Photo preparation in progress" : "")))
        .accessibilityIdentifier(isLabelOnlyEntry ? "carbin.meal.checkedAmount" : "carbin.meal.analyze")
    }

    private var canBuildLocalReview: Bool {
        !isAnalyzing
            && !isPreparingPhoto
            && (selectedPhoto != nil || labelPhoto != nil || !mealDescription.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
    }

    private func requestReviewReplacement(_ action: ReviewReplacementAction) {
        guard hasExistingReview else {
            performReviewReplacement(action)
            return
        }
        pendingReviewReplacement = action
        showReviewReplacementAlert = true
    }

    private func performReviewReplacement(_ action: ReviewReplacementAction) {
        switch action {
        case .analyze: analyze()
        case .checkedEntry: showCheckedEntry = true
        case let .practice(meal): applyPracticeMeal(meal)
        }
    }

    private func analyze() {
        cancelPendingAnalysis()
        let runID = UUID()
        analysisRunID = runID
        isAnalyzing = true
        analysisTask = Task { @MainActor in
            var result: MealAnalysis
            if foodPhotos.isEmpty, let labelImage = labelPhoto?.image {
                result = await MealAnalysisEngine().analyzeLabel(labelImage, language: localization.language)
                result.description = mealDescription
                result.referenceItemPresent = referenceItemPresent
            } else {
                result = await MealAnalysisEngine().analyze(
                    source: inputSource,
                    demoMeal: selectedMeal,
                    description: mealDescription,
                    referenceItemPresent: referenceItemPresent,
                    foodImages: foodPhotos.map(\.image),
                    labelImage: labelPhoto?.image,
                    language: localization.language
                )
            }
            guard !Task.isCancelled, analysisRunID == runID else { return }
            analysisTask = nil
            isAnalyzing = false
            onAnalyze(result)
        }
    }

    private func prepareCheckedAnalysis(_ item: CheckedMealItem) throws {
        var result = MealAnalysis.empty()
        result.source = mealPhotos.isEmpty ? .manual : foodPhotos.isEmpty ? .labelOnly : .personalPhoto
        result.description = mealDescription
        result.referenceItemPresent = referenceItemPresent
        result.methodNote = "Amount you entered"
        try result.addCheckedItem(item)
        pendingCheckedAnalysis = result
    }

    private func prepareCapturedPhoto(_ image: UIImage) {
        showCamera = false
        cancelPendingAnalysis()
        invalidatePendingPhotoLoad()
        let role = cameraRole
        let token = UUID()
        photoLoadToken = token
        isPreparingPhoto = true
        let maxPixelSize: CGFloat = role == .label ? 2_400 : 1_800
        photoLoadTask = Task<Void, Never> { @MainActor in
            defer {
                if photoLoadToken == token {
                    photoLoadTask = nil
                    isPreparingPhoto = false
                }
            }
            guard !Task.isCancelled, photoLoadToken == token else { return }
            let prepared = await MealPhotoPreparation.downsampledImageAsync(
                from: image, maxPixelSize: maxPixelSize
            )
            guard !Task.isCancelled, photoLoadToken == token else { return }
            guard let prepared else {
                photoLoadError = "MealMirror could not prepare that photo. Choose another image or use the camera."
                return
            }
            // Clear the completed task before appending invalidates its token.
            photoLoadTask = nil
            appendPersonalPhotos([prepared], role: role)
        }
    }

    private func appendPersonalPhotos(_ images: [UIImage], role: MealPhotoRole) {
        guard !images.isEmpty else { return }
        cancelPendingAnalysis()
        let isUntouchedDemoPrompt = inputSource == .demo
            && (mealDescription == selectedMeal.prompt || mealDescription == localization.text(selectedMeal.prompt))
        invalidatePendingPhotoLoad()
        foodPickerItems = []
        labelPickerItems = []
        let available = role == .food ? remainingFoodSlots : (labelPhoto == nil ? 1 : 0)
        mealPhotos.append(contentsOf: images.prefix(available).map { MealPhoto(image: $0, role: role) })
        inputSource = .personalPhoto
        if isUntouchedDemoPrompt {
            mealDescription = ""
        }
    }

    private func removePhoto(_ id: UUID) {
        cancelPendingAnalysis()
        invalidatePendingPhotoLoad()
        mealPhotos.removeAll { $0.id == id }
        if mealPhotos.isEmpty { inputSource = .manual }
    }

    private func loadSelectedPhotos(_ items: [PhotosPickerItem], role: MealPhotoRole) {
        cancelPendingAnalysis()
        invalidatePendingPhotoLoad()
        let token = UUID()
        photoLoadToken = token
        isPreparingPhoto = true
        photoLoadTask = Task { @MainActor in
            defer {
                if photoLoadToken == token {
                    photoLoadTask = nil
                    isPreparingPhoto = false
                }
            }
            do {
                var prepared: [UIImage] = []
                for item in items {
                    guard !Task.isCancelled, photoLoadToken == token else { return }
                    let data = try await PhotoDataTransfer.load(item)
                    guard !Task.isCancelled, photoLoadToken == token else { return }
                    let image: UIImage?
                    if let data {
                        image = await MealPhotoPreparation.downsampledImageAsync(
                            from: data,
                            maxPixelSize: role == .label ? 2_400 : 1_800
                        )
                    } else {
                        image = nil
                    }
                    guard !Task.isCancelled, photoLoadToken == token else { return }
                    guard let image else {
                        foodPickerItems = []
                        labelPickerItems = []
                        photoLoadError = "MealMirror could not prepare that photo. Choose another image or use the camera."
                        return
                    }
                    prepared.append(image)
                }
                guard !Task.isCancelled, photoLoadToken == token else { return }
                photoLoadTask = nil
                appendPersonalPhotos(prepared, role: role)
            } catch is CancellationError {
                // Cancellation is navigation/replacement, not an import error.
                guard photoLoadToken == token else { return }
                foodPickerItems = []
                labelPickerItems = []
            } catch {
                guard !Task.isCancelled, photoLoadToken == token else { return }
                foodPickerItems = []
                labelPickerItems = []
                photoLoadError = "That photo could not be loaded. Choose it again, select a different image, or use the camera."
            }
        }
    }

    private func selectDemo(_ meal: DemoMeal) {
        requestReviewReplacement(.practice(meal))
    }

    private func applyPracticeMeal(_ meal: DemoMeal) {
        cancelPendingAnalysis()
        invalidatePendingPhotoLoad()
        foodPickerItems = []
        labelPickerItems = []
        photoLoadError = nil
        onSelectMeal(meal)
        onAnalyze(meal.analysis(
            description: localization.text(meal.prompt),
            referenceItemPresent: referenceItemPresent
        ))
    }

    private func invalidatePendingPhotoLoad() {
        photoLoadToken = UUID()
        photoLoadTask?.cancel()
        photoLoadTask = nil
        isPreparingPhoto = false
    }

    private func cancelPendingAnalysis() {
        analysisRunID = UUID()
        analysisTask?.cancel()
        analysisTask = nil
        isAnalyzing = false
    }

    @ViewBuilder private var mealPhotoActions: some View {
        if CameraAccess.isAvailable {
            PixelPhotoSourceTray {
                mealCameraAction
            } second: {
                mealLibraryAction
            }
        } else {
            mealLibraryAction
        }
    }

    private var mealCameraAction: some View {
        Button { openCamera(for: .food) } label: {
            PixelPhotoChoiceLabel(title: "Camera", kind: .camera)
        }
        .buttonStyle(.plain)
        .disabled(isPreparingPhoto || !CameraAccess.isAvailable || remainingFoodSlots == 0)
        .opacity(!isPreparingPhoto && CameraAccess.isAvailable && remainingFoodSlots > 0 ? 1 : 0.5)
        .accessibilityHint(Text(LocalizedStringKey(CameraAccess.isAvailable ? "Opens the camera after you grant access." : "Camera is available when this app is run on an iPhone or iPad with a camera.")))
        .accessibilityIdentifier("carbin.meal.camera")
    }

    private var mealLibraryAction: some View {
        Button { showPhotoPicker = true } label: {
            PixelPhotoChoiceLabel(title: "Choose from Photos", kind: .photos)
        }
        .buttonStyle(.plain)
        .disabled(isPreparingPhoto || remainingFoodSlots == 0)
        .accessibilityLabel(Text(LocalizedStringKey("Choose a meal photo from your library")))
        .accessibilityIdentifier("carbin.meal.library")
    }

    @ViewBuilder private var labelPhotoActions: some View {
        if CameraAccess.isAvailable {
            PixelPhotoSourceTray {
                labelCameraAction
            } second: {
                labelLibraryAction
            }
        } else {
            labelLibraryAction
        }
    }

    private var labelCameraAction: some View {
        Button { openCamera(for: .label) } label: {
            PixelPhotoChoiceLabel(title: "Camera", kind: .camera)
        }
        .buttonStyle(.plain)
        .disabled(isPreparingPhoto || !CameraAccess.isAvailable)
        .accessibilityLabel(Text(LocalizedStringKey("Take a photo of the nutrition label")))
        .accessibilityIdentifier("carbin.meal.labelCamera")
    }

    private var labelLibraryAction: some View {
        Button { showLabelPicker = true } label: {
            PixelPhotoChoiceLabel(title: "Choose from Photos", kind: .photos)
        }
        .buttonStyle(.plain)
        .disabled(isPreparingPhoto)
        .accessibilityLabel(Text(LocalizedStringKey("Choose a nutrition label photo")))
        .accessibilityIdentifier("carbin.meal.labelLibrary")
    }

    private func reopenLibrary(for role: MealPhotoRole) {
        showsPhotoInput = true
        if role == .label { showLabelPicker = true } else { showPhotoPicker = true }
    }

    private func describeMealAfterError() {
        showsPhotoInput = false
        showMealDetails = true
        isMealDescriptionFocused = true
    }

    private func openCamera(for role: MealPhotoRole) {
        Task { @MainActor in
            let authorized = await CameraAccess.requestAuthorization()
            cameraRole = role
            if authorized {
                showCamera = true
            } else {
                cameraError = "Camera access is off. You can allow it in Settings, or choose a photo without giving MealMirror access to your whole library."
            }
        }
    }
}

// The picker can present as soon as its destination is actually on screen.
// UIKit delivers this after an animated push as well as for a cold-start route.
private struct MealEntryPresentationAnchor: UIViewControllerRepresentable {
    let onReady: () -> Void

    final class Controller: UIViewController {
        var onReady: (() -> Void)?

        override func viewDidAppear(_ animated: Bool) {
            super.viewDidAppear(animated)
            Task { @MainActor [weak self] in
                guard let self, self.viewIfLoaded?.window != nil else { return }
                let ready = self.onReady
                self.onReady = nil
                ready?()
            }
        }
    }

    func makeUIViewController(context: Context) -> Controller {
        let controller = Controller()
        controller.onReady = onReady
        controller.view.isUserInteractionEnabled = false
        return controller
    }

    func updateUIViewController(_ controller: Controller, context: Context) {}

    static func dismantleUIViewController(_ controller: Controller, coordinator: ()) {
        controller.onReady = nil
    }
}

private struct LabelInspectionView: View {
    let image: UIImage
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var zoom: CGFloat = 1
    @State private var maximumZoom: CGFloat = 4
    @State private var pinchStartZoom: CGFloat?

    var body: some View {
        VStack(spacing: 0) {
            Group {
                if dynamicTypeSize.isAccessibilitySize {
                    VStack(alignment: .leading, spacing: 8) { viewerTitle; closeButton }
                } else {
                    HStack(alignment: .top, spacing: 12) { viewerTitle; closeButton }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            GeometryReader { viewport in
                let fitScale = min(
                    max(1, viewport.size.width) / max(1, image.size.width),
                    max(1, viewport.size.height) / max(1, image.size.height)
                )
                // Camera and library labels are bounded to 2,400 pixels on their longest edge.
                // Let even a tall label reach two points per retained pixel in a short viewport.
                let pixelZoom = 2 * image.scale / fitScale
                let zoomLimit = max(4, pixelZoom)
                let displayZoom = min(zoom, zoomLimit)
                let fittedWidth = image.size.width * fitScale
                let fittedHeight = image.size.height * fitScale
                ScrollView([.horizontal, .vertical]) {
                    Image(uiImage: image)
                        .resizable()
                        .interpolation(.high)
                        .scaledToFit()
                        .frame(width: fittedWidth, height: fittedHeight)
                        .scaleEffect(displayZoom)
                        .frame(width: fittedWidth * displayZoom, height: fittedHeight * displayZoom)
                        .frame(minWidth: max(1, viewport.size.width), minHeight: max(1, viewport.size.height))
                        .accessibilityLabel("Nutrition label")
                        .accessibilityValue(Text(Double(displayZoom), format: .percent.precision(.fractionLength(0))))
                }
                .background(CarbInTheme.canvas)
                .accessibilityIdentifier("carbin.labelViewer.image")
                .simultaneousGesture(
                    MagnifyGesture()
                        .onChanged { value in
                            if pinchStartZoom == nil { pinchStartZoom = zoom }
                            zoom = min(zoomLimit, max(1, (pinchStartZoom ?? zoom) * value.magnification))
                        }
                        .onEnded { _ in pinchStartZoom = nil }
                )
                .onChange(of: zoomLimit, initial: true) { _, limit in
                    maximumZoom = limit
                    zoom = min(zoom, limit)
                }
            }
            .safeAreaInset(edge: .bottom) {
                Group {
                    if dynamicTypeSize.isAccessibilitySize {
                        VStack(spacing: 8) { zoomOut; zoomIn }
                    } else {
                        HStack(spacing: 8) { zoomOut; zoomIn }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(CarbInTheme.canvas)
            }
        }
        .background(CarbInTheme.canvas)
        .tint(CarbInTheme.moss)
    }

    private var viewerTitle: some View {
        Text("Nutrition label")
            .font(CarbInTheme.reading(.headline, size: 18, weight: .bold))
            .foregroundStyle(CarbInTheme.ink)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityAddTraits(.isHeader)
    }

    private var closeButton: some View {
        Button("Close") { dismiss() }
            .font(CarbInTheme.reading(.body, size: 17, weight: .semibold))
            .padding(.horizontal, 12)
            .frame(minWidth: 44, minHeight: 44)
            .background(CarbInTheme.surface, in: PixelRoundedRectangle(cornerRadius: PixelSurfaceTier.field))
            .fixedSize(horizontal: true, vertical: true)
            .accessibilityIdentifier("carbin.labelViewer.close")
    }

    private var zoomOut: some View {
        Button { zoom = max(1, zoom / 1.5) } label: {
            Label("Smaller", systemImage: "minus.magnifyingglass")
        }
        .buttonStyle(CompactActionStyle())
        .accessibilityValue(Text(Double(zoom), format: .percent.precision(.fractionLength(0))))
        .disabled(zoom <= 1)
        .accessibilityIdentifier("carbin.labelViewer.smaller")
    }

    private var zoomIn: some View {
        Button { zoom = min(maximumZoom, zoom * 1.5) } label: {
            Label("Larger", systemImage: "plus.magnifyingglass")
        }
        .buttonStyle(CompactActionStyle())
        .accessibilityValue(Text(Double(zoom), format: .percent.precision(.fractionLength(0))))
        .disabled(zoom >= maximumZoom)
        .accessibilityIdentifier("carbin.labelViewer.larger")
    }
}

private struct EstimateView: View {
    @Binding var analysis: MealAnalysis
    @Binding var photoNameReview: PhotoNameReview
    let fallbackMeal: DemoMeal
    let selectedPhoto: UIImage?
    let labelImage: UIImage?
    let onReview: () -> Void
    let onDoneForNow: () -> Void

    @State private var showIngredientEditor = false
    @State private var showLabelInspection = false
    private struct ManualEntryRequest: Identifiable {
        let id = UUID()
        let initialName: String
    }

    @State private var manualEntryRequest: ManualEntryRequest?
    @State private var editingCheckedItem: CheckedMealItem?
    private struct PhotoNameEditRequest: Identifiable {
        let original: String
        let current: String
        var id: String { original }
    }
    @State private var photoNameEditRequest: PhotoNameEditRequest?
    private struct ReferenceNameEditRequest: Identifiable {
        let id: String
        let original: String
        let current: String
    }
    @State private var referenceNameEditRequest: ReferenceNameEditRequest?
    @AccessibilityFocusState private var referenceNamesFocused: Bool
    @State private var showUserFoodEntry = false
    @State private var editingUserFood: UserFoodName?
    @AccessibilityFocusState private var userFoodsFocused: Bool
    @AccessibilityFocusState private var photoNamesFocused: Bool
    @State private var photoNamesNeedItemReview = false
    @AccessibilityFocusState private var checkedItemsNoticeFocused: Bool
    @AccessibilityFocusState private var confirmationFocused: Bool
    @State private var hasConfirmedMealParts = false
    @State private var showReviewTrail = false
    @Environment(\.locale) private var locale
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass
    @EnvironmentObject private var localization: LocalizationStore
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    private var inlineActions: Bool {
        dynamicTypeSize.isAccessibilitySize || verticalSizeClass == .compact
    }

    var body: some View {
        ScrollViewReader { reader in
        ScreenScroll(maxWidth: 960) {
            VStack(alignment: .leading, spacing: 24) {
                if analysis.source == .demo {
                    StepRail(current: 2)
                } else if !analysis.checkedItems.isEmpty {
                    MealJourneyHeading(title: "Review your amounts", symbol: "checklist")
                } else if showsLabelFirst {
                    MealJourneyHeading(title: "Check the label", symbol: "text.viewfinder")
                } else {
                    MealJourneyHeading(title: "2. Name the food", symbol: "pencil")
                }
                if inlineActions && analysis.isReadyForReview && !hasConfirmedMealParts {
                    estimateAction { showConfirmation(reader) }
                }
                if analysis.checkedTotalMayBePartial {
                    Text("Amounts shown cover only foods you checked.")
                        .font(CarbInTheme.reading(.body, size: 17))
                        .fixedSize(horizontal: false, vertical: true)
                }

                if let feedback = photoAnalysisFeedback {
                    if feedback == .suggestions && !analysis.photoAI.names.isEmpty {
                        photoNameClues
                    } else {
                        photoOutcome(feedback)
                    }
                }

                if hasManualDescription && analysis.checkedItems.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        PixelKitchenActionLabel(title: "Meal description", kind: .details)
                            .font(CarbInTheme.reading(.headline, size: 18, weight: .bold))
                            .accessibilityAddTraits(.isHeader)
                        Text(verbatim: analysis.description)
                            .font(CarbInTheme.reading(.body, size: 17))
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("carbin.estimate.description")
                    }
                    .padding(.vertical, 4)
                }
                if showsLabelFirst { labelEvidence }
                if analysis.source != .demo && analysis.overallRange == nil { userFoodNames }

                if photoNamesNeedItemReview && hasAddedAmounts {
                    VStack(alignment: .leading, spacing: 10) {
                        Label("Review added foods", systemImage: "exclamationmark.circle")
                            .font(CarbInTheme.reading(.headline, size: 18, weight: .bold))
                            .accessibilityAddTraits(.isHeader)
                            .accessibilityFocused($checkedItemsNoticeFocused)
                        Text("Your added foods and amounts are unchanged. Check them below, then confirm again.")
                            .font(CarbInTheme.reading(.body, size: 17))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .mealTicket()
                    .accessibilityIdentifier("carbin.photoName.reviewCheckedItems")
                }

                if horizontalSizeClass == .regular && !dynamicTypeSize.isAccessibilitySize && (selectedPhoto != nil || analysis.source == .demo) {
                    HStack(alignment: .top, spacing: 18) {
                        if !canFinishWithoutAmount { rangeWorkbench }
                        mealPreview
                    }
                    if !analysis.components.isEmpty {
                        ingredientLedger
                    }
                } else {
                    if !canFinishWithoutAmount { rangeWorkbench }
                    if !analysis.components.isEmpty {
                        ingredientLedger
                    }
                    if selectedPhoto != nil || analysis.source == .demo { mealPreview }
                }
                if !analysis.checkedItems.isEmpty {
                    VStack(alignment: .leading, spacing: 16) {
                        PixelKitchenActionLabel(title: "Checked amounts", kind: .check)
                            .font(CarbInTheme.reading(.headline, size: 18, weight: .bold))
                            .accessibilityAddTraits(.isHeader)
                        ForEach(analysis.checkedItems) { item in
                            Divider()
                            CheckedItemSummary(item: item)
                            Button("Edit amount") { editingCheckedItem = item }
                                .buttonStyle(MealLedgerRowStyle(kind: .adjust))
                                .accessibilityValue(Text(verbatim: item.name))
                                .accessibilityIdentifier("carbin.checked.edit.\(item.id)")
                            Button("Remove", role: .destructive) {
                                analysis.removeCheckedItem(id: item.id)
                            }
                            .buttonStyle(MealLedgerRowStyle(kind: .delete))
                            .accessibilityValue(Text(verbatim: item.name))
                            .accessibilityIdentifier("carbin.checked.remove.\(item.id)")
                        }
                    }
                    .mealTicket()
                }
                if analysis.source == .demo || analysis.overallRange != nil { userFoodNames }
                if labelImage != nil && !showsLabelFirst { labelEvidence }
                reviewTrail

                SafetyRail(
                    title: "A clear boundary",
                    detail: LocalizedStringKey(analysis.currentUncertaintyNote),
                    symbol: "exclamationmark.triangle.fill"
                )

                if analysis.isReadyForReview {
                    confirmationToggle.id("astra-confirm")
                }

                if !analysis.components.isEmpty {
                    Button {
                        showIngredientEditor = true
                    } label: {
                        PixelKitchenActionLabel(title: "Adjust ingredients", kind: .adjust)
                    }
                    .buttonStyle(SecondaryActionStyle())
                    .accessibilityIdentifier("carbin.estimate.adjust")
                } else if !startsWithManualName && photoAnalysisFeedback != .noClues && photoAnalysisFeedback != .unavailable {
                    Button {
                        manualEntryRequest = ManualEntryRequest(initialName: "")
                    } label: {
                        Label("Add a checked amount", systemImage: "plus.circle")
                    }
                    .buttonStyle(SecondaryActionStyle())
                    .accessibilityHint("Add a carbohydrate amount from packaging or another trusted source.")
                    .accessibilityIdentifier("carbin.estimate.addVerified")
                }

                if showsEstimateAction && inlineActions && (!analysis.isReadyForReview || hasConfirmedMealParts) {
                    estimateAction { showConfirmation(reader) }
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            if !inlineActions && showsEstimateAction {
                estimateAction { showConfirmation(reader) }
            }
        }
        }
        .kitchenNavigationTitle("Your estimate")
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(CarbInTheme.canvas, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
        .sheet(isPresented: $showIngredientEditor) {
            IngredientEditorSheet(analysis: $analysis, labelImage: labelImage, photoNameReview: photoNameReview)
        }
        .fullScreenCover(isPresented: $showLabelInspection) {
            if let labelImage { LabelInspectionView(image: labelImage) }
        }
        .sheet(item: $manualEntryRequest) { request in
            CheckedAmountEntrySheet(initialName: request.initialName, labelImage: labelImage, locale: locale) { item in
                try analysis.addCheckedItem(item)
            }
        }
        .sheet(item: $photoNameEditRequest, onDismiss: focusAfterPhotoNameChange) { request in
            PhotoNameEditSheet(initialName: request.current) { name in
                changePhotoNames { photoNameReview.correct(request.original, to: name) }
            }
        }
        .sheet(item: $referenceNameEditRequest, onDismiss: focusAfterReferenceNameChange) { request in
            PhotoNameEditSheet(initialName: request.current) { name in
                changePhotoNames {
                    photoNameReview.correctReference(id: request.id, original: request.original, to: name)
                }
            }
        }
        .sheet(isPresented: $showUserFoodEntry, onDismiss: focusAfterUserFoodChange) {
            UserFoodNameEntrySheet { name in
                try changePhotoNames { try photoNameReview.addUserFood(name) }
            }
        }
        .sheet(item: $editingUserFood, onDismiss: focusAfterUserFoodChange) { food in
            UserFoodNameEntrySheet(initialName: food.name) { name in
                try changePhotoNames { try photoNameReview.updateUserFood(id: food.id, name: name) }
            }
        }
        .sheet(item: $editingCheckedItem) { original in
            CheckedAmountEntrySheet(item: original, labelImage: labelImage, locale: locale) { item in
                var replacement = analysis
                replacement.removeCheckedItem(id: original.id)
                try replacement.addCheckedItem(item)
                analysis = replacement
            }
        }
        .onChange(of: analysis.components) { _, _ in
            hasConfirmedMealParts = false
        }
        .onChange(of: analysis.checkedItems) { _, _ in
            hasConfirmedMealParts = false
        }
        .onChange(of: hasConfirmedMealParts) { _, confirmed in
            if confirmed { photoNamesNeedItemReview = false }
        }
    }

    private var photoAnalysisFeedback: PhotoAnalysisFeedback? {
        guard analysis.source == .personalPhoto, selectedPhoto != nil else { return nil }
        return PhotoAnalysisFeedback.resolve(photoAI: analysis.photoAI, vision: analysis.visionStatus)
    }

    private func photoOutcome(_ feedback: PhotoAnalysisFeedback) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            Label {
                Text(LocalizedStringKey(feedback == .suggestions
                    ? "Possible foods to check"
                    : feedback == .noClues
                    ? "Not sure what’s in the photo."
                    : "Could not check the photo."))
            } icon: {
                Image(systemName: feedback == .suggestions ? "camera.viewfinder" : "questionmark.circle")
            }
            .font(.headline)
            .accessibilityAddTraits(.isHeader)
            if feedback != .suggestions {
                Text("You can type a name even if you don’t know the carbs.")
                    .font(.body)
                    .fixedSize(horizontal: false, vertical: true)
                if shouldStartWithName {
                    Button { showUserFoodEntry = true } label: {
                        Label("Type a food name", systemImage: "pencil").font(.headline)
                    }
                    .buttonStyle(PrimaryActionStyle())
                    .accessibilityIdentifier("carbin.estimate.photoOutcome.typeFood")
                }
            }

            if feedback == .suggestions && !analysis.components.isEmpty {
                Button {
                    showIngredientEditor = true
                } label: {
                    PixelKitchenActionLabel(title: "Adjust ingredients", kind: .adjust)
                }
                .buttonStyle(SecondaryActionStyle())
                .accessibilityIdentifier("carbin.estimate.photoOutcome.adjust")
            } else if feedback != .suggestions {
                Button {
                    manualEntryRequest = ManualEntryRequest(initialName: "")
                } label: {
                    Label("Add a checked amount", systemImage: "plus.circle")
                }
                .buttonStyle(SecondaryActionStyle())
                .accessibilityHint("Add a carbohydrate amount from packaging or another trusted source.")
                .accessibilityIdentifier("carbin.estimate.photoOutcome.addItem")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .mealTicket()
    }

    private var photoNameClues: some View {
        VStack(alignment: .leading, spacing: 12) {
            PixelKitchenActionLabel(title: "Possible foods to check", kind: .foodView)
                .font(CarbInTheme.reading(.headline, size: 18, weight: .bold))
                .foregroundStyle(CarbInTheme.ink)
                .accessibilityAddTraits(.isHeader)
                .accessibilityFocused($photoNamesFocused)
            Text("Tap a name to change it. Check any carb amounts separately.")
                .font(.body)
                .fixedSize(horizontal: false, vertical: true)
            if visiblePhotoNames.isEmpty {
                Text("No photo suggestions selected.")
                    .font(CarbInTheme.reading(.body, size: 17))
                    .fixedSize(horizontal: false, vertical: true)
            }
            ForEach(visiblePhotoNames, id: \.self) { original in
                let name = photoNameReview.displayName(for: original)
                Divider()
                VStack(alignment: .leading, spacing: 10) {
                    Button {
                        photoNameEditRequest = PhotoNameEditRequest(original: original, current: name)
                    } label: {
                        Text(verbatim: name)
                    }
                    .buttonStyle(MealLedgerRowStyle(kind: .adjust))
                    .accessibilityHint("Edit food name")
                    .accessibilityIdentifier("carbin.photoName.edit.\(photoNameIndex(original))")
                    if photoNameReview.isCorrected(original) {
                        Text("Your correction")
                            .font(CarbInTheme.reading(.subheadline, size: 15, weight: .semibold))
                        Text(localization.text("Photo suggestion: %@", arguments: "\u{2068}\(original)\u{2069}"))
                            .font(CarbInTheme.reading(.footnote, size: 13))
                            .foregroundStyle(CarbInTheme.mutedInk)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Button("Add a checked amount") {
                        manualEntryRequest = ManualEntryRequest(initialName: name)
                    }
                    .buttonStyle(MealLedgerRowStyle(kind: .check))
                    .accessibilityValue(Text(verbatim: name))
                    Button("Not this food") {
                        changePhotoNames { photoNameReview.dismiss(original) }
                        focusAfterPhotoNameChange()
                    }
                    .buttonStyle(MealLedgerRowStyle(kind: .delete))
                    .accessibilityValue(Text(verbatim: name))
                    .accessibilityIdentifier("carbin.photoName.dismiss.\(photoNameIndex(original))")
                }
            }
            if !photoNameReview.dismissed.isEmpty {
                Button("Restore removed suggestions") {
                    changePhotoNames { photoNameReview.restoreDismissed() }
                    focusAfterPhotoNameChange()
                }
                .buttonStyle(MealLedgerRowStyle(kind: .replay))
                .accessibilityIdentifier("carbin.photoName.restore")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .mealTicket()
        .accessibilityIdentifier("carbin.estimate.photoNameClues")
    }

    private var visiblePhotoNames: [String] {
        analysis.photoAI.names.filter { !photoNameReview.dismissed.contains($0) }
    }

    private var hasAddedAmounts: Bool {
        !analysis.checkedItems.isEmpty || !analysis.componentsEligibleForNewSave.isEmpty
    }

    private func changePhotoNames(_ change: () throws -> Void) rethrows {
        let previous = photoNameReview
        try change()
        guard photoNameReview != previous else { return }
        hasConfirmedMealParts = false
        photoNamesNeedItemReview = hasAddedAmounts
    }

    private func focusAfterPhotoNameChange() {
        if photoNamesNeedItemReview && hasAddedAmounts {
            checkedItemsNoticeFocused = true
        } else {
            photoNamesFocused = true
        }
    }

    private func photoNameIndex(_ original: String) -> Int {
        analysis.photoAI.names.firstIndex(of: original) ?? 0
    }

    private func focusAfterUserFoodChange() {
        if photoNamesNeedItemReview && hasAddedAmounts {
            checkedItemsNoticeFocused = true
        } else {
            userFoodsFocused = true
        }
    }

    private func focusAfterReferenceNameChange() {
        if photoNamesNeedItemReview && hasAddedAmounts {
            checkedItemsNoticeFocused = true
        } else {
            referenceNamesFocused = true
        }
    }

    private var showsLabelFirst: Bool { labelImage != nil && selectedPhoto == nil }

    private var startsWithManualName: Bool {
        analysis.source == .manual && analysis.checkedItems.isEmpty && !hasNamesOnlyDraft
    }

    private var hasManualDescription: Bool {
        analysis.source == .manual && !analysis.description.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var canFinishWithoutAmount: Bool {
        hasNamesOnlyDraft || (hasManualDescription && analysis.checkedItems.isEmpty)
    }

    private var hasNamesOnlyDraft: Bool {
        guard analysis.source != .demo, analysis.checkedItems.isEmpty else { return false }
        return !photoNameReview.userFoods.isEmpty
            || photoNameReview.corrections.keys.contains { !photoNameReview.dismissed.contains($0) }
            || photoNameReview.referenceCorrections.keys.contains { !photoNameReview.dismissedReferences.contains($0) }
    }

    private var addFoodNameAction: some View {
        Button { showUserFoodEntry = true } label: {
            Label("Add food name", systemImage: "pencil")
        }
        .accessibilityIdentifier("carbin.userFood.add")
    }

    private var userFoodNames: some View {
        VStack(alignment: .leading, spacing: 12) {
            PixelKitchenActionLabel(title: "Foods you named", kind: .details)
                .font(CarbInTheme.reading(.headline, size: 18, weight: .bold))
                .accessibilityAddTraits(.isHeader)
                .accessibilityFocused($userFoodsFocused)
            Text("For this meal only. Names alone do not change the total or get saved to history.")
                .font(CarbInTheme.reading(.body, size: 17))
                .fixedSize(horizontal: false, vertical: true)
            if startsWithManualName && !canFinishWithoutAmount {
                addFoodNameAction.buttonStyle(PrimaryActionStyle())
            } else {
                addFoodNameAction.buttonStyle(SecondaryActionStyle())
            }
            if startsWithManualName {
                Button("Add a checked amount") {
                    manualEntryRequest = ManualEntryRequest(initialName: "")
                }
                .buttonStyle(SecondaryActionStyle())
                .accessibilityIdentifier("carbin.estimate.addAmount")
            }
            ForEach(photoNameReview.userFoods) { food in
                Divider()
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: food.name)
                        .font(CarbInTheme.reading(.body, size: 17, weight: .semibold))
                        .fixedSize(horizontal: false, vertical: true)
                    Button("Edit food name") { editingUserFood = food }
                        .buttonStyle(MealLedgerRowStyle(kind: .adjust))
                        .accessibilityValue(Text(verbatim: food.name))
                        .accessibilityIdentifier("carbin.userFood.edit.\(food.id)")
                    Button("Remove") {
                        changePhotoNames { photoNameReview.removeUserFood(id: food.id) }
                        focusAfterUserFoodChange()
                    }
                    .buttonStyle(MealLedgerRowStyle(kind: .delete))
                    .accessibilityValue(Text(verbatim: food.name))
                    .accessibilityIdentifier("carbin.userFood.remove.\(food.id)")
                    Button("Check an amount") {
                        // Copy only the user-selected name into a NEW checked entry.
                        // Never match, remove or link records by their text.
                        manualEntryRequest = ManualEntryRequest(initialName: food.name)
                    }
                    .buttonStyle(MealLedgerRowStyle(kind: .check))
                    .accessibilityValue(Text(verbatim: food.name))
                    .accessibilityIdentifier("carbin.userFood.amount.\(food.id)")
                }
            }
        }
        .mealTicket(inset: 16)
    }

    private var rangeWorkbench: some View {
        Group {
            if let range = analysis.overallRange {
                rangeCopy(range)
            } else if analysis.source != .demo {
                Label("No amounts checked yet", systemImage: "list.bullet")
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
            } else {
                VStack(alignment: .leading, spacing: 10) {
                    Label("No reliable range yet", systemImage: "questionmark.circle")
                        .font(CarbInTheme.display(.title3, size: 19))
                        .foregroundStyle(CarbInTheme.tomato)
                    Text(LocalizedStringKey(analysis.components.isEmpty
                            ? "Add a carbohydrate amount from a package label or trusted source, go back and describe the meal in more detail, or choose an optional Practice meal."
                            : "Add the foods you recognize to build an inspectable carbohydrate range."))
                        .font(CarbInTheme.reading(.subheadline, size: 15))
                        .foregroundStyle(CarbInTheme.mutedInk)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .workbenchSurface(fill: analysis.overallRange == nil ? CarbInTheme.surface : CarbInTheme.basilSoft)
    }

    private func rangeCopy(_ range: CarbRange) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if analysis.source == .demo {
                Text("Practice meal")
                    .font(CarbInTheme.reading(.headline, size: 17, weight: .semibold))
                    .foregroundStyle(CarbInTheme.basil)
                    .accessibilityAddTraits(.isHeader)
                Text("This example range belongs to the practice meal, not your plate.")
                    .font(CarbInTheme.reading(.subheadline, size: 15, weight: .semibold))
                    .fixedSize(horizontal: false, vertical: true)
            }
            if !analysis.checkedItems.isEmpty {
                Text(localization.text(analysis.componentsEligibleForNewSave.isEmpty ? "Checked amounts" : "Reference range plus checked amounts"))
                    .font(CarbInTheme.reading(.subheadline, size: 15))
                    .fixedSize(horizontal: false, vertical: true)
            }
            if range.low != range.high && (analysis.checkedItems.isEmpty || !analysis.componentsEligibleForNewSave.isEmpty) {
                Text(localization.text("Starting carbohydrate range"))
                    .font(CarbInTheme.display(.headline, size: 16))
                    .foregroundStyle(CarbInTheme.ink)
            }
            Text(analysisAmount(analysis, localization: localization))
                .font(CarbInTheme.reading(.largeTitle, size: dynamicTypeSize.isAccessibilitySize ? 34 : 40, weight: .bold))
                .monospacedDigit()
                .foregroundStyle(CarbInTheme.basil)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("carbin.estimate.checkedTotal")
            if !hasOnlyCheckedAmounts {
                Divider().overlay(CarbInTheme.line)
                Text(localization.text(range.low == range.high
                     ? "Use a package label or another trusted source. This field records carbohydrates only; it never calculates insulin."
                     : "Keep the full range visible while you verify portions, ingredients, and labels. This is not dose advice."))
                    .font(CarbInTheme.reading(.footnote, size: 13))
                    .foregroundStyle(CarbInTheme.mutedInk)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var mealPreview: some View {
        VStack(alignment: .leading, spacing: 8) {
            PixelKitchenActionLabel(
                title: analysis.source == .demo ? "Practice meal review" : "Selected meal photo",
                kind: analysis.source == .demo ? .replay : .foodView
            )
            .font(CarbInTheme.reading(.headline, size: 17, weight: .semibold))
            .foregroundStyle(CarbInTheme.ink)
            .accessibilityHidden(true)
            PhotoPreview(
                meal: fallbackMeal,
                selectedPhoto: selectedPhoto,
                source: analysis.source,
                aspectRatio: 1.3,
                emptyState: .descriptionReview
            )
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var labelEvidence: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label {
                Text("Nutrition label text")
            } icon: {
                PixelKitchenIcon(kind: .nutritionLabel)
                    .frame(width: 24, height: 24)
            }
                .font(CarbInTheme.display(.headline, size: 16))
                .foregroundStyle(CarbInTheme.ink)
            Text("Label text is a transcription, not a verified carbohydrate amount. Check the photo and serving size yourself.")
                .font(CarbInTheme.reading(.footnote, size: 13))
                .foregroundStyle(CarbInTheme.mutedInk)
                .fixedSize(horizontal: false, vertical: true)
            if let labelImage {
                Button { showLabelInspection = true } label: {
                    VStack(alignment: .leading, spacing: 6) {
                        Image(uiImage: labelImage)
                            .resizable()
                            .scaledToFit()
                            .frame(maxWidth: 250, maxHeight: 250)
                            .clipShape(PixelRoundedRectangle(cornerRadius: PixelSurfaceTier.card))
                        Label("View full label", systemImage: "arrow.up.left.and.arrow.down.right")
                            .font(CarbInTheme.reading(.footnote, size: 13, weight: .semibold))
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel(localization.text("Nutrition label") + ", " + localization.text("View full label"))
                .accessibilityIdentifier("carbin.estimate.viewLabel")
            }
            Button {
                manualEntryRequest = ManualEntryRequest(initialName: "")
            } label: {
                Label("Check an amount", systemImage: "square.and.pencil")
            }
            .buttonStyle(SecondaryActionStyle())
            .accessibilityIdentifier("carbin.estimate.labelAmount")
            switch analysis.labelTextStatus {
            case .notRun:
                EmptyView()
            case let .read(lines):
                if lines.isEmpty {
                    Text("No readable label text found. You can still enter a value after checking the label yourself.")
                        .foregroundStyle(CarbInTheme.mutedInk)
                } else {
                    DisclosureGroup("Read label text") {
                        VStack(alignment: .leading, spacing: 5) {
                            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                                Text(line)
                                    .font(CarbInTheme.reading(.body, size: 15))
                                    .foregroundStyle(CarbInTheme.ink)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                            }
                        }
                        .padding(.top, 8)
                    }
                    .accessibilityIdentifier("carbin.estimate.labelText")
                }
            case .unavailable:
                Text("Label text could not be read. You can still use the photo and enter a checked value.")
                    .foregroundStyle(CarbInTheme.mutedInk)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .mealTicket()
    }

    private var ingredientLedger: some View {
        VStack(alignment: .leading, spacing: 12) {
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline) {
                    rangeHeading
                    Spacer()
                    rangeStatus
                }
                VStack(alignment: .leading, spacing: 4) {
                    rangeHeading
                    rangeStatus
                }
            }
            Divider().overlay(CarbInTheme.line)
            if analysis.source == .demo {
                ForEach(analysis.components) { component in
                    ComponentRow(component: component, allowsReferenceAmounts: true)
                }
            } else {
                // The real-meal projection cannot carry a range or a portion.
                Text("Possible foods to check")
                    .font(CarbInTheme.reading(.headline, size: 18, weight: .bold))
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityFocused($referenceNamesFocused)
                ForEach(analysis.realMealNameClues.filter { !photoNameReview.dismissedReferences.contains($0.id) }) { clue in
                    let original = MealTextResolver.resolve(
                        clue.name, treatment: clue.nameTreatment,
                        localize: { localization.text($0) }
                    )
                    let name = photoNameReview.referenceCorrections[clue.id] ?? original
                    Divider()
                    VStack(alignment: .leading, spacing: 4) {
                        Text(verbatim: name)
                            .font(CarbInTheme.reading(.body, size: 17, weight: .semibold))
                            .fixedSize(horizontal: false, vertical: true)
                        if photoNameReview.referenceCorrections[clue.id] != nil {
                            Text("Your correction")
                                .font(CarbInTheme.reading(.subheadline, size: 15, weight: .semibold))
                        }
                        Button("Edit food name") {
                            referenceNameEditRequest = ReferenceNameEditRequest(
                                id: clue.id, original: original, current: name
                            )
                        }
                        .buttonStyle(MealLedgerRowStyle(kind: .adjust))
                        .accessibilityValue(Text(verbatim: name))
                        .accessibilityIdentifier("carbin.referenceName.edit.\(clue.id)")
                        Button("Not this food") {
                            changePhotoNames { photoNameReview.dismissReference(id: clue.id) }
                            focusAfterReferenceNameChange()
                        }
                        .buttonStyle(MealLedgerRowStyle(kind: .delete))
                        .accessibilityValue(Text(verbatim: name))
                        .accessibilityIdentifier("carbin.referenceName.dismiss.\(clue.id)")
                        Text("For this meal only. Names alone do not change the total or get saved to history.")
                            .font(CarbInTheme.reading(.footnote, size: 13))
                            .fixedSize(horizontal: false, vertical: true)
                        Button("Check an amount") {
                            manualEntryRequest = ManualEntryRequest(
                                initialName: name
                            )
                        }
                        .buttonStyle(MealLedgerRowStyle(kind: .check))
                        .accessibilityIdentifier("carbin.referenceName.amount.\(clue.id)")
                    }
                }
                if !photoNameReview.dismissedReferences.isEmpty {
                    Button("Restore removed suggestions") {
                        changePhotoNames { photoNameReview.restoreReferences() }
                        focusAfterReferenceNameChange()
                    }
                    .buttonStyle(MealLedgerRowStyle(kind: .replay))
                    .accessibilityIdentifier("carbin.referenceName.restore")
                }
            }
        }
        .mealTicket()
    }

    private var reviewTrail: some View {
        DisclosureGroup(isExpanded: $showReviewTrail) {
            VStack(alignment: .leading, spacing: 14) {
                ConfidenceTrail(
                    descriptionProvided: !analysis.description.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                    referenceItemPresent: analysis.referenceItemPresent,
                    visionStatus: analysis.visionStatus,
                    source: analysis.source,
                    photoAI: analysis.photoAI,
                    hasFoodPhoto: selectedPhoto != nil
                )
                if case let .unavailable(reason, source) = analysis.photoAI {
                    let title = switch source {
                    case .appleIntelligence: "Apple Intelligence on this device"
                    case .mealMirror: "MealMirror"
                    }
                    EvidenceRow(
                        symbol: "camera.viewfinder",
                        title: title,
                        detail: reason.detail,
                        isActive: false
                    )
                }
                Text(LocalizedStringKey(methodNoteForDisplay))
                    .font(CarbInTheme.reading(.footnote, size: 13))
                    .foregroundStyle(CarbInTheme.mutedInk)
                    .fixedSize(horizontal: false, vertical: true)
                Text(localizedVisionDetail)
                    .font(CarbInTheme.reading(.footnote, size: 13))
                    .foregroundStyle(CarbInTheme.mutedInk)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(.top, 12)
        } label: {
            Label("Review trail", systemImage: "list.bullet.clipboard")
                .font(CarbInTheme.display(.headline, size: 16))
                .foregroundStyle(CarbInTheme.ink)
        }
        .tint(CarbInTheme.basil)
        .mealTicket()
    }

    private var methodNoteForDisplay: String {
        if analysis.source != .demo,
           analysis.methodNote == "Add the foods you recognize to build an inspectable carbohydrate range." {
            return "Photo and description clues are names only. Enter and check amounts from a label or another trusted source."
        }
        return analysis.methodNote
    }

    private func showConfirmation(_ reader: ScrollViewProxy) {
        reader.scrollTo("astra-confirm", anchor: .center)
        confirmationFocused = true
    }

    private var confirmationToggle: some View {
        VStack(alignment: .leading, spacing: 10) {
            Toggle(isOn: $hasConfirmedMealParts) {
                Text("Confirm the parts you recognize before you keep a local record.")
                    .font(CarbInTheme.reading(.subheadline, size: 15, weight: .bold))
                    .foregroundStyle(CarbInTheme.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .tint(CarbInTheme.basil)
            .accessibilityHint(analysis.source == .demo && !analysis.components.isEmpty && analysis.components.allSatisfy(\.allowsPortionAdjustment)
                ? "Confirm whether each item belongs in the total, then choose the closest portion. These local reference ranges are a starting point—not a substitute for a product label or your own trusted carb-counting method."
                : "Confirm the parts you recognize before you keep a local record.")
            .accessibilityFocused($confirmationFocused)
            .accessibilityIdentifier("carbin.estimate.confirmParts")

            if !hasOnlyCheckedAmounts {
                Text(hasSingleAmount
                     ? localization.text("Use a package label or another trusted source. This field records carbohydrates only; it never calculates insulin.")
                     : localization.text("Recipe, portion size, sauces, and product labels can change this range. Confirm or adjust every listed item."))
                    .font(CarbInTheme.reading(.footnote, size: 13))
                    .foregroundStyle(CarbInTheme.mutedInk)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .insetControlGroup()
    }

    private var showsEstimateAction: Bool {
        canFinishWithoutAmount || (!shouldStartWithName && !startsWithManualName)
    }

    private var shouldStartWithName: Bool {
        !analysis.isReadyForReview && !hasNamesOnlyDraft
            && (photoAnalysisFeedback == .noClues || photoAnalysisFeedback == .unavailable)
    }

    private func estimateAction(onFindConfirmation: @escaping () -> Void) -> some View {
        Group {
            if canFinishWithoutAmount {
                VStack(alignment: .leading, spacing: 6) {
                    Label("No amounts checked yet", systemImage: "list.bullet")
                        .font(.headline)
                    Text("Use Resume meal on Home to keep editing.")
                        .font(.subheadline)
                        .fixedSize(horizontal: false, vertical: true)
                    Button("Done for now", action: onDoneForNow)
                        .buttonStyle(PrimaryActionStyle())
                        .accessibilityIdentifier("carbin.userFood.doneForNow")
                }
            } else if analysis.isReadyForReview && !hasConfirmedMealParts {
                Button(action: onFindConfirmation) {
                    PixelKitchenActionLabel(title: "Check the meal", kind: .review)
                }
                .buttonStyle(PrimaryActionStyle())
                .accessibilityIdentifier("carbin.estimate.findConfirmation")
            } else if analysis.isReadyForReview {
                Button(action: onReview) {
                    PixelKitchenActionLabel(title: "Review before saving", kind: .review)
                }
                .buttonStyle(PrimaryActionStyle(isEnabled: hasConfirmedMealParts))
                .disabled(!hasConfirmedMealParts)
                .accessibilityIdentifier("carbin.estimate.review")
            } else if !analysis.components.isEmpty {
                Button(action: { showIngredientEditor = true }) {
                    PixelKitchenActionLabel(title: "Adjust ingredients", kind: .adjust)
                }
                .buttonStyle(PrimaryActionStyle())
                .accessibilityIdentifier("carbin.estimate.reviewCandidates")
            } else {
                Button(action: { manualEntryRequest = ManualEntryRequest(initialName: "") }) {
                    Label {
                        Text(LocalizedStringKey(labelImage == nil ? "Add a checked amount" : "Add amount from label"))
                    } icon: {
                        Image(systemName: "plus.circle")
                    }
                }
                .buttonStyle(PrimaryActionStyle())
                .accessibilityIdentifier("carbin.estimate.addAmount")
            }
        }
        .frame(maxWidth: 840)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity)
        .background(CarbInTheme.canvas)
        .overlay(alignment: .top) { Rectangle().fill(CarbInTheme.line.opacity(0.45)).frame(height: 1) }
    }

    private var localizedVisionDetail: String {
        if analysis.photoAI.usedLocalModel {
            return localization.text("Food names only. Check each name against your photo; no carbohydrate amount comes from these clues.")
        }
        return switch analysis.visionStatus {
        case .notRun:
            if analysis.source == .demo {
                localization.text("No photo inspection was needed for this Practice meal.")
            } else if case .unavailable = analysis.photoAI {
                localization.text("Food-photo inspection was unavailable. It did not supply an amount.")
                + " " + localization.text("Amounts are entered and checked separately.")
            } else {
                localization.text(selectedPhoto != nil
                    ? "Food photo selected; inspection not run." : "No food photo inspected.")
                + " " + localization.text("Amounts are entered and checked separately.")
            }
        case let .inspected(labels):
            if labels.isEmpty {
                localization.text("No clear food clues found in this photo.")
            } else {
                localization.text("Photo inspected on this device. Visual cues: %@.", arguments: labels.joined(separator: ", "))
            }
        case .unavailable:
            localization.text("Food-photo inspection was unavailable. It did not supply an amount.")
        }
    }

    @ViewBuilder private var rangeHeading: some View {
        if analysis.isReadyForReview && !hasSingleAmount {
            Text(localization.text("What shaped the range"))
                .font(CarbInTheme.display(.headline, size: 16))
                .foregroundStyle(CarbInTheme.ink)
        }
    }

    private var hasOnlyCheckedAmounts: Bool {
        analysis.componentsEligibleForNewSave.isEmpty && !analysis.checkedItems.isEmpty
    }

    private var hasSingleAmount: Bool {
        if hasOnlyCheckedAmounts { return true }
        guard let range = analysis.overallRange else { return false }
        return range.low == range.high
    }

    private var rangeStatus: some View {
        Text(LocalizedStringKey(analysis.isReadyForReview || !analysis.components.isEmpty ? "Adjust if needed" : "Add more detail"))
            .font(CarbInTheme.reading(.caption1, size: 13))
            .foregroundStyle(CarbInTheme.mutedInk)
    }
}

private struct MealLedgerRowStyle: ButtonStyle {
    let kind: PixelKitchenIconKind

    func makeBody(configuration: Configuration) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            PixelKitchenIcon(kind: kind)
                .frame(width: 24, height: 24)
                .frame(width: 32)
                .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 6 }
            configuration.label
                .font(CarbInTheme.reading(.body, size: 17, weight: .semibold))
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(configuration.role == .destructive ? CarbInTheme.tomato : CarbInTheme.navy)
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .contentShape(Rectangle())
        .background(configuration.isPressed ? CarbInTheme.inset : Color.clear)
    }
}

private struct ReviewView: View {
    @Binding var analysis: MealAnalysis
    @Binding var saveIntent: ReviewSaveIntent
    let selectedPhoto: UIImage?
    let nameOnlyFoods: [UserFoodName]
    let onSaved: () -> Void
    let onStartAnother: () -> Void

    @State private var showSaveError = false
    @AccessibilityFocusState private var savedStatusFocused: Bool
    @AccessibilityFocusState private var saveErrorFocused: Bool
    @EnvironmentObject private var localization: LocalizationStore
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    private var saved: Bool {
        saveIntent.saved && saveIntent.payload == ReviewSavePayload(analysis)
    }

    private var usesInlineReviewAction: Bool {
        dynamicTypeSize.isAccessibilitySize || verticalSizeClass == .compact
    }

    var body: some View {
        ScreenScroll(maxWidth: 680) {
            VStack(alignment: .leading, spacing: 24) {
                if analysis.source == .demo { StepRail(current: 3) }
                SectionHeading(
                    eyebrow: "Review",
                    title: saved ? "Saved privately." : "Review before saving",
                    detail: saved ? savedDetail : "Check the foods and amounts below.",
                    detailTreatment: saved ? .formattedLocalized : .localizedCatalog
                )

                if analysis.checkedTotalMayBePartial {
                    Text("Amounts shown cover only foods you checked.")
                        .font(CarbInTheme.reading(.body, size: 17))
                        .fixedSize(horizontal: false, vertical: true)
                }
                reviewTicket
                if !nameOnlyFoods.isEmpty {
                    VStack(alignment: .leading, spacing: 12) {
                        PixelKitchenActionLabel(title: "Foods you named", kind: .details)
                            .font(CarbInTheme.reading(.headline, size: 18, weight: .bold))
                            .accessibilityAddTraits(.isHeader)
                        Text("For this meal only. Names alone do not change the total or get saved to history.")
                            .font(CarbInTheme.reading(.body, size: 17))
                            .fixedSize(horizontal: false, vertical: true)
                        ForEach(nameOnlyFoods) { food in
                            Divider()
                            Text(verbatim: food.name)
                                .font(CarbInTheme.reading(.body, size: 17))
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .mealTicket()
                }
                Text("History keeps foods with amounts and may use your typed meal description as the title. Photos, scanned label text and name-only suggestions stay out of History.")
                    .font(CarbInTheme.reading(.body, size: 17))
                    .foregroundStyle(CarbInTheme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("carbin.review.savedScope")

                if usesInlineReviewAction {
                    reviewAction
                } else {
                    Color.clear.frame(height: 66)
                }
            }
        }
        .safeAreaInset(edge: .bottom) {
            if usesInlineReviewAction {
                EmptyView()
            } else {
                reviewAction
            }
        }
        .kitchenNavigationTitle("Review")
        .navigationBarTitleDisplayMode(.inline)
        .onChange(of: showSaveError) { _, failed in
            saveErrorFocused = failed
        }
        .onChange(of: saved) { _, didSave in
            savedStatusFocused = didSave
        }
        .onChange(of: ReviewSavePayload(analysis)) { _, _ in
            showSaveError = false
        }
    }

    private var reviewTicket: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top, spacing: 12) {
                reviewStatusIcon
                reviewSummary
            }
            Divider()

            if !analysis.checkedItems.isEmpty && !analysis.componentsEligibleForNewSave.isEmpty {
                Text("Reference range plus checked amounts")
                    .font(CarbInTheme.reading(.body, size: 17))
            }
            ForEach(analysis.checkedItems) { item in
                CheckedItemSummary(item: item)
                Divider()
            }

            if !analysis.componentsEligibleForNewSave.isEmpty {
                Text("Meal items")
                    .font(CarbInTheme.display(.headline, size: 17))
                    .foregroundStyle(CarbInTheme.ink)

                VStack(alignment: .leading, spacing: 0) {
                    ForEach(analysis.componentsEligibleForNewSave.indices, id: \.self) { index in
                        let component = analysis.componentsEligibleForNewSave[index]
                        if index > 0 {
                            Rectangle()
                                .fill(CarbInTheme.line.opacity(0.30))
                                .frame(height: 1)
                                .padding(.vertical, 11)
                        }
                        VStack(alignment: .leading, spacing: 5) {
                            if dynamicTypeSize.isAccessibilitySize {
                                VStack(alignment: .leading, spacing: 2) {
                                    reviewItemName(component)
                                    reviewItemAmount(component)
                                }
                            } else {
                                ViewThatFits(in: .horizontal) {
                                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                                        reviewItemName(component)
                                        Spacer(minLength: 6)
                                        reviewItemAmount(component)
                                    }
                                    VStack(alignment: .leading, spacing: 2) {
                                        reviewItemName(component)
                                        reviewItemAmount(component)
                                    }
                                }
                            }
                            Text(componentSource(component))
                                .font(CarbInTheme.reading(.footnote, size: 13))
                                .foregroundStyle(CarbInTheme.mutedInk)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .accessibilityElement(children: .combine)
                    }
                }
            }

            if !saved, analysis.source == .personalPhoto, let selectedPhoto {
                Image(uiImage: selectedPhoto)
                    .resizable()
                    .scaledToFit()
                    .frame(maxWidth: .infinity, maxHeight: 200, alignment: .leading)
                    .clipShape(PixelRoundedRectangle(cornerRadius: PixelSurfaceTier.card))
                    .accessibilityLabel("Selected meal photo")
            }

            ReviewFact(
                symbol: "text.alignleft",
                title: "Description",
                value: analysis.description,
                valueTreatment: .verbatimUser
            )
            ReviewFact(
                symbol: analysis.referenceItemPresent ? "ruler.fill" : "ruler",
                title: "Reference note",
                value: analysis.referenceItemPresent ? "Recorded only; it does not alter this carbohydrate range" : "No reference item recorded"
            )

            Divider()
            VStack(alignment: .leading, spacing: 5) {
                PixelKitchenActionLabel(title: "No insulin recommendation", kind: .medical)
                    .font(CarbInTheme.reading(.subheadline, size: 15, weight: .bold))
                    .accessibilityAddTraits(.isHeader)
                Text("This estimate is not a dose calculator. Use the approach and care plan you and your diabetes team have agreed on.")
                    .font(CarbInTheme.reading(.footnote, size: 13))
                    .foregroundStyle(CarbInTheme.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .mealTicket(inset: 20)
    }

    private func reviewItemName(_ component: MealComponent) -> some View {
        Text(MealTextResolver.resolve(component.name, treatment: component.nameTreatment, localize: { localization.text($0) }))
            .font(CarbInTheme.reading(.subheadline, size: 15, weight: .semibold))
            .foregroundStyle(CarbInTheme.ink)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func reviewItemAmount(_ component: MealComponent) -> some View {
        Text(localization.carbohydrateRange(component.carbohydrates))
            .font(CarbInTheme.reading(.subheadline, size: 15, weight: .bold).monospacedDigit())
            .foregroundStyle(CarbInTheme.basil)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func componentSource(_ component: MealComponent) -> String {
        let signal = component.signal.trimmingCharacters(in: .whitespacesAndNewlines)
        let source = signal.isEmpty
            ? localization.text("Source not recorded")
            : MealTextResolver.resolve(signal, treatment: component.signalTreatment, localize: { localization.text($0) })
        return analysis.source == .demo ? localization.text("Practice meal") + " · " + source : source
    }

    private var reviewAction: some View {
        VStack(spacing: 8) {
            if saved {
                Label("Saved to History on this device", systemImage: "checkmark.circle")
                    .font(.headline)
                    .foregroundStyle(CarbInTheme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityFocused($savedStatusFocused)
                    .accessibilityIdentifier("carbin.review.savedStatus")
                Button(action: onStartAnother) {
                    Label("Back to Home", systemImage: "house").font(.headline)
                }
                .buttonStyle(PrimaryActionStyle())
                .accessibilityIdentifier("carbin.review.another")
            } else {
                Text("Your typed meal description may become the History title. Photos are left out.")
                    .font(CarbInTheme.reading(.subheadline, size: 15))
                    .foregroundStyle(CarbInTheme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("carbin.review.saveScopeReminder")
                if showSaveError {
                    Label("The local review could not be saved. Nothing was uploaded. Try again while your device is unlocked.", systemImage: "exclamationmark.circle")
                        .font(.body)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityFocused($saveErrorFocused)
                }
                Button(action: saveReview) {
                    Label(LocalizedStringKey(showSaveError ? "Try again" : "Save foods with amounts"), systemImage: "tray.and.arrow.down")
                        .font(.headline)
                }
                .buttonStyle(PrimaryActionStyle())
                .accessibilityHint("History keeps foods with amounts and may use your typed meal description as the title. Photos, scanned label text and name-only suggestions stay out of History.")
                .accessibilityIdentifier("carbin.review.save")
            }
        }
        .frame(maxWidth: 680)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .frame(maxWidth: .infinity)
        .background(CarbInTheme.canvas)
        .overlay(alignment: .top) { Rectangle().fill(CarbInTheme.line.opacity(0.45)).frame(height: 1) }
    }

    private var reviewSummary: some View {
        VStack(alignment: .leading, spacing: 6) {
            if analysis.source == .demo {
                Text("Practice meal")
                    .font(CarbInTheme.reading(.headline, size: 17, weight: .semibold))
                    .foregroundStyle(CarbInTheme.basil)
            }
            Text(LocalizedStringKey(analysis.source == .demo ? analysis.title : "Your meal review"))
                .font(CarbInTheme.display(.headline, size: 18))
                .foregroundStyle(CarbInTheme.ink)
                .accessibilityAddTraits(.isHeader)
            if analysis.source != .demo && !analysis.checkedItems.isEmpty {
                Text("Checked amounts")
                    .font(CarbInTheme.reading(.subheadline, size: 15, weight: .semibold))
                    .foregroundStyle(CarbInTheme.mutedInk)
            }
            Text(localization.text("%@ carbohydrates", arguments: analysisAmount(analysis, localization: localization)))
                .font(CarbInTheme.reading(.title1, size: 28, weight: .bold).monospacedDigit())
                .foregroundStyle(CarbInTheme.ink)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var reviewStatusIcon: some View {
        PixelKitchenIcon(kind: saved ? .reviewSavedRecord : .reviewPendingRecord)
            .frame(width: 32, height: 32)
            .accessibilityHidden(true)
    }

    private var savedDetail: String {
        switch analysis.source {
        case .personalPhoto, .labelOnly:
            localization.text("Only this compact review was saved on this device. Your selected photos were not copied into history.")
        case .demo:
            localization.text("Only this compact review was saved on this device. The Practice image was not copied into history.")
        case .manual:
            localization.text("Only this compact review was saved on this device. No photo was attached to this meal.")
        }
    }

    private func saveReview() {
        let payload = ReviewSavePayload(analysis)
        // Synchronous reconciliation protects the write even before UI updates.
        saveIntent.observe(payload)
        guard !saveIntent.saved else { return }
        let intentID = saveIntent.id
        if LocalReviewStore.save(analysis: analysis, reviewID: intentID) {
            saveIntent.recordSuccess(id: intentID, payload: payload)
            onSaved()
        } else {
            showSaveError = true
        }
    }
}

private struct IngredientEditorSheet: View {
    @Binding var analysis: MealAnalysis
    let labelImage: UIImage?
    let photoNameReview: PhotoNameReview
    @Environment(\.dismiss) private var dismiss
    @State private var showManualEntry = false
    @State private var editingManualComponent: MealComponent?
    @State private var editingCheckedItem: CheckedMealItem?
    private struct ReferenceAmountRequest: Identifiable {
        let id = UUID()
        let name: String
    }
    @State private var referenceAmountRequest: ReferenceAmountRequest?
    @Environment(\.locale) private var locale
    @EnvironmentObject private var localization: LocalizationStore

    var body: some View {
        NavigationStack {
            ZStack {
                CountertopBackdrop()
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                    if analysis.source == .demo && !analysis.components.isEmpty && analysis.components.allSatisfy(\.allowsPortionAdjustment) {
                        Text("This example range belongs to the practice meal, not your plate.")
                            .font(CarbInTheme.reading(.body, size: 17))
                            .foregroundStyle(CarbInTheme.mutedInk)
                            .workbenchSurface()
                    }

                    if !analysis.checkedItems.isEmpty {
                        Text("Checked amounts")
                            .font(CarbInTheme.reading(.headline, size: 18, weight: .bold))
                            .accessibilityAddTraits(.isHeader)
                    }
                    ForEach(analysis.checkedItems) { item in
                        VStack(alignment: .leading, spacing: 10) {
                            CheckedItemSummary(item: item)
                            Button("Edit amount") { editingCheckedItem = item }
                                .buttonStyle(CompactActionStyle())
                                .accessibilityValue(Text(verbatim: item.name))
                            Button("Remove", role: .destructive) { analysis.removeCheckedItem(id: item.id) }
                                .frame(minHeight: 44)
                                .accessibilityValue(Text(verbatim: item.name))
                        }
                        .workbenchSurface()
                    }
                    if analysis.source == .demo && !analysis.components.isEmpty {
                        Text("Practice meal")
                            .font(CarbInTheme.reading(.headline, size: 18, weight: .bold))
                            .accessibilityAddTraits(.isHeader)
                    }
                    ForEach(analysis.source == .demo ? Array(analysis.components.indices) : [], id: \.self) { index in
                        let component = analysis.components[index]
                        VStack(alignment: .leading, spacing: 10) {
                            if analysis.source == .demo {
                                Toggle(isOn: $analysis.components[index].isIncluded) {
                                    Text(display(component.name, treatment: component.nameTreatment))
                                }
                                    .tint(CarbInTheme.moss)
                                Text(display(component.detail, treatment: component.detailTreatment))
                                    .font(CarbInTheme.reading(.footnote, size: 13))
                                    .foregroundStyle(CarbInTheme.mutedInk)

                                if !component.allowsPortionAdjustment {
                                    Button {
                                        editingManualComponent = component
                                    } label: {
                                        Label("Adjust if needed", systemImage: "pencil")
                                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                                    }
                                    .foregroundStyle(CarbInTheme.moss)
                                    .accessibilityIdentifier("carbin.ingredient.edit.\(component.id)")
                                } else if component.isIncluded {
                                    Picker(
                                        localization.text(
                                            "Portion for %@",
                                            arguments: display(component.name, treatment: component.nameTreatment)
                                        ),
                                        selection: $analysis.components[index].portion
                                    ) {
                                        ForEach(PortionAdjustment.allCases) { adjustment in
                                            Text(LocalizedStringKey(adjustment.title)).tag(adjustment)
                                        }
                                    }
                                    .pickerStyle(.menu)
                                    .accessibilityHint("Changes the local carbohydrate range for this ingredient.")
                                }
                            }
                        }
                        .workbenchSurface()
                    }

                    if !analysis.realMealNameClues.isEmpty {
                        Text("Possible foods to check")
                            .font(CarbInTheme.reading(.headline, size: 18, weight: .bold))
                            .accessibilityAddTraits(.isHeader)
                        Text("For this meal only. Names alone do not change the total or get saved to history.")
                            .font(CarbInTheme.reading(.body, size: 17))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    ForEach(analysis.realMealNameClues.filter { !photoNameReview.dismissedReferences.contains($0.id) }) { clue in
                        let name = photoNameReview.referenceCorrections[clue.id]
                            ?? display(clue.name, treatment: clue.nameTreatment)
                        VStack(alignment: .leading, spacing: 10) {
                            Text(verbatim: name)
                                .font(CarbInTheme.reading(.body, size: 17, weight: .semibold))
                                .fixedSize(horizontal: false, vertical: true)
                            Button("Check an amount") {
                                referenceAmountRequest = ReferenceAmountRequest(
                                    name: name
                                )
                            }
                            .buttonStyle(CompactActionStyle())
                            .accessibilityHint("Add a carbohydrate amount from packaging or another trusted source.")
                            .accessibilityIdentifier("carbin.ingredient.checkReference.\(clue.id)")
                        }
                        .workbenchSurface()
                    }

                    Button {
                        showManualEntry = true
                    } label: {
                        PixelKitchenActionLabel(title: "Add a checked amount", kind: .check)
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    }
                    .buttonStyle(SecondaryActionStyle())
                    .accessibilityHint("Add a carbohydrate amount from packaging or your own trusted reference.")
                    .accessibilityIdentifier("carbin.ingredient.addVerified")
                    }
                    .frame(maxWidth: 560, alignment: .leading)
                    .padding(20)
                    .frame(maxWidth: .infinity)
                }
            }
            .kitchenNavigationTitle("Adjust ingredients")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .fontWeight(.semibold)
                }
            }
            .sheet(isPresented: $showManualEntry) {
                CheckedAmountEntrySheet(labelImage: labelImage, locale: locale) { item in
                    try analysis.addCheckedItem(item)
                }
            }
            .sheet(item: $editingCheckedItem) { original in
                CheckedAmountEntrySheet(item: original, labelImage: labelImage, locale: locale) { item in
                    var replacement = analysis
                    replacement.removeCheckedItem(id: original.id)
                    try replacement.addCheckedItem(item)
                    analysis = replacement
                }
            }
            .sheet(item: $referenceAmountRequest) { request in
                CheckedAmountEntrySheet(initialName: request.name, labelImage: labelImage, locale: locale) { item in
                    try analysis.addCheckedItem(item)
                }
            }
            .sheet(item: $editingManualComponent) { component in
                ManualCarbEntrySheet(initialComponent: component) { updated in
                    guard analysis.source == .demo,
                          let index = analysis.components.firstIndex(where: { $0.id == updated.id }) else { return }
                    analysis.components[index] = updated
                }
            }
        }
    }

    private func display(_ value: String, treatment: MealTextTreatment) -> String {
        MealTextResolver.resolve(value, treatment: treatment, localize: { localization.text($0) })
    }
}

private struct ManualCarbEntrySheet: View {
    let initialComponent: MealComponent?
    let onSave: (MealComponent) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @State private var name: String
    @State private var grams: String
    @FocusState private var gramsFocused: Bool

    init(initialComponent: MealComponent? = nil, initialName: String = "", onSave: @escaping (MealComponent) -> Void) {
        self.initialComponent = initialComponent
        self.onSave = onSave
        _name = State(initialValue: initialComponent?.name ?? initialName)
        _grams = State(initialValue: initialComponent.map { String($0.baselineCarbohydrates.low) } ?? "")
    }

    var body: some View {
        NavigationStack {
            ZStack {
                CountertopBackdrop()
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                    Text("Practice meal")
                        .font(CarbInTheme.reading(.headline, size: 18, weight: .bold))
                        .accessibilityAddTraits(.isHeader)
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Food name")
                            .font(CarbInTheme.reading(.subheadline, size: 15, weight: .semibold))
                        TextField("For example, packaged drink", text: $name)
                            .textInputAutocapitalization(.words)
                            .pixelInputField()
                            .accessibilityLabel("Food name")
                            .accessibilityIdentifier("carbin.ingredient.name")
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Carbohydrates in whole grams")
                            .font(CarbInTheme.reading(.subheadline, size: 15, weight: .semibold))
                        TextField("For example, 18", text: $grams)
                            .keyboardType(.numberPad)
                            .focused($gramsFocused)
                            .pixelInputField()
                            .accessibilityLabel("Carbohydrates in whole grams")
                            .accessibilityIdentifier("carbin.ingredient.grams")
                    }

                    if !grams.isEmpty && !isValidGrams {
                        Label("Enter a whole number from 0 to 500.", systemImage: "exclamationmark.circle")
                            .font(CarbInTheme.reading(.footnote, size: 13))
                            .foregroundStyle(CarbInTheme.terracotta)
                    }

                    Text("Use a package label or another trusted source. This field records carbohydrates only; it never calculates insulin.")
                        .font(CarbInTheme.reading(.footnote, size: 13))
                        .foregroundStyle(CarbInTheme.mutedInk)
                        .fixedSize(horizontal: false, vertical: true)
                    Button(action: saveItem) {
                        PixelKitchenActionLabel(title: initialComponent == nil ? "Add" : "Done", kind: .check)
                    }
                    .buttonStyle(PrimaryActionStyle(isEnabled: canAdd))
                    .disabled(!canAdd)
                    .accessibilityHint(Text(LocalizedStringKey(!canAdd
                        ? "Enter an item name and a whole carbohydrate amount from 0 to 500 grams first."
                        : initialComponent == nil
                        ? "Adds the amount you entered to the review."
                        : "Changes the local carbohydrate range for this ingredient.")))
                    .accessibilityIdentifier(initialComponent == nil
                        ? "carbin.ingredient.confirm"
                        : "carbin.ingredient.saveEdit")
                    }
                    .frame(maxWidth: 560, alignment: .leading)
                    .padding(20)
                    .frame(maxWidth: .infinity)
                }
            }
            .kitchenNavigationTitle(initialComponent == nil ? "Add item" : "Adjust ingredients")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItemGroup(placement: .keyboard) {
                    if gramsFocused {
                        Spacer()
                        Button("Done") { gramsFocused = false }
                    }
                }
            }
        }
    }

    private func saveItem() {
        guard let value = parsedGrams else { return }
        onSave(
            MealComponent(
                id: initialComponent?.id ?? UUID().uuidString,
                name: name.trimmingCharacters(in: .whitespacesAndNewlines),
                detail: "Amount you entered",
                carbohydrates: CarbRange(low: value, high: value),
                symbol: "checkmark.seal.fill",
                signal: "Your entry",
                nameTreatment: .verbatimUser,
                allowsPortionAdjustment: false,
                isIncluded: initialComponent?.isIncluded ?? true
            )
        )
        dismiss()
    }

    private var isValidGrams: Bool {
        parsedGrams != nil
    }

    private var canAdd: Bool {
        !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && isValidGrams
    }

    private var parsedGrams: Int? {
        WholeGramParser.parse(grams, locale: locale)
    }
}

private struct HowItWorksView: View {
    let onReplayOnboarding: () -> Void
    let onPractice: () -> Void

    var body: some View {
        ScreenScroll {
            VStack(alignment: .leading, spacing: 24) {
                Button(action: onReplayOnboarding) {
                    PixelKitchenActionLabel(title: "Replay the welcome guide", kind: .replay)
                }
                .buttonStyle(SecondaryActionStyle())
                .accessibilityIdentifier("carbin.how.replay")

                Button(action: onPractice) {
                    PixelKitchenActionLabel(title: "Optional Practice", kind: .replay)
                }
                .buttonStyle(SecondaryActionStyle())
                .accessibilityIdentifier("carbin.how.practice")

                SectionHeading(
                    eyebrow: "THE APPROACH",
                    title: "How it works",
                    detail: "A photo alone cannot reliably understand portions, recipes, or ingredients hidden by the frame. MealMirror is designed around that reality."
                )

                VStack(spacing: 0) {
                    HowItWorksStep(number: "01", icon: .camera, title: "Show the meal", detail: "Take a photo or choose one from your library, then describe the foods you can identify. You can record a familiar reference object for your own review; it does not alter the carbohydrate range.")
                    HowItWorksStep(number: "02", icon: .review, title: "Check possible food clues", detail: "Photo and description clues are names only. Enter and check amounts from a label or another trusted source.")
                    HowItWorksStep(number: "03", icon: .check, title: "Keep your judgment", detail: "History keeps foods with amounts and may use your typed meal description as the title. Photos, scanned label text and name-only suggestions stay out of History.")
                }
                .mealTicket()

                VStack(alignment: .leading, spacing: 9) {
                    Text("What MealMirror can and cannot do")
                        .font(CarbInTheme.display(.headline, size: 16))
                        .foregroundStyle(CarbInTheme.ink)
                    Text("Photo and description clues are names only. Enter and check amounts from a label or another trusted source.")
                        .font(CarbInTheme.reading(.footnote, size: 13))
                        .foregroundStyle(CarbInTheme.mutedInk)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .mirrorCard()

                VStack(alignment: .leading, spacing: 12) {
                    Text("Reference note")
                        .font(CarbInTheme.display(.headline, size: 16))
                        .foregroundStyle(CarbInTheme.ink)

                    Text("Example ranges and portion controls are only for Practice meals.")
                        .font(CarbInTheme.reading(.footnote, size: 13))
                        .foregroundStyle(CarbInTheme.mutedInk)
                        .fixedSize(horizontal: false, vertical: true)

                    Text("Carbohydrate values can differ by recipe, product, serving, preparation, and hidden ingredients. Features may change as safety, legal, accessibility, and platform requirements evolve.")
                        .font(CarbInTheme.reading(.caption1, size: 13))
                        .foregroundStyle(CarbInTheme.mutedInk)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .mirrorCard()
                .accessibilityIdentifier("carbin.methodology.sources")

            }
        }
        .kitchenNavigationTitle("How it works")
        .navigationBarTitleDisplayMode(.inline)
    }

}

private struct PrivacyView: View {
    @State private var historyState = HistoryState.loading
    @State private var hasStoredReviewFile = false
    @AccessibilityFocusState private var historySummaryFocused: Bool
    @State private var selectedReview: SavedReview?
    @State private var pendingDeleteID: UUID?
    @State private var showDeleteAllConfirmation = false
    @State private var showDeleteError = false
    @EnvironmentObject private var localization: LocalizationStore

    var body: some View {
        ScreenScroll {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Local review history")
                        .font(CarbInTheme.display(.largeTitle, size: 30))
                        .foregroundStyle(CarbInTheme.ink)
                    Text("Your meal stays close.")
                        .font(CarbInTheme.reading(.body, size: 17, weight: .semibold))
                        .foregroundStyle(CarbInTheme.mutedInk)
                }
                VStack(alignment: .leading, spacing: 12) {
                    switch historyState {
                    case .loading:
                        EmptyView()
                    case .unreadable:
                        Label("History couldn’t be read", systemImage: "exclamationmark.triangle.fill")
                            .font(CarbInTheme.reading(.subheadline, size: 15, weight: .semibold))
                            .foregroundStyle(CarbInTheme.terracotta)
                            .fixedSize(horizontal: false, vertical: true)
                        Button {
                            refreshHistory()
                            if case .loaded = historyState { historySummaryFocused = true }
                        } label: {
                            Label("Try again", systemImage: "arrow.clockwise")
                        }
                        .buttonStyle(CompactActionStyle())
                        .accessibilityIdentifier("carbin.history.retry")
                    case .loaded(let reviews):
                        Text(reviews.count == 1
                             ? localization.text("1 local review is saved on this device.")
                             : localization.text("%lld local reviews are saved on this device.", arguments: Int64(reviews.count)))
                            .font(CarbInTheme.reading(.subheadline, size: 15))
                            .foregroundStyle(CarbInTheme.mutedInk)
                            .accessibilityFocused($historySummaryFocused)

                        if reviews.isEmpty {
                            Label("No saved reviews yet", systemImage: "tray")
                                .font(CarbInTheme.reading(.subheadline, size: 15))
                                .foregroundStyle(CarbInTheme.mutedInk)
                                .frame(maxWidth: .infinity, minHeight: 52, alignment: .leading)
                        } else {
                            VStack(spacing: 10) {
                                ForEach(Array(reviews.enumerated()), id: \.element.id) { index, review in
                                    SavedReviewRow(
                                        review: review,
                                        index: index,
                                        onOpen: { selectedReview = review },
                                        onDelete: { pendingDeleteID = review.id }
                                    )
                                }
                            }
                        }
                    }

                    Button(role: .destructive) {
                        showDeleteAllConfirmation = true
                    } label: {
                        PixelKitchenActionLabel(title: "Delete all saved reviews", kind: .delete)
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .foregroundStyle(CarbInTheme.terracotta)
                    .disabled(!hasStoredReviewFile)
                    .opacity(hasStoredReviewFile ? 1 : 0.45)
                    .accessibilityHint("Deletes all saved local reviews from this device.")
                    .accessibilityIdentifier("carbin.history.deleteAll")
                }
                .mirrorCard()

                Text("Privacy")
                    .font(CarbInTheme.display(.title2, size: 22))
                    .foregroundStyle(CarbInTheme.ink)

                VStack(spacing: 0) {
                    PrivacyRow(symbol: "wifi.slash", title: "No developer server", detail: "MealMirror makes no requests to a developer-operated server.")
                    PrivacyRow(symbol: "person.crop.circle.badge.xmark", title: "No account", detail: "There is no sign-in and no user profile to create.")
                    PrivacyRow(symbol: "icloud.slash", title: "Backup-excluded local storage", detail: "Reviews are saved in a device-protected local file that MealMirror excludes from backups.")
                    PrivacyRow(symbol: "photo.on.rectangle.angled", title: "Photos stay out of history", detail: "Chosen meal and label photos are inspected only for the active review; saved history stores no photos or recognized label text.")
                }
                .mealTicket()

            }
        }
        .kitchenNavigationTitle("Local review history")
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { refreshHistory() }
        .sheet(item: $selectedReview) { review in
            SavedReviewDetailView(
                review: review,
                onDelete: { delete(review.id) }
            )
        }
        .confirmationDialog(
            "Delete this saved review?",
            isPresented: Binding(
                get: { pendingDeleteID != nil },
                set: { if !$0 { pendingDeleteID = nil } }
            ),
            titleVisibility: .visible
        ) {
            if let pendingDeleteID {
                Button("Delete review", role: .destructive) {
                    // Capture the selected identifier while building the dialog.
                    // SwiftUI can dismiss the presentation binding before invoking
                    // the action, which clears the backing optional in its setter.
                    delete(pendingDeleteID)
                }
                .accessibilityIdentifier("carbin.history.delete.confirm")
            }
            Button("Cancel", role: .cancel) { pendingDeleteID = nil }
        } message: {
            Text("This removes only the selected local review. It cannot be undone.")
        }
        .alert("Delete all saved reviews?", isPresented: $showDeleteAllConfirmation) {
            Button("Delete", role: .destructive) {
                if LocalReviewStore.clear() {
                    refreshHistory()
                } else {
                    showDeleteError = true
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This removes the locally saved meal reviews from this device. It cannot be undone.")
        }
        .alert("Couldn’t delete local reviews", isPresented: $showDeleteError) {
            Button("OK", role: .cancel) {}
        } message: {
            Text("The local review file could not be deleted. Try again while your device is unlocked.")
        }
    }

    private func delete(_ id: UUID) {
        pendingDeleteID = nil
        if LocalReviewStore.delete(id: id) {
            refreshHistory()
            if selectedReview?.id == id { selectedReview = nil }
        } else {
            showDeleteError = true
        }
    }

    private func refreshHistory() {
        historyState = .read()
        hasStoredReviewFile = LocalReviewStore.hasStoredReviewFile
    }
}

private struct SavedReviewRow: View {
    let review: SavedReview
    let index: Int
    let onOpen: () -> Void
    let onDelete: () -> Void

    @Environment(\.locale) private var locale
    @EnvironmentObject private var localization: LocalizationStore

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if review.historicalAmountNeedsRecheck {
                Label("Recheck this recorded amount", systemImage: "exclamationmark.circle")
                    .font(CarbInTheme.reading(.headline, size: 17, weight: .bold))
                    .foregroundStyle(CarbInTheme.terracotta)
                    .accessibilityAddTraits(.isHeader)
            } else if review.source != .demo {
                Text("Amounts shown cover only foods you checked.")
                    .font(CarbInTheme.reading(.body, size: 17))
                    .fixedSize(horizontal: false, vertical: true)
            }
            ViewThatFits(in: .horizontal) {
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    reviewSummary
                    Spacer(minLength: 8)
                    Text(savedAmount(review, localization: localization))
                        .font(CarbInTheme.reading(.subheadline, size: 15, weight: .bold).monospacedDigit())
                        .foregroundStyle(review.historicalAmountNeedsRecheck ? CarbInTheme.terracotta : CarbInTheme.moss)
                }
                VStack(alignment: .leading, spacing: 4) {
                    reviewSummary
                    Text(savedAmount(review, localization: localization))
                        .font(CarbInTheme.reading(.subheadline, size: 15, weight: .bold).monospacedDigit())
                        .foregroundStyle(review.historicalAmountNeedsRecheck ? CarbInTheme.terracotta : CarbInTheme.moss)
                }
            }

            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) { rowActions }
                VStack(spacing: 8) { rowActions }
            }
        }
        .padding(12)
        .background(CarbInTheme.elevatedSurface, in: PixelRoundedRectangle(cornerRadius: PixelSurfaceTier.card))
        .overlay {
            PixelRoundedRectangle(cornerRadius: PixelSurfaceTier.card)
                .strokeBorder(CarbInTheme.line.opacity(0.7), lineWidth: 1)
        }
    }

    private var reviewSummary: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(localization.text(review.source?.title ?? "Source not recorded"))
                .font(CarbInTheme.reading(.caption1, size: 13, weight: .bold))
                .foregroundStyle(review.source == .demo || review.source == nil ? CarbInTheme.terracotta : CarbInTheme.mutedInk)
            Text(MealTextResolver.resolve(
                review.mealName,
                treatment: review.mealNameTreatment,
                localize: { localization.text($0) }
            ))
                .font(CarbInTheme.reading(.subheadline, size: 15, weight: .semibold))
                .foregroundStyle(CarbInTheme.ink)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("carbin.history.item.\(index)")
            Text(review.createdAt.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened).locale(locale)))
                .font(CarbInTheme.reading(.caption1, size: 13))
                .foregroundStyle(CarbInTheme.mutedInk)
        }
    }

    @ViewBuilder
    private var rowActions: some View {
        Button(action: onOpen) {
            PixelKitchenActionLabel(title: "View details", kind: .details)
        }
        .buttonStyle(CompactActionStyle())
        .accessibilityIdentifier("carbin.history.open.\(index)")

        Button(role: .destructive, action: onDelete) {
            PixelKitchenActionLabel(title: "Delete review", kind: .delete)
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(Rectangle())
        }
        .foregroundStyle(CarbInTheme.terracotta)
        .accessibilityIdentifier("carbin.history.delete.\(index)")
    }
}

private struct SavedReviewDetailView: View {
    let review: SavedReview
    let onDelete: () -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @EnvironmentObject private var localization: LocalizationStore
    @State private var showDeleteConfirmation = false

    var body: some View {
        NavigationStack {
            ScreenScroll {
                VStack(alignment: .leading, spacing: 20) {
                    SectionHeading(
                        eyebrow: "SAVED ON THIS DEVICE",
                        title: review.mealName,
                        detail: "This compact record contains no photo and can be deleted at any time.",
                        titleTreatment: review.mealNameTreatment
                    )

                    if review.source == .demo {
                        SafetyRail(
                            title: "Practice meal",
                            detail: "Use a bundled Practice meal to learn the review controls. Practice values are examples, not an analysis of your meal."
                        )
                    } else if review.historicalAmountNeedsRecheck {
                        SafetyRail(
                            title: "Recheck this recorded amount",
                            detail: "This recorded amount needs a new check. Use a label or another trusted source."
                        )
                    } else {
                        Text("Amounts shown cover only foods you checked.")
                            .font(CarbInTheme.reading(.body, size: 17))
                            .fixedSize(horizontal: false, vertical: true)
                        Text("History keeps foods with amounts and may use your typed meal description as the title. Photos, scanned label text and name-only suggestions stay out of History.")
                            .font(CarbInTheme.reading(.body, size: 17))
                            .fixedSize(horizontal: false, vertical: true)
                    }

                    VStack(alignment: .leading, spacing: 14) {
                        LabeledContent("Meal source") {
                            Text(localization.text(review.source?.title ?? "Not recorded"))
                                .multilineTextAlignment(.trailing)
                        }
                        LabeledContent(amountTitle) {
                            Text(savedAmount(review, localization: localization))
                                .font(CarbInTheme.reading(.headline, size: 17, weight: .semibold).monospacedDigit())
                                .foregroundStyle(review.historicalAmountNeedsRecheck ? CarbInTheme.terracotta : CarbInTheme.moss)
                        }
                        LabeledContent("Saved") {
                            Text(review.createdAt.formatted(Date.FormatStyle(date: .long, time: .shortened).locale(locale)))
                                .multilineTextAlignment(.trailing)
                        }
                        LabeledContent("Reference note") {
                            Text(localization.text(referenceNote))
                                .multilineTextAlignment(.trailing)
                        }
                    }
                    .mirrorCard()

                    if review.historicalAmountNeedsRecheck {
                        DisclosureGroup("View original details") {
                            originalRecordedDetails
                        }
                        .mirrorCard()
                        .accessibilityIdentifier("carbin.history.detail.original")
                    } else {
                        if !review.items.isEmpty && !review.checkedItems.isEmpty {
                            Text("Reference range plus checked amounts")
                        }
                        ForEach(review.checkedItems) { item in
                            CheckedItemSummary(item: item).mirrorCard()
                        }

                        if review.items.isEmpty && review.checkedItems.isEmpty {
                            Text("This older saved review contains only the total range. Its individual sources were not saved.")
                                .font(CarbInTheme.reading(.subheadline, size: 15))
                                .foregroundStyle(CarbInTheme.mutedInk)
                                .mirrorCard()
                        } else {
                            VStack(alignment: .leading, spacing: 14) {
                                if !review.items.isEmpty && review.range.low != review.range.high {
                                    Text(localization.text("What shaped the range"))
                                        .font(CarbInTheme.display(.headline, size: 17))
                                        .foregroundStyle(CarbInTheme.ink)
                                }
                                ForEach(review.items) { item in
                                    VStack(alignment: .leading, spacing: 4) {
                                        Text(MealTextResolver.resolve(item.name, treatment: item.nameTreatment, localize: { localization.text($0) }))
                                            .font(CarbInTheme.reading(.subheadline, size: 15, weight: .semibold))
                                        if item.allowsPortionAdjustment ?? (item.source != "Your entry") {
                                            Text(localization.text("%@ portion", arguments: localization.text(item.portion.title)))
                                                .font(CarbInTheme.reading(.caption1, size: 13, weight: .semibold))
                                                .foregroundStyle(review.historicalAmountNeedsRecheck ? CarbInTheme.terracotta : CarbInTheme.moss)
                                        }
                                        Text(localization.carbohydrateRange(item.carbohydrates))
                                            .font(CarbInTheme.reading(.subheadline, size: 15).monospacedDigit())
                                        Text(MealTextResolver.resolve(item.source, treatment: item.sourceTreatment, localize: { localization.text($0) }))
                                            .font(CarbInTheme.reading(.caption1, size: 13))
                                            .foregroundStyle(CarbInTheme.mutedInk)
                                    }
                                    .accessibilityElement(children: .combine)
                                }
                                if !review.items.isEmpty {
                                    Text(localization.text("A photo cannot reveal every ingredient or portion. Confirm the foods, adjust portions, and prefer a package label or trusted reference when available."))
                                        .font(CarbInTheme.reading(.caption1, size: 13))
                                        .foregroundStyle(CarbInTheme.mutedInk)
                                }
                                Text(localization.text("This estimate is not a dose calculator. Use the approach and care plan you and your diabetes team have agreed on."))
                                    .font(CarbInTheme.reading(.caption1, size: 13, weight: .semibold))
                                    .foregroundStyle(CarbInTheme.terracotta)
                            }
                            .mirrorCard()
                        }

                    }

                    Button(role: .destructive) {
                        showDeleteConfirmation = true
                    } label: {
                        PixelKitchenActionLabel(title: "Delete this review", kind: .delete)
                            .frame(maxWidth: .infinity, minHeight: 52)
                            .contentShape(Rectangle())
                    }
                    .foregroundStyle(CarbInTheme.terracotta)
                    .accessibilityIdentifier("carbin.history.detail.delete")
                }
            }
            .kitchenNavigationTitle("Saved review")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                        .accessibilityIdentifier("carbin.history.detail.close")
                }
            }
            .alert("Delete this saved review?", isPresented: $showDeleteConfirmation) {
                Button("Delete review", role: .destructive) { onDelete() }
                    .accessibilityIdentifier("carbin.history.detail.delete.confirm")
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This removes only this local record. It cannot be undone.")
            }
        }
    }

    private var amountTitle: String {
        if review.historicalAmountNeedsRecheck { return localization.text("Recorded amount") }
        return localization.text(review.items.isEmpty && !review.checkedItems.isEmpty
            ? "Checked amounts" : review.range.low == review.range.high ? "Carbohydrate amount" : "Carbohydrate range")
    }

    private var originalRecordedDetails: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("These are original recorded values, not newly checked amounts.")
                .font(CarbInTheme.reading(.body, size: 17))
                .fixedSize(horizontal: false, vertical: true)
            if review.items.isEmpty && review.checkedItems.isEmpty {
                Text("This older saved review contains only the total range. Its individual sources were not saved.")
                    .font(CarbInTheme.reading(.body, size: 17))
                    .fixedSize(horizontal: false, vertical: true)
            }
            ForEach(review.checkedItems) { item in
                VStack(alignment: .leading, spacing: 8) {
                    Text(verbatim: item.name)
                        .font(CarbInTheme.reading(.body, size: 17, weight: .semibold))
                    LabeledContent("Recorded amount") {
                        Text(checkedGrams(item.carbohydrateGrams, localization: localization))
                    }
                    LabeledContent("Source") { Text(localization.text(checkedSourceName(item.source))) }
                    Text(verbatim: item.sourceDetail)
                        .font(CarbInTheme.reading(.body, size: 17))
                    if case let .sameServing(grams, serving, count) = item.basis {
                        LabeledContent("Serving description") { Text(verbatim: serving) }
                        LabeledContent("Carbs per serving (g)") { Text(checkedNumber(grams, locale: locale)) }
                        LabeledContent("Servings eaten") { Text(checkedNumber(count, locale: locale)) }
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            ForEach(review.items) { item in
                VStack(alignment: .leading, spacing: 8) {
                    Text(MealTextResolver.resolve(item.name, treatment: item.nameTreatment,
                                                 localize: { localization.text($0) }))
                        .font(CarbInTheme.reading(.body, size: 17, weight: .semibold))
                    LabeledContent("Recorded amount") { Text(localization.carbohydrateRange(item.carbohydrates)) }
                    Text(localization.text("%@ portion", arguments: localization.text(item.portion.title)))
                    Text(MealTextResolver.resolve(item.source, treatment: item.sourceTreatment,
                                                 localize: { localization.text($0) }))
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            Text("This estimate is not a dose calculator. Use the approach and care plan you and your diabetes team have agreed on.")
                .font(CarbInTheme.reading(.body, size: 17))
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var referenceNote: String {
        switch review.referenceItemPresent {
        case .some(true): "Recorded only; it does not change this range"
        case .some(false): "No reference item recorded"
        case .none: "Not recorded"
        }
    }
}

private struct ScreenScroll<Content: View>: View {
    let maxWidth: CGFloat
    @ViewBuilder let content: Content
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    init(maxWidth: CGFloat = 840, @ViewBuilder content: () -> Content) {
        self.maxWidth = maxWidth
        self.content = content()
    }

    var body: some View {
        ZStack {
            CountertopBackdrop()
            ScrollView {
                content
                    .frame(maxWidth: maxWidth, alignment: .leading)
                    .padding(.horizontal, horizontalSizeClass == .regular ? 32 : 16)
                    .padding(.vertical, 24)
                    .frame(maxWidth: .infinity, alignment: .center)
            }
        }
        .toolbarBackground(CarbInTheme.canvas, for: .navigationBar)
        .toolbarBackground(.visible, for: .navigationBar)
    }
}

private struct SectionHeading: View {
    let eyebrow: String
    let title: String
    let detail: String
    let titleTreatment: MealTextTreatment
    let detailTreatment: MealTextTreatment
    @EnvironmentObject private var localization: LocalizationStore

    init(
        eyebrow: String,
        title: String,
        detail: String,
        titleTreatment: MealTextTreatment = .localizedCatalog,
        detailTreatment: MealTextTreatment = .localizedCatalog
    ) {
        self.eyebrow = eyebrow
        self.title = title
        self.detail = detail
        self.titleTreatment = titleTreatment
        self.detailTreatment = detailTreatment
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(LocalizedStringKey(eyebrow))
                .font(CarbInTheme.display(.caption1, size: 13))
                .tracking(localization.language.supportsDecorativeTracking ? 0.8 : 0)
                .foregroundStyle(CarbInTheme.ink)
            Text(MealTextResolver.resolve(title, treatment: titleTreatment, localize: { localization.text($0) }))
                .font(CarbInTheme.display(.title1, size: 29))
                .foregroundStyle(CarbInTheme.ink)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            Text(MealTextResolver.resolve(detail, treatment: detailTreatment, localize: { localization.text($0) }))
                .font(CarbInTheme.reading(.body, size: 17))
                .foregroundStyle(CarbInTheme.mutedInk)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct MealChoiceCard: View {
    let meal: DemoMeal
    let isSelected: Bool
    let action: () -> Void
    @EnvironmentObject private var localization: LocalizationStore
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    var body: some View {
        let amount = meal.analysis(description: meal.prompt, referenceItemPresent: false)
            .overallRange.map(localization.carbohydrateRange) ?? localization.text("Review needed")
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(alignment: .center, spacing: 14))
        return Button(action: action) {
            layout {
                DemoMealImage(meal: meal)
                    .frame(width: 80, height: 60)
                    .clipShape(PixelRoundedRectangle(cornerRadius: 9))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(localization.text(meal.name))
                        .font(CarbInTheme.reading(.headline, size: 18, weight: .bold))
                        .foregroundStyle(CarbInTheme.ink)
                    Text(verbatim: amount)
                        .font(CarbInTheme.reading(.subheadline, size: 15).monospacedDigit())
                        .foregroundStyle(CarbInTheme.moss)
                }
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.vertical, 10)
            .padding(.horizontal, 4)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(isSelected ? CarbInTheme.basilSoft : Color.clear)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(
            localization.text("Practice meal") + ". "
            + localization.text(
                "%@, %@ carbohydrate range%@",
                arguments: localization.text(meal.name),
                amount,
                isSelected ? localization.text(", selected") : ""
            )
        )
        .accessibilityHint("Use a bundled Practice meal to learn the review controls. Practice values are examples, not an analysis of your meal.")
        .accessibilityIdentifier("carbin.practice.\(meal.id)")
    }
}

private enum PhotoPreviewEmptyState {
    case mealEntry
    case descriptionReview

    var titleKey: String {
        switch self {
        case .mealEntry:
            "Your meal starts empty"
        case .descriptionReview:
            "No photo selected"
        }
    }

    var detailKey: String {
        switch self {
        case .mealEntry:
            "Start with a photo or a few words. Add context when a picture leaves questions."
        case .descriptionReview:
            "No photo was selected, so the review uses only the meal description."
        }
    }
}

private struct PhotoPreview: View {
    let meal: DemoMeal
    let selectedPhoto: UIImage?
    let source: MealInputSource
    let aspectRatio: CGFloat
    let emptyState: PhotoPreviewEmptyState
    @EnvironmentObject private var localization: LocalizationStore

    var body: some View {
        SwiftUI.Group {
            if let selectedPhoto {
                CarbInTheme.surface
                    .aspectRatio(aspectRatio, contentMode: .fit)
                    .overlay {
                        Image(uiImage: selectedPhoto)
                            .resizable()
                            .scaledToFit()
                    }
            } else if source == .demo {
                DemoMealImage(meal: meal)
                    .aspectRatio(aspectRatio, contentMode: .fit)
                    .clipped()
            } else {
                ZStack {
                    CarbInTheme.elevatedSurface
                    VStack(spacing: 10) {
                        Image(systemName: "fork.knife")
                            .font(.system(.largeTitle, design: .rounded).weight(.semibold))
                            .foregroundStyle(CarbInTheme.moss)
                        Text(LocalizedStringKey(emptyState.titleKey))
                            .font(CarbInTheme.reading(.subheadline, size: 15, weight: .semibold))
                            .foregroundStyle(CarbInTheme.ink)
                        Text(LocalizedStringKey(emptyState.detailKey))
                            .font(CarbInTheme.reading(.caption1, size: 13))
                            .foregroundStyle(CarbInTheme.mutedInk)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .multilineTextAlignment(.center)
                    .padding(28)
                }
                .frame(maxWidth: .infinity, minHeight: 180)
            }
        }
        .frame(maxWidth: .infinity)
        .clipShape(PixelRoundedRectangle(cornerRadius: 9))
        .overlay {
            PixelRoundedRectangle(cornerRadius: 9)
                .strokeBorder(CarbInTheme.line, lineWidth: 1)
                .allowsHitTesting(false)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityAddTraits(.isImage)
        .accessibilityLabel(
            selectedPhoto != nil
                ? localization.text("Selected meal photo")
                : source == .demo
                    ? localization.text("Practice photo of %@", arguments: localization.text(meal.name))
                    : emptyStateAccessibilityLabel
        )
    }

    private var emptyStateAccessibilityLabel: String {
        localization.text(emptyState.titleKey)
            + ". "
            + localization.text(emptyState.detailKey)
    }
}

private struct DemoMealImage: View {
    let meal: DemoMeal

    var body: some View {
        if let image = DemoMealImageLoader.image(named: meal.imageName) {
            Image(uiImage: image)
                .resizable()
                .scaledToFill()
        } else {
            ZStack {
                CarbInTheme.elevatedSurface
                Image(systemName: "photo")
                    .font(.title2)
                    .foregroundStyle(CarbInTheme.mutedInk)
            }
        }
    }
}

private enum DemoMealImageLoader {
    static func image(named name: String) -> UIImage? {
        guard let url = Bundle.module.url(forResource: name, withExtension: "png") else { return nil }
        return UIImage(contentsOfFile: url.path)
    }
}

private struct ConfidenceTrail: View {
    let descriptionProvided: Bool
    let referenceItemPresent: Bool
    let visionStatus: VisionStatus
    let source: MealInputSource
    var photoAI: PhotoAIStatus = .notRun
    let hasFoodPhoto: Bool
    @EnvironmentObject private var localization: LocalizationStore

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            ViewThatFits(in: .horizontal) {
                HStack {
                    trailTitle
                    Spacer()
                    trailSubtitle
                }
                VStack(alignment: .leading, spacing: 3) {
                    trailTitle
                    trailSubtitle
                }
            }

            EvidenceRow(
                symbol: "camera.viewfinder",
                title: "On-device photo inspection",
                detail: photoInspectionDetail,
                isActive: false
            )
            EvidenceRow(symbol: "text.alignleft", title: "Your description", detail: descriptionProvided ? "Added to the review" : "Not provided", isActive: descriptionProvided)
            EvidenceRow(
                symbol: "ruler.fill",
                title: "Reference note",
                detail: referenceItemPresent
                    ? (source == .demo ? "Recorded only; it does not change this range" : "Recorded only; it does not change checked amounts.")
                    : "Not recorded",
                isActive: referenceItemPresent
            )
        }
        .padding(.vertical, 8)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(source == .demo
            ? localization.text("Review trail: possible photo matches are suggestions only and start excluded. Only the foods and portions you confirm affect the displayed carbohydrate range.")
            : localization.text("Review trail: food names and checked amounts are separate. Only checked entries affect the amounts shown."))
    }

    private var photoInspectionDetail: String {
        if photoAI.inspectionSource == .mealMirror {
            return localization.text(photoAI.names.isEmpty
                ? "No clear food clues found in this photo."
                : "Food names only. Check each name against your photo; no carbohydrate amount comes from these clues.")
        }
        if photoAI.inspectionSource == .appleIntelligence {
            return localization.text("Apple Intelligence on this device") + ". "
                + localization.text(photoAI.names.isEmpty
                    ? "No clear food clues found in this photo."
                    : "Food names only. Check each name against your photo; no carbohydrate amount comes from these clues.")
        }
        return switch visionStatus {
        case .notRun:
            if source == .demo {
                localization.text("Not run for this Practice meal")
            } else if case .unavailable = photoAI {
                localization.text("Food-photo inspection was unavailable. It did not supply an amount.")
                + " " + localization.text("Amounts are entered and checked separately.")
            } else {
                localization.text(hasFoodPhoto ? "Food photo selected; inspection not run." : "No food photo inspected.")
                + " " + localization.text("Amounts are entered and checked separately.")
            }
        case let .inspected(labels):
            labels.isEmpty
                ? "Inspected locally; no clear food clues found"
                : localizedPhotoClues(labels)
        case .unavailable:
            localization.text("Food-photo inspection was unavailable. It did not supply an amount.")
        }
    }

    private func localizedPhotoClues(_ labels: [String]) -> String {
        let names = labels.joined(separator: ", ")
        let isolatedNames = localization.language.isRightToLeft ? "\u{2068}\(names)\u{2069}" : names
        return localization.text("Photo inspected on this device. Visual cues: %@.", arguments: isolatedNames)
            + " "
            + localization.text(source == .demo ? "Add the foods you recognize to build an inspectable carbohydrate range." : "Amounts are entered and checked separately.")
    }

    private var trailTitle: some View {
        Text("Review trail")
            .font(CarbInTheme.display(.headline, size: 17))
            .foregroundStyle(CarbInTheme.ink)
    }

    private var trailSubtitle: some View {
        Text("How inputs were handled")
            .font(CarbInTheme.reading(.caption1, size: 13))
            .foregroundStyle(CarbInTheme.mutedInk)
    }
}

private struct EvidenceRow: View {
    let symbol: String
    let title: String
    let detail: String
    let isActive: Bool
    @EnvironmentObject private var localization: LocalizationStore

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: symbol)
                .font(CarbInTheme.reading(.subheadline, size: 15, weight: .semibold))
                .foregroundStyle(isActive ? CarbInTheme.moss : CarbInTheme.mutedInk)
                .frame(width: 32, height: 32)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(localization.text(title))
                    .font(CarbInTheme.reading(.subheadline, size: 15, weight: .semibold))
                    .foregroundStyle(CarbInTheme.ink)
                Text(localization.text(detail))
                    .font(CarbInTheme.reading(.caption1, size: 13))
                    .foregroundStyle(CarbInTheme.mutedInk)
            }
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
    }
}

private struct ComponentRow: View {
    let component: MealComponent
    let allowsReferenceAmounts: Bool
    @EnvironmentObject private var localization: LocalizationStore
    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.layoutDirection) private var layoutDirection
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    var body: some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize || (layoutDirection == .rightToLeft && horizontalSizeClass != .regular) {
                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 10) {
                        componentIcon
                        rangeText
                    }
                    componentDetails
                }
            } else {
                HStack(spacing: 13) {
                    componentIcon
                    componentDetails
                    Spacer(minLength: 8)
                    rangeText
                }
            }
        }
        .padding(.vertical, 11)
        .overlay(alignment: .bottom) {
            Rectangle().fill(CarbInTheme.line.opacity(0.40)).frame(height: 1)
        }
        .accessibilityElement(children: .combine)
    }

    private var componentIcon: some View {
        Image(systemName: component.symbol)
            .font(CarbInTheme.reading(.body, size: 17, weight: .medium))
            .foregroundStyle(CarbInTheme.basil)
            .frame(width: 38, height: 38)
            .accessibilityHidden(true)
    }

    private var componentDetails: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(display(component.name, treatment: component.nameTreatment))
                .font(CarbInTheme.reading(.subheadline, size: 15, weight: .semibold))
                .foregroundStyle(CarbInTheme.ink)
            Text(
                display(component.detail, treatment: component.detailTreatment)
                + " • "
                + display(component.signal, treatment: component.signalTreatment)
                + (component.portion == .usual
                   ? ""
                   : " • " + localization.text("%@ portion", arguments: localization.text(component.portion.title)))
            )
                .font(CarbInTheme.reading(.caption1, size: 13))
                .foregroundStyle(CarbInTheme.mutedInk)
        }
    }

    private var rangeText: some View {
        Text(showsReferenceAmount ? localization.carbohydrateRange(component.carbohydrates) : localization.text("Excluded"))
            .font(CarbInTheme.reading(.subheadline, size: 15, weight: .semibold).monospacedDigit())
            .foregroundStyle(showsReferenceAmount ? CarbInTheme.moss : CarbInTheme.mutedInk)
            .accessibilityLabel(showsReferenceAmount
                ? (component.carbohydrates.low == component.carbohydrates.high
                   ? localization.carbohydrateRange(component.carbohydrates)
                   : localization.text("%lld to %lld grams", arguments: Int64(component.carbohydrates.low), Int64(component.carbohydrates.high)))
                : localization.text("Excluded from total"))
    }

    private var showsReferenceAmount: Bool {
        allowsReferenceAmounts && component.isIncluded
    }

    private func display(_ value: String, treatment: MealTextTreatment) -> String {
        MealTextResolver.resolve(value, treatment: treatment, localize: { localization.text($0) })
    }
}

private struct ReviewFact: View {
    let symbol: String
    let title: String
    let value: String
    let valueTreatment: MealTextTreatment
    @EnvironmentObject private var localization: LocalizationStore

    init(
        symbol: String,
        title: String,
        value: String,
        valueTreatment: MealTextTreatment = .localizedCatalog
    ) {
        self.symbol = symbol
        self.title = title
        self.value = value
        self.valueTreatment = valueTreatment
    }

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: symbol)
                .foregroundStyle(CarbInTheme.moss)
                .frame(width: 20)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 2) {
                Text(localization.text(title))
                    .font(CarbInTheme.reading(.caption1, size: 13, weight: .semibold))
                    .foregroundStyle(CarbInTheme.mutedInk)
                Text(MealTextResolver.resolve(value, treatment: valueTreatment, localize: { localization.text($0) }))
                    .font(CarbInTheme.reading(.subheadline, size: 15))
                    .foregroundStyle(CarbInTheme.ink)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

private struct HowItWorksStep: View {
    let number: String
    let icon: PixelKitchenIconKind
    let title: String
    let detail: String
    @EnvironmentObject private var localization: LocalizationStore
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.layoutDirection) private var layoutDirection

    var body: some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize || layoutDirection == .rightToLeft {
                VStack(alignment: .leading, spacing: 12) {
                    stepMarker
                    stepCopy
                }
            } else {
                HStack(alignment: .top, spacing: 16) {
                    stepMarker
                    stepCopy
                }
            }
        }
        .padding(.vertical, 14)
        .overlay(alignment: .bottom) {
            Rectangle().fill(CarbInTheme.line.opacity(0.40)).frame(height: 1)
        }
    }

    private var stepMarker: some View {
        VStack(spacing: 8) {
            Text(number)
                .font(CarbInTheme.reading(.caption1, size: 13, weight: .bold).monospacedDigit())
                .foregroundStyle(CarbInTheme.canvas)
                .frame(width: 34, height: 24)
                .background(CarbInTheme.terracotta)
            PixelKitchenIconBadge(kind: icon, size: 42)
        }
    }

    private var stepCopy: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(localization.text(title))
                .font(CarbInTheme.display(.headline, size: 16))
                .foregroundStyle(CarbInTheme.ink)
            Text(localization.text(detail))
                .font(CarbInTheme.reading(.subheadline, size: 15))
                .foregroundStyle(CarbInTheme.mutedInk)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

private struct PrivacyRow: View {
    let symbol: String
    let title: String
    let detail: String
    @EnvironmentObject private var localization: LocalizationStore

    var body: some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: symbol)
                .font(.body.weight(.semibold))
                .foregroundStyle(CarbInTheme.basil)
                .frame(width: 38, height: 38)
                    .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 4) {
                Text(localization.text(title))
                    .font(CarbInTheme.display(.headline, size: 16))
                    .foregroundStyle(CarbInTheme.ink)
                Text(localization.text(detail))
                    .font(CarbInTheme.reading(.subheadline, size: 15))
                    .foregroundStyle(CarbInTheme.mutedInk)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 14)
        .overlay(alignment: .bottom) {
            Rectangle().fill(CarbInTheme.line.opacity(0.40)).frame(height: 1)
        }
    }
}

// Decimal amounts stay separate from the legacy whole-gram reference envelope.
private func checkedNumber(_ amount: Decimal, locale: Locale) -> String {
    let formatter = NumberFormatter()
    formatter.locale = locale
    formatter.numberStyle = .decimal
    formatter.usesGroupingSeparator = false
    formatter.maximumFractionDigits = 38
    return formatter.string(from: NSDecimalNumber(decimal: amount)) ?? NSDecimalNumber(decimal: amount).stringValue
}

@MainActor private func checkedGrams(_ amount: Decimal, localization: LocalizationStore) -> String {
    let number = checkedNumber(amount, locale: localization.language.locale)
    let isolated = localization.language.isRightToLeft ? "\u{2066}\(number)\u{2069}" : number
    return localization.text("%@ g", arguments: isolated)
}

@MainActor private func analysisAmount(_ analysis: MealAnalysis, localization: LocalizationStore) -> String {
    if analysis.componentsEligibleForNewSave.isEmpty, !analysis.checkedItems.isEmpty,
       let exact = analysis.checkedCarbohydrateTotal {
        return checkedGrams(exact, localization: localization)
    }
    return analysis.overallRange.map(localization.carbohydrateRange) ?? localization.text("No range")
}

@MainActor private func savedAmount(_ review: SavedReview, localization: LocalizationStore) -> String {
    if review.historicalAmountNeedsRecheck { return localization.carbohydrateRange(review.range) }
    if review.items.isEmpty, !review.checkedItems.isEmpty {
        let exact = review.checkedItems.reduce(Decimal.zero) { $0 + $1.carbohydrateGrams }
        return checkedGrams(exact, localization: localization)
    }
    return localization.carbohydrateRange(review.range)
}

private func checkedSourceName(_ source: CheckedAmountSource) -> String {
    switch source {
    case .label: "Nutrition label"
    case .trustedReference: "Trusted reference"
    case .userChecked: "Your entry"
    }
}

private struct CheckedItemSummary: View {
    let item: CheckedMealItem
    @EnvironmentObject private var localization: LocalizationStore

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(verbatim: item.name)
                .font(CarbInTheme.reading(.headline, size: 18, weight: .bold))
            Text(localization.text("%@ carbohydrates", arguments: checkedGrams(item.carbohydrateGrams, localization: localization)))
                .font(CarbInTheme.reading(.title3, size: 20, weight: .bold).monospacedDigit())
            Text(localization.text(checkedSourceName(item.source)))
            Text(verbatim: item.sourceDetail)
            if case let .sameServing(grams, serving, count) = item.basis {
                Text(localization.text("Serving description"))
                Text(verbatim: serving)
                Text(verbatim: "\u{2066}\(checkedGrams(grams, localization: localization)) × \(checkedNumber(count, locale: localization.language.locale)) = \(checkedGrams(item.carbohydrateGrams, localization: localization))\u{2069}")
                    .monospacedDigit()
            }
        }
        .font(CarbInTheme.reading(.body, size: 17))
        .foregroundStyle(CarbInTheme.ink)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
    }
}

private struct UserFoodNameEntrySheet: View {
    let onUse: (String) throws -> Void
    let isEditing: Bool
    @State private var name: String
    @State private var errorKey: String?
    @FocusState private var nameFocused: Bool
    @AccessibilityFocusState private var errorFocused: Bool
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var localization: LocalizationStore

    init(initialName: String = "", onUse: @escaping (String) throws -> Void) {
        self.onUse = onUse
        self.isEditing = !initialName.isEmpty
        _name = State(initialValue: initialName)
    }

    var body: some View {
        NavigationStack {
            ScreenScroll(maxWidth: 560) {
                VStack(alignment: .leading, spacing: 16) {
                    Text("Use the food names you use at home.")
                        .font(CarbInTheme.reading(.body, size: 17))
                        .fixedSize(horizontal: false, vertical: true)
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Food name")
                            .font(CarbInTheme.reading(.body, size: 17, weight: .semibold))
                            .accessibilityHidden(true)
                        TextField("", text: $name)
                            .font(CarbInTheme.reading(.body, size: 17))
                            .textInputAutocapitalization(.words)
                            .pixelInputField()
                            .focused($nameFocused)
                            .accessibilityLabel("Food name")
                            .accessibilityHint("You can type a name even if you don’t know the carbs.")
                            .accessibilityIdentifier("carbin.userFood.name")
                            .submitLabel(.done)
                            .onSubmit(useName)
                        Text("Use 1–120 characters.")
                            .font(CarbInTheme.reading(.footnote, size: 13))
                            .foregroundStyle(CarbInTheme.mutedInk)
                            .fixedSize(horizontal: false, vertical: true)
                        if let errorKey {
                            Text(localization.text(errorKey))
                                .font(CarbInTheme.reading(.body, size: 17))
                                .foregroundStyle(CarbInTheme.terracotta)
                                .fixedSize(horizontal: false, vertical: true)
                                .accessibilityFocused($errorFocused)
                        }
                    }
                    .workbenchSurface()
                    Button(action: useName) {
                        PixelKitchenActionLabel(title: "Use name", kind: .check)
                    }
                    .buttonStyle(PrimaryActionStyle(isEnabled: PhotoNameReview.validName(name) != nil))
                    .disabled(PhotoNameReview.validName(name) == nil)
                    .accessibilityIdentifier("carbin.userFood.use")
                }
            }
            .kitchenNavigationTitle(isEditing ? "Edit food name" : "Add food name")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .accessibilityIdentifier("carbin.userFood.cancel")
                }
            }
            .onAppear { nameFocused = true }
            .onChange(of: name) { _, value in
                errorKey = PhotoNameReview.exceedsScalarLimit(value)
                    ? "This name is too long to use. Try a shorter name." : nil
                errorFocused = errorKey != nil
            }
        }
    }

    private func useName() {
        guard let name = PhotoNameReview.validName(name) else { return }
        do {
            try onUse(name)
            dismiss()
        } catch UserFoodNameError.duplicate {
            errorKey = "That name is already in this list."
            errorFocused = true
        } catch UserFoodNameError.full {
            errorKey = "This meal can hold up to 20 food names."
            errorFocused = true
        } catch {
            errorKey = "Could not use this name. Try again."
            errorFocused = true
        }
    }
}

private struct PhotoNameEditSheet: View {
    let onSave: (String) -> Void
    @State private var name: String
    @FocusState private var nameFocused: Bool
    @AccessibilityFocusState private var nameLimitErrorFocused: Bool
    @Environment(\.dismiss) private var dismiss

    init(initialName: String, onSave: @escaping (String) -> Void) {
        self.onSave = onSave
        _name = State(initialValue: initialName)
    }

    var body: some View {
        NavigationStack {
            ScreenScroll(maxWidth: 560) {
                VStack(alignment: .leading, spacing: 16) {
                    Text("Name only. No carbohydrate amount is added.")
                        .font(CarbInTheme.reading(.body, size: 17))
                        .fixedSize(horizontal: false, vertical: true)
                    VStack(alignment: .leading, spacing: 6) {
                        Text("Food name")
                            .font(CarbInTheme.reading(.body, size: 17, weight: .semibold))
                            .accessibilityHidden(true)
                        TextField("", text: $name)
                            .font(CarbInTheme.reading(.body, size: 17))
                            .textInputAutocapitalization(.words)
                            .pixelInputField()
                            .focused($nameFocused)
                            .accessibilityLabel("Food name")
                            .accessibilityHint("This changes the photo suggestion for this meal only. The suggestion is not saved to history.")
                            .accessibilityIdentifier("carbin.photoName.name")
                            .submitLabel(.done)
                            .onSubmit(saveName)
                        Text("Use 1–120 characters.")
                            .font(CarbInTheme.reading(.footnote, size: 13))
                            .foregroundStyle(CarbInTheme.mutedInk)
                            .fixedSize(horizontal: false, vertical: true)
                        if PhotoNameReview.exceedsScalarLimit(name) {
                            Text("This name is too long to use. Try a shorter name.")
                                .font(CarbInTheme.reading(.body, size: 17))
                                .foregroundStyle(CarbInTheme.terracotta)
                                .fixedSize(horizontal: false, vertical: true)
                                .accessibilityFocused($nameLimitErrorFocused)
                                .accessibilityIdentifier("carbin.photoName.tooLong")
                        }
                    }
                    .workbenchSurface()
                    Text("This changes the photo suggestion for this meal only. The suggestion is not saved to history.")
                        .font(CarbInTheme.reading(.subheadline, size: 15))
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("carbin.photoName.lifetime")

                    Button(action: saveName) {
                        PixelKitchenActionLabel(title: "Use name", kind: .check)
                    }
                    .buttonStyle(PrimaryActionStyle(isEnabled: PhotoNameReview.validName(name) != nil))
                    .disabled(PhotoNameReview.validName(name) == nil)
                    .accessibilityHint("This changes the photo suggestion for this meal only. The suggestion is not saved to history.")
                    .accessibilityIdentifier("carbin.photoName.save")
                }
            }
            .kitchenNavigationTitle("Edit food name")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .accessibilityIdentifier("carbin.photoName.cancel")
                }
            }
            .onAppear { nameFocused = true }
            .onChange(of: name) { _, value in
                nameLimitErrorFocused = PhotoNameReview.exceedsScalarLimit(value)
            }
        }
    }

    private func saveName() {
        guard let name = PhotoNameReview.validName(name) else { return }
        onSave(name)
        dismiss()
    }
}

private struct CheckedAmountEntrySheet: View {
    let labelImage: UIImage?
    let isEditingItem: Bool
    let onConfirm: (CheckedMealItem) throws -> Void
    @State private var name: String
    @State private var source: CheckedAmountSource
    @State private var sourceDetail: String
    @State private var sameServing: Bool
    @State private var serving: String
    @State private var grams: String
    @State private var count: String
    @State private var checked: CheckedMealItem?
    @State private var needsRecheck = false
    private struct FormIssue: Identifiable {
        let id = UUID()
        let fieldID: String
        let message: String
    }

    @State private var issue: FormIssue?
    @State private var showLabel = false
    @FocusState private var focusedField: String?
    @AccessibilityFocusState private var resultFocused: Bool
    @AccessibilityFocusState private var errorFocused: Bool
    @AccessibilityFocusState private var labelButtonFocused: Bool
    @Environment(\.verticalSizeClass) private var verticalSizeClass

    private var usesInlineActions: Bool {
        dynamicTypeSize.isAccessibilitySize || verticalSizeClass == .compact || focusedField != nil
    }
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @EnvironmentObject private var localization: LocalizationStore

    init(item: CheckedMealItem? = nil, initialName: String = "", labelImage: UIImage?, locale: Locale,
         onConfirm: @escaping (CheckedMealItem) throws -> Void) {
        self.labelImage = labelImage
        isEditingItem = item != nil
        self.onConfirm = onConfirm
        _name = State(initialValue: item?.name ?? initialName)
        _source = State(initialValue: item?.source ?? (labelImage == nil ? .userChecked : .label))
        _sourceDetail = State(initialValue: item?.sourceDetail ?? "")
        switch item?.basis {
        case let .some(.sameServing(amount, description, servings)):
            _sameServing = State(initialValue: true)
            _serving = State(initialValue: description)
            _grams = State(initialValue: checkedNumber(amount, locale: locale))
            _count = State(initialValue: checkedNumber(servings, locale: locale))
        case let .some(.finalAmount(amount)):
            _sameServing = State(initialValue: false)
            _serving = State(initialValue: "")
            _grams = State(initialValue: checkedNumber(amount, locale: locale))
            _count = State(initialValue: "")
        case nil:
            _sameServing = State(initialValue: labelImage != nil)
            _serving = State(initialValue: "")
            _grams = State(initialValue: "")
            _count = State(initialValue: "")
        }
    }

    var body: some View {
        NavigationStack {
            ScrollViewReader { reader in
                ScreenScroll(maxWidth: 560) {
                    form
                }
                .onChange(of: issue?.id) { _, issueID in
                    guard issueID != nil, let issue else { return }
                    reader.scrollTo(issue.fieldID, anchor: .center)
                }
                .safeAreaInset(edge: .bottom) {
                    if !usesInlineActions { addAction }
                }
            }
            .kitchenNavigationTitle("Check an amount")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .accessibilityIdentifier("carbin.ingredient.cancel")
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button("Done") { focusedField = nil }
                }
            }
        }
        .fullScreenCover(isPresented: $showLabel, onDismiss: {
            labelButtonFocused = true
        }) {
            if let labelImage { LabelInspectionView(image: labelImage) }
        }
    }

    private var form: some View {
        VStack(alignment: .leading, spacing: 20) {
            MealJourneyHeading(title: "3. Check the amount", symbol: "checkmark.circle")
            Text("Find the carbs on the package or in a source you trust.")
                .font(CarbInTheme.reading(.body, size: 17))
                .fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 12) {
                Label("Food and source", systemImage: "tag")
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                field("Food name", text: $name, id: "carbin.ingredient.name")
                Picker("Source", selection: editing($source)) {
                    ForEach([CheckedAmountSource.label, .trustedReference, .userChecked], id: \.self) { value in
                        Text(localization.text(checkedSourceName(value))).tag(value)
                    }
                }
                .pickerStyle(.menu)
                .frame(minHeight: 44, alignment: .leading)
                if let labelImage {
                    Button {
                        focusedField = nil
                        showLabel = true
                    } label: {
                        HStack(spacing: 12) {
                            Image(uiImage: labelImage)
                                .resizable()
                                .scaledToFit()
                                .frame(width: 56, height: 56)
                                .accessibilityHidden(true)
                            Label("View full label", systemImage: "arrow.up.left.and.arrow.down.right")
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .buttonStyle(CompactActionStyle())
                    .accessibilityFocused($labelButtonFocused)
                    .accessibilityIdentifier("carbin.checked.viewLabel")
                }
                field("Where did you check?", text: $sourceDetail, id: "carbin.checked.sourceDetail",
                      example: "For example, the label on my rice packet")
            }
            .workbenchSurface()
            VStack(alignment: .leading, spacing: 12) {
                Label("Carbohydrates", systemImage: "list.number")
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                Toggle(localization.text("Calculate from servings"), isOn: editing($sameServing))
                    .accessibilityIdentifier("carbin.checked.sameServing")
                if sameServing {
                    Text(localization.text("Enter the carbs in one serving and how many servings you ate."))
                        .font(CarbInTheme.reading(.body, size: 17))
                    field("Serving shown on your source", text: $serving, id: "carbin.checked.serving")
                    field("Carbs per serving (g)", text: $grams, id: "carbin.ingredient.grams", number: true)
                    field("Servings eaten", text: $count, id: "carbin.checked.count", number: true)
                } else {
                    Text("Amount for my portion")
                        .font(.subheadline.weight(.semibold))
                    field("Carbs for this item (g)", text: $grams, id: "carbin.ingredient.grams", number: true)
                }
            }
            .workbenchSurface()
            issueMessage(for: "carbin.checked.form")
                .id("carbin.checked.form")
            if needsRecheck && issue == nil {
                Text("You changed an entry. Check the values again.")
                    .font(.body)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if checked == nil {
                Button(action: checkValues) {
                    PixelKitchenActionLabel(title: "I checked these values.", kind: .check)
                }
                .buttonStyle(PrimaryActionStyle())
                .accessibilityIdentifier("carbin.checked.check")
            }
            if let checked {
                VStack(alignment: .leading, spacing: 6) {
                    Label("Checked amounts", systemImage: "checkmark.seal.fill")
                        .font(.headline)
                    Text(verbatim: checked.name)
                        .font(CarbInTheme.reading(.body, size: 17, weight: .semibold))
                        .fixedSize(horizontal: false, vertical: true)
                    Text(localization.text("%@ carbs for this item", arguments: checkedGrams(checked.carbohydrateGrams, localization: localization)))
                        .font(.title2.bold().monospacedDigit())
                    if case let .sameServing(perServing, _, servings) = checked.basis {
                        Text(localization.text("%@ per serving × %@ servings",
                                               arguments: checkedGrams(perServing, localization: localization),
                                               checkedNumber(servings, locale: locale)))
                            .font(.body.monospacedDigit())
                    }
                }
                .foregroundStyle(CarbInTheme.ink)
                .workbenchSurface(fill: CarbInTheme.basilSoft)
                .accessibilityElement(children: .combine)
                .accessibilityFocused($resultFocused)
            }
            if usesInlineActions { addAction }
        }
    }

    @ViewBuilder
    private func issueMessage(for id: String) -> some View {
        if let issue, issue.fieldID == id {
            Label(localization.text(issue.message), systemImage: "exclamationmark.circle")
                .font(.body)
                .foregroundStyle(CarbInTheme.ink)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityFocused($errorFocused)
                .accessibilityIdentifier("carbin.checked.error")
                .task(id: issue.id) {
                    await Task.yield()
                    guard !Task.isCancelled, self.issue?.id == issue.id else { return }
                    errorFocused = true
                }
        }
    }

    private func field(_ key: String, text: Binding<String>, id: String, number: Bool = false,
                       example: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(localization.text(key))
                .font(CarbInTheme.reading(.body, size: 17, weight: .semibold))
                .accessibilityHidden(true)
            TextField("", text: editing(text),
                      prompt: example.map { Text(localization.text($0)) })
                .keyboardType(number ? .decimalPad : .default)
                .font(CarbInTheme.reading(.body, size: 17))
                .pixelInputField()
                .focused($focusedField, equals: id)
                .accessibilityLabel(localization.text(key))
                .accessibilityIdentifier(id)
            issueMessage(for: id)
        }
        .id(id)
    }

    // Clear the check synchronously before any form input mutates.
    private func editing<Value>(_ binding: Binding<Value>) -> Binding<Value> {
        Binding(get: { binding.wrappedValue }, set: { value in
            if checked != nil { needsRecheck = true }
            checked = nil
            issue = nil
            resultFocused = false
            binding.wrappedValue = value
        })
    }

    private func checkValues() {
        checked = nil
        focusedField = nil
        errorFocused = false
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty, trimmedName.count <= 120 else {
            issue = FormIssue(fieldID: "carbin.ingredient.name", message: "Enter a food name using 1–120 characters.")
            return
        }
        let detail = sourceDetail.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !detail.isEmpty, detail.count <= 240 else {
            issue = FormIssue(fieldID: "carbin.checked.sourceDetail", message: "Describe where you found the amount in 1–240 characters.")
            return
        }
        if sameServing && (serving.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || serving.count > 120) {
            issue = FormIssue(fieldID: "carbin.checked.serving", message: "Describe one serving from your source in 1–120 characters.")
            return
        }
        guard let amount = ServingDecimalParser.parse(grams, locale: locale), amount >= 0, amount <= 500 else {
            issue = FormIssue(fieldID: "carbin.ingredient.grams", message: "Enter 0 to 500 grams. Use up to 3 decimal places.")
            return
        }
        let basis: CheckedAmountBasis
        if sameServing {
            guard let servings = ServingDecimalParser.parse(count, locale: locale), servings > 0, servings <= 100 else {
                issue = FormIssue(fieldID: "carbin.checked.count", message: "Enter more than 0 and up to 100 servings. Use up to 3 decimal places.")
                return
            }
            basis = .sameServing(carbohydrateGrams: amount, servingDescription: serving, consumedServings: servings)
        } else {
            basis = .finalAmount(grams: amount)
        }
        var draft = CheckedAmountDraft(name: name, source: source, sourceDetail: sourceDetail, basis: basis)
        do {
            try draft.confirm()
            checked = try draft.checkedItem()
            needsRecheck = false
            issue = nil
            resultFocused = true
        } catch CheckedAmountError.amountOutOfBounds {
            issue = FormIssue(fieldID: sameServing ? "carbin.checked.count" : "carbin.ingredient.grams",
                              message: "Check the total for this food. Enter an amount from 0 to 500 g.")
        } catch {
            issue = FormIssue(fieldID: "carbin.checked.form", message: "Check the food name, source and values.")
        }
    }

    private var addAction: some View {
        Button {
            guard let checked else { return }
            self.checked = nil
            do {
                try onConfirm(checked)
                dismiss()
            } catch {
                self.checked = nil
                issue = FormIssue(fieldID: "carbin.checked.form", message: "Could not add this item. Check the values and try again.")
            }
        } label: {
            Text(LocalizedStringKey(isEditingItem ? "Update amount" : "Add item"))
        }
        .buttonStyle(PrimaryActionStyle(isEnabled: checked != nil))
        .disabled(checked == nil)
        .accessibilityIdentifier("carbin.ingredient.confirm")
        .padding(16)
        .frame(maxWidth: .infinity)
        .background(CarbInTheme.canvas)
    }
}
