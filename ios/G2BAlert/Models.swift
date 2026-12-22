import Foundation

/// 알림 종류. 입찰은 bids.json, 나머지는 alerts.json 피드에서 온다.
enum AlertKind: String, Codable, CaseIterable, Identifiable {
    case dash, bid, grant, notice, web
    var id: String { rawValue }
    /// 화면에 보이는 종류. 사내 공지는 쓰지 않는다.
    static let visible: [AlertKind] = [.dash, .bid, .grant, .web]
    /// 일감(입찰·의뢰·지원사업): 고려/별로를 정하고 마감을 챙기는 종류
    var isOpportunity: Bool { self == .bid || self == .grant }

    var label: String {
        switch self {
        case .dash: "대시보드"
        case .bid: "입찰"
        case .grant: "지원사업"
        case .notice: "사내 공지"
        case .web: "메일 확인"
        }
    }
    var short: String { self == .notice ? "공지" : label }
    var iconAsset: String { "icon_\(rawValue)" }

    /// 설정 화면 문구
    var settingTitle: String {
        switch self {
        case .dash: "대시보드 장애"
        case .bid: "입찰 공고"
        case .grant: "지원사업 공고"
        case .notice: "사내 공지"
        case .web: "메일 확인"
        }
    }
    var settingSub: String {
        switch self {
        case .dash: "서비스 장애 · 데이터 갱신 멈춤 · 인증서 만료"
        case .bid: "나라장터 IT 용역 · 크몽 외주 의뢰"
        case .grant: "기업마당 · K-Startup · IT/창업"
        case .notice: "전사 공지와 일정"
        case .web: "홈페이지 문의 메일 접수"
        }
    }

    /// FCM 토픽. 입찰은 기존 토픽을 그대로 쓴다.
    var topic: String { self == .bid ? "g2b-bids" : "hinow-\(rawValue)" }
}

enum ItemStatus: String, Codable {
    case waiting, doing, done
    var label: String {
        switch self {
        case .waiting: "대기"
        case .doing: "진행 중"
        case .done: "완료"
        }
    }
}

struct Metric: Codable, Hashable {
    let label: String
    let value: String
}

struct TimelineEvent: Codable, Hashable {
    let time: String
    let text: String
}

/// docs/alerts.json 한 건 (대시보드 장애 · 사내 공지 · 홈페이지 문의)
struct FeedAlert: Codable, Hashable {
    let id: String
    let kind: AlertKind
    let level: String?
    let title: String
    let body: String?
    let source: String?
    let posted: String
    let url: String?
    let metrics: [Metric]?
    let events: [TimelineEvent]?
}

/// 화면에 보이는 알림 한 건
struct HNItem: Identifiable, Hashable {
    let id: String
    let kind: AlertKind
    let urgent: Bool
    let tag: String
    let title: String
    let meta: String
    let source: String
    let posted: Date
    let close: Date?
    let url: URL?
    let metrics: [Metric]
    let events: [TimelineEvent]
    let bid: Bid?
    /// 3줄 요약 (label = 무엇을/규모·기간/조건…)
    let summary: [Metric]
    /// 첨부 문서 (과업지시서 등)
    let docs: [BidDoc]
    /// 대시보드 장애가 자동으로 복구된 건
    let resolved: Bool

