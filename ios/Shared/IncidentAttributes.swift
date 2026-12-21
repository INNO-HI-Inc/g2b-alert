import ActivityKit
import Foundation

/// 잠금화면 · 다이내믹 아일랜드에 떠 있는 장애 카드 (앱과 위젯이 함께 쓴다)
struct IncidentAttributes: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var owner: String
        var resolved: Bool
        var endedAt: Date?
    }

    var itemID: String
    var title: String
    var source: String
    var since: Date
}
