import CoreGraphics
// Private host test template. pin-test.py fills every marked slot with current
// application source; this is not an XCTest or a SwiftUI interaction test.
import Foundation
import Combine
import Darwin

/*@amount*/
/*@names*/
/*@models*/
/*@progress*/
/*@roles*/

private struct PhotoStub {
    let role: MealPhotoRole
    let isBundledSample: Bool
    let pins: [MealPin]
}

private func review(_ mealPhotos: [PhotoStub], typedName: String? = nil) -> PhotoNameReview {
    /*@join*/
    return names
}

private final class PinSession {
    let sample: String?
    var pins: [MealPin]
    var choices: [MealPin]
    var working: [MealPin]
    var undoStack: [[MealPin]] = []
    var applied: [[MealPin]] = []
    var dismissed = false

    init(_ sample: String?, _ current: [MealPin] = []) {
        let prepared = MealPin.illustration(sample)
        self.sample = sample
        pins = current
        choices = prepared
        working = /*@start*/
    }

    var otherPins: [MealPin] = []
    /*@limit*/
    /*@change*/
    /*@position*/

    func tap(_ index: Int) { toggle(choices[index]) }
    func edit(_ item: MealPin, as value: String) -> NameEditor {
        NameEditor(value, pin: item, others: otherFoods(except: item))
    }
    func location(_ x: Double, _ y: Double) -> CGPoint {
        spot(x, y, size: CGSize(width: 360, height: 240), inset: 17)
    }
    func save(_ revised: MealPin) { /*@save*/ }
    func remove(_ item: MealPin) { /*@remove*/ }
    func undo() { /*@undo*/ }
    func all() { /*@all*/ }
    func apply(_ names: [MealPin]) { applied.append(names) }
    func dismiss() { dismissed = true }
    func done() { /*@done*/ }
    func cancel() { /*@cancel*/ }
}

private final class NameEditor {
    let pin: MealPin
    let others: [MealPin]
    var name: String
    var error: String?
    var errorFocused = false
    var saved: MealPin?
    var dismissed = false

    init(_ raw: String, pin: MealPin = MealPin(name: ""), others: [MealPin] = []) {
        self.name = raw
        self.pin = pin
        self.others = others
        commit()
    }

    func save(_ revised: MealPin) { saved = revised }
    func dismiss() { dismissed = true }
    /*@commit*/
}

@main @MainActor
private struct PinProgressTests {
    struct Failure: Error, CustomStringConvertible {
        let description: String
        init(_ text: String) { description = text }
    }
    static var checks = 0

    static func expect(_ value: Bool, _ reason: String) throws {
        guard value else { throw Failure(reason) }
        checks += 1
    }

    static func checkPractice() throws {
        let suite = "mealmirror.qa.pins." + UUID().uuidString
        guard let store = UserDefaults(suiteName: suite) else { throw Failure("QA preference suite unavailable") }
        defer { store.removePersistentDomain(forName: suite) }
        let key = "mealmirror.practice.plates.v1"
        store.set("unrelated", forKey: "sentinel")
        let progress = PracticeProgress(defaults: store)
        try expect(!progress.enabled && !progress.remember && progress.points == 0, "Fresh defaults")
        progress.setRemember(true)
        try expect(!progress.remember && store.object(forKey: key) == nil, "Cannot remember while off")
        try expect(!progress.award("serving") && progress.done.isEmpty, "Off earns nothing")
        progress.setEnabled(true)
        for invalid in ["", "tofu", "healthier", "carbs", "smaller", "glucose", "streak", "insulin", "meal", "5"] {
            try expect(!progress.award(invalid), "Unrecognized award accepted")
        }
        progress.selectPlate("berry")
        try expect(progress.plate == "classic" && !progress.unlocked("sky"), "Locked styles")
        try expect(progress.award("serving") && progress.points == 5, "First practice skill")
        try expect(!progress.award("serving") && progress.points == 5, "No repeated reward")
        progress.selectPlate("berry")
        try expect(progress.plate == "berry" && !progress.unlocked("sky"), "First style only")
        try expect(store.object(forKey: key) == nil, "Session saved without opt-in")
        let fresh = PracticeProgress(defaults: store)
        try expect(!fresh.enabled && fresh.points == 0 && fresh.plate == "classic", "Session persisted")
        progress.setRemember(true)
        let restored = PracticeProgress(defaults: store)
        try expect(restored.enabled && restored.remember && restored.done == ["serving"] && restored.plate == "berry", "Opt-in restore")
        try expect(restored.award("label") && restored.points == 10 && restored.unlocked("sky"), "Second style")
        restored.selectPlate("sky")
        restored.selectPlate("unknown")
        try expect(restored.plate == "sky" && restored.award("compare") && restored.points == 15, "Final skill")
        let value = store.dictionary(forKey: key) ?? [:]
        try expect(Set(value.keys) == ["done", "plate"], "Persisted unrelated data")
        try expect(value["done"] as? [String] == ["compare", "label", "serving"], "Persisted skill keys")
        let capped = PracticeProgress(defaults: store)
        try expect(capped.points == 15 && capped.plate == "sky" && !capped.award("compare"), "Reload cap")
        capped.setRemember(false)
        try expect(capped.points == 15 && capped.enabled && !capped.remember && store.object(forKey: key) == nil, "Forget keeps current session only")
        capped.setRemember(true)
        capped.setEnabled(false)
        try expect(!capped.remember && capped.points == 0 && capped.plate == "classic" && store.object(forKey: key) == nil, "Disable resets skill state")
        try expect(store.string(forKey: "sentinel") == "unrelated", "Disable cleared unrelated preference")
        store.set(["done": ["label", "label", "meal", "mystery"], "plate": "sky"] as [String: Any], forKey: key)
        let filtered = PracticeProgress(defaults: store)
        try expect(filtered.points == 5 && filtered.plate == "classic", "Unknown skill or locked style restored")
        store.set(["done": 5, "plate": "sky"] as [String: Any], forKey: key)
        let invalid = PracticeProgress(defaults: store)
        try expect(!invalid.enabled && !invalid.remember && invalid.points == 0, "Malformed preferences enabled points")
        try expect(ServingExample.choices.count == 6, "Sample set")
        for food in ServingExample.choices {
            let packCount = Int(food.pack.prefix { $0.isNumber })
            let servingCount = Int(food.serving.prefix { $0.isNumber })
            try expect(food.groups > 1 && food.units == servingCount && food.groups * food.units == packCount, "Teaching label math")
        }
    }

