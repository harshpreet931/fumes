import SwiftUI
import AppKit
import CoreText

/// Paper Mono (SIL OFL 1.1), shipped as one variable TTF in Contents/Resources/Fonts.
/// Registered for this process only at launch. If that fails, everything falls
/// back to the system monospaced font so the UI still renders.
enum PaperMono {
    /// Registers the bundled font once. Safe to call repeatedly.
    @discardableResult static func register() -> Bool { available }

    static let available: Bool = {
        if NSFont(name: name(for: .regular), size: 12) != nil { return true }
        guard let dir = Bundle.main.resourceURL?.appendingPathComponent("Fonts", isDirectory: true),
              let files = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: nil)
        else { return false }
        for url in files where ["ttf", "otf"].contains(url.pathExtension.lowercased()) {
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
        return NSFont(name: name(for: .regular), size: 12) != nil
    }()

    /// PostScript names of the variable font's named instances.
    static func name(for weight: NSFont.Weight) -> String {
        switch weight.rawValue {
        case ..<(-0.7): "PaperMono-Thin"
        case ..<(-0.5): "PaperMono-ExtraLight"
        case ..<(-0.2): "PaperMono-Light"
        case ..<0.1: "PaperMono-Regular"
        case ..<0.27: "PaperMono-Medium"
        case ..<0.35: "PaperMono-SemiBold"
        case ..<0.5: "PaperMono-Bold"
        default: "PaperMono-ExtraBold"
        }
    }

    static func nsFont(_ size: CGFloat, _ weight: NSFont.Weight = .regular) -> NSFont {
        (available ? NSFont(name: name(for: weight), size: size) : nil)
            ?? .monospacedSystemFont(ofSize: size, weight: weight)
    }
}

extension Font {
    /// Paper Mono at a fixed point size (macOS has no Dynamic Type to scale with).
    static func paper(_ size: CGFloat, _ weight: NSFont.Weight = .regular) -> Font {
        PaperMono.available
            ? .custom(PaperMono.name(for: weight), fixedSize: size)
            : .system(size: size, weight: Font.Weight(weight), design: .monospaced)
    }
}

private extension Font.Weight {
    init(_ w: NSFont.Weight) {
        switch w.rawValue {
        case ..<(-0.5): self = .thin
        case ..<(-0.2): self = .light
        case ..<0.1: self = .regular
        case ..<0.27: self = .medium
        case ..<0.35: self = .semibold
        default: self = .bold
        }
    }
}
