import AppKit
import CoreServices
import Observation

/// Keeps the numbers fresh without hammering the endpoint:
/// - Claude Code activity (writes under ~/.claude/projects) → fetch a few seconds later
/// - popover open → fetch now, then every 30s while it stays open
/// - otherwise every 2 min (catches claude.ai / desktop usage), plus on wake
/// - never more than one request per 15s; 429s back off exponentially
@MainActor @Observable
final class UsageStore {
    private(set) var usage: Usage?
    private(set) var error: UsageError?
    private(set) var loading = false
    /// Spinner only shows for slow fetches, so fast ones don't flash.
    private(set) var showSpinner = false

    var popoverOpen = false {
        didSet {
            guard popoverOpen != oldValue else { return }
            if popoverOpen { refresh() } else { reschedule() }
        }
    }

    var isStale: Bool {
        guard let u = usage else { return true }
        return error != nil || Date.now.timeIntervalSince(u.fetchedAt) > 600
    }

    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var debounce: Timer?
    @ObservationIgnored private var backoffUntil: Date = .distantPast
    @ObservationIgnored private var backoff: TimeInterval = 0
    @ObservationIgnored private var lastAttempt: Date = .distantPast
    @ObservationIgnored private var watcher: ActivityWatcher?
    @ObservationIgnored private let demo: Bool

    private let minGap: TimeInterval = 15
    private var interval: TimeInterval { popoverOpen ? 30 : 120 }

    /// `FUMES_DEMO=1` (or any value) shows canned numbers; `FUMES_DEMO=ultra` and
    /// `FUMES_DEMO=fable` pick the variants in `demoUsage(_:)`.
    init(demo variant: String? = ProcessInfo.processInfo.environment["FUMES_DEMO"]) {
        self.demo = variant != nil
        if let variant { usage = Self.demoUsage(variant); return }

        watcher = ActivityWatcher { [weak self] in
            Task { @MainActor in self?.activity() }
        }
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.refresh(force: true) }
        }
        refresh(force: true)
    }

    /// Claude Code wrote something: usage likely moved. Throttle, don't debounce:
    /// during a long agent run events never stop, and we still want updates
    /// (at most one every 30s while busy, ~4s after the first write).
    private func activity() {
        guard debounce == nil else { return }
        let wait = max(4, 30 - Date.now.timeIntervalSince(lastAttempt))
        debounce = Timer.scheduledTimer(withTimeInterval: wait, repeats: false) { [weak self] _ in
            Task { @MainActor in
                self?.debounce = nil
                self?.refresh()
            }
        }
        debounce?.tolerance = 1
    }

    private func reschedule(after t: TimeInterval? = nil) {
        timer?.invalidate()
        let wait = max(t ?? interval, backoffUntil.timeIntervalSinceNow)
        timer = Timer.scheduledTimer(withTimeInterval: wait, repeats: false) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
        timer?.tolerance = popoverOpen ? 1 : 10
    }

    func refresh(force: Bool = false) {
        guard !demo, !loading, Date.now >= backoffUntil else { return }
        let since = Date.now.timeIntervalSince(lastAttempt)
        if since < minGap && !force {
            // Too soon: make sure a fetch still lands right after the gap.
            reschedule(after: minGap - since)
            return
        }
        lastAttempt = .now
        loading = true
        let spinnerTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            if self?.loading == true { self?.showSpinner = true }
        }
        Task {
            defer {
                spinnerTask.cancel()
                loading = false
                showSpinner = false
                reschedule()
            }
            do {
                let u = try await UsageService.fetch()
                if u != usage { usage = u } else { usage?.fetchedAt = u.fetchedAt }
                error = nil
                backoff = 0
            } catch let e as UsageError {
                error = e
                if case .http(429) = e {
                    backoff = min(max(backoff * 2, 60), 900)
                    backoffUntil = .now.addingTimeInterval(backoff)
                }
            } catch {
                self.error = .offline
            }
        }
    }

    static func demoUsage(_ variant: String) -> Usage {
        let week: TimeInterval = 7 * 86400
        let session = Window(utilization: 63, resetsAt: .now.addingTimeInterval(2 * 3600 + 14 * 60), length: 5 * 3600)
        switch variant.lowercased() {
        case "ultra":
            // No rolling 5-hour limit; the week leads and is running hot.
            return Usage(
                session: nil,
                weekly: Window(utilization: 72, resetsAt: .now.addingTimeInterval(3 * 86400 + 5 * 3600), length: week),
                scoped: [ScopedLimit(name: "Fable", window: Window(utilization: 34, resetsAt: .now.addingTimeInterval(3 * 86400 + 5 * 3600), length: week))],
                fetchedAt: .now
            )
        case "fable", "max":
            return Usage(
                session: session,
                weekly: Window(utilization: 41, resetsAt: .now.addingTimeInterval(3 * 86400 + 5 * 3600), length: week),
                scoped: [ScopedLimit(name: "Fable", window: Window(utilization: 18, resetsAt: .now.addingTimeInterval(3 * 86400 + 5 * 3600), length: week)),
                         ScopedLimit(name: "Opus", window: Window(utilization: 7, resetsAt: .now.addingTimeInterval(3 * 86400 + 5 * 3600), length: week))],
                fetchedAt: .now
            )
        default:
            return Usage(
                session: session,
                weekly: Window(utilization: 41, resetsAt: .now.addingTimeInterval(3 * 86400 + 5 * 3600), length: week),
                fetchedAt: .now
            )
        }
    }
}

/// FSEvents on Claude Code's transcript folder. Costs nothing while idle:
/// the kernel coalesces events and we get one callback per ~2s burst.
final class ActivityWatcher {
    private var stream: FSEventStreamRef?
    private let onChange: () -> Void

    init?(onChange: @escaping () -> Void) {
        self.onChange = onChange
        let base = ProcessInfo.processInfo.environment["CLAUDE_CONFIG_DIR"].map { URL(fileURLWithPath: $0) }
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".claude")
        let path = base.appendingPathComponent("projects").path
        guard FileManager.default.fileExists(atPath: path) else { return nil }

        var ctx = FSEventStreamContext(version: 0, info: Unmanaged.passUnretained(self).toOpaque(),
                                       retain: nil, release: nil, copyDescription: nil)
        let cb: FSEventStreamCallback = { _, info, _, _, _, _ in
            guard let info else { return }
            Unmanaged<ActivityWatcher>.fromOpaque(info).takeUnretainedValue().onChange()
        }
        guard let s = FSEventStreamCreate(nil, cb, &ctx, [path] as CFArray,
                                          FSEventStreamEventId(kFSEventStreamEventIdSinceNow), 2.0,
                                          FSEventStreamCreateFlags(kFSEventStreamCreateFlagNone)) else { return nil }
        stream = s
        FSEventStreamSetDispatchQueue(s, DispatchQueue.global(qos: .utility))
        FSEventStreamStart(s)
    }

    deinit {
        if let s = stream { FSEventStreamStop(s); FSEventStreamInvalidate(s); FSEventStreamRelease(s) }
    }
}
