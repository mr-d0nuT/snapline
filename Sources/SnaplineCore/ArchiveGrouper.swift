import Foundation

/// Archive grouping modes — extends traditional Day/Week/Month with Tag grouping.
public enum ArchiveGrouping: String, CaseIterable, Sendable {
    case day
    case week
    case month
    case tag
}

public struct ArchiveBucket: Identifiable, Equatable, Sendable {
    public let id: String
    public let title: String
    public let sortDate: Date
    public let items: [SnapItem]

    public init(id: String, title: String, sortDate: Date, items: [SnapItem]) {
        self.id = id
        self.title = title
        self.sortDate = sortDate
        self.items = items
    }
}

public enum ArchiveGrouper {
    public static func group(
        items: [SnapItem],
        by grouping: ArchiveGrouping,
        tags: [TagCategory] = [],
        calendar: Calendar = .current,
        locale: Locale = .current
    ) -> [ArchiveBucket] {
        let archived = items.filter { $0.isArchived && $0.archivedAt != nil }
        guard !archived.isEmpty else { return [] }

        if grouping == .tag {
            let tagLookup = Dictionary(uniqueKeysWithValues: tags.map { ($0.id, $0) })
            var grouped: [UUID?: [SnapItem]] = [:]
            for item in archived {
                grouped[item.tagID, default: []].append(item)
            }
            return grouped.map { key, list in
                let sorted = list.sorted { ($0.archivedAt ?? .distantPast) > ($1.archivedAt ?? .distantPast) }
                let newest = sorted.first?.archivedAt ?? .distantPast
                if let key, let tag = tagLookup[key] {
                    return ArchiveBucket(id: "tag-\(key.uuidString)", title: tag.name, sortDate: newest, items: sorted)
                }
                return ArchiveBucket(id: "tag-none", title: "Untagged", sortDate: newest, items: sorted)
            }
            .sorted { $0.sortDate > $1.sortDate }
        }

        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.calendar = calendar

        var byStart: [Date: [SnapItem]] = [:]
        for item in archived {
            guard let date = item.archivedAt else { continue }
            let start: Date
            switch grouping {
            case .day:
                start = calendar.startOfDay(for: date)
            case .week:
                start = calendar.dateInterval(of: .weekOfYear, for: date)?.start ?? calendar.startOfDay(for: date)
            case .month:
                start = calendar.dateInterval(of: .month, for: date)?.start ?? calendar.startOfDay(for: date)
            case .tag:
                start = calendar.startOfDay(for: date)
            }
            byStart[start, default: []].append(item)
        }

        return byStart.map { start, list in
            let sorted = list.sorted { ($0.archivedAt ?? .distantPast) > ($1.archivedAt ?? .distantPast) }
            let title: String
            switch grouping {
            case .day:
                formatter.dateStyle = .medium
                formatter.timeStyle = .none
                title = formatter.string(from: start)
            case .week:
                formatter.dateFormat = "'Week of' MMM d"
                title = formatter.string(from: start)
            case .month:
                formatter.dateFormat = "MMMM yyyy"
                title = formatter.string(from: start)
            case .tag:
                title = ""
            }
            return ArchiveBucket(id: "\(grouping.rawValue)-\(Int(start.timeIntervalSince1970))",
                                 title: title,
                                 sortDate: start,
                                 items: sorted)
        }
        .sorted { $0.sortDate > $1.sortDate }
    }
}
