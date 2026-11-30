import SwiftUI

@main
struct AmphionApp: App {
    init() {
        AmphionFont.registerAll()
    }

    var body: some Scene {
        WindowGroup {
            MainTabView()
        }
    }
}
