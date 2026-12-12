import Foundation
import MealCore

/// This manifest accompanies only a separately accepted, calibrated visual-name model.
struct DishModelContract: Decodable, Sendable {
    let version: Int
    let modelID: String
    let benchmarkSHA256: String
    let labels: [String]
    let thresholds: [Double]
    let minimumMargin: Double

    var isWellFormed: Bool {
        version == 1 &&
        (1...80).contains(modelID.count) &&
        modelID.utf8.allSatisfy { (48...57).contains($0) || (65...90).contains($0) || (97...122).contains($0) || $0 == 45 || $0 == 46 } &&
        benchmarkSHA256.utf8.count == 64 &&
        benchmarkSHA256.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) } &&
        (2...256).contains(labels.count) &&
        labels.count == thresholds.count &&
        labels.allSatisfy { label in
            !label.isEmpty && label.count <= 70 &&
            label == label.trimmingCharacters(in: .whitespacesAndNewlines) &&
            label.unicodeScalars.allSatisfy { !CharacterSet.controlCharacters.contains($0) }
        } &&
        Set(labels.map { $0.precomposedStringWithCanonicalMapping.lowercased() }).count == labels.count &&
        thresholds.allSatisfy { $0.isFinite && $0 > 0 && $0 < 1 } &&
        minimumMargin.isFinite && minimumMargin > 0 && minimumMargin < 1
    }

    /// All images show the same meal. Never let the first confident frame
    /// mask a competing name, or treat several angles as extra servings.
    /// This conservative rule must be evaluated with the release thresholds.
    func agreedNames(views: [[Double]]) -> [String] {
        guard (1...3).contains(views.count), isWellFormed,
              views.allSatisfy({ $0.count == labels.count && $0.allSatisfy(\.isFinite) }) else { return [] }
        let votes = views.compactMap { selectedName(logits: $0) }
        guard votes.count > views.count / 2, Set(votes).count == 1 else { return [] }
        return PhotoNamePolicy.names(from: votes, visibleFood: true)
    }

    /// Independent sigmoids allow dishes on mixed plates. Return a single reviewed
    /// thresholded name, or abstain if the leading possibilities are too close.
    func selectedName(logits: [Double]) -> String? {
        guard isWellFormed, logits.count == labels.count, logits.allSatisfy(\.isFinite) else { return nil }
        let confidence = logits.map { x -> Double in
            if x >= 0 { return 1 / (1 + exp(-x)) }
            let y = exp(x); return y / (1 + y)
        }
        let rank = confidence.indices.sorted { confidence[$0] > confidence[$1] }
        let top = rank[0]
        guard confidence[top] >= thresholds[top],
              confidence[top] - confidence[rank[1]] >= minimumMargin else { return nil }
        return labels[top]
    }
}
