import UserNotifications

/// 푸시가 도착하면 종류별 3D 아이콘을 썸네일로 붙이고, 종류별로 묶어 잠금화면을 정리한다.
final class NotificationService: UNNotificationServiceExtension {
    private var handler: ((UNNotificationContent) -> Void)?
    private var content: UNMutableNotificationContent?

    override func didReceive(_ request: UNNotificationRequest, withContentHandler contentHandler: @escaping (UNNotificationContent) -> Void) {
        handler = contentHandler
        guard let c = request.content.mutableCopy() as? UNMutableNotificationContent else {
            contentHandler(request.content)
            return
        }
        content = c
        let info = c.userInfo
        let kind = (info["kind"] as? String).flatMap { ["dash", "bid", "notice", "web"].contains($0) ? $0 : nil } ?? "bid"
        let urgent = (info["level"] as? String) == "urgent"

        c.threadIdentifier = "hinow-\(kind)"
        c.categoryIdentifier = "HINOW_ALERT"
        c.relevanceScore = urgent ? 1 : 0.4
        c.summaryArgument = ["dash": "대시보드", "bid": "입찰", "notice": "사내 공지", "web": "홈페이지"][kind] ?? ""

        if let src = Bundle.main.url(forResource: "icon_\(kind)", withExtension: "png") {
            let tmp = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).png")
            if (try? FileManager.default.copyItem(at: src, to: tmp)) != nil,
               let att = try? UNNotificationAttachment(identifier: "icon", url: tmp, options: nil) {
                c.attachments = [att]
            }
        }
        contentHandler(c)
    }

    override func serviceExtensionTimeWillExpire() {
        if let handler, let content { handler(content) }
    }
}
