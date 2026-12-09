import SwiftUI

/// Colour carries state only. Below 70% everything is plain ink (labelColor),
/// like the Battery menu. Orange and red appear only past a threshold, and are
/// always paired with words.
enum Theme {
    enum Level { case calm, warn, critical }

    static func level(_ pct: Double) -> Level {
        pct >= 90 ? .critical : pct >= 70 ? .warn : .calm
    }

    static func fill(_ pct: Double) -> Color {
        switch level(pct) {
        case .calm: Color.primary
        case .warn: Color(nsColor: .systemOrange)
        case .critical: Color(nsColor: .systemRed)
        }
    }
}
