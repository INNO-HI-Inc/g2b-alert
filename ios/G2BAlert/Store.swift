import Foundation
import Observation
import UIKit

/// 알림 피드 + 처리 상태. 담당·상태는 TeamSync(Firestore)로 팀과 공유하고, 기기에도 캐시한다.
@Observable
@MainActor
final class Store {
    static let shared = Store()

    #if DEBUG
    /// QA용: 실행 인자 -debugFeedBase http://localhost:8800 으로 로컬 데이터를 읽는다
    private static let base = UserDefaults.standard.string(forKey: "debugFeedBase") ?? "https://inno-hi-inc.github.io/g2b-alert"
    #else
    private static let base = "https://inno-hi-inc.github.io/g2b-alert"
    #endif
    static let bidsURL = URL(string: "\(base)/bids.json")!
    static let alertsURL = URL(string: "\(base)/alerts.json")!
    private static let bidsCache = URL.cachesDirectory.appending(path: "bids.json")
    private static let alertsCache = URL.cachesDirectory.appending(path: "alerts.json")
    private static let recordsKey = "statusRecords"

    var bids: [Bid] = []
    var feed: [FeedAlert] = []
    var loading = false
    /// 앱을 켠 뒤 목록을 한 번이라도 받아 왔는지 (알림을 눌러 들어왔을 때 '없음'과 '아직 로딩 중'을 구분)
    var loaded = false
    /// 푸시에 실려 온 건. 웹 목록이 갱신되기 전에도 상세 화면을 바로 보여 준다.
    var pushedBids: [String: Bid] = [:]
    var pushedFeed: [String: FeedAlert] = [:]
    var error: String?
    var records: [String: StatusRecord] = [:] {
        didSet { if let d = try? JSONEncoder().encode(records) { UserDefaults.standard.set(d, forKey: Self.recordsKey) } }
    }

    /// 이 폰에서 열어 본 알림 (읽음은 사람마다 따로)
    var readIDs: Set<String> = Set(UserDefaults.standard.stringArray(forKey: "readIDs") ?? []) {
        didSet { UserDefaults.standard.set(Array(readIDs), forKey: "readIDs") }
    }
    func isRead(_ i: HNItem) -> Bool { readIDs.contains(i.id) }
    func markRead(_ id: String) { if !readIDs.contains(id) { readIDs.insert(id) } }
    func markAllRead() { readIDs.formUnion(fresh.map(\.id)) }

    init() {
        if let d = try? Data(contentsOf: Self.bidsCache), let v = try? JSONDecoder().decode([Bid].self, from: d) { bids = v }
        if let d = try? Data(contentsOf: Self.alertsCache), let v = try? JSONDecoder().decode([FeedAlert].self, from: d) { feed = v }
        if let d = UserDefaults.standard.data(forKey: Self.recordsKey),
           let v = try? JSONDecoder().decode([String: StatusRecord].self, from: d) { records = v }
    }

    // MARK: 불러오기

    func load() async {
        loading = true
        defer { loading = false }
        async let b = fetch(Self.bidsURL, cache: Self.bidsCache, as: [Bid].self)
        async let a = fetch(Self.alertsURL, cache: Self.alertsCache, as: [FeedAlert].self)
        let (bids, feed) = await (b, a)
        if let bids { self.bids = bids }
        if let feed { self.feed = feed }
        loaded = true
        error = bids == nil ? "알림을 불러오지 못했어요. 아래로 당겨 다시 시도해 주세요." : nil
    }

    private nonisolated func fetch<T: Decodable>(_ url: URL, cache: URL, as: T.Type) async -> T? {
        var req = URLRequest(url: url)
        req.cachePolicy = .reloadIgnoringLocalCacheData
        guard let (data, resp) = try? await URLSession.shared.data(for: req),
              (resp as? HTTPURLResponse)?.statusCode == 200,
              let v = try? JSONDecoder().decode(T.self, from: data) else { return nil }
        try? data.write(to: cache)
        return v
    }

    // MARK: 화면용 목록

    /// 마감 안 된 입찰 + 피드 알림
    var items: [HNItem] {
        let known = Set(bids.map(\.no)), knownFeed = Set(feed.map(\.id))
        let allBids = bids + pushedBids.values.filter { !known.contains($0.no) }
        let allFeed = feed + pushedFeed.values.filter { !knownFeed.contains($0.id) }
        let b = allBids.filter { !$0.isClosed }.map(HNItem.init(bid:))
        let f = allFeed.map(HNItem.init(feed:)).filter { AlertKind.visible.contains($0.kind) }
        return (f + b).sorted(by: order)
    }

