import MealCore
import SwiftUI
import UIKit

/// A draft name, optionally attached to a point in the displayed, upright image.
/// A typed name without a location stays in the list and has no invented position.
struct MealPin: Identifiable, Equatable {
    let id: UUID
    var name: String
    let x: Double?
    let y: Double?

    init(id: UUID = UUID(), name: String, x: Double? = nil, y: Double? = nil) {
        self.id = id
        self.name = name
        self.x = x
        self.y = y
    }

    /// Only these three illustrations have prepared names. Keep their keys stable
    /// across language changes and translate only the text we show.
    fileprivate static func illustration(_ key: String?) -> [MealPin] {
        switch key {
        case "breakfast":
            [MealPin(name: "Toast", x: 0.25, y: 0.36), MealPin(name: "Berries", x: 0.65, y: 0.21),
             MealPin(name: "Yogurt", x: 0.75, y: 0.53), MealPin(name: "Eggs", x: 0.41, y: 0.73)]
        case "grain":
            [MealPin(name: "Quinoa", x: 0.30, y: 0.20), MealPin(name: "Lentils", x: 0.74, y: 0.70),
             MealPin(name: "Potato", x: 0.66, y: 0.20), MealPin(name: "Tomatoes", x: 0.48, y: 0.45),
             MealPin(name: "Broccoli", x: 0.32, y: 0.74)]
        case "rice":
            [MealPin(name: "Rice", x: 0.23, y: 0.45), MealPin(name: "Chicken", x: 0.36, y: 0.67),
             MealPin(name: "Raita", x: 0.72, y: 0.25), MealPin(name: "Salad", x: 0.76, y: 0.58)]
        default: []
        }
    }
}

struct PhotoPinsView: View {
    let image: UIImage
    let sample: String?
    @Binding private var pins: [MealPin]
    private let otherPins: [MealPin]
    private let apply: ([MealPin]) -> Void
    @State private var choices: [MealPin]
    @State private var working: [MealPin]
    @State private var undoStack: [[MealPin]] = []
    @State private var editing: MealPin?
    @EnvironmentObject private var localization: LocalizationStore
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize

    init(image: UIImage, sample: String?, pins: Binding<[MealPin]>, otherPins: [MealPin] = [], apply: @escaping ([MealPin]) -> Void) {
        self.image = image
        self.sample = sample
        _pins = pins
        self.otherPins = otherPins
        self.apply = apply
        let prepared = MealPin.illustration(sample)
        _choices = State(initialValue: prepared)
        let current = pins.wrappedValue
        _working = State(initialValue: sample == nil ? current : prepared.filter { choice in
            current.contains { $0.name == choice.name }
        })
    }

    private var full: Bool { working.count + otherPins.count >= PhotoNameReview.maximumUserFoods }

