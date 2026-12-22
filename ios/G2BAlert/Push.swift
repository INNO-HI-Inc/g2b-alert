import UIKit
import UserNotifications
import FirebaseCore
import FirebaseMessaging

/// 푸시 알림: 종류별 FCM 토픽을 구독하는 방식이라 기기 토큰을 모으는 서버가 필요 없다.
@MainActor
final class Push: NSObject, ObservableObject {
    static let shared = Push()
    static let category = "HINOW_ALERT"
    private static let offKey = "pushOffKinds"

    /// Firebase 설정 파일(GoogleService-Info.plist)이 앱에 들어 있는지
    let configured: Bool
    @Published var authorized = false
    @Published var off: Set<String> = Set(UserDefaults.standard.stringArray(forKey: offKey) ?? [])
    /// 알림을 눌러 열어야 할 알림 id
    @Published var pendingID: String?

    override init() {
        configured = Bundle.main.path(forResource: "GoogleService-Info", ofType: "plist") != nil
        super.init()
    }

    func start() {
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        // 잠금화면에서 길게 눌렀을 때 나오는 버튼
        let take = UNNotificationAction(identifier: "TAKE", title: "내가 볼게요", options: [], icon: .init(systemImageName: "hand.raised"))
        let open = UNNotificationAction(identifier: "OPEN", title: "자세히 보기", options: [.foreground], icon: .init(systemImageName: "arrow.up.forward"))
        let snooze = UNNotificationAction(identifier: "SNOOZE", title: "30분 뒤 다시 알림", options: [], icon: .init(systemImageName: "clock"))
        center.setNotificationCategories([
            UNNotificationCategory(identifier: Self.category, actions: [take, open, snooze], intentIdentifiers: [],
                                   hiddenPreviewsBodyPlaceholder: "새 알림", options: [.customDismissAction]),
        ])
        guard configured else { return }
        FirebaseApp.configure()
        Messaging.messaging().delegate = self
        Task { await refreshAuthorization() }
    }

    @discardableResult
    func requestPermission() async -> Bool {
        let center = UNUserNotificationCenter.current()
        let granted = (try? await center.requestAuthorization(options: [.alert, .sound, .badge])) ?? false
        authorized = granted
        if granted { UIApplication.shared.registerForRemoteNotifications() }
        return granted
    }

    func refreshAuthorization() async {
        let s = await UNUserNotificationCenter.current().notificationSettings()
        authorized = s.authorizationStatus == .authorized || s.authorizationStatus == .provisional
        if authorized { UIApplication.shared.registerForRemoteNotifications() }
    }

    func isOn(_ kind: AlertKind) -> Bool { !off.contains(kind.rawValue) }

    func set(_ kind: AlertKind, on: Bool) {
        if on { off.remove(kind.rawValue) } else { off.insert(kind.rawValue) }
        UserDefaults.standard.set(Array(off), forKey: Self.offKey)
        syncTopics()
    }

    func syncTopics() {
        guard configured, Messaging.messaging().apnsToken != nil else { return }
        for k in AlertKind.allCases {
            if isOn(k), AlertKind.visible.contains(k) { Messaging.messaging().subscribe(toTopic: k.topic) } else { Messaging.messaging().unsubscribe(fromTopic: k.topic) }
        }
        // 팀원이 나에게 보낸 알림
        let me = Member.named(UserDefaults.standard.string(forKey: "profileName"))
        for m in Member.allCases {
            if m == me { Messaging.messaging().subscribe(toTopic: m.topic) } else { Messaging.messaging().unsubscribe(fromTopic: m.topic) }
        }
    }

    func didRegister(deviceToken: Data) {
        guard configured else { return }
        Messaging.messaging().apnsToken = deviceToken
        syncTopics()
    }

    /// 같은 알림을 30분 뒤에 이 기기에서 한 번 더 띄운다
    nonisolated static func snooze(_ content: UNNotificationContent) {
        let c = (content.mutableCopy() as? UNMutableNotificationContent) ?? UNMutableNotificationContent()
        c.subtitle = "다시 알림 · " + content.subtitle
        let req = UNNotificationRequest(identifier: UUID().uuidString, content: c,
                                        trigger: UNTimeIntervalNotificationTrigger(timeInterval: 30 * 60, repeats: false))
        UNUserNotificationCenter.current().add(req)
    }
}

extension Push: MessagingDelegate {
    nonisolated func messaging(_ messaging: Messaging, didReceiveRegistrationToken fcmToken: String?) {
        Task { @MainActor in self.syncTopics() }
    }
}

extension Push: UNUserNotificationCenterDelegate {
    // 앱을 보고 있을 때도 배너 표시
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        let info = notification.request.content.userInfo
        let rec = info["rec"] as? String, alert = info["alert"] as? String
        await MainActor.run { Store.shared.inject(rec: rec, alert: alert) }
        await Store.shared.load()
        return [.banner, .sound, .list]
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        let content = response.notification.request.content
        let info = content.userInfo
        let id = (info["id"] as? String) ?? (info["no"] as? String)
        // 웹 목록이 아직 갱신 전이어도 알림에 실려 온 내용으로 바로 상세 화면을 그린다
        let rec = info["rec"] as? String, alert = info["alert"] as? String
        await MainActor.run { Store.shared.inject(rec: rec, alert: alert) }
        switch response.actionIdentifier {
        case "TAKE":
            guard let id else { return }
            await MainActor.run { Store.shared.take(id, me: Profile.shared.displayName) }
        case "SNOOZE":
            Push.snooze(content)
        case UNNotificationDismissActionIdentifier:
            break
        default:
            guard let id else { return }
            await MainActor.run { self.pendingID = id }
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
