import SwiftUI

/// Design tokens. Components use only these; colors map to macOS semantic colors so light,
/// dark and Increase Contrast are handled by the system. See DESIGN.md for the reasoning.
enum Theme {
    enum Color {
        /// Opaque card surface: an alert has to stay readable over any window.
        static let surface = SwiftUI.Color(nsColor: .windowBackgroundColor)
        static let foreground = SwiftUI.Color(nsColor: .labelColor)
        static let textSecondary = SwiftUI.Color(nsColor: .secondaryLabelColor)
        static let textTertiary = SwiftUI.Color(nsColor: .tertiaryLabelColor)
        static let border = SwiftUI.Color(nsColor: .separatorColor)
        static let hover = SwiftUI.Color(nsColor: .quaternaryLabelColor).opacity(0.5)
        /// Urgency dots. The only color in the overlay, and it carries meaning.
        static let warning = SwiftUI.Color(nsColor: .systemOrange)
        static let danger = SwiftUI.Color(nsColor: .systemRed)
        static let neutral = SwiftUI.Color(nsColor: .tertiaryLabelColor)
        static let shadow = SwiftUI.Color.black.opacity(0.18)
    }

    enum Font {
        /// One scale: 13 / 12 / 11. Medium is the heaviest weight used.
        static let title = SwiftUI.Font.system(size: 13, weight: .medium)
        /// Commands and paths are code: monospace keeps them scannable and unmistakable.
        static let detail = SwiftUI.Font.system(size: 12, design: .monospaced)
        static let body = SwiftUI.Font.system(size: 12)
        static let hint = SwiftUI.Font.system(size: 11)
    }

    enum Space {
        static let xs: CGFloat = 4
        static let s: CGFloat = 8
        static let m: CGFloat = 12
        static let l: CGFloat = 16
    }

    enum Radius {
        static let small: CGFloat = 4
        static let card: CGFloat = 10
    }

    enum Motion {
        static let enter = Animation.easeOut(duration: 0.18)
        static let exit = Animation.easeIn(duration: 0.12)
    }

    /// Wide enough for a typical command, narrow enough to stay peripheral.
    static let cardWidth: CGFloat = 340
}
