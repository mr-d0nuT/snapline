import Foundation

/// Defines the active workday window used to filter receipts on the 3D Done Spike.
/// Supports same-day shifts, overnight shifts (e.g. 15:00 → next day 06:00),
/// and 24-hour continuous mode (`00:00 → next day 00:00`).
public struct WorkSchedule: Codable, Equatable, Sendable {
    public var startMinute: Int
    public var endMinute: Int
    public var endsNextDay: Bool

    public init(startMinute: Int = 0, endMinute: Int = 0, endsNextDay: Bool? = nil) {
        let clampedStart = min(max(startMinute, 0), 1439)
        let clampedEnd = min(max(endMinute, 0), 1439)
        self.startMinute = clampedStart
        self.endMinute = clampedEnd
        self.endsNextDay = endsNextDay ?? (clampedEnd <= clampedStart)
    }

    /// Resolves the half-open `[start, end)` interval containing `instant`,
    /// or `nil` if `instant` falls inside the off-hours rest gap.
    public func activeInterval(containing instant: Date, calendar: Calendar = .current) -> DateInterval? {
        let today = calendar.startOfDay(for: instant)
        guard let yesterday = calendar.date(byAdding: .day, value: -1, to: today) else { return nil }

        for anchorDay in [today, yesterday] {
            guard let start = calendar.date(byAdding: .minute, value: startMinute, to: anchorDay),
                  let endDay = endsNextDay ? calendar.date(byAdding: .day, value: 1, to: anchorDay) : anchorDay,
                  let end = calendar.date(byAdding: .minute, value: endMinute, to: endDay),
                  end > start else {
                continue
            }
            if instant >= start && instant < end {
                return DateInterval(start: start, end: end)
            }
        }
        return nil
    }

    public func includes(_ timestamp: Date, forWorkdayContaining reference: Date, calendar: Calendar = .current) -> Bool {
        guard let interval = activeInterval(containing: reference, calendar: calendar) else { return false }
        return timestamp >= interval.start && timestamp < interval.end
    }

    public var formattedRange: String {
        let start = Self.format(minute: startMinute)
        let end = Self.format(minute: endMinute)
        return endsNextDay ? "\(start) → +\(end)" : "\(start) → \(end)"
    }

    public static func format(minute: Int) -> String {
        let clamped = min(max(minute, 0), 1439)
        return String(format: "%02d:%02d", clamped / 60, clamped % 60)
    }
}
