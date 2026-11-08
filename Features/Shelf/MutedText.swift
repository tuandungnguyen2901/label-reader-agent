import SwiftUI
import UIKit

extension Color {
    /// Quieter text that still keeps at least 4.5:1 contrast on system and secondary system backgrounds,
    /// in light and dark mode (the system's secondary label color doesn't, on gray cards).
    static let mutedText = Color(uiColor: UIColor { traits in
        if traits.accessibilityContrast == .high {
            return traits.userInterfaceStyle == .dark ? UIColor(white: 0.88, alpha: 1) : UIColor(white: 0.18, alpha: 1)
        }
        return traits.userInterfaceStyle == .dark ? UIColor(white: 0.78, alpha: 1) : UIColor(white: 0.30, alpha: 1)
    })
}
