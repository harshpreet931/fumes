import Foundation
import CryptoKit

struct Window: Equatable, Sendable {
    var utilization: Double   // 0–100 (can exceed 100)
    var resetsAt: Date?
    var length: TimeInterval  // 5h or 7d

    /// The window rolled over since we fetched: the old number no longer applies.
    func hasReset(now: Date = .now) -> Bool { resetsAt.map { $0 <= now } ?? false }

    /// What to display right now. After a reset we know usage is ~0 until the next fetch.
    func current(now: Date = .now) -> Double { hasReset(now: now) ? 0 : utilization }

    /// Fraction of the window that has elapsed: "where steady pace would be".
    func elapsed(now: Date = .now) -> Double? {
        guard let resetsAt, !hasReset(now: now) else { return nil }
        return min(max(1 - resetsAt.timeIntervalSince(now) / length, 0), 1)
    }
}

/// A weekly cap on one model (Fable, Opus, Sonnet...), on top of the overall week.
struct ScopedLimit: Equatable, Sendable {
    var name: String          // "Fable"
    var window: Window
}

struct Usage: Equatable, Sendable {
    /// Rolling 5-hour window. nil on plans without one (Ultra).
    var session: Window?
    var weekly: Window
    /// Extra per-model weekly caps, in the order the API lists them.
    var scoped: [ScopedLimit] = []
    var fetchedAt: Date

    /// The window that leads the menu bar and the popover: the session when
    /// the plan has one, otherwise the week.
    var primary: Window { session ?? weekly }
}

enum UsageError: LocalizedError, Equatable {
    case noCredentials, expired, offline, http(Int), decode

    var errorDescription: String? {
        switch self {
        case .noCredentials: "Sign in to Claude Code to see your limits."
        case .expired: "Session expired. Open Claude Code once to renew it."
        case .offline: "Offline"
        case .http(429): "Rate limited, retrying soon"
        case .http(let c) where c >= 500: "Claude is having trouble (\(c))"
        case .http(let c): "Usage request failed (\(c))"
        case .decode: "Unexpected response from Claude"
        }
    }

    /// Errors where showing the last known numbers is still useful.
    var isTransient: Bool {
        switch self { case .offline, .http, .decode: true; default: false }
    }
}

enum UsageService {
    private static let endpoint = URL(string: "https://api.anthropic.com/api/oauth/usage")!

    private static let session: URLSession = {
        let c = URLSessionConfiguration.ephemeral
        c.timeoutIntervalForRequest = 15
        c.waitsForConnectivity = false
        c.urlCache = nil
        return URLSession(configuration: c)
    }()

    // MARK: Credentials: read-only. We never refresh Claude Code's token ourselves.

    private struct Creds: Decodable {
        struct OAuth: Decodable { let accessToken: String; let expiresAt: Double? }
        let claudeAiOauth: OAuth?
    }

    /// Token cached in memory until it expires, so we don't spawn `security` on every poll.
    nonisolated(unsafe) private static var cached: (token: String, expires: Date)?
    private static let lock = NSLock()

    static func token(fresh: Bool = false) throws -> String {
        lock.lock(); defer { lock.unlock() }
        if !fresh, let c = cached, c.expires.timeIntervalSinceNow > 60 { return c.token }
        let raw = keychainBlob() ?? fileBlob()
        guard let raw, let creds = try? JSONDecoder().decode(Creds.self, from: raw),
              let oauth = creds.claudeAiOauth else { cached = nil; throw UsageError.noCredentials }
        let exp = oauth.expiresAt.map { Date(timeIntervalSince1970: $0 / 1000) } ?? .now.addingTimeInterval(3600)
        guard exp > .now else { cached = nil; throw UsageError.expired }
        cached = (oauth.accessToken, exp)
        return oauth.accessToken
    }

    /// Claude Code suffixes the service with a hash when CLAUDE_CONFIG_DIR is set.
    private static var serviceName: String {
        guard let dir = ProcessInfo.processInfo.environment["CLAUDE_CONFIG_DIR"], !dir.isEmpty else {
            return "Claude Code-credentials"
        }
        let hex = SHA256.hash(data: Data(dir.utf8)).map { String(format: "%02x", $0) }.joined()
        return "Claude Code-credentials-" + hex.prefix(8)
    }

    /// Shell out to /usr/bin/security: it's already on the item's ACL, so no prompt.
    private static func keychainBlob() -> Data? {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/security")
        p.arguments = ["find-generic-password", "-s", serviceName, "-a", NSUserName(), "-w"]
        let out = Pipe()
        p.standardOutput = out
        p.standardError = FileHandle.nullDevice
        do { try p.run() } catch { return nil }
        let data = out.fileHandleForReading.readDataToEndOfFile()
        p.waitUntilExit()
        guard p.terminationStatus == 0, !data.isEmpty else { return nil }
        return data
    }

    private static func fileBlob() -> Data? {
        let base = ProcessInfo.processInfo.environment["CLAUDE_CONFIG_DIR"].map { URL(fileURLWithPath: $0) }
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude")
        return try? Data(contentsOf: base.appendingPathComponent(".credentials.json"))
    }