    /// 24시간 안에 새로 올라온, 아직 안 읽은 대기 건 (최신순)
    var fresh: [HNItem] {
        waiting()
            .filter { $0.kind.isOpportunity && Date.now.timeIntervalSince($0.posted) < 86_400 && !readIDs.contains($0.id) }
            .sorted { $0.posted > $1.posted }
    }

    func item(_ id: String) -> HNItem? {
        if let f = feed.first(where: { $0.id == id }) { return HNItem(feed: f) }
        if let b = bids.first(where: { $0.no == id }) { return HNItem(bid: b) }
        if let f = pushedFeed[id] { return HNItem(feed: f) }
        if let b = pushedBids[id] { return HNItem(bid: b) }
        return nil
    }

    /// 푸시 data의 rec(입찰·지원사업) / alert(대시보드)를 기억해 둔다
    func inject(rec: String?, alert: String?) {
        let dec = JSONDecoder()
        if let d = rec?.data(using: .utf8), let b = try? dec.decode(Bid.self, from: d) { pushedBids[b.no] = b }
        if let d = alert?.data(using: .utf8), let a = try? dec.decode(FeedAlert.self, from: d) { pushedFeed[a.id] = a }
    }

    /// 급한 대기 → 대기 → 진행 중 → 완료, 같은 단계는 최근 순
    private func order(_ a: HNItem, _ b: HNItem) -> Bool {
        func rank(_ i: HNItem) -> Int {
            if verdict(i) == .pass { return 5 }
            return switch status(i) {
            case .waiting: i.urgent ? 0 : verdict(i) == .consider ? 1 : 2
            case .doing: 3
            case .done: 4
            }
        }
        let (ra, rb) = (rank(a), rank(b))
        if ra != rb { return ra < rb }
        if ra <= 1, let ca = a.close, let cb = b.close { return ca < cb }
        return a.posted > b.posted
    }

    /// 저절로 복구된 장애는 따로 처리할 게 없으니 완료로 본다
    func status(_ i: HNItem) -> ItemStatus { records[i.id]?.status ?? (i.resolved ? .done : .waiting) }
    func owner(_ i: HNItem) -> String? { records[i.id].flatMap { $0.owner.isEmpty ? nil : $0.owner } }
    func verdict(_ i: HNItem) -> Verdict? { records[i.id]?.verdict }

    /// 처리 안 된 건. "별로"로 표시한 건은 빼고 센다.
    func waiting(_ kind: AlertKind? = nil) -> [HNItem] {
        items.filter { status($0) == .waiting && verdict($0) != .pass && (kind == nil || $0.kind == kind) }
    }
    var urgentWaiting: [HNItem] { waiting().filter(\.urgent) }

    /// 종류 카드 숫자. 장애·메일은 처리 안 된 건, 일감(입찰·지원사업)은 아직 안 본 새 건.
    /// (공고 48건 전부를 '할 일'로 세면 숫자가 의미를 잃는다)
    func badgeCount(_ kind: AlertKind?) -> Int {
        waiting(kind).filter {
            $0.kind.isOpportunity ? (!isRead($0) && verdict($0) == nil && Date.now.timeIntervalSince($0.posted) < 86_400) : true
        }.count
    }
    var consideringCount: Int { items.filter { verdict($0) == .consider && status($0) != .done }.count }

    var doneToday: [HNItem] {
        let ids = records.filter { $0.value.status == .done && $0.value.doneAt.map(Fmt.calendar.isDateInToday) == true }.keys
        return ids.compactMap(item).sorted { (records[$0.id]?.doneAt ?? .distantPast) > (records[$1.id]?.doneAt ?? .distantPast) }
    }

    /// 이번 주 내가 맡은 수, 해결 수, 평균 응답(게시→맡기)
    func weekStats(me: String) -> (taken: Int, done: Int, avg: String) {
        guard let week = Fmt.calendar.dateInterval(of: .weekOfYear, for: .now) else { return (0, 0, "-") }
        let mine = records.filter { $0.value.owner == me && ($0.value.takenAt.map(week.contains) ?? false) }
        let done = mine.filter { $0.value.status == .done }.count
        let waits = mine.compactMap { kv -> TimeInterval? in
            guard let t = kv.value.takenAt, let i = item(kv.key) else { return nil }
            return t.timeIntervalSince(i.posted)
        }.filter { $0 >= 0 && $0 < 86_400 * 3 }
        let avg = waits.isEmpty ? "-" : Self.duration(waits.reduce(0, +) / Double(waits.count))
        return (mine.count, done, avg)
    }

