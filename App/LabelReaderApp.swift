import SwiftData
import SwiftUI

@main
struct LabelReaderApp: App {
    private let shelfContainer = ShelfStore.makeAppContainer()

    var body: some Scene {
        WindowGroup {
            RootView()
        }
        .modelContainer(shelfContainer)
    }
}
