import Foundation

/// The outcome of inspecting the photo, independent of description matches.
enum PhotoAnalysisFeedback: Equatable {
    case suggestions, noClues, unavailable

    static func resolve(photoAI: PhotoAIStatus, vision: VisionStatus) -> Self? {
        if case let .inspected(names, _, _) = photoAI {
            return names.isEmpty ? .noClues : .suggestions
        }
        switch vision {
        case let .inspected(labels):
            return labels.isEmpty ? .noClues : .suggestions
        case .unavailable:
            return .unavailable
        case .notRun:
            if case .unavailable = photoAI { return .unavailable }
            return nil
        }
    }
}
