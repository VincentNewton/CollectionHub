import SwiftUI

@main
struct CollectionHubApp: App {
    init() {
        DoubanAuthManager.restoreDoubanCookies()
    }

    var body: some Scene {
        WindowGroup {
            RootTabView()
        }
    }
}
