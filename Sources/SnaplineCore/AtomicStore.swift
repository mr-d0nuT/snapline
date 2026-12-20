import Foundation

/// Schema-versioned atomic JSON persistence with backup rotation (`.bak`)
/// and automatic quarantine on unreadable/corrupt payloads.
public final class AtomicStore<Payload: Codable & Sendable> {
    private struct Envelope: Codable {
        let schemaVersion: Int
        let savedAt: Date
        let payload: Payload
    }

    public let fileURL: URL
    public let backupURL: URL
    public let schemaVersion: Int

    private let encoder: JSONEncoder
    private let decoder: JSONDecoder

    public init(fileURL: URL, schemaVersion: Int = 1) {
        self.fileURL = fileURL
        self.backupURL = fileURL.appendingPathExtension("bak")
        self.schemaVersion = schemaVersion

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        self.encoder = encoder

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        self.decoder = decoder
    }

    public func load(defaultValue: Payload) throws -> Payload {
        let fm = FileManager.default
        guard fm.fileExists(atPath: fileURL.path) else {
            if fm.fileExists(atPath: backupURL.path), let recovered = try? decode(at: backupURL) {
                return recovered
            }
            return defaultValue
        }

        do {
            return try decode(at: fileURL)
        } catch {
            // Preserve the corrupt file untouched for inspection rather than overwriting it.
            throw SnapError.corruptedStore(error.localizedDescription)
        }
    }

    public func save(_ payload: Payload) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)

        let envelope = Envelope(schemaVersion: schemaVersion, savedAt: Date(), payload: payload)
        let data = try encoder.encode(envelope)

        // Rotate previous valid file into `.bak` before replacing atomically.
        if fm.fileExists(atPath: fileURL.path) {
            if fm.fileExists(atPath: backupURL.path) {
                try? fm.removeItem(at: backupURL)
            }
            try? fm.copyItem(at: fileURL, to: backupURL)
        }

        try data.write(to: fileURL, options: [.atomic])
    }

    /// Moves an unreadable file aside with a timestamped `.corrupt` suffix so the app can recover cleanly.
    @discardableResult
    public func quarantineCorruptFile() -> URL? {
        let fm = FileManager.default
        guard fm.fileExists(atPath: fileURL.path) else { return nil }
        let stamp = Int(Date().timeIntervalSince1970)
        let target = fileURL.appendingPathExtension("corrupt-\(stamp)")
        guard (try? fm.moveItem(at: fileURL, to: target)) != nil else { return nil }
        return target
    }

    private func decode(at url: URL) throws -> Payload {
        let data = try Data(contentsOf: url)
        let envelope = try decoder.decode(Envelope.self, from: data)
        return envelope.payload
    }
}
