import SwiftUI

@main
struct RemoteApp: App {
    var body: some Scene {
        WindowGroup {
            RemoteView()
                .preferredColorScheme(.light)
        }
    }
}