    var body: some View {
        NavigationStack {
            GeometryReader { space in
                let width = max(1, min(space.size.width, 1000) - 32)
                let wide = width >= 645 && typeSize <= .xLarge
                let side = min(wide ? width * 0.51 : width, 490)
                let numbered = typeSize > .xLarge || side < 318 || localization.language != .english
                ScrollView {
                    let layout = wide ? AnyLayout(HStackLayout(alignment: .top, spacing: 22))
                                      : AnyLayout(VStackLayout(spacing: 14))
                    layout {
                        photo(side: side, numbered: numbered)
                        controls(numbered: numbered, stackActions: typeSize > .xLarge || (wide ? width - side - 22 : width) < 330)
                            .frame(maxWidth: 490)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(16)
                }
                .background(CarbInTheme.canvas)
            }
            .navigationTitle(localization.text("Point out foods"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button { dismiss() } label: {
                        Image(systemName: "xmark").frame(minWidth: 44, minHeight: 44)
                    }
                    .accessibilityLabel(localization.text("Cancel"))
                    .accessibilityIdentifier("pin.cancel")
                }
            }
            .sheet(item: $editing) { item in
                let previous = working.firstIndex { $0.id == item.id }
                PinNameEditor(pin: item, others: otherFoods(except: item),
                              number: (previous ?? working.count) + 1, isNew: previous == nil,
                              save: { revised in
                    var next = working
                    if let index = next.firstIndex(where: { $0.id == revised.id }) {
                        next[index] = revised
                    } else if !full {
                        next.append(revised)
                    }
                    change(to: next)
                }, remove: { change(to: working.filter { $0.id != item.id }) })
            }
        }
    }

    // Review has one list across all views of a meal. Catch a repeated name
    // while the editor is open, without preventing edits to the mark itself.
    private func otherFoods(except item: MealPin) -> [MealPin] {
        otherPins + working.filter { $0.id != item.id }
    }

    private func change(to next: [MealPin]) {
        guard working != next else { return }
        if undoStack.count == 60 { undoStack.removeFirst() }
        undoStack.append(working)
        working = next
    }

    private func selected(_ item: MealPin) -> Bool {
        working.contains { $0.id == item.id }
    }

    private func toggle(_ item: MealPin) {
        change(to: choices.filter { $0.id == item.id ? !selected(item) : selected($0) })
    }

    /// Both the image and the tap gesture use the same fitted rectangle.
    /// Image coordinates remain physical left-to-right in every language.
    private func photo(side: CGFloat, numbered: Bool) -> some View {
        let scale = side / max(1, max(image.size.width, image.size.height))
        let size = CGSize(width: max(1, image.size.width * scale), height: max(1, image.size.height * scale))
        let rim = PixelRoundedRectangle(cornerRadius: PixelSurfaceTier.card)
        return ZStack {
            Image(uiImage: image)
                .resizable()
                .frame(width: size.width, height: size.height)
                .clipShape(rim)
                .overlay { rim.strokeBorder(CarbInTheme.controlLine, lineWidth: 1) }
                .contentShape(rim)
                .onTapGesture(coordinateSpace: .local) { point in
                    guard sample == nil, !full else { return }
                    editing = MealPin(name: "", x: min(1, max(0, point.x / size.width)),
                                      y: min(1, max(0, point.y / size.height)))
                }
                .accessibilityHidden(sample != nil || full)
                .accessibilityLabel(localization.text("Add by name"))
                .accessibilityHint(localization.text("You can type a name even if you don’t know the carbs."))
                .accessibilityAddTraits(.isButton)
                .accessibilityAction { if sample == nil && !full { editing = MealPin(name: "") } }
                .accessibilityIdentifier("pin.photo")
            if sample == nil {
                ForEach(Array(working.enumerated()), id: \.element.id) { index, item in
                    if let x = item.x, let y = item.y {
                        Button { editing = item } label: {
                            PinNumber(number: index + 1)
                                .frame(width: 44, height: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .position(spot(x, y, size: size, inset: 17))
                        // The same action follows in the named, ordered list.
                        .accessibilityHidden(true)
                    }
                }
            } else {
                ForEach(Array(choices.enumerated()), id: \.element.id) { index, item in
                    if let x = item.x, let y = item.y {
                        pinButton(item, index: index, numbered: numbered, side: side)
                            .position(spot(x, y, size: size, inset: 23))
                    }
                }
            }
        }
        .frame(width: size.width, height: size.height)
        .environment(\.layoutDirection, .leftToRight)
    }

    private func spot(_ x: Double, _ y: Double, size: CGSize, inset: CGFloat) -> CGPoint {
        func coordinate(_ fraction: Double, _ length: CGFloat) -> CGFloat {
            guard length > 2 * inset, fraction.isFinite else { return length / 2 }
            return min(length - inset, max(inset, CGFloat(fraction) * length))
        }
        return CGPoint(x: coordinate(x, size.width), y: coordinate(y, size.height))
    }

    private func pinButton(_ item: MealPin, index: Int, numbered: Bool, side: CGFloat) -> some View {
        let marked = selected(item)
        let ink = Color(red: 0.16, green: 0.11, blue: 0.29)
        let shape = PixelRoundedRectangle(cornerRadius: 11)
        return Button { toggle(item) } label: {
            HStack(spacing: 4) {
                Image(systemName: marked ? "checkmark" : "plus")
                    .font(.system(size: 13, weight: .bold))
                Text(verbatim: numbered ? String(index + 1) : localization.text(item.name))
                    .font(numbered ? .system(size: 16, weight: .bold) : CarbInTheme.reading(.callout, size: 16, weight: .bold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.88)
            }
            .foregroundStyle(ink)
            .padding(.horizontal, numbered ? 7 : 10)
            .frame(minHeight: 36)
            .background {
                shape.fill(marked ? CarbInTheme.butter : Color.white)
                    .shadow(color: ink.opacity(0.45), radius: 0, y: 2)
                shape.strokeBorder(ink, lineWidth: 2)
            }
            .frame(minWidth: 44, maxWidth: numbered ? 46 : max(44, side * 0.345), minHeight: 46)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(localization.text(item.name))
        .accessibilityAddTraits(marked ? .isSelected : [])
        .accessibilityHidden(numbered)
        .accessibilityIdentifier("pin.mark.\(index)")
    }

    private func controls(numbered: Bool, stackActions: Bool) -> some View {
        VStack(alignment: .leading, spacing: 14) {
            if sample == nil {
                Text(localization.text(full ? "This meal can hold up to 20 food names."
                                       : "Tap each food in your photo and name it. You can also add a name below."))
            } else {
                Text(localization.text("Tap a food to mark it. Tap again to take the mark off."))
                if numbered {
                    ForEach(Array(choices.enumerated()), id: \.element.id) { index, item in
                        Button { toggle(item) } label: {
                            HStack(spacing: 10) {
                                PinNumber(number: index + 1)
                                Text(localization.text(item.name))
                                Spacer(minLength: 4)
                                Image(systemName: selected(item) ? "checkmark" : "plus")
                            }
                        }
                        .buttonStyle(SecondaryActionStyle())
                        .accessibilityAddTraits(selected(item) ? .isSelected : [])
                        .accessibilityIdentifier("pin.choice.\(index)")
                    }
                }
                VStack(alignment: .leading, spacing: 5) {
                    Text(verbatim: working.isEmpty ? localization.text("No foods marked") :
                        working.map { localization.text($0.name) }.joined(separator: " · "))
                        .font(CarbInTheme.reading(.headline, size: 18, weight: .bold))
                        .foregroundStyle(CarbInTheme.basil)
                    Text(localization.text("These are practice names. Marking a food won’t change the carbs."))
                        .font(CarbInTheme.reading(.callout, size: 16))
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(CarbInTheme.basilSoft, in: PixelRoundedRectangle(cornerRadius: PixelSurfaceTier.card))
                .accessibilityElement(children: .combine)
            }
            let pair = stackActions ? AnyLayout(VStackLayout(spacing: 12)) : AnyLayout(HStackLayout(spacing: 12))
            pair {
                if sample == nil {
                    Button { editing = MealPin(name: "") } label: {
                        Label(localization.text("Add by name"), systemImage: "plus")
                    }
                    .disabled(full)
                    .accessibilityIdentifier("pin.add")
                } else {
                    Button(localization.text("Mark all")) { change(to: choices) }
                        .disabled(working.count == choices.count)
                        .accessibilityIdentifier("pin.markAll")
                }
                Button {
                    if let previous = undoStack.popLast() { working = previous }
                } label: {
                    Label(localization.text("Undo"), systemImage: "arrow.uturn.backward")
                }
                .disabled(undoStack.isEmpty)
                .accessibilityIdentifier("pin.undo")
            }
            .buttonStyle(SecondaryActionStyle())
            if sample == nil {
                ForEach(Array(working.enumerated()), id: \.element.id) { index, item in
                    Button { editing = item } label: {
                        HStack(spacing: 10) {
                            PinNumber(number: index + 1)
                            Text(verbatim: item.name).multilineTextAlignment(.leading)
                            Spacer(minLength: 4)
                            Image(systemName: "pencil")
                        }
                    }
                    .buttonStyle(SecondaryActionStyle())
                    .accessibilityLabel(localization.text("Edit food name"))
                    .accessibilityValue("\(index + 1), \(item.name)")
                    .accessibilityIdentifier("pin.edit.\(index)")
                }
                Text(localization.text("Tap a name to change it. Check any carb amounts separately."))
                    .font(CarbInTheme.reading(.callout, size: 16))
                    .foregroundStyle(CarbInTheme.mutedInk)
            }
            Button(localization.text("Done")) {
                pins = working
                if sample == nil { apply(working) }
                dismiss()
            }
            .buttonStyle(PrimaryActionStyle())
            .accessibilityIdentifier("pin.done")
        }
        .font(CarbInTheme.reading(.body, size: 17))
        .foregroundStyle(CarbInTheme.ink)
    }
}

private struct PinNumber: View {
    let number: Int
    var body: some View {
        Text(verbatim: String(number))
            .font(.system(size: 16, weight: .bold, design: .rounded))
            .foregroundStyle(Color(red: 0.16, green: 0.11, blue: 0.29))
            .frame(width: 32, height: 32)
            .background(CarbInTheme.butter, in: PixelRoundedRectangle(cornerRadius: 13))
            .overlay { PixelRoundedRectangle(cornerRadius: 13).strokeBorder(Color(red: 0.16, green: 0.11, blue: 0.29), lineWidth: 2) }
    }
}

private struct PinNameEditor: View {
    let pin: MealPin
    let others: [MealPin]
    let number: Int
    let isNew: Bool
    let save: (MealPin) -> Void
    let remove: () -> Void
    @State private var name = ""
    @State private var error: String?
    @EnvironmentObject private var localization: LocalizationStore
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focused: Bool
    @AccessibilityFocusState private var errorFocused: Bool

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack(spacing: 10) {
                        PinNumber(number: number)
                        Text(localization.text("What food is here?"))
                            .font(CarbInTheme.reading(.headline, size: 20, weight: .bold))
                    }
                    .accessibilityElement(children: .combine)
                    .accessibilityAddTraits(.isHeader)
                    TextField(localization.text("Type a food name"), text: $name)
                        .font(CarbInTheme.reading(.body, size: 17))
                        .pixelInputField()
                        .textInputAutocapitalization(.words)
                        .focused($focused)
                        .submitLabel(.done)
                        .onSubmit { commit() }
                        .onChange(of: name) { _, _ in error = nil }
                        .accessibilityLabel(localization.text("Food name"))
                        .accessibilityIdentifier("pin.name")
                    if let error {
                        Text(localization.text(error))
                            .foregroundStyle(CarbInTheme.tomato)
                            .accessibilityFocused($errorFocused)
                            .accessibilityIdentifier("pin.error")
                    }
                    Button(localization.text(isNew ? "Add food" : "Save name")) { commit() }
                        .buttonStyle(PrimaryActionStyle())
                        .accessibilityIdentifier("pin.save")
                    if !isNew {
                        Button(localization.text("Remove this mark"), role: .destructive) {
                            remove()
                            dismiss()
                        }
                        .buttonStyle(SecondaryActionStyle())
                        .accessibilityIdentifier("pin.remove")
                    }
                }
                .padding(20)
                .frame(maxWidth: 490)
            }
            .frame(maxWidth: .infinity)
            .background(CarbInTheme.canvas)
            .foregroundStyle(CarbInTheme.ink)
            .navigationTitle(localization.text(isNew ? "Add food name" : "Edit food name"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(localization.text("Cancel")) { dismiss() }
                }
            }
            .onAppear {
                name = pin.name
                focused = true
            }
        }
    }

    private func commit() {
        guard let clean = PhotoNameReview.validName(name), CheckedAmountText.hasVisibleContent(clean) else {
            error = "Enter a food name using 1–120 characters."
            errorFocused = true
            return
        }
        let locale = Locale(identifier: "en_US_POSIX")
        let key = clean.folding(options: .caseInsensitive, locale: locale)
        guard !others.contains(where: { $0.name.folding(options: .caseInsensitive, locale: locale) == key }) else {
            error = "That name is already in this list."
            errorFocused = true
            return
        }
        var revised = pin
        revised.name = clean
        save(revised)
        dismiss()
    }
}
