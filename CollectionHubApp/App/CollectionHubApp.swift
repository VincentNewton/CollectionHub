import SwiftUI

@main
struct CollectionHubApp: App {
    @AppStorage("appLanguage") private var appLanguage = AppLanguage.system.rawValue

    var body: some Scene {
        WindowGroup {
            RootTabView()
                .environment(\.locale, (AppLanguage(rawValue: appLanguage) ?? .system).locale)
        }
    }
}
