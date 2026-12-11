import SwiftUI
import AppKit

@main
struct FumesApp: App {
    @State private var store = UsageStore()

    init() {
        PaperMono.register()
        GlyphStyle.migrateLegacyPreference()
        // `Fumes --snapshot out.png` renders the popover (with demo data) for design review.
        let args = CommandLine.arguments
        if let i = args.firstIndex(of: "--glyphs"), i + 1 < args.count {
            Glyph.sheet(to: args[i + 1]); exit(0)
        }
        if let i = args.firstIndex(of: "--snapshot"), i + 1 < args.count {
            Snapshot.write(to: args[i + 1])
            exit(0)
        }
        // `Fumes --check` prints the live numbers (never the token) and exits.
        if args.contains("--check") {
            Task.detached {
                do {
                    let u = try await UsageService.fetch()
                    func line(_ label: String, _ w: Window) {
                        print("\(label): \(w.utilization)%  resets \(w.resetsAt.map { "\($0)" } ?? "-")")
                    }
                    if let s = u.session { line("5h", s) } else { print("5h: no session limit on this plan") }
                    line("7d", u.weekly)
                    for l in u.scoped { line("7d \(l.name)", l.window) }
                } catch { print("error: \(error.localizedDescription)") }
                exit(0)
            }
            RunLoop.main.run()
        }
    }

    var body: some Scene {
        MenuBarExtra {
            PopoverView(store: store)
        } label: {
            StatusLabel(usage: store.usage, stale: store.isStale)
        }
        .menuBarExtraStyle(.window)
    }
}

/// Hourglass (session draining) + one percent, drawn as a template
/// image so the menu bar tints it. Fixed width so neighbours never shift.
/// Shows the session, or the week if that is the one at 90%+ (or the plan has no
/// session limit); red only at 90%+; dims when stale.
struct StatusLabel: View {
    var usage: Usage?
    var stale = false

    var body: some View {
        Image(nsImage: StatusIcon.make(usage: usage, stale: stale))
            .accessibilityLabel(StatusIcon.spoken(usage))
    }
}

enum GlyphStyle: String, CaseIterable {
    case level, ring, ticks, gauge
    /// `defaults write com.harshpreet931.fumes glyph ring` to switch.
    static var preferred: GlyphStyle {
        UserDefaults.standard.string(forKey: "glyph").flatMap(GlyphStyle.init) ?? .level
    }

    /// One-time: carry the glyph pref over from the app's pre-rename bundle id.
    static func migrateLegacyPreference() {
        let d = UserDefaults.standard
        guard d.string(forKey: "glyph") == nil else { return }
        let legacyDomain = ["local", "claude" + "limits"].joined(separator: ".")
        if let old = UserDefaults(suiteName: legacyDomain)?.string(forKey: "glyph") {
            d.set(old, forKey: "glyph")
        }
    }
}

enum StatusIcon {
    static func spoken(_ u: Usage?) -> String {
        guard let u else { return "Fumes" }
        let week = "week \(Int(u.weekly.current().rounded())) percent"
        guard let s = u.session else { return "Fumes: " + week }
        return "Fumes: session \(Int(s.current().rounded())) percent, " + week
    }

    static func make(usage: Usage?, stale: Bool, style: GlyphStyle = .preferred, showText: Bool = true) -> NSImage {
        // No session limit (Ultra): the vessel and the number track the week instead.
        let s = (usage?.primary.current() ?? 0) / 100
        let w = (usage?.weekly.current() ?? 0) / 100
        let pace = usage?.primary.elapsed()
        // Number matches the vessel (session), unless the week is the one about to bite.
        let lead = (w >= 0.9 && w > s) ? w : s
        let critical = max(s, w) >= 0.9
        let text = usage.map { _ in "\(Int(min(lead * 100, 100).rounded()))%" } ?? "–"
        let font = PaperMono.nsFont(13)
        // Hug the actual text: no reserved slot, so never dead space on the right.
        // (Paper Mono is monospaced, so same-length numbers never jiggle.)
        let textW = showText ? ceil(NSAttributedString(string: text, attributes: [.font: font]).size().width) : 0
        let glyphW: CGFloat = 16, gap: CGFloat = showText ? 3.5 : 0
        let size = NSSize(width: glyphW + gap + textW, height: 18)

        let img = NSImage(size: size, flipped: false) { _ in
            let ink = (critical ? NSColor.systemRed : NSColor.black).withAlphaComponent(stale ? 0.45 : 1)
            Glyph.draw(style, in: NSRect(x: 0, y: 1, width: 16, height: 16),
                       session: s, week: w, pace: pace, ink: ink)
            if showText {
                let a = NSAttributedString(string: text, attributes: [.font: font, .foregroundColor: ink])
                
                a.draw(at: NSPoint(x: glyphW + gap, y: (18 - a.size().height) / 2 + 0.5))
            }
            return true
        }
        img.isTemplate = !critical
        return img
    }
}

