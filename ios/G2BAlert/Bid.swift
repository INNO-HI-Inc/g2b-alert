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
    /// 3줄 요약 (Claude가 원문을 읽고 만든 것). 없을 수 있다.
    var summary: [SummaryLine]? = nil
    /// 나라장터 첨부 문서
    var docs: [BidDoc]? = nil

    var id: String { no }
    var isKmong: Bool { no.hasPrefix("KM") }
    /// 정부 지원사업 (기업마당 BZ · K-Startup KS)
    var isGrant: Bool { no.hasPrefix("BZ") || no.hasPrefix("KS") }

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

    /// D-day 표시. 날짜는 달력 기준(서울)으로 센다: 오늘 23:59 마감이든 00:10 마감이든 "오늘".
    var dday: (text: String, urgent: Bool, today: Bool) {
        guard let d = closeDate else { return ("-", false, false) }
        if d < .now { return ("마감", false, false) }
        let cal = Fmt.calendar
        let days = cal.dateComponents([.day], from: cal.startOfDay(for: .now), to: cal.startOfDay(for: d)).day ?? 0
        if days == 0 { return ("오늘 \(Fmt.hm(d)) 마감", true, true) }
        if days == 1 { return ("내일 \(Fmt.hm(d)) 마감", true, false) }
        return ("D-\(days)", days <= 3, false)
    }

    var closeShort: String { closeDate.map { Fmt.md($0) + " " + Fmt.hm($0) } ?? "-" }
    var shortClose: String { String(close.prefix(16)) }
    var shortPosted: String { String(posted.prefix(16)) }
}

struct SummaryLine: Codable, Hashable {
    let label: String
    let text: String
}

struct BidDoc: Codable, Hashable {
    let name: String
    let url: String
}
