import SwiftUI

// Motion vocabulary: one spring, no bounce, everything data-driven rides it.
enum Motion {
    static let data = Animation.spring(duration: 0.3, bounce: 0)
    static let fade = Animation.easeOut(duration: 0.15)
    static let hover = Animation.easeInOut(duration: 0.12)
}

struct PopoverView: View {
    var store: UsageStore
    var animate = true
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    // Displayed values. Seeded without animation on open (a surface opened
    // dozens of times a day shouldn't perform); animated only when data changes.
    @State private var session: Double?
    @State private var weekly: Double?

    var body: some View {
        TimelineView(.periodic(from: .now, by: 1)) { ctx in
            content(now: animate ? ctx.date : .now)
        }
        .frame(width: 292)
        .font(.paper(13))
        .onAppear {
            seed()
            store.popoverOpen = true
        }
        .onDisappear { store.popoverOpen = false }
        .onChange(of: store.usage) { _, _ in
            withAnimation(reduceMotion ? Motion.fade : Motion.data) { seed() }
        }
    }

    private func seed() {
        session = store.usage?.session?.current()
        weekly = store.usage?.weekly.current()
    }

    @ViewBuilder private func content(now: Date) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            if let u = store.usage {
                if let sw = u.session {
                    LimitRow(title: "Current session", window: sw,
                             shown: animate ? session ?? sw.current(now: now) : sw.current(now: now),
                             kind: .session, now: now)
                }
                LimitRow(title: "This week", window: u.weekly,
                         shown: animate ? weekly ?? u.weekly.current(now: now) : u.weekly.current(now: now),
                         kind: .weekly, now: now)
                    .padding(.top, u.session == nil ? 0 : 22)
                if !u.scoped.isEmpty || u.session == nil {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(u.scoped, id: \.name) { l in
                            ScopedRow(limit: l, now: now)
                        }
                        if u.session == nil {
                            Text("No 5-hour limit on your plan")
                                .foregroundStyle(.tertiary)
                        }
                    }
                    .font(.paper(11))
                    .padding(.top, 14)
                }
            } else if let e = store.error, !e.isTransient || store.usage == nil, !store.loading {
                EmptyState(error: e) { store.refresh(force: true) }
            } else {
                LimitRow.placeholder
                LimitRow.placeholder.padding(.top, 22)
            }

            footer(now: now)
                .padding(.top, 16)
        }
        .padding(.horizontal, 16)
        .padding(.top, 16)
        .padding(.bottom, 8)
        .opacity(store.isStale && store.usage != nil && store.error != nil ? 0.62 : 1)
        .animation(Motion.fade, value: store.isStale)
    }

    private func footer(now: Date) -> some View {
        HStack(spacing: 0) {
            status(now: now)
                .lineLimit(1)
                .truncationMode(.tail)
            Spacer(minLength: 8)
            IconButton(symbol: "arrow.clockwise", help: "Refresh", spinning: store.showSpinner) {
                store.refresh(force: true)
            }
            IconButton(symbol: "power", help: "Quit") { NSApp.terminate(nil) }
        }
        .font(.paper(11))
        .padding(.top, 8)
        .overlay(alignment: .top) {
            Rectangle().fill(.separator).frame(height: 0.5)
        }
    }

    /// Error lives in the footer's left slot, so nothing above it ever jumps.
    @ViewBuilder private func status(now: Date) -> some View {
        if let e = store.error, store.usage != nil {
            HStack(spacing: 5) {
                Image(systemName: e == .offline ? "wifi.slash" : "exclamationmark.triangle.fill")
                    .foregroundStyle(Color(nsColor: .systemOrange))
                Text(e.localizedDescription + " · " + ago(store.usage!.fetchedAt, now: now))
            }
            .foregroundStyle(.secondary)
            .help(e.localizedDescription)
            .transition(.blurFade)
        } else if let t = store.usage?.fetchedAt {
            HStack(spacing: 6) {
                LiveDot(active: now.timeIntervalSince(t) < 90)
                Text("Updated " + ago(t, now: now))
                    .monospacedDigit()
                    .contentTransition(.numericText())
            }
            .foregroundStyle(.secondary)
            .transition(.blurFade)
        } else {
            Text(store.loading ? "Checking…" : " ").foregroundStyle(.secondary)
        }
    }

    private func ago(_ t: Date, now: Date) -> String {
        let s = max(0, Int(now.timeIntervalSince(t)))
        if s < 5 { return "just now" }
        if s < 60 { return "\(s)s ago" }
        if s < 3600 { return "\(s / 60) min ago" }
        return t.formatted(date: .omitted, time: .shortened)
    }
}

