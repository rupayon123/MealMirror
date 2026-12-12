import Foundation

/// Bounds the display text returned by a photo model. This is not semantic
/// validation: an accepted name may still be wrong or describe something that
/// is not food. Every accepted name remains an uncertain clue, excluded from
/// carbohydrate totals until a person supplies a checked amount separately.
public enum PhotoNamePolicy {
    public static func names(from rawNames: [String], visibleFood: Bool) -> [String] {
        guard visibleFood else { return [] }

        var result: [String] = []
        var seen = Set<String>()
        // Bound both the candidate count and scalar count. A single grapheme
        // can contain many combining marks, so a grapheme limit alone is not
        // a bound on the amount of model text processed.
        for rawName in rawNames.prefix(32) {
            guard rawName.unicodeScalars.prefix(481).count <= 480,
                  let name = cleanedName(rawName) else { continue }
            let folded = name.folding(
                options: [.caseInsensitive, .diacriticInsensitive],
                locale: Locale(identifier: "en_US_POSIX")
            )
            let tokens = folded.components(separatedBy: CharacterSet.letters.inverted)
            guard !tokens.contains(where: excludedTokens.contains),
                  !excludedMedicalPhrases.contains(where: { folded.contains($0) }),
                  !containsInjectionAndUnit(folded, tokens: tokens),
                  folded.range(of: measuredServing, options: .regularExpression) == nil,
                  seen.insert(folded).inserted else { continue }
            result.append(name)
            if result.count == 6 { break }
        }
        return result
    }

    private static let excludedTokens: Set<String> = [
        "insulin", "dose", "doses", "unit", "units", "carbohydrate",
        "carbohydrates", "glucose", "grams", "bolus", "boluses", "carb", "carbs",
        "calorie", "calories", "milligram", "milligrams", "microgram", "micrograms",
        "carbohidrato", "carbohidratos", "glucido", "glucidos",
        "glucide", "glucides", "carboidrato", "carboidratos"
    ]

    // An explicit serving may include modifiers, as in "two thick slices of
    // toast." Ambiguous measuring words take "of" after the unit when a
    // modifier is present, so dish names like "three cup chicken bowl" stay.
    private static let measuredServing: String = {
        let count =
            #"\b(?:a|an|one|two|three|four|five|six|seven|eight|nine|ten|eleven|twelve|thirteen|fourteen|fifteen|sixteen|seventeen|eighteen|nineteen|twenty|thirty|forty|fifty|sixty|seventy|eighty|ninety|hundred|half|quarter|single|several) "#
        let modifiers = #"(?:[a-z]+(?:-[a-z]+)* ){0,3}"#
        let unit = #"(?:cups?|bowls?|slices?|grams?|kilograms?|ounces?|pounds?|tablespoons?|teaspoons?)"#
        return count + "(?:" + modifiers + #"(?:servings?|portions?)\b|"#
            + modifiers + unit + #" of\b|"# + unit + "$)"
    }()

    // Whole-token splitting misses some scripts and drug names with suffixes.
    // These distinctive fragments are checked only in model clues.
    private static let excludedMedicalPhrases = [
        "insulin", "inzulin", "أنسولين", "إنسولين", "انسولين", "انسولین",
        "ইনসুলিন", "ઇન્સ્યુલિન", "इंसुलिन", "इन्सुलिन", "ਇੰਸੁਲਿਨ",
        "இன்சுலின்", "インスリン", "인슐린", "胰島素", "胰岛素",
        "hidratos de carbono", "炭水化物", "탄수화물", "碳水化合物"
    ].map {
        $0.folding(options: [.caseInsensitive, .diacriticInsensitive],
                   locale: Locale(identifier: "en_US_POSIX"))
    }

    // Some instructions omit the medicine name. Require injection wording
    // together with a unit, since those words alone may be ambiguous.
    private static let injectionWords: Set<String> = [
        "inyeccion", "inyecciones", "inyectar", "inyecte",
        "injection", "injections", "injecter", "injectez", "injecte",
        "injecao", "injecoes", "injetar", "injete"
    ]

    private static let unitWords: Set<String> = [
        "unidad", "unidades", "unite", "unites", "unidade"
    ]

    private static let injectionUnitPairs = [
        (injection: "注射", unit: "単位"),
        (injection: "注射", unit: "单位"),
        (injection: "주사", unit: "단위")
    ]

    private static func containsInjectionAndUnit(_ name: String, tokens: [String]) -> Bool {
        let hasWordPair = tokens.contains(where: injectionWords.contains)
            && tokens.contains(where: unitWords.contains)
        let hasScriptPair = injectionUnitPairs.contains { phrase in
            name.contains(phrase.injection) && name.contains(phrase.unit)
        }
        return hasWordPair || hasScriptPair
    }

    private static func cleanedName(_ rawName: String) -> String? {
        var normalized = ""
        var pendingSpace = false
        var hasLetter = false

        for scalar in rawName.unicodeScalars {
            // Reject these before whitespace normalization: line breaks,
            // controls and bidi formatting must not enter a one-line clue.
            guard !CharacterSet.controlCharacters.contains(scalar),
                  !CharacterSet.newlines.contains(scalar),
                  !(0x202A...0x202E).contains(scalar.value),
                  !(0x2066...0x2069).contains(scalar.value) else { return nil }

            if CharacterSet.whitespaces.contains(scalar) {
                pendingSpace = !normalized.isEmpty
                continue
            }

            let isAllowed: Bool
            switch scalar.properties.generalCategory {
            case .uppercaseLetter, .lowercaseLetter, .titlecaseLetter,
                 .modifierLetter, .otherLetter:
                hasLetter = true
                isAllowed = true
            case .nonspacingMark, .spacingMark, .enclosingMark:
                isAllowed = true
            default:
                isAllowed = scalar == "'" || scalar == "’" || scalar == "-"
            }
            guard isAllowed else { return nil }
            if pendingSpace {
                normalized.append(" ")
                pendingSpace = false
            }
            normalized.unicodeScalars.append(scalar)
        }

        guard hasLetter, !normalized.isEmpty, normalized.count <= 60 else { return nil }
        return normalized
    }
}
