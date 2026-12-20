import Foundation

/// Unified item categories supported across Snapline's desktop shelf,
/// workspace list, archive, and 3D Done Spike.
public enum SnapKind: String, Codable, CaseIterable, Sendable {
    case screenshot
    case recording
    case image
    case note
    case code
    case webPage
    case meeting
    case document
    case appWindow
    case idea
    case reminder
    case secret
}

/// Lifecycle state of an item. Ephemeral secrets stay in memory only.
public enum SnapState: String, Codable, CaseIterable, Sendable {
    case active
    case archived
}

/// Where clicking an item returns the user.
public enum SourceTarget: Codable, Equatable, Sendable {
    case none
    case file(path: String)
    case web(url: String)
    case appWindow(bundleID: String, appName: String, resumeURL: String?)
    case document(path: String, bundleID: String?)
}

/// Free spatial placement on the desktop clothesline.
public struct SpatialLayout: Codable, Equatable, Sendable {
    /// Normalized horizontal position in `0.04...0.96`.
    public var x: Double
    /// Monotonically increasing stacking order; highest renders on top.
    public var zOrder: Int
    /// Subtle resting rotation in degrees.
    public var tilt: Double

    public init(x: Double = 0.5, zOrder: Int = 0, tilt: Double = 0) {
        self.x = min(max(x, 0.04), 0.96)
        self.zOrder = zOrder
        self.tilt = min(max(tilt, -6), 6)
    }
}

/// 3D placement of an archived receipt slip on the SceneKit Done Spike.
public struct SpikePlacement: Codable, Equatable, Sendable {
    public var attached: Bool
    public var x: Double
    public var y: Double
    public var z: Double
    public var scale: Double

    public static let xBounds: ClosedRange<Double> = -0.95...0.95
    public static let yBounds: ClosedRange<Double> = 0.72...3.05
    public static let zBounds: ClosedRange<Double> = -0.38...0.38
    public static let scaleBounds: ClosedRange<Double> = 0.60...1.50

    public init(attached: Bool = true, x: Double = 0, y: Double = 1.25, z: Double = 0, scale: Double = 1.0) {
        self.attached = attached
        self.x = Self.clamp(x, to: Self.xBounds)
        self.y = Self.clamp(y, to: Self.yBounds)
        self.z = Self.clamp(z, to: Self.zBounds)
        self.scale = Self.clamp(scale, to: Self.scaleBounds)
    }

    public mutating func clamp() {
        x = Self.clamp(x, to: Self.xBounds)
        y = Self.clamp(y, to: Self.yBounds)
        z = Self.clamp(z, to: Self.zBounds)
        scale = Self.clamp(scale, to: Self.scaleBounds)
    }

    private static func clamp(_ value: Double, to range: ClosedRange<Double>) -> Double {
        min(max(value, range.lowerBound), range.upperBound)
    }
}

/// Optional scheduled reminder metadata.
public struct ReminderInfo: Codable, Equatable, Sendable {
    public var fireAt: Date
    public var completed: Bool

    public init(fireAt: Date, completed: Bool = false) {
        self.fireAt = fireAt
        self.completed = completed
    }
}

/// User-defined color-coded tag/category.
public struct TagCategory: Codable, Identifiable, Equatable, Sendable {
    public let id: UUID
    public var name: String
    /// 24-bit RGB hex (e.g. `0x0EA5E9`).
    public var colorHex: UInt32

    public init(id: UUID = UUID(), name: String, colorHex: UInt32) {
        self.id = id
        self.name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        self.colorHex = colorHex & 0xFFFFFF
    }
}

/// A single unified record for everything Snapline hangs, searches, archives,
/// and restores — screenshots, clipboard snippets, web pages, files, app
/// windows, ideas, and reminders share one cohesive schema.
public struct SnapItem: Codable, Identifiable, Equatable, Sendable {
    public let id: UUID
    public var title: String
    public var body: String
    public var kind: SnapKind
    public var state: SnapState
    public var pinned: Bool
    public var source: SourceTarget
    /// Filename inside the app's Previews directory (relative, portable).
    public var previewFilename: String?
    /// Full OCR text indexed on-device from screenshots, images, or PDFs.
    public var ocrText: String
    /// Deduplication token for external capture sources (e.g. browser inbox).
    public var externalID: String?
    public var tagID: UUID?
    public var reminder: ReminderInfo?
    public var layout: SpatialLayout
    public var spike: SpikePlacement
    public var createdAt: Date
    public var updatedAt: Date
    public var archivedAt: Date?

    public init(
        id: UUID = UUID(),
        title: String,
        body: String = "",
        kind: SnapKind,
        state: SnapState = .active,
        pinned: Bool = false,
        source: SourceTarget = .none,
        previewFilename: String? = nil,
        ocrText: String = "",
        externalID: String? = nil,
        tagID: UUID? = nil,
        reminder: ReminderInfo? = nil,
        layout: SpatialLayout = SpatialLayout(),
        spike: SpikePlacement = SpikePlacement(),
        createdAt: Date = Date(),
        updatedAt: Date = Date(),
        archivedAt: Date? = nil
    ) {
        self.id = id
        self.title = title
        self.body = body
        self.kind = kind
        self.state = state
        self.pinned = pinned
        self.source = source
        self.previewFilename = previewFilename
        self.ocrText = ocrText
        self.externalID = externalID
        self.tagID = tagID
        self.reminder = reminder
        self.layout = layout
        self.spike = spike
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.archivedAt = archivedAt
    }

    public var isArchived: Bool { state == .archived }
    public var isOnSpike: Bool { isArchived && spike.attached }

    public var webURLString: String? {
        switch source {
        case .web(let url): return url
        case .appWindow(_, _, let resumeURL): return resumeURL
        default: return nil
        }
    }

    public var meetingPlatform: MeetingPlatform? {
        URLSanitizer.detectMeeting(webURLString)
    }

    public var displayDomain: String? {
        guard let raw = webURLString, let host = URLSanitizer.parseWebURL(raw)?.host else { return nil }
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }

    public var fileURL: URL? {
        switch source {
        case .file(let path), .document(let path, _):
            return URL(fileURLWithPath: path)
        default:
            return nil
        }
    }
}

/// Errors surfaced cleanly by SnaplineCore repositories and validators.
public enum SnapError: LocalizedError, Equatable, Sendable {
    case emptyTitle
    case emptyTagName
    case duplicateTagName(String)
    case invalidURL(String)
    case itemNotFound(UUID)
    case corruptedStore(String)

    public var errorDescription: String? {
        switch self {
        case .emptyTitle: return "Title cannot be empty."
        case .emptyTagName: return "Tag name cannot be empty."
        case .duplicateTagName(let name): return "A tag named “\(name)” already exists."
        case .invalidURL(let value): return "Invalid URL: \(value)"
        case .itemNotFound: return "The item no longer exists."
        case .corruptedStore(let detail): return "Stored data could not be read: \(detail)"
        }
    }
}
