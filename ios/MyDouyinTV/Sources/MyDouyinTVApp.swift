import SwiftUI

@main
struct MyDouyinTVApp: App {
    @StateObject private var state = AppState.shared

    var body: some Scene {
        WindowGroup {
            AppRootView(state: state)
                .preferredColorScheme(.dark)
        }
    }
}