/// Menu bar glyphs. All single-ink (template friendly); contrast comes from
/// knock-outs, not a second colour.
enum Glyph {
    static func draw(_ style: GlyphStyle, in r: NSRect, session s: Double, week w: Double,
                     pace: Double?, ink: NSColor) {
        let c = NSPoint(x: r.midX, y: r.midY)
        let ctx = NSGraphicsContext.current!
        func deg(_ f: Double) -> CGFloat { 90 - 360 * CGFloat(min(max(f, 0), 1)) } // clockwise from 12
        func wedge(_ f: Double, radius: CGFloat) {
            guard f > 0 else { return }
            let p = NSBezierPath()
            p.move(to: c)
            p.appendArc(withCenter: c, radius: radius, startAngle: 90, endAngle: f >= 1 ? -270 : deg(f), clockwise: true)
            p.close(); p.fill()
        }
        func ring(_ radius: CGFloat, width: CGFloat, alpha: CGFloat = 1) {
            ink.withAlphaComponent(ink.alphaComponent * alpha).setStroke()
            let p = NSBezierPath(ovalIn: NSRect(x: c.x - radius, y: c.y - radius, width: radius * 2, height: radius * 2))
            p.lineWidth = width; p.stroke()
        }
        func cut(at f: Double, from r0: CGFloat, to r1: CGFloat, width: CGFloat) {
            let a = deg(f) * .pi / 180
            ctx.saveGraphicsState()
            ctx.compositingOperation = .destinationOut
            NSColor.black.setStroke()
            let p = NSBezierPath()
            p.move(to: NSPoint(x: c.x + r0 * cos(a), y: c.y + r0 * sin(a)))
            p.line(to: NSPoint(x: c.x + r1 * cos(a), y: c.y + r1 * sin(a)))
            p.lineWidth = width; p.lineCapStyle = .butt; p.stroke()
            ctx.restoreGraphicsState()
        }

        switch style {
        case .level:
            // A vessel with a waterline: fuller = more used. Height, not area,
            // so 84% looks 84% full. No wedge (not a pie), no bars (not CodexBar).
            ring(6.6, width: 1.5)
            guard s > 0 else { break }
            ctx.saveGraphicsState()
            NSBezierPath(ovalIn: NSRect(x: c.x - 4.55, y: c.y - 4.55, width: 9.1, height: 9.1)).addClip()
            ink.setFill()
            NSRect(x: c.x - 5, y: c.y - 4.55, width: 10, height: 9.1 * CGFloat(max(0.1, min(s, 1)))).fill()
            ctx.restoreGraphicsState()

        case .ring:
            // Capacity ring = session; small centre disc fills with the week.
            ring(6.4, width: 1.6, alpha: 0.3)
            if s > 0 {
                ink.setStroke()
                let p = NSBezierPath()
                p.appendArc(withCenter: c, radius: 6.4, startAngle: 90, endAngle: deg(max(s, 0.03)), clockwise: true)
                p.lineWidth = 1.6; p.lineCapStyle = .round; p.stroke()
            }
            ink.withAlphaComponent(ink.alphaComponent * 0.3).setFill(); wedge(1, radius: 3)
            ink.setFill(); wedge(w, radius: 3)

        case .ticks:
            // Ten segments, Nothing/TE style: count the lit ones.
            let lit = Int((s * 10).rounded(.up))
            for k in 0..<10 {
                let a = (90 - 36 * CGFloat(k) - 18) * .pi / 180
                let p = NSBezierPath()
                p.move(to: NSPoint(x: c.x + 3.6 * cos(a), y: c.y + 3.6 * sin(a)))
                p.line(to: NSPoint(x: c.x + 6.9 * cos(a), y: c.y + 6.9 * sin(a)))
                p.lineWidth = 1.5; p.lineCapStyle = .round
                ink.withAlphaComponent(ink.alphaComponent * (k < lit ? 1 : 0.28)).setStroke(); p.stroke()
            }

        case .gauge:
            // 270° fuel gauge; a dot rides the track at the weekly position.
            let start: CGFloat = 225, sweep: CGFloat = 270, rad: CGFloat = 6.2
            func arc(_ f: Double, alpha: CGFloat) {
                guard f > 0 else { return }
                ink.withAlphaComponent(ink.alphaComponent * alpha).setStroke()
                let p = NSBezierPath()
                p.appendArc(withCenter: c, radius: rad, startAngle: start,
                            endAngle: start - sweep * CGFloat(min(f, 1)), clockwise: true)
                p.lineWidth = 2; p.lineCapStyle = .round; p.stroke()
            }
            arc(1, alpha: 0.3); arc(s, alpha: 1)
            ink.setFill()
            NSBezierPath(ovalIn: NSRect(x: c.x - 1.5, y: c.y - 1.5, width: 3, height: 3)).fill()
        }
    }

