import SwiftUI

@main
struct G2BAlertApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var store = BidStore()
    @StateObject private var push = Push.shared

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environment(store)
                .environmentObject(push)
        }
    }
}
