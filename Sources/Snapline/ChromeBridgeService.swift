import Foundation
import SnaplineCore

/// Manages Chrome Native Messaging host installation, health checks,
/// and offline JSON inbox ingestion.
enum ChromeBridgeService {
    struct IncomingCapture: Decodable {
        let url: String
        let title: String?
        let screenshot: String?
    }

    static var chromeHostsDirectory: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/Google/Chrome/NativeMessagingHosts", isDirectory: true)
    }

    static var manifestURL: URL {
        chromeHostsDirectory.appendingPathComponent("\(BridgeProtocol.hostName).json")
    }

    static func hostExecutableURL(dataDirectory: URL) -> URL {
        dataDirectory.appendingPathComponent("BrowserBridge/snapline_host.py")
    }

    static func isInstalled(dataDirectory: URL) -> Bool {
        guard let data = try? Data(contentsOf: manifestURL) else { return false }
        return BridgeProtocol.isValidManifest(data, expectedExecutable: hostExecutableURL(dataDirectory: dataDirectory))
    }

    static func install(dataDirectory: URL) throws {
        guard let source = Bundle.main.resourceURL?.appendingPathComponent("NativeHost/snapline_host.py"),
              FileManager.default.fileExists(atPath: source.path) else {
            throw NSError(
                domain: BridgeProtocol.hostName,
                code: 1,
                userInfo: [NSLocalizedDescriptionKey: "Packaged snapline_host.py was not found. Build Snapline.app first."]
            )
        }
        let destination = hostExecutableURL(dataDirectory: dataDirectory)
        let fm = FileManager.default
        try fm.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(contentsOf: source).write(to: destination, options: .atomic)
        try fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: destination.path)

        try fm.createDirectory(at: chromeHostsDirectory, withIntermediateDirectories: true)
        let manifest: [String: Any] = [
            "name": BridgeProtocol.hostName,
            "description": "Snapline Chrome capture bridge",
            "path": destination.path,
            "type": "stdio",
            "allowed_origins": ["chrome-extension://\(BridgeProtocol.defaultExtensionID)/"]
        ]
        let payload = try JSONSerialization.data(withJSONObject: manifest, options: [.prettyPrinted, .sortedKeys])
        try payload.write(to: manifestURL, options: .atomic)
    }

    static func drainInbox(in inboxDirectory: URL) -> [(id: String, capture: IncomingCapture, pngData: Data?)] {
        let fm = FileManager.default
        guard let files = try? fm.contentsOfDirectory(at: inboxDirectory, includingPropertiesForKeys: [.fileSizeKey]) else {
            return []
        }
        var results: [(String, IncomingCapture, Data?)] = []
        for file in files where file.pathExtension == "json" {
            let size = (try? file.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0
            guard size > 0, size <= BridgeProtocol.maxPayloadBytes,
                  let data = try? Data(contentsOf: file),
                  let decoded = try? JSONDecoder().decode(IncomingCapture.self, from: data),
                  URLSanitizer.parseWebURL(decoded.url) != nil else {
                try? fm.moveItem(at: file, to: file.appendingPathExtension("invalid"))
                continue
            }
            let png = decoded.screenshot.flatMap { Data(base64Encoded: $0) }
            results.append((file.lastPathComponent, decoded, png))
            try? fm.removeItem(at: file)
        }
        return results
    }
}
