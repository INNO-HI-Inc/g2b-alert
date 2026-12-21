import Foundation

/// docs/bids.json 한 줄 (alert.py의 to_record와 같은 구조)
struct Bid: Codable, Identifiable, Hashable {
    let no: String
    let ord: String
    let kind: String
    let title: String
    let org: String
    let ntceOrg: String
    let price: String
    let budget: String
    let method: String
    let award: String
    let cls: String
    let posted: String
    let close: String
    let open: String
    let regions: [String]
    let url: String

    var id: String { no }

    private static let parser: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "Asia/Seoul")
        return f
    }()

    static func date(_ s: String) -> Date? {
        guard !s.isEmpty else { return nil }
        parser.dateFormat = s.count > 16 ? "yyyy-MM-dd HH:mm:ss" : "yyyy-MM-dd HH:mm"
        return parser.date(from: s)
    }

    var closeDate: Date? { Bid.date(close) }
    var postedDate: Date? { Bid.date(posted) }

    var amount: Double { Double(price).flatMap { $0 > 0 ? $0 : nil } ?? Double(budget) ?? 0 }

    var amountText: String {
        let n = amount
        if n <= 0 { return "-" }
        if n >= 1e8 { return String(format: "%.1f억원", n / 1e8) }
        let f = NumberFormatter()
        f.numberStyle = .decimal
        return (f.string(from: NSNumber(value: Int((n / 1e4).rounded()))) ?? "") + "만원"
    }

    var isClosed: Bool { closeDate.map { $0 < .now } ?? false }
    var isNew: Bool { postedDate.map { Date.now.timeIntervalSince($0) < 86_400 } ?? false }

    /// D-day 표시와 강조 여부
    var dday: (text: String, urgent: Bool) {
        guard let d = closeDate else { return ("-", false) }
        let secs = d.timeIntervalSinceNow
        if secs < 0 { return ("마감", false) }
        let days = Int(secs / 86_400)
        if days == 0 { return ("오늘 " + String(close.dropFirst(11).prefix(5)), true) }
        return ("D-\(days)", days <= 3)
    }

    var shortClose: String { String(close.prefix(16)) }
    var shortPosted: String { String(posted.prefix(16)) }
}
