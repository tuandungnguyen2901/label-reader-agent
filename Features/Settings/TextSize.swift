import SwiftUI

/// The in-app A- / A+ control. It shifts the system Dynamic Type size up or down by a few steps,
/// so the user's system setting still counts and the app just adds to it.
enum TextSize {
    /// UserDefaults / @AppStorage key for the step (0 = follow the system).
    static let stepDefaultsKey = "textSize.step"
    /// How far A- and A+ can go from the system size.
    static let stepRange = -3...5

    /// Every Dynamic Type size, smallest to largest.
    static let sizes: [DynamicTypeSize] = DynamicTypeSize.allCases.sorted()

    /// The system size moved by `step`, clamped to the sizes that exist.
    static func adjusted(_ base: DynamicTypeSize, step: Int) -> DynamicTypeSize {
        let index = sizes.firstIndex(of: base) ?? sizes.firstIndex(of: .large) ?? 0
        let target = min(max(index + clamp(step), 0), sizes.count - 1)
        return sizes[target]
    }

    static func clamp(_ step: Int) -> Int {
        min(max(step, stepRange.lowerBound), stepRange.upperBound)
    }

    /// True when A- would still make the text smaller.
    static func canShrink(_ base: DynamicTypeSize, step: Int) -> Bool {
        step > stepRange.lowerBound && adjusted(base, step: step - 1) != adjusted(base, step: step)
    }

    /// True when A+ would still make the text bigger.
    static func canGrow(_ base: DynamicTypeSize, step: Int) -> Bool {
        step < stepRange.upperBound && adjusted(base, step: step + 1) != adjusted(base, step: step)
    }

    /// Short words for the current setting, e.g. "Standard", "2 steps larger".
    static func describe(step: Int) -> String {
        switch clamp(step) {
        case 0: return "Standard"
        case 1: return "1 step larger"
        case -1: return "1 step smaller"
        case let s where s > 0: return "\(s) steps larger"
        case let s: return "\(-s) steps smaller"
        }
    }
}

/// Applies the saved A- / A+ step on top of the system Dynamic Type size.
struct AppTextSizeModifier: ViewModifier {
    @Environment(\.dynamicTypeSize) private var systemSize
    @AppStorage(TextSize.stepDefaultsKey) private var step = 0

    func body(content: Content) -> some View {
        content
            .dynamicTypeSize(TextSize.adjusted(systemSize, step: step))
            .environment(\.systemDynamicTypeSize, systemSize)
    }
}

private struct SystemDynamicTypeSizeKey: EnvironmentKey {
    static let defaultValue: DynamicTypeSize = .large
}

extension EnvironmentValues {
    /// The system Dynamic Type size before the in-app A- / A+ step.
    var systemDynamicTypeSize: DynamicTypeSize {
        get { self[SystemDynamicTypeSizeKey.self] }
        set { self[SystemDynamicTypeSizeKey.self] = newValue }
    }
}

extension View {
    /// Use once, at the root, so every screen follows the A- / A+ setting.
    func appTextSize() -> some View { modifier(AppTextSizeModifier()) }
}

/// Applies the saved A- / A+ step inside a sheet or full-screen cover. Presented content can't rely on inheriting
/// the root's adjusted size, so it reads the system size from UIKit and adds the same step (same result either way).
struct SheetTextSizeModifier: ViewModifier {
    @AppStorage(TextSize.stepDefaultsKey) private var step = 0
    @State private var systemSize = SheetTextSizeModifier.currentSystemSize()

    func body(content: Content) -> some View {
        content
            .dynamicTypeSize(TextSize.adjusted(systemSize, step: step))
            .environment(\.systemDynamicTypeSize, systemSize)
            .onReceive(NotificationCenter.default.publisher(for: UIContentSizeCategory.didChangeNotification)) { _ in
                systemSize = Self.currentSystemSize()
            }
    }

    @MainActor
    static func currentSystemSize() -> DynamicTypeSize {
        DynamicTypeSize(UIApplication.shared.preferredContentSizeCategory) ?? .large
    }
}

extension View {
    /// Use on the content of every sheet and full-screen cover, so A- / A+ applies there too.
    func sheetTextSize() -> some View { modifier(SheetTextSizeModifier()) }
}
