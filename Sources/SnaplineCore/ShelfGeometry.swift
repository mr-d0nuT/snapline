import Foundation

/// Pure geometry calculations for Snapline's floating desktop shelf,
/// card aspect-ratio scaling, drop-target visibility, and vertical placement.
public enum ShelfGeometry {
    public struct CardSize: Equatable, Sendable {
        public let width: Double
        public let height: Double
    }

    public static func clampNormalized(_ value: Double, bounds: ClosedRange<Double> = 0...1) -> Double {
        min(max(value, bounds.lowerBound), bounds.upperBound)
    }

    /// Computes AppKit screen-space Y origin where `0` pins the shelf at the
    /// top of the visible frame and `1` rests it right above the Dock.
    public static func panelOriginY(
        visibleMinY: Double,
        visibleHeight: Double,
        panelHeight: Double,
        verticalPosition: Double
    ) -> Double {
        let travel = max(visibleHeight - panelHeight, 0)
        return visibleMinY + travel * (1.0 - clampNormalized(verticalPosition))
    }

    /// Drop target only shows when the shelf is open AND an external drag is active.
    public static func shouldShowDropTarget(shelfVisible: Bool, dragInProgress: Bool) -> Bool {
        shelfVisible && dragInProgress
    }

    /// Returns the subtle parabolic sag Y coordinate along the horizon line.
    public static func lineY(atX x: Double, totalWidth: Double, baseTop: Double = 14, maxSag: Double = 18) -> Double {
        guard totalWidth > 0 else { return baseTop }
        let t = clampNormalized(x / totalWidth)
        let sag = min(maxSag, totalWidth * 0.012)
        return baseTop + 4.0 * sag * t * (1.0 - t)
    }

    /// Scales a card preview to a balanced target area while preserving its
    /// natural aspect ratio within ergonomic min/max dimensions.
    public static func cardSize(forAspectWidth w: Double, height h: Double, compact: Bool) -> CardSize {
        let minW: Double = compact ? 132 : 152
        let maxW: Double = compact ? 236 : 292
        let minH: Double = compact ? 92 : 112
        let maxH: Double = compact ? 174 : 216
        let targetArea: Double = compact ? 19_500 : 32_000

        guard w > 0, h > 0 else {
            return CardSize(width: compact ? 176 : 212, height: compact ? 120 : 144)
        }
        let ratio = min(max(w / h, 0.55), 2.4)
        var width = sqrt(targetArea * ratio)
        var height = width / ratio

        if width > maxW { width = maxW; height = width / ratio }
        if height > maxH { height = maxH; width = height * ratio }
        if width < minW { width = minW; height = min(maxH, max(minH, width / ratio)) }
        if height < minH { height = minH; width = min(maxW, max(minW, height * ratio)) }

        return CardSize(width: width.rounded(), height: height.rounded())
    }

    /// Default evenly spread positions when adding a new card without an explicit drop point.
    public static func defaultPosition(index: Int, count: Int) -> Double {
        guard count > 1 else { return 0.5 }
        let span = count <= 3 ? 0.36 : 0.72
        let start = 0.5 - span / 2
        return start + span * (Double(index) / Double(count - 1))
    }
}
