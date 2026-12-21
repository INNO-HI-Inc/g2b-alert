import SwiftUI

@main
struct HiNowApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var push = Push.shared

    var body: some Scene {
        WindowGroup {
            RootView()
                .environment(Store.shared)
                .environment(Profile.shared)
                .environmentObject(push)
                .preferredColorScheme(.dark)
        }
    }
}
