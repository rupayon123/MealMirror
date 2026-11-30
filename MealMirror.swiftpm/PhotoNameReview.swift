import Foundation

/// A person-entered name, with no amount and no persistence representation.
struct UserFoodName: Identifiable, Equatable, Sendable {
    let id: UUID
    let name: String
    fileprivate init(id: UUID = UUID(), name: String) {
        self.id = id
        self.name = name
    }
}

enum UserFoodNameError: Error {
    case invalid, duplicate, full, missing
}

/// User edits for the active review, separate from model output and amounts.
/// Original names remain the lookup keys so a correction never becomes an AI claim.
struct PhotoNameReview: Equatable {
    static let maximumNameScalars = 480
    static let maximumUserFoods = 20
    private(set) var corrections: [String: String] = [:]
    private(set) var dismissed: Set<String> = []
    // Catalog/Vision clue IDs are a separate namespace from AI name text.
    private(set) var referenceCorrections: [String: String] = [:]
    private(set) var dismissedReferences: Set<String> = []
    private(set) var userFoods: [UserFoodName] = []

    mutating func addUserFood(_ raw: String) throws {
        guard let name = Self.validName(raw) else { throw UserFoodNameError.invalid }
        guard !hasUserFood(named: name) else { throw UserFoodNameError.duplicate }
        guard userFoods.count < Self.maximumUserFoods else { throw UserFoodNameError.full }
        userFoods.append(UserFoodName(name: name))
    }

    mutating func updateUserFood(id: UUID, name raw: String) throws {
        guard let index = userFoods.firstIndex(where: { $0.id == id }) else { throw UserFoodNameError.missing }
        guard let name = Self.validName(raw) else { throw UserFoodNameError.invalid }
        guard !hasUserFood(named: name, excluding: id) else { throw UserFoodNameError.duplicate }
        userFoods[index] = UserFoodName(id: id, name: name)
    }

    mutating func removeUserFood(id: UUID) {
        userFoods.removeAll { $0.id == id }
    }

    private func hasUserFood(named name: String, excluding id: UUID? = nil) -> Bool {
        let locale = Locale(identifier: "en_US_POSIX")
        let key = name.folding(options: .caseInsensitive, locale: locale)
        return userFoods.contains {
            $0.id != id && $0.name.folding(options: .caseInsensitive, locale: locale) == key
        }
    }

    func displayName(for original: String) -> String {
        corrections[original] ?? original
    }

    func isCorrected(_ original: String) -> Bool {
        corrections[original] != nil
    }

    static func validName(_ name: String) -> String? {
        // Bound raw work before trimming or grapheme counting: a single
        // displayed character may contain arbitrarily many combining marks.
        guard !exceedsScalarLimit(name) else { return nil }
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        return (1...120).contains(trimmed.count) ? trimmed : nil
    }

    static func exceedsScalarLimit(_ name: String) -> Bool {
        name.unicodeScalars.prefix(maximumNameScalars + 1).count > maximumNameScalars
    }

    mutating func correct(_ original: String, to name: String) {
        guard let name = Self.validName(name) else { return }
        if name == original {
            corrections.removeValue(forKey: original)
        } else {
            corrections[original] = name
        }
    }

    mutating func dismiss(_ original: String) {
        dismissed.insert(original)
    }

    mutating func restoreDismissed() {
        dismissed.removeAll()
    }

    mutating func correctReference(id: String, original: String, to raw: String) {
        guard let name = Self.validName(raw) else { return }
        if name == original {
            referenceCorrections.removeValue(forKey: id)
        } else {
            referenceCorrections[id] = name
        }
    }

    mutating func dismissReference(id: String) {
        dismissedReferences.insert(id)
    }

    mutating func restoreReferences() {
        dismissedReferences.removeAll()
    }
}