    static func duration(_ s: TimeInterval) -> String {
        let m = Int(s / 60)
        if m < 60 { return "\(max(m, 1))분" }
        if m < 60 * 24 { return "\(m / 60)시간" }
        return "\(m / 1440)일"
    }

    // MARK: 처리

    func take(_ id: String, me: String) {
        var r = records[id] ?? StatusRecord(status: .waiting, owner: "")
        r.status = .doing
        r.owner = me
        r.takenAt = .now
        records[id] = r
        TeamSync.shared.write(id, r)
        if let i = item(id) { IncidentActivity.start(i, owner: me) }
    }

    func resolve(_ id: String) {
        var r = records[id] ?? StatusRecord(status: .waiting, owner: "")
        r.status = .done
        r.doneAt = .now
        records[id] = r
        TeamSync.shared.write(id, r)
        IncidentActivity.end(id)
    }

    /// 고려/별로 표시. 같은 걸 다시 누르면 지운다.
    func setVerdict(_ id: String, _ v: Verdict) {
        var r = records[id] ?? StatusRecord(status: .waiting, owner: "")
        r.verdict = r.verdict == v ? nil : v
        if r.status == .waiting, r.owner.isEmpty, r.verdict == nil {
            records[id] = nil
            TeamSync.shared.write(id, nil)
        } else {
            records[id] = r
            TeamSync.shared.write(id, r)
        }
    }

    func reopen(_ id: String) {
        records[id] = nil
        TeamSync.shared.write(id, nil)
        IncidentActivity.end(id)
    }

    /// 처리 기록을 타임라인에 붙인다
    func timeline(_ i: HNItem) -> [TimelineEvent] {
        var ev = i.events
        if let r = records[i.id] {
            if let t = r.takenAt { ev.append(TimelineEvent(time: Fmt.hm(t), text: "\(r.owner)님이 맡았어요")) }
            if let t = r.doneAt { ev.append(TimelineEvent(time: Fmt.hm(t), text: i.kind.isOpportunity ? "검토 완료" : "해결됐어요")) }
        }
        return ev
    }

    // MARK: 일정

    func deadlines(on day: Date) -> [HNItem] {
        items.filter { $0.close.map { Fmt.calendar.isDate($0, inSameDayAs: day) } ?? false }
            .sorted { ($0.close ?? .distantFuture) < ($1.close ?? .distantFuture) }
    }

    var nextDeadline: HNItem? {
        items.filter { ($0.close ?? .distantPast) > .now && status($0) != .done }
            .min { ($0.close ?? .distantFuture) < ($1.close ?? .distantFuture) }
    }
}

/// 이름과 프로필 사진
@Observable
@MainActor
final class Profile {
    static let shared = Profile()
    private static let photoURL = URL.documentsDirectory.appending(path: "profile.jpg")

    var name: String = UserDefaults.standard.string(forKey: "profileName") ?? "" {
        didSet { UserDefaults.standard.set(name, forKey: "profileName") }
    }
    /// a, c, d, b(캐릭터) · blue, red(이니셜) · photo
    var avatar: String = UserDefaults.standard.string(forKey: "profileAvatar") ?? "a" {
        didSet { UserDefaults.standard.set(avatar, forKey: "profileAvatar") }
    }
    var photo: UIImage? = UIImage(contentsOfFile: Profile.photoURL.path())

    var displayName: String { name.trimmingCharacters(in: .whitespaces).isEmpty ? "나" : name.trimmingCharacters(in: .whitespaces) }
    var initials: String { String(displayName.suffix(2)) }

    func setPhoto(_ data: Data) {
        guard let img = UIImage(data: data) else { return }
        let side: CGFloat = 512
        let scale = side / min(img.size.width, img.size.height)
        let size = CGSize(width: img.size.width * scale, height: img.size.height * scale)
        let out = UIGraphicsImageRenderer(size: CGSize(width: side, height: side)).image { _ in
            img.draw(in: CGRect(x: (side - size.width) / 2, y: (side - size.height) / 2, width: size.width, height: size.height))
        }
        try? out.jpegData(compressionQuality: 0.85)?.write(to: Self.photoURL)
        photo = out
        avatar = "photo"
    }
}
