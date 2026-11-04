import SwiftData
import SwiftUI

@main
struct LabelReaderApp: App {
    private let shelfContainer = ShelfStore.makeAppContainer()

    /// UI tests pass this so screens settle without waiting on animations.
    static let disableAnimationsArgument = "-UITestDisableAnimations"

    init() {
        if ProcessInfo.processInfo.arguments.contains(Self.disableAnimationsArgument) {
            UIView.setAnimationsEnabled(false)
        }
    }

    var body: some Scene {
        WindowGroup {
            RootView()
        }
        .modelContainer(shelfContainer)
    }
}
