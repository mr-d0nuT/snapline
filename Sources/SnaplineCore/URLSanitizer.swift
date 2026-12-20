import Foundation

/// Video-conferencing platforms recognized automatically for one-click joining.
public enum MeetingPlatform: String, Codable, CaseIterable, Sendable {
    case zoom
    case googleMeet
    case microsoftTeams
    case webex
    case tencentMeeting
    case feishu
    case lark

    public var displayName: String {
        switch self {
        case .zoom: return "Zoom"
        case .googleMeet: return "Google Meet"
        case .microsoftTeams: return "Microsoft Teams"
        case .webex: return "Webex"
        case .tencentMeeting: return "Tencent Meeting"
        case .feishu: return "Feishu"
        case .lark: return "Lark"
        }
    }
}

/// Strict URL normalization and meeting-link classification.
public enum URLSanitizer {
    /// Accepts only safe `http` / `https` URLs with a non-empty host,
    /// no embedded whitespace, and no user/password credentials.
    public static func parseWebURL(_ raw: String?) -> URL? {
        guard var candidate = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              !candidate.isEmpty,
              !candidate.contains(where: \.isWhitespace) else {
            return nil
        }
        if candidate.lowercased().hasPrefix("www.") {
            candidate = "https://" + candidate
        }
        guard let components = URLComponents(string: candidate),
              let scheme = components.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = components.host, !host.isEmpty,
              components.user == nil,
              components.password == nil,
              let url = components.url else {
            return nil
        }
        return url
    }

    /// Permits validated web URLs as well as safe `obsidian://open?...` deep links.
    public static func parseResumeURL(_ raw: String?) -> URL? {
        if let web = parseWebURL(raw) { return web }
        guard let candidate = raw?.trimmingCharacters(in: .whitespacesAndNewlines),
              !candidate.contains(where: \.isWhitespace),
              let components = URLComponents(string: candidate),
              components.scheme?.lowercased() == "obsidian",
              components.host?.lowercased() == "open",
              let query = components.query, !query.isEmpty else {
            return nil
        }
        return components.url
    }

    /// Classifies recognized online meeting URLs across seven major platforms.
    public static func detectMeeting(_ raw: String?) -> MeetingPlatform? {
        guard let url = parseWebURL(raw) else { return nil }
        return detectMeeting(url)
    }

    public static func detectMeeting(_ url: URL) -> MeetingPlatform? {
        guard let host = url.host?.lowercased() else { return nil }
        let path = url.path.lowercased()
        guard !path.isEmpty, path != "/" else { return nil }

        if hostMatches(host, "zoom.us") || hostMatches(host, "zoom.com") || hostMatches(host, "zoomgov.com") {
            let markers = ["/j/", "/s/", "/w/", "/my/", "/wc/join/"]
            return markers.contains(where: path.contains) ? .zoom : nil
        }
        if hostMatches(host, "meet.google.com") {
            let code = path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            return code.contains("-") && code.count >= 9 ? .googleMeet : nil
        }
        if hostMatches(host, "teams.microsoft.com") || hostMatches(host, "teams.live.com") {
            return path.contains("/meetup-join/") || path.contains("/meet/") ? .microsoftTeams : nil
        }
        if hostMatches(host, "webex.com") {
            return path.contains("/meet/") || path.contains("/join/") || path.contains("/wbxmjs/") ? .webex : nil
        }
        if hostMatches(host, "meeting.tencent.com") || hostMatches(host, "voovmeeting.com") {
            return .tencentMeeting
        }
        if hostMatches(host, "vc.feishu.cn") || hostMatches(host, "meetings.feishu.cn") {
            return .feishu
        }
        if hostMatches(host, "vc.larksuite.com") || hostMatches(host, "meetings.larksuite.com") {
            return .lark
        }
        return nil
    }

    private static func hostMatches(_ host: String, _ domain: String) -> Bool {
        host == domain || host.hasSuffix("." + domain)
    }
}
