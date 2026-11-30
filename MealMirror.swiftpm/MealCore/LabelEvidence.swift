import Foundation

/// Transient, untrusted text evidence. Deliberately not Codable or part of saved reviews.
public struct LabelTextRegion: Hashable, Sendable, Identifiable {
    public let id: String
    public let text: String
    /// Normalized image coordinates, origin at lower left. Axis-aligned bounds.
    public let x: Double, y: Double, width: Double, height: Double
    public init(id: String, text: String, x: Double, y: Double, width: Double, height: Double) {
        self.id = id; self.text = text; self.x = x; self.y = y; self.width = width; self.height = height
    }
}

public struct LabelTableCell: Hashable, Sendable {
    public let tableID: String
    public let rows: ClosedRange<Int>
    public let columns: ClosedRange<Int>
    public let region: LabelTextRegion
    public init(tableID: String, rows: ClosedRange<Int>, columns: ClosedRange<Int>, region: LabelTextRegion) {
        self.tableID = tableID; self.rows = rows; self.columns = columns; self.region = region
    }
}

public struct LabelEvidence: Hashable, Sendable {
    public enum Route: String, Hashable, Sendable { case spatialOCR, structuredDocuments, liveText }
    public let route: Route
    public let regions: [LabelTextRegion]
    public let tables: [LabelTableCell]
    public let isTruncated: Bool
    /// No numeric candidate has passed independent field/basis acceptance yet.
    public var requiresManualReview: Bool { true }
    public init(route: Route, regions: [LabelTextRegion], tables: [LabelTableCell] = [], isTruncated: Bool = false) {
        self.route = route; self.regions = regions; self.tables = tables; self.isTruncated = isTruncated
    }
}
