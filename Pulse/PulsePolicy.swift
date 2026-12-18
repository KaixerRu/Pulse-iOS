import Foundation

enum PulsePolicy {
    private static let domain = "pulse-track.ru"
    static let home = URL(string: "https://\(domain)/?mobile=ios")!

    // Compare the authority as written too. URL.host can decode escaped hostnames.
    private static func webHost(_ url: URL) -> String? {
        guard let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http",
              let host = url.host?.lowercased(), !host.isEmpty,
              url.user == nil, url.password == nil else { return nil }
        if let port = url.port, !(1...65535).contains(port) { return nil }

        let raw = url.absoluteString
        let prefix = scheme + "://"
        guard raw.prefix(prefix.count).lowercased() == prefix else { return nil }
        let authority = raw.dropFirst(prefix.count).prefix { !"/?#".contains($0) }
        let expected = host + (url.port.map { ":\($0)" } ?? "")
        guard !authority.contains("%"), !authority.contains("\\"),
              authority.lowercased() == expected else { return nil }
        return host
    }

    static func isTrusted(_ url: URL?) -> Bool {
        guard let url else { return false }
        return webHost(url) == domain && url.scheme?.lowercased() == "https"
            && (url.port == nil || url.port == 443)
    }

    static func isExternal(_ url: URL?) -> Bool {
        guard let url, let host = webHost(url) else { return false }
        return host != domain && host != domain + "."
    }

    static func canDownload(_ url: URL?) -> Bool {
        if isTrusted(url) { return true }
        // Pulse generates blob URLs for PDF, calendar and portfolio exports.
        guard let url, url.scheme?.lowercased() == "blob",
              let inner = URL(string: String(url.absoluteString.dropFirst("blob:".count))),
              isTrusted(inner) else { return false }
        return inner.path.count > 1
    }

    static func filename(_ name: String) -> String {
        let path = name.replacingOccurrences(of: "\\", with: "/")
        let leaf = path.split(separator: "/", omittingEmptySubsequences: false).last ?? ""
        let safe = String(leaf).precomposedStringWithCanonicalMapping
            .replacingOccurrences(of: #"[^\p{L}\p{N}\p{Pd}_. ]"#, with: "_", options: .regularExpression)
            .trimmingCharacters(in: CharacterSet(charactersIn: " ."))
        guard !safe.isEmpty else { return "Pulse" }
        guard safe.utf8.count > 180 else { return safe }
        let ext = (safe as NSString).pathExtension
        return ext.isEmpty || ext.utf8.count > 32 ? "Pulse" : "Pulse.\(ext)"
    }
}
