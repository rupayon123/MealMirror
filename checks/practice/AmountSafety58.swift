import Foundation

// Run on macOS with bash checks/practice/run.sh from the repository root.
// Tests model values and decoding. Device UI behavior needs separate tests.

@main
struct AmountSafety58 {
    private struct Failure: Error, CustomStringConvertible {
        let description: String
    }

    private static func check(_ condition: Bool, _ message: String) throws {
        guard condition else { throw Failure(description: message) }
    }

    private static func expectAmountError(
        _ expected: CheckedAmountError,
        _ message: String,
        _ operation: () throws -> Void
    ) throws {
        do {
            try operation()
        } catch let error as CheckedAmountError where error == expected {
            return
        }
        throw Failure(description: message)
    }

    private static func namesStaySeparate() throws {
        let suggestions = PhotoNamePolicy.names(from: ["rice", "rice 37 g", "hot dog"], visibleFood: true)
        try check(suggestions == ["rice", "hot dog"], "Photo clue accepted numeric amount text")
        try check(PhotoNamePolicy.names(from: ["rice"], visibleFood: false).isEmpty,
                  "Ungrounded photo produced a name")

        var review = PhotoNameReview()
        review.correct("rice", to: "cooked rice")
        review.correctReference(id: "rice", original: "rice", to: "steamed rice")
        try review.addUserFood(" হাতের ভাত ")
        let annotation = review.userFoods[0]
        try check(annotation.name == "হাতের ভাত", "User annotation did not preserve the typed name")
        try check(review.displayName(for: "rice") == "cooked rice" &&
                  review.referenceCorrections["rice"] == "steamed rice",
                  "Model and reference name edits shared identity")

        // Even a copy of a name into amount entry needs independent evidence.
        var emptyEvidence = CheckedAmountDraft(name: annotation.name, source: .userChecked,
                                               sourceDetail: "", basis: .finalAmount(grams: .zero))
        try expectAmountError(.unconfirmed, "Name-only entry created an amount") {
            _ = try emptyEvidence.checkedItem()
        }
        try expectAmountError(.missingSource, "Name-only entry allowed a checked zero") {
            try emptyEvidence.confirm()
        }

        var amount = CheckedAmountDraft(name: annotation.name, source: .label,
                                        sourceDetail: "My package label", basis: .finalAmount(grams: 37))
        try amount.confirm()
        let checkedBefore = try amount.checkedItem()
        try review.updateUserFood(id: annotation.id, name: "Steamed rice")
        try check(review.userFoods.first?.id == annotation.id, "Editing a name replaced its identity")
        review.removeUserFood(id: annotation.id)
        try check(review.userFoods.isEmpty, "Removing a name left a duplicate")
        let checkedAfter = try amount.checkedItem()
        try check(checkedAfter == checkedBefore && checkedAfter.carbohydrateGrams == 37,
                  "Name-only edits changed a separately checked amount")
    }

    private static func editsRequireTheirOwnConfirmation() throws {
        var amount = CheckedAmountDraft(name: "Toast", source: .label,
                                        sourceDetail: "My package label", basis: .finalAmount(grams: 37))
        try amount.confirm()
        let original = try amount.checkedItem()
        amount.update(name: "Toast with seeds", source: .label,
                      sourceDetail: original.sourceDetail, basis: original.basis)
        try check(!amount.isConfirmed, "Editing only the amount item's name kept stale confirmation")
        try expectAmountError(.unconfirmed, "Stale checked amount escaped after renaming") {
            _ = try amount.checkedItem()
        }

        amount.update(name: "Toast with seeds", source: .trustedReference,
                      sourceDetail: "My checked reference", basis: .finalAmount(grams: 31))
        try amount.confirm()
        let rechecked = try amount.checkedItem()
        try check(rechecked.id == original.id && rechecked.name == "Toast with seeds" &&
                  rechecked.source == .trustedReference && rechecked.carbohydrateGrams == 31,
                  "Explicit amount revision failed to retain identity and update evidence")

        amount.update(name: rechecked.name, source: rechecked.source, sourceDetail: "\u{200B}",
                      basis: rechecked.basis)
        try expectAmountError(.missingSource, "Invisible source text was accepted") {
            try amount.confirm()
        }
        try expectAmountError(.unconfirmed, "Invalid source left a stale confirmation") {
            _ = try amount.checkedItem()
        }
    }

    private static func numbersAndStoredEvidenceStayConsistent() throws {
        let locale = Locale(identifier: "en_US")
        try check(ServingDecimalParser.parse("", locale: locale) == nil &&
                  ServingDecimalParser.parse("37 g", locale: locale) == nil &&
                  ServingDecimalParser.parse("0", locale: locale) == Decimal.zero,
                  "Blank or decorated text was confused with an explicit numeric amount")
        let half = Decimal(3) / Decimal(2)
        let basis = CheckedAmountBasis.sameServing(carbohydrateGrams: 24, servingDescription: "One marked serving",
                                                   consumedServings: half)
        let calculated = try CheckedMealItem.calculate(basis)
        try check(calculated == 36, "Serving calculation changed")

        var draft = CheckedAmountDraft(name: "Toast", source: .label, sourceDetail: "My package label", basis: basis)
        try draft.confirm()
        let checked = try draft.checkedItem()
        let encoded = try JSONEncoder().encode(checked)
        let decoded = try JSONDecoder().decode(CheckedMealItem.self, from: encoded)
        try check(decoded == checked, "Restored checked amount lost identity or evidence")

        guard var edited = try JSONSerialization.jsonObject(with: encoded) as? [String: Any] else {
            throw Failure(description: "Unexpected checked item JSON shape")
        }
        edited["carbohydrateGrams"] = 37
        let tampered = try JSONSerialization.data(withJSONObject: edited)
        try expectAmountError(.inconsistentStoredAmount, "Stored amount inconsistent with checked basis was accepted") {
            _ = try JSONDecoder().decode(CheckedMealItem.self, from: tampered)
        }
    }

    static func main() throws {
        try namesStaySeparate()
        try editsRequireTheirOwnConfirmation()
        try numbersAndStoredEvidenceStayConsistent()
        print("AmountSafety58 passed: name-only, confirmation invalidation and stored evidence")
    }
}
