import Foundation

/// Thresholds and frame-matching logic for dragging external app window
/// title bars onto Snapline's desktop shelf and restoring their position.
public enum WindowDragDetector {
    public struct Rect: Equatable, Sendable {
        public let x: Double
        public let y: Double
        public let width: Double
        public let height: Double

        public init(x: Double, y: Double, width: Double, height: Double) {
            self.x = x
            self.y = y
            self.width = width
            self.height = height
        }
    }

    public static let minTravelDistance: Double = 44.0
    public static let minDragDuration: TimeInterval = 0.28
    public static let minTargetDwell: TimeInterval = 0.22
    public static let maxFrameMatchScore: Double = 80.0

    public static func isDeliberateDrop(
        travelDistance: Double,
        duration: TimeInterval,
        dwellInTarget: TimeInterval,
        insideTarget: Bool
    ) -> Bool {
        insideTarget
            && travelDistance >= minTravelDistance
            && duration >= minDragDuration
            && dwellInTarget >= minTargetDwell
    }

    public static func bestMatchingWindowIndex(current: Rect, candidates: [Rect]) -> Int? {
        var bestIndex: Int?
        var bestScore = Double.greatestFiniteMagnitude
        for (index, candidate) in candidates.enumerated() {
            let score = hypot(candidate.x - current.x, candidate.y - current.y)
                + abs(candidate.width - current.width)
                + abs(candidate.height - current.height)
            if score < bestScore {
                bestScore = score
                bestIndex = index
            }
        }
        guard let bestIndex, bestScore <= maxFrameMatchScore else { return nil }
        return bestIndex
    }
}