// MARK: - One limit

struct LimitRow: View {
    enum Kind { case session, weekly }
    var title: String
    var window: Window
    var shown: Double
    var kind: Kind
    var now: Date
    @State private var hover = false

    static var placeholder: some View {
        LimitRow(title: "Current session", window: Window(utilization: 0, resetsAt: nil, length: 1),
                 shown: 42, kind: .session, now: .now)
            .redacted(reason: .placeholder)
    }

    var body: some View {
        let tint = Theme.fill(shown)
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .firstTextBaseline, spacing: 0) {
                Text(title)
                    .font(.paper(13, .medium))
                Spacer(minLength: 8)
                (Text("\(Int(shown.rounded()))")
                    .font(.paper(28, .semibold))
                    .tracking(-0.7)
                    .foregroundStyle(tint)
                 + Text("%")
                    .font(.paper(14, .medium))
                    .foregroundStyle(.secondary))
                    .contentTransition(.numericText(value: shown))
            }
            .monospacedDigit()

            UsageBar(progress: shown / 100, pace: window.elapsed(now: now), tint: tint)
                .padding(.top, 5)

            HStack(alignment: .firstTextBaseline, spacing: 8) {
                ZStack(alignment: .leading) {
                    // Hover swaps the countdown for the exact clock time.
                    if hover, let r = window.resetsAt, !window.hasReset(now: now) {
                        Text("Resets " + clock(r)).transition(.blurFade)
                    } else {
                        Text(resetText).transition(.blurFade)
                    }
                }
                .lineLimit(1)
                Spacer(minLength: 0)
                paceText
                    .lineLimit(1)
                    .layoutPriority(1)
            }
            .font(.paper(11))
            .monospacedDigit()
            .foregroundStyle(.secondary)
            .padding(.top, 8)
        }
        .contentShape(Rectangle())
        .onHover { h in withAnimation(Motion.hover) { hover = h } }
        .accessibilityElement(children: .combine)
    }

    private func clock(_ d: Date) -> String {
        let sameDay = Calendar.current.isDate(d, inSameDayAs: now)
        let time = d.formatted(date: .omitted, time: .shortened)
        // "Mon 20:44", no comma: weekly reset and weekly run-out share one line.
        return sameDay ? time : d.formatted(.dateTime.weekday(.abbreviated)) + " " + time
    }

    private var resetText: String {
        guard let r = window.resetsAt else {
            return window.utilization == 0 ? "Not started" : "Reset time unknown"
        }
        if window.hasReset(now: now) { return "Reset · refreshing" }
        let s = r.timeIntervalSince(now)
        if kind == .weekly && s >= 86400 { return "Resets " + clock(r) }
        if s < 60 { return "Resets in under a minute" }
        let d = Duration.seconds(s).formatted(.units(allowed: [.hours, .minutes], width: .narrow,
                                                     zeroValueUnits: .hide))
        return "Resets in " + d
    }

    /// The one insight this app adds: are you burning faster than the window allows?
    @ViewBuilder private var paceText: some View {
        if let e = window.elapsed(now: now), let r = window.resetsAt, e > 0.02 {
            let u = window.utilization
            if u >= 100 {
                Text("Limit reached").foregroundStyle(Theme.fill(100))
            } else if u > 0, u / e > 100 {
                // Linear projection of when usage crosses 100%.
                let start = r.addingTimeInterval(-window.length)
                let hit = start.addingTimeInterval(now.timeIntervalSince(start) * 100 / u)
                Text("Runs out ~" + clock(hit)).foregroundStyle(Theme.fill(max(u, 70)))
            } else if e * 100 - u >= 3 {
                Text("\(Int((e * 100 - u).rounded()))% under pace")
            } else {
                Text("On pace")
            }
        }
    }
}