    static func checkSamples() throws {
        let cases: [(String, [(String, Int, Int)])] = [
            ("breakfast", [("Toast",25,36), ("Berries",65,21), ("Yogurt",75,53), ("Eggs",41,73)]),
            ("grain", [("Quinoa",30,20), ("Lentils",74,70), ("Potato",66,20), ("Tomatoes",48,45), ("Broccoli",32,74)]),
            ("rice", [("Rice",23,45), ("Chicken",36,67), ("Raita",72,25), ("Salad",76,58)])
        ]
        try expect(MealPin.illustration(nil).isEmpty && MealPin.illustration("other").isEmpty, "No prepared guesses on personal/unknown")
        for (key, expected) in cases {
            let session = PinSession(key, [MealPin(name: "Unknown")])
            try expect(session.working.isEmpty && session.choices.count == expected.count, "Wrong illustration")
            for (i, entry) in expected.enumerated() {
                let pin = session.choices[i]
                try expect(pin.name == entry.0 && pin.x == Double(entry.1)/100 && pin.y == Double(entry.2)/100, "Hand-placed label mismatch")
                session.tap(i)
                try expect(session.working == [pin], "Mark")
                session.tap(i)
                try expect(session.working.isEmpty, "Unmark")
                session.undo()
                try expect(session.working == [pin], "Restore one")
                session.undo()
                try expect(session.working.isEmpty && session.undoStack.isEmpty, "Undo to empty")
            }
            session.all()
            session.all()
            try expect(session.working == session.choices && session.undoStack.count == 1, "Idempotent Mark all")
            session.undo()
            try expect(session.working.isEmpty && session.undoStack.isEmpty, "Undo Mark all")
            session.all()
            session.done()
            try expect(session.applied.isEmpty && session.dismissed && session.pins == session.choices, "Practice crossed into a personal meal")
            let reopened = PinSession(key, session.pins)
            try expect(reopened.working == reopened.choices, "Selections lost on reopen")
        }
        let toast = PinSession("breakfast", [MealPin(name: "Toast")])
        toast.tap(1)
        toast.all()
        toast.undo()
        try expect(toast.working.map(\.name) == ["Toast", "Berries"], "Undo restored wrong order")
        toast.undo()
        try expect(toast.working.map(\.name) == ["Toast"], "Undo lost original seeded toast")
        for _ in 0..<61 { toast.tap(1) }
        try expect(toast.undoStack.count == 60, "Unbounded undo")
        for _ in 0..<65 { toast.undo() }
        try expect(toast.working.map(\.name) == ["Toast", "Berries"], "Undo past retained history")
    }

