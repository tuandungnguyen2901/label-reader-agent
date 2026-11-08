import SwiftUI
import UIKit

/// "Scan a label" from an empty tab: switches to the Scan tab.
///
/// RootView can supply its own action (for example one that sets a `TabView(selection:)` binding) with
/// `.environment(\.openScanTab, OpenScanTabAction { tab = .scan })`. Until it does, the default selects the
/// first tab (Scan) on the tab bar controller that backs SwiftUI's `TabView`.
struct OpenScanTabAction {
    let action: @MainActor () -> Void

    init(_ action: @escaping @MainActor () -> Void) {
        self.action = action
    }

    @MainActor
    func callAsFunction() { action() }

    /// Scan is the first tab in RootView.
    static let selectFirstTab = OpenScanTabAction {
        let windows = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .flatMap(\.windows)
        for window in windows.sorted(by: { $0.isKeyWindow && !$1.isKeyWindow }) {
            if let tabs = tabBarController(in: window.rootViewController) {
                tabs.selectedIndex = 0
                return
            }
        }
    }

    @MainActor
    private static func tabBarController(in controller: UIViewController?) -> UITabBarController? {
        guard let controller else { return nil }
        if let tabs = controller as? UITabBarController { return tabs }
        for child in controller.children {
            if let found = tabBarController(in: child) { return found }
        }
        return tabBarController(in: controller.presentedViewController)
    }
}

extension EnvironmentValues {
    /// Switches to the Scan tab. See `OpenScanTabAction`.
    @Entry var openScanTab = OpenScanTabAction.selectFirstTab
}

/// The button under an empty state: "Scan a label".
struct ScanALabelButton: View {
    let identifier: String
    @Environment(\.openScanTab) private var openScanTab

    var body: some View {
        Button {
            openScanTab()
        } label: {
            Label("Scan a label", systemImage: "text.viewfinder")
                .font(.headline)
                .padding(.horizontal, 12)
                .frame(minWidth: 48, minHeight: 48)
        }
        .buttonStyle(.borderedProminent)
        .tint(Color("AccentFill"))
        .accessibilityHint("Opens the Scan tab.")
        .accessibilityIdentifier(identifier)
    }
}
