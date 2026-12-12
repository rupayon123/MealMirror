import Foundation

public enum CheckedAmountSource: String, Codable, Hashable, Sendable {
    case label, trustedReference, userChecked
}

public enum CheckedAmountBasis: Codable, Hashable, Sendable {
    case sameServing(carbohydrateGrams: Decimal, servingDescription: String, consumedServings: Decimal)
    case finalAmount(grams: Decimal)
}

public enum CheckedAmountError: Error, Equatable {
    case invalidName, missingSource, invalidBasis, invalidNumber
    case amountOutOfBounds, unconfirmed, inconsistentStoredAmount, duplicateItem
}

public enum ServingDecimalParser {
    public static func parse(_ text: String, locale: Locale) -> Decimal? {
        let input = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let separator = locale.decimalSeparator ?? "."
        guard !input.isEmpty, input.count <= 24 else { return nil }
        var normalized = "", fractional = 0, sawSeparator = false, digits = 0
        for character in input {
            if String(character) == separator {
                guard !sawSeparator, digits > 0 else { return nil }
                sawSeparator = true
                normalized.append(".")
            } else {
                guard character.unicodeScalars.count == 1,
                      let scalar = character.unicodeScalars.first,
                      scalar.properties.generalCategory == .decimalNumber,
                      let digit = character.wholeNumberValue, (0...9).contains(digit) else { return nil }
                normalized.append(String(digit)); digits += 1
                if sawSeparator { fractional += 1; if fractional > 3 { return nil } }
            }
        }
        guard digits > 0, !sawSeparator || fractional > 0 else { return nil }
        return Decimal(string: normalized, locale: Locale(identifier: "en_US_POSIX"))
    }
}

public enum CheckedAmountText {
    /// Joiners and combining marks may accompany a visible base in any script.
    public static func hasVisibleContent(_ text: String) -> Bool {
        text.unicodeScalars.contains { scalar in
            let properties = scalar.properties
            guard !properties.isDefaultIgnorableCodePoint, scalar.value != 0x2800 else { return false }
            switch properties.generalCategory {
            case .control, .format, .unassigned, .spaceSeparator, .lineSeparator, .paragraphSeparator,
                 .nonspacingMark, .enclosingMark, .spacingMark:
                return false
            default:
                return true
            }
        }
    }
}

public struct CheckedMealItem: Identifiable, Codable, Hashable, Sendable {
    public let id: UUID
    public let name: String
    public let source: CheckedAmountSource
    public let sourceDetail: String
    public let basis: CheckedAmountBasis
    public let carbohydrateGrams: Decimal

    fileprivate init(id: UUID, name: String, source: CheckedAmountSource, sourceDetail: String, basis: CheckedAmountBasis) throws {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let detail = sourceDetail.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty, name.count <= 120 else { throw CheckedAmountError.invalidName }
        guard !detail.isEmpty, detail.count <= 240 else { throw CheckedAmountError.missingSource }
        self.id = id; self.name = name; self.source = source; self.sourceDetail = detail; self.basis = basis
        carbohydrateGrams = try Self.storedAmount(basis)
    }

    /// Previous versions allowed invisible text. Keep its original value readable in History.
    public var missingEvidence: CheckedAmountError? {
        if !CheckedAmountText.hasVisibleContent(name) { return .invalidName }
        if !CheckedAmountText.hasVisibleContent(sourceDetail) { return .missingSource }
        return Self.hasVisibleServingDescription(basis) ? nil : .invalidBasis
    }

    private static func hasVisibleServingDescription(_ basis: CheckedAmountBasis) -> Bool {
        if case let .sameServing(_, description, _) = basis {
            return CheckedAmountText.hasVisibleContent(description)
        }
        return true
    }

    private static func valid(_ value: Decimal, max: Decimal) -> Bool {
        !value.isNaN && value >= 0 && value <= max
    }

    public static func calculate(_ basis: CheckedAmountBasis) throws -> Decimal {
        guard hasVisibleServingDescription(basis) else { throw CheckedAmountError.invalidBasis }
        return try storedAmount(basis)
    }

    private static func storedAmount(_ basis: CheckedAmountBasis) throws -> Decimal {
        switch basis {
        case let .finalAmount(grams):
            guard valid(grams, max: 500) else { throw CheckedAmountError.amountOutOfBounds }
            return grams
        case let .sameServing(grams, description, count):
            guard !description.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
                  description.count <= 120 else { throw CheckedAmountError.invalidBasis }
            guard valid(grams, max: 500), valid(count, max: 100), count > 0 else {
                throw CheckedAmountError.invalidNumber
            }
            var grams = grams, count = count, total = Decimal()
            guard NSDecimalMultiply(&total, &grams, &count, .plain) == .noError,
                  valid(total, max: 500) else { throw CheckedAmountError.amountOutOfBounds }
            return total
        }
    }

    private enum CodingKeys: String, CodingKey { case id, name, source, sourceDetail, basis, carbohydrateGrams }
    public init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        try self.init(id: c.decode(UUID.self, forKey: .id), name: c.decode(String.self, forKey: .name),
                      source: c.decode(CheckedAmountSource.self, forKey: .source),
                      sourceDetail: c.decode(String.self, forKey: .sourceDetail), basis: c.decode(CheckedAmountBasis.self, forKey: .basis))
        guard try c.decode(Decimal.self, forKey: .carbohydrateGrams) == carbohydrateGrams else {
            throw CheckedAmountError.inconsistentStoredAmount
        }
    }
}

public struct CheckedAmountDraft: Sendable {
    public private(set) var name: String
    public private(set) var source: CheckedAmountSource
    public private(set) var sourceDetail: String
    public private(set) var basis: CheckedAmountBasis
    private let id: UUID
    private var confirmation: CheckedMealItem?
    public var isConfirmed: Bool { confirmation != nil }

    public init(name: String, source: CheckedAmountSource, sourceDetail: String, basis: CheckedAmountBasis) {
        id = UUID(); self.name = name; self.source = source; self.sourceDetail = sourceDetail; self.basis = basis
    }
    public mutating func update(name: String, source: CheckedAmountSource, sourceDetail: String, basis: CheckedAmountBasis) {
        confirmation = nil
        self.name = name; self.source = source; self.sourceDetail = sourceDetail; self.basis = basis
    }
    public mutating func confirm() throws {
        confirmation = nil
        let item = try CheckedMealItem(id: id, name: name, source: source, sourceDetail: sourceDetail, basis: basis)
        if let issue = item.missingEvidence { throw issue }
        confirmation = item
    }
    public func checkedItem() throws -> CheckedMealItem {
        guard let confirmation else { throw CheckedAmountError.unconfirmed }
        return confirmation
    }
}

/// Regional formatting and strict parsing for a checked amount.
public struct CheckedAmountNumberFormat: Sendable {
    private let locale: Locale

    public init(locale: Locale = .current) {
        self.locale = locale
    }

    public func parse(_ text: String) -> Decimal? {
        ServingDecimalParser.parse(text, locale: locale)
    }

    public func string(_ amount: Decimal) -> String {
        let formatter = NumberFormatter()
        formatter.locale = locale
        formatter.numberStyle = .decimal
        formatter.usesGroupingSeparator = false
        formatter.maximumFractionDigits = 38
        let number = NSDecimalNumber(decimal: amount)
        return formatter.string(from: number)
            ?? number.stringValue.replacingOccurrences(of: ".", with: locale.decimalSeparator ?? ".")
    }
}
