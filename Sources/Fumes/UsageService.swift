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

struct Usage: Equatable, Sendable {
    var session: Window
    var weekly: Window
    var weeklyOpus: Window?
    var fetchedAt: Date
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

    private struct RawWindow: Decodable { let utilization: Double?; let resets_at: String? }
    private struct Raw: Decodable {
        let five_hour: RawWindow?
        let seven_day: RawWindow?
        let seven_day_opus: RawWindow?
    }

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
        guard let raw = try? JSONDecoder().decode(Raw.self, from: data) else { throw UsageError.decode }

        func win(_ r: RawWindow?, _ len: TimeInterval) -> Window {
            Window(utilization: r?.utilization ?? 0, resetsAt: parseDate(r?.resets_at), length: len)
        }
        return Usage(
            session: win(raw.five_hour, 5 * 3600),
            weekly: win(raw.seven_day, 7 * 86400),
            weeklyOpus: raw.seven_day_opus?.utilization.map { _ in win(raw.seven_day_opus, 7 * 86400) },
            fetchedAt: .now
        )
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