// MARK: - Per-model weekly cap

/// "Fable this week  34%": one quiet line under the week. Colour only past 70%.
struct ScopedRow: View {
    var limit: ScopedLimit
    var now: Date

    var body: some View {
        let pct = limit.window.current(now: now)
        HStack(spacing: 0) {
            Text(limit.name + " this week")
            Spacer(minLength: 8)
            Text("\(Int(pct.rounded()))%")
                .monospacedDigit()
                .foregroundStyle(Theme.level(pct) == .calm ? AnyShapeStyle(.secondary) : AnyShapeStyle(Theme.fill(pct)))
        }
        .foregroundStyle(.secondary)
        .lineLimit(1)
        .help(limit.window.resetsAt.map { "Resets " + $0.formatted(.dateTime.weekday(.abbreviated).hour().minute()) } ?? "")
        .accessibilityElement(children: .combine)
    }
}

// MARK: - Bar

/// 6pt capsule. The fill moves by transform (offset inside a clip), never width,
/// so animating it costs no layout. The caret marks where even pacing puts you.
struct UsageBar: View {
    var progress: Double
    var pace: Double?
    var tint: Color

    var body: some View {
        GeometryReader { geo in
            let w = geo.size.width
            let p = min(max(progress, 0), 1)
            ZStack(alignment: .topLeading) {
                Capsule()
                    .fill(tint)
                    .offset(x: -w * (1 - p) - (p > 0 ? 0 : 6))
                    .frame(width: w, height: 6)
                    .background(Capsule().fill(.quaternary))
                    .clipShape(Capsule())
                    .offset(y: 6)
                if let pace, pace > 0.01, pace < 0.99 {
                    Capsule()
                        .fill(.tertiary)
                        .frame(width: 1.5, height: 4)
                        .offset(x: w * pace - 0.75)
                }
            }
        }
        .frame(height: 12)
    }
}

// MARK: - Bits

/// Green when the last fetch is fresh. Static, no breathing loops.
struct LiveDot: View {
    var active: Bool
    var body: some View {
        Circle()
            .fill(active ? Color(nsColor: .systemGreen) : Color.secondary.opacity(0.5))
            .frame(width: 5, height: 5)
            .animation(Motion.fade, value: active)
    }
}

struct EmptyState: View {
    var error: UsageError
    var retry: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Image(systemName: error == .offline ? "wifi.slash" : "person.crop.circle.badge.exclamationmark")
                .font(.system(size: 20, weight: .regular))
                .foregroundStyle(.secondary)
            Text(error.localizedDescription)
                .font(.paper(13, .medium))
                .fixedSize(horizontal: false, vertical: true)
            Button("Try again", action: retry)
                .controlSize(.small)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 6)
    }
}

struct IconButton: View {
    var symbol: String
    var help: String
    var spinning = false
    var action: () -> Void
    @State private var hover = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(hover ? .primary : .secondary)
                .symbolEffect(.rotate, isActive: spinning && !reduceMotion)
                .frame(width: 30, height: 30)
                .background(.primary.opacity(hover ? 0.08 : 0),
                            in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .help(help)
        .accessibilityLabel(help)
        .onHover { h in withAnimation(Motion.hover) { hover = h } }
    }
}

struct PressStyle: ButtonStyle {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed && !reduceMotion ? 0.96 : 1)
            .opacity(configuration.isPressed && reduceMotion ? 0.7 : 1)
            .animation(.spring(duration: 0.16, bounce: 0), value: configuration.isPressed)
    }
}

/// Text that changes meaning reads as one thing morphing: fade + 2pt blur + 2pt drift.
struct BlurFade: ViewModifier {
    var on: Bool
    func body(content: Content) -> some View {
        content.opacity(on ? 0 : 1).blur(radius: on ? 2 : 0).offset(y: on ? 2 : 0)
    }
}

extension AnyTransition {
    static var blurFade: AnyTransition {
        .modifier(active: BlurFade(on: true), identity: BlurFade(on: false))
            .animation(.easeOut(duration: 0.2))
    }
}