    init(bid b: Bid) {
        id = b.no
        kind = b.isGrant ? .grant : .bid
        let d = b.dday
        urgent = false  // 입찰은 권유 알림이라 긴급으로 치지 않는다 (긴급은 대시보드 장애 등만)
        tag = b.isKmong || b.isGrant ? "\(b.kind) · \(d.text)" : "입찰 · " + d.text + (b.kind != "등록공고" && !b.kind.isEmpty ? " · \(b.kind)" : "")
        title = b.title
        meta = b.isGrant ? "\(b.org) · \(b.method)" : "\(b.org) · \(b.amountText)"
        source = b.org
        posted = b.postedDate ?? .distantPast
        close = b.closeDate
        url = URL(string: b.url)
        metrics = b.isKmong
            ? [Metric(label: "예산", value: b.amountText), Metric(label: "모집 마감", value: b.closeShort), Metric(label: "조건", value: b.method)]
            : b.isGrant
            ? [Metric(label: "접수 마감", value: b.closeDate == nil ? "상시·소진 시" : b.closeShort), Metric(label: "분야", value: b.cls.isEmpty ? "-" : b.cls), Metric(label: "출처", value: b.ntceOrg)]
            : [Metric(label: "금액", value: b.amountText), Metric(label: "마감", value: b.closeShort)]
        var ev = [TimelineEvent(time: Fmt.hm(b.postedDate), text: (b.isGrant ? "공고 확인 · " : "공고 게시 · ") + b.ntceOrg)]
        if let c = b.closeDate { ev.append(TimelineEvent(time: Fmt.md(c), text: (b.isGrant ? "접수 마감 " : b.isKmong ? "모집 마감 " : "입찰 마감 ") + Fmt.hm(c))) }
        if let o = Bid.date(b.open) { ev.append(TimelineEvent(time: Fmt.md(o), text: "개찰 \(Fmt.hm(o))")) }
        events = ev
        bid = b
        summary = (b.summary ?? []).map { Metric(label: $0.label, value: $0.text) }
        docs = b.docs ?? []
        resolved = false
    }

    init(feed f: FeedAlert) {
        id = f.id
        kind = f.kind
        urgent = f.level == "urgent"
        resolved = f.level == "resolved"
        tag = f.kind.label + (urgent ? " · 긴급" : resolved ? " · 복구됨" : f.level == "warn" ? " · 주의" : "")
        title = f.title
        meta = f.body ?? f.source ?? ""
        source = f.source ?? f.kind.label
        posted = Bid.date(f.posted) ?? .now
        close = nil
        url = f.url.flatMap(URL.init(string:))
        metrics = f.metrics ?? []
        events = f.events ?? []
        bid = nil
        summary = []
        docs = []
    }
}

/// 내가 처리한 기록. 아직 서버가 없어 이 기기에만 저장된다.
struct StatusRecord: Codable, Hashable {
    var status: ItemStatus
    var owner: String
    var takenAt: Date?
    var doneAt: Date?
    var verdict: Verdict?
}

/// 입찰 판단: 고려 / 별로(안 함)
enum Verdict: String, Codable {
    case consider, pass
    var label: String { self == .consider ? "고려" : "별로" }
}

enum Fmt {
    static let seoul = TimeZone(identifier: "Asia/Seoul")!
    static var calendar: Calendar = {
        var c = Calendar(identifier: .gregorian)
        c.timeZone = seoul
        c.locale = Locale(identifier: "ko_KR")
        c.firstWeekday = 2
        return c
    }()

    private static func f(_ pattern: String) -> DateFormatter {
        let d = DateFormatter()
        d.locale = Locale(identifier: "ko_KR")
        d.timeZone = seoul
        d.dateFormat = pattern
        return d
    }
    private static let hmF = f("HH:mm")
    private static let mdF = f("M/d")
    private static let fullF = f("M월 d일 EEEE")
    private static let mdhmF = f("M/d HH:mm")

    static func hm(_ d: Date?) -> String { d.map(hmF.string(from:)) ?? "-" }
    static func md(_ d: Date) -> String { mdF.string(from: d) }
    static func day(_ d: Date) -> String { fullF.string(from: d) }
    static func mdhm(_ d: Date?) -> String { d.map(mdhmF.string(from:)) ?? "-" }

    /// "방금", "10분 전", "어제" …
    static func ago(_ d: Date, now: Date = .now) -> String {
        let s = now.timeIntervalSince(d)
        if s < 60 { return "방금" }
        if s < 3600 { return "\(Int(s / 60))분 전" }
        if calendar.isDateInToday(d) { return hm(d) }
        if calendar.isDateInYesterday(d) { return "어제" }
        return md(d)
    }
}
