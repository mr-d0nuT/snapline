import Foundation

/// Validation and framing constants for Snapline's Chrome Native Messaging host.
public enum BridgeProtocol {
    public static let hostName = "app.snapline.capture"
    public static let defaultExtensionID = "ahkgcekpbdbdkgmkfefnlpacglodpiji"
    public static let maxPayloadBytes = 16 * 1024 * 1024

    public static func manifestExecutableURL(in data: Data) -> URL? {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let path = object["path"] as? String else { return nil }
        return URL(fileURLWithPath: path)
    }

    public static func isValidManifest(
        _ data: Data,
        expectedExecutable: URL,
        extensionID: String = defaultExtensionID
    ) -> Bool {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              object["name"] as? String == hostName,
              object["type"] as? String == "stdio",
              let path = object["path"] as? String,
              let origins = object["allowed_origins"] as? [String],
              origins.contains("chrome-extension://\(extensionID)/") else {
            return false
        }
        let actual = URL(fileURLWithPath: path).standardizedFileURL.resolvingSymlinksInPath()
        let expected = expectedExecutable.standardizedFileURL.resolvingSymlinksInPath()
        return actual == expected && FileManager.default.isExecutableFile(atPath: expected.path)
    }
}