    /// `--glyphs out.png`: every style at several levels, on light and dark bars, 1x and zoomed.
    @MainActor static func sheet(to path: String) {
        let cases: [(Double, Double, Double)] = [(0.12, 0.30, 0.4), (0.63, 0.41, 0.55), (0.83, 0.67, 0.7), (0.95, 0.80, 0.8)]
        func u(_ c: (Double, Double, Double)) -> Usage {
            Usage(session: Window(utilization: c.0 * 100, resetsAt: .now.addingTimeInterval(5 * 3600 * (1 - c.2)), length: 5 * 3600),
                  weekly: Window(utilization: c.1 * 100, resetsAt: .now.addingTimeInterval(86400), length: 7 * 86400),
                  fetchedAt: .now)
        }
        let view = VStack(alignment: .leading, spacing: 14) {
            ForEach(GlyphStyle.allCases, id: \.self) { st in
                HStack(spacing: 18) {
                    Text(st.rawValue).font(.paper(13, .semibold)).frame(width: 80, alignment: .leading)
                    ForEach(0..<cases.count, id: \.self) { i in
                        let img = StatusIcon.make(usage: u(cases[i]), stale: false, style: st)
                        HStack(spacing: 10) {
                            Image(nsImage: img).renderingMode(img.isTemplate ? .template : .original)
                                .foregroundStyle(.black).padding(6).background(Color(white: 0.93))
                            Image(nsImage: img).renderingMode(img.isTemplate ? .template : .original)
                                .foregroundStyle(.white).padding(6).background(Color(white: 0.16))
                            Image(nsImage: img).renderingMode(img.isTemplate ? .template : .original)
                                .interpolation(.none).resizable().frame(width: img.size.width * 3, height: 54)
                                .foregroundStyle(.black)
                        }
                    }
                }
            }
        }.padding(20).background(.white)
        let r = ImageRenderer(content: view); r.scale = 2
        guard let cg = r.cgImage else { return }
        try? NSBitmapImageRep(cgImage: cg).representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }
}

/// `--snapshot out.png`: light and dark renders side by side, with demo data.
@MainActor enum Snapshot {
    /// Honors `FUMES_DEMO=ultra` etc. to pick the demo variant.
    static func write(to path: String) {
        let store = UsageStore(demo: ProcessInfo.processInfo.environment["FUMES_DEMO"] ?? "default")
        func panel(_ scheme: ColorScheme) -> some View {
            VStack(spacing: 10) {
                Image(nsImage: StatusIcon.make(usage: store.usage, stale: false))
                    .renderingMode(.template)
                    .foregroundStyle(.primary)
                    .padding(.horizontal, 10).padding(.vertical, 3)
                    .background(.quaternary, in: Capsule())
                PopoverView(store: store, animate: false)
                    .background(Color(nsColor: .windowBackgroundColor),
                                in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            }
            .padding(20)
            .environment(\.colorScheme, scheme)
            .background(scheme == .dark ? Color(white: 0.12) : Color(white: 0.86))
        }
        let r = ImageRenderer(content: HStack(spacing: 0) { panel(.light); panel(.dark) })
        r.scale = 2
        guard let cg = r.cgImage else { return }
        let rep = NSBitmapImageRep(cgImage: cg)
        try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: path))
    }
}