    // MARK: Fetch

    static func fetch() async throws -> Usage {
        do { return try await attempt(freshToken: false) }
        catch UsageError.expired {
            // Claude Code may have renewed the token since we cached it.
            return try await attempt(freshToken: true)
        }
    }

    private static func attempt(freshToken: Bool) async throws -> Usage {
        let token = try await Task.detached { try UsageService.token(fresh: freshToken) }.value
        var req = URLRequest(url: endpoint)
        req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        req.setValue("oauth-2025-04-20", forHTTPHeaderField: "anthropic-beta")
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        req.setValue("claude-code/2.1.0", forHTTPHeaderField: "User-Agent")

        let data: Data, resp: URLResponse
        do { (data, resp) = try await session.data(for: req) }
        catch is URLError { throw UsageError.offline }
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if code == 401 { throw UsageError.expired }
        guard code == 200 else { throw UsageError.http(code) }
        guard let usage = decode(data) else { throw UsageError.decode }
        return usage
    }

    // MARK: Decode
    // Hand-rolled over JSONSerialization so new or renamed keys never break us.
    // Shape seen Dec 2026: `five_hour`, `seven_day`, `seven_day_<x>` windows
    // ({utilization, resets_at, ...} or null), plus a `limits` array where
    // per-model weekly caps appear as {kind: "weekly_scoped", percent,
    // resets_at, scope: {model: {display_name}}}.

    private static let week: TimeInterval = 7 * 86400
    private static let fiveHours: TimeInterval = 5 * 3600

    /// `seven_day_*` keys that are not per-model caps (surfaces, internal codenames).
    private static let nonModelKeys: Set<String> = ["oauth_apps", "cowork", "omelette", "breakdown"]

    static func decode(_ data: Data, now: Date = .now) -> Usage? {
        guard let root = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else { return nil }
        let limits = (root["limits"] as? [[String: Any]]) ?? []

        func window(_ v: Any?, _ len: TimeInterval) -> Window? {
            guard let d = v as? [String: Any], let u = number(d["utilization"]) else { return nil }
            return Window(utilization: u, resetsAt: parseDate(d["resets_at"] as? String), length: len)
        }
        func limitWindow(_ l: [String: Any], _ len: TimeInterval) -> Window? {
            guard let p = number(l["percent"]) ?? number(l["percent_precise"]) else { return nil }
            return Window(utilization: p, resetsAt: parseDate(l["resets_at"] as? String), length: len)
        }

        let session = window(root["five_hour"], fiveHours)
            ?? limits.first { $0["kind"] as? String == "session" }.flatMap { limitWindow($0, fiveHours) }
        let weekly = window(root["seven_day"], week)
            ?? limits.first { $0["kind"] as? String == "weekly_all" }.flatMap { limitWindow($0, week) }
        guard session != nil || weekly != nil else { return nil }

        var scoped: [ScopedLimit] = []
        func add(_ name: String, _ w: Window) {
            guard !scoped.contains(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) else { return }
            scoped.append(ScopedLimit(name: name, window: w))
        }
        // 1. The `limits` array: this is where Fable shows up today.
        for l in limits where l["kind"] as? String == "weekly_scoped" {
            let scope = l["scope"] as? [String: Any]
            let name = ((scope?["model"] as? [String: Any])?["display_name"] as? String)
                ?? ((scope?["surface"] as? [String: Any])?["display_name"] as? String)
            if let name, !name.isEmpty, let w = limitWindow(l, week) { add(name, w) }
        }
        // 2. Legacy top-level `seven_day_<model>` windows (seven_day_opus, seven_day_sonnet, ...).
        for key in root.keys.sorted() where key.hasPrefix("seven_day_") {
            let suffix = String(key.dropFirst("seven_day_".count))
            guard !nonModelKeys.contains(suffix), let w = window(root[key], week) else { continue }
            // Same cap as a `limits` entry under a fuller name ("sonnet" vs "Sonnet 4.5"): skip.
            let name = displayName(suffix)
            let family = { (s: String) in s.split(separator: " ").first?.lowercased() }
            guard !scoped.contains(where: { family($0.name) == family(name) }) else { continue }
            add(name, w)
        }

        return Usage(session: session,
                     weekly: weekly ?? Window(utilization: 0, resetsAt: nil, length: week),
                     scoped: scoped, fetchedAt: now)
    }

    private static func number(_ v: Any?) -> Double? {
        // NSNumber bridges to Bool for 0/1, so check the CF type instead of `is Bool`.
        guard let n = v as? NSNumber, CFGetTypeID(n) != CFBooleanGetTypeID() else { return nil }
        return n.doubleValue
    }

    /// "opus" -> "Opus", "sonnet_4" -> "Sonnet 4".
    static func displayName(_ key: String) -> String {
        key.split(separator: "_").map { $0.prefix(1).uppercased() + $0.dropFirst() }.joined(separator: " ")
    }

    private static func parseDate(_ s: String?) -> Date? {
        guard let s else { return nil }
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = f.date(from: s) { return d }
        f.formatOptions = [.withInternetDateTime]
        return f.date(from: s)
    }
}
