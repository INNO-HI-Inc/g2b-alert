import UIKit
import UserNotifications
import FirebaseCore
import FirebaseMessaging

/// 푸시 알림: FCM 토픽 하나(g2b-bids)를 구독하는 방식이라 별도 서버가 필요 없다.
@MainActor
final class Push: NSObject, ObservableObject {
    static let shared = Push()
    static let topic = "g2b-bids"
    private static let enabledKey = "pushEnabled"

    /// Firebase 설정 파일(GoogleService-Info.plist)이 앱에 들어 있는지
    let configured: Bool
    @Published var authorized = false
    @Published var enabled: Bool = UserDefaults.standard.object(forKey: enabledKey) as? Bool ?? true
    /// 알림을 눌러 열어야 할 공고 링크
    @Published var pendingURL: URL?

    override init() {
        configured = Bundle.main.path(forResource: "GoogleService-Info", ofType: "plist") != nil
        super.init()
    }

    func start() {
        UNUserNotificationCenter.current().delegate = self
        guard configured else { return }
        FirebaseApp.configure()
        Messaging.messaging().delegate = self
        Task { await requestPermission() }
    }

    func requestPermission() async {
        let center = UNUserNotificationCenter.current()
        let granted = (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
        authorized = granted
        if granted { UIApplication.shared.registerForRemoteNotifications() }
    }

    func refreshAuthorization() async {
        let settings = await UNUserNotificationCenter.current().notificationSettings()
        authorized = settings.authorizationStatus == .authorized
    }

    func setEnabled(_ on: Bool) {
        enabled = on
        UserDefaults.standard.set(on, forKey: Self.enabledKey)
        syncTopic()
    }

    func syncTopic() {
        guard configured, Messaging.messaging().apnsToken != nil else { return }
        if enabled {
            Messaging.messaging().subscribe(toTopic: Self.topic)
        } else {
            Messaging.messaging().unsubscribe(fromTopic: Self.topic)
        }
    }

    func didRegister(deviceToken: Data) {
        guard configured else { return }
        Messaging.messaging().apnsToken = deviceToken
        syncTopic()
    }
}

extension Push: MessagingDelegate {
    nonisolated func messaging(_ messaging: Messaging, didReceiveRegistrationToken fcmToken: String?) {
        Task { @MainActor in self.syncTopic() }
    }
}

extension Push: UNUserNotificationCenterDelegate {
    // 앱을 보고 있을 때도 배너 표시
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound, .list]
    }

    // 알림을 누르면 해당 공고 열기
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let info = response.notification.request.content.userInfo
        if let s = info["url"] as? String, let url = URL(string: s) {
            await MainActor.run { self.pendingURL = url }
        }
    }
}

final class AppDelegate: NSObject, UIApplicationDelegate {
    func application(_ application: UIApplication, didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        Push.shared.start()
        return true
    }

    func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data) {
        Push.shared.didRegister(deviceToken: deviceToken)
    }

    func application(_ application: UIApplication, didFailToRegisterForRemoteNotificationsWithError error: Error) {
        print("푸시 등록 실패:", error.localizedDescription)
    }
}