    static func checkNames() throws {
        let pin = MealPin(name: "Rice", x: 0.15, y: 0.7)
        let plain = MealPin(name: "ডাল")
        let draft = PinSession(nil, [pin])
        try expect(draft.location(0, 1) == CGPoint(x: 17, y: 223) && draft.location(0.5, 0.5) == CGPoint(x: 180, y: 120), "Location guard")
        try expect(draft.location(.nan, .infinity) == CGPoint(x: 180, y: 120), "Nonfinite point")
        try expect(plain.x == nil && plain.y == nil, "Typed name acquired a location")
        let edit = NameEditor("  Pilaf  ", pin: pin, others: [plain])
        guard let saved = edit.saved else { throw Failure("Valid name rejected") }
        try expect(edit.dismissed && saved.id == pin.id && saved.name == "Pilaf" && saved.x == pin.x && saved.y == pin.y, "Edit identity")
        draft.save(saved)
        draft.save(plain)
        draft.remove(saved)
        try expect(draft.working == [plain], "Remove")
        draft.undo()
        try expect(draft.working == [saved, plain], "Undo remove")
        draft.undo()
        draft.undo()
        try expect(draft.working == [pin], "Undo add and edit")
        draft.save(plain)
        draft.cancel()
        try expect(draft.dismissed && draft.pins == [pin] && draft.applied.isEmpty, "Cancel leaked changes")
        let personal = PinSession(nil)
        personal.save(pin)
        personal.save(plain)
        personal.done()
        try expect(personal.pins == [pin, plain] && personal.applied == [[pin, plain]], "Done lost names")
        let clearing = PinSession(nil, [pin])
        clearing.remove(pin)
        clearing.done()
        try expect(clearing.pins.isEmpty && clearing.applied == [[]], "Final deletion not applied")
        for raw in ["  ", "\u{200B}", "\u{2800}", " rIce ", String(repeating: "a", count: 121), "a"+String(repeating: "\u{301}", count: 480)] {
            let rejected = NameEditor(raw, others: [pin])
            try expect(!rejected.dismissed && rejected.saved == nil && rejected.error != nil && rejected.errorFocused, "Bad or duplicate name accepted")
        }
        let limit = PinSession(nil)
        for i in 0..<21 { limit.save(MealPin(name: "QA \(i)")) }
        try expect(limit.working.count == 20 && limit.undoStack.count == 20, "Pin limit")
        let lastPhoto = PinSession(nil)
        lastPhoto.otherPins = (0..<19).map { MealPin(name: "Other \($0)") }
        lastPhoto.save(plain)
        lastPhoto.save(pin)
        try expect(lastPhoto.working == [plain], "Multi-photo cap")
        lastPhoto.remove(plain)
        lastPhoto.save(pin)
        try expect(lastPhoto.working == [pin], "Reuse freed spot")
        let another = PinSession(nil, [plain])
        another.otherPins = [pin]
        let duplicate = another.edit(MealPin(name: ""), as: "  rICE ")
        try expect(duplicate.saved == nil && duplicate.errorFocused, "Duplicate across photos")
        try expect(another.edit(plain, as: "rice").saved == nil, "Rename duplicated a food from another photo")
        try expect(another.edit(plain, as: plain.name).saved == plain, "Unchanged name rejected on edit")
        try expect(another.edit(plain, as: "Fried rice").saved?.name == "Fried rice", "Distinct item rejected")
        let all = review([
            PhotoStub(role: .food, isBundledSample: false, pins: personal.pins),
            PhotoStub(role: .food, isBundledSample: true, pins: MealPin.illustration("breakfast")),
            PhotoStub(role: .label, isBundledSample: false, pins: [MealPin(name: "Excluded")]),
            PhotoStub(role: .food, isBundledSample: false, pins: [MealPin(name:"rIce"), MealPin(name: "Tofu")])
        ], typedName: "  Naan ")
        try expect(all.userFoods.map(\.name) == ["Naan", "Rice", "ডাল", "Tofu"], "Photo-to-review filter, order or duplicate")
        try expect(all.corrections.isEmpty && all.referenceCorrections.isEmpty && all.dismissed.isEmpty, "Name mutated automatic clues")
        for food in all.userFoods {
            try expect(Set(Mirror(reflecting: food).children.compactMap { $0.label }) == ["id", "name"], "Amount or location crossed name boundary")
        }
        var amount = CheckedAmountDraft(name: pin.name, source: .label, sourceDetail: "", basis: .finalAmount(grams: 8))
        try expect(!amount.isConfirmed && (try? amount.checkedItem()) == nil, "Unconfirmed name created an amount")
        try expect((try? amount.confirm()) == nil && !amount.isConfirmed, "Source missing but accepted")
        amount.update(name: pin.name, source: .label, sourceDetail: "QA label", basis: .finalAmount(grams: 8))
        try amount.confirm()
        let checked = try amount.checkedItem()
        try expect(checked.carbohydrateGrams == 8 && checked.name == pin.name, "Confirmed item")
        amount.update(name: saved.name, source: .label, sourceDetail: "QA label", basis: .finalAmount(grams: 8))
        try expect(!amount.isConfirmed && (try? amount.checkedItem()) == nil, "Changing the name retained confirmation")
    }

    static func main() {
        do {
            try checkPractice()
            print("PASS PracticeProgress, opt-in persistence, serving examples (\(checks) checks)")
            let beforeSamples = checks
            try checkSamples()
            print("PASS prepared pins and undo (\(checks - beforeSamples) checks)")
            let beforeNames = checks
            try checkNames()
            print("PASS personal draft, name-only transfer and safety (\(checks - beforeNames) checks)")
            print("PASS \(checks) host checks")
        } catch {
            print("FAIL after \(checks) successful checks: \(error)")
            exit(1)
        }
    }
}
