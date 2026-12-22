import SwiftUI

struct HomeView: View {
    @Environment(Store.self) private var store
    @Environment(Profile.self) private var profile
    @Binding var tab: Tab
    @State private var filter: AlertKind?

    private var urgent: [HNItem] { store.urgentWaiting }
    private var top: HNItem? { urgent.first }
    private var allDone: Bool { store.waiting().isEmpty && !store.items.isEmpty }
    private var fresh: [HNItem] { store.fresh }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                header
                if allDone { doneHero } else { hero }
                if !allDone { categories }
                listCard
                if let err = store.error {
                    Text(err).font(.system(size: 13)).foregroundStyle(HN.sub).padding(.horizontal, 20).padding(.top, 10)
                }
            }
            .padding(.bottom, 24)
        }
        .scrollIndicators(.hidden)
        .refreshable { await store.load() }
        .background(alignment: .top) {
            HN.mood(top != nil).frame(height: 520).ignoresSafeArea()
        }
        .background(HN.bg)
        .toolbar(.hidden, for: .navigationBar)
    }

    // MARK: 머리

    private var header: some View {
        HStack {
            Text("하이나우").font(.system(size: 22, weight: .heavy)).tracking(-0.5)
            Spacer()
            Button { tab = .my } label: { AvatarView(size: 40) }
                .accessibilityLabel("내 정보")
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 20)
        .padding(.top, 8)
    }

    private var hero: some View {
        VStack(alignment: .leading, spacing: 0) {
            ZStack(alignment: .topTrailing) {
                VStack(alignment: .leading, spacing: 0) {
                    Text(top?.tag ?? "최근 24시간")
                        .font(.system(size: 14, weight: .bold))
                        .padding(.horizontal, 11).padding(.vertical, 6)
                        .background(Color.white.opacity(0.2), in: Capsule())
                    Text("\(top != nil ? urgent.count : fresh.count)")
                        .font(.system(size: 96, weight: .heavy))
                        .tracking(-4)
                        .padding(.top, 6)
                        .contentTransition(.identity)
                    Text(top != nil ? "긴급 알림이 있어요" : fresh.isEmpty ? "새 공고를 기다리는 중이에요" : "새 공고가 올라왔어요")
                        .font(.system(size: 21, weight: .heavy))
                        .padding(.top, 2)
                    Text(top?.title ?? (fresh.isEmpty ? "올라오면 바로 알려 드릴게요" : (store.consideringCount > 0 ? "고려 중 \(store.consideringCount)건 · " : "") + "검색 탭에서 모아 봐요"))
                        .font(.system(size: 15))
                        .opacity(0.88)
                        .lineLimit(2)
                        .padding(.top, 4)
                        .padding(.trailing, 150)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                Image(top != nil ? "char_b" : "char_c")
                    .resizable().scaledToFit()
                    .frame(width: 180, height: 180)
                    .offset(x: 8, y: -4)
                    .accessibilityHidden(true)
            }
            .foregroundStyle(.white)
            .accessibilityElement(children: .combine)

            HStack(spacing: 8) {
                if let top, top.kind == .dash {
                    Button("내가 볼게요") {
                        store.take(top.id, me: profile.displayName)
                        UINotificationFeedbackGenerator().notificationOccurred(.success)
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    NavigationLink("자세히", value: top.id).buttonStyle(GlassButtonStyle())
                } else if let top {
                    Menu {
                        ForEach(Member.allCases) { m in
                            Button("\(m.name)에게 보내기") { TeamSync.shared.ping(to: m, item: top, from: profile.displayName) }
                        }
                    } label: {
                        Text("알림 보내기")
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    NavigationLink("자세히", value: top.id).buttonStyle(GlassButtonStyle())
                } else if let next = store.nextDeadline {
                    Button { tab = .schedule } label: {
                        HStack(spacing: 4) {
                            Text("다음 마감 · " + (next.bid?.dday.text ?? Fmt.mdhm(next.close)))
                            Image(systemName: "chevron.right").font(.system(size: 13, weight: .bold))
                        }
                        .frame(maxWidth: .infinity)
                    }
                    .buttonStyle(GlassButtonStyle())
                }
            }
            .padding(.top, 18)
        }
        .padding(.horizontal, 20)
        .padding(.top, 16)
    }

    private var doneHero: some View {
        VStack(spacing: 6) {
            Image("char_c").resizable().scaledToFit().frame(width: 200, height: 200).accessibilityHidden(true)
            Text("지금 처리할 게 없어요").font(.system(size: 26, weight: .heavy))
            Text("새 알림이 오면 바로 알려 드릴게요").font(.system(size: 15)).opacity(0.86)
        }
        .foregroundStyle(.white)
        .frame(maxWidth: .infinity)
        .padding(.top, 8)
        .padding(.bottom, 10)
    }

    // MARK: 종류 카드

    private var categories: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                CategoryCard(kind: nil, count: store.badgeCount(nil), selected: filter == nil) { filter = nil }
                ForEach(AlertKind.visible) { k in
                    CategoryCard(kind: k, count: store.badgeCount(k), selected: filter == k) { filter = k }
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 22)
    }

    // MARK: 목록

    private var listCard: some View {
        let rows: [HNItem] = allDone ? store.doneToday : store.items.filter { filter == nil || $0.kind == filter }
        let title = allDone ? "오늘 처리한 일" : (filter?.label ?? "전체 알림")
        return Card {
            HStack {
                Text(title).font(.system(size: 17, weight: .heavy))
                Spacer()
                Text("\(rows.count)건").font(.system(size: 13)).foregroundStyle(HN.sub)
            }
            .foregroundStyle(.white)
            .padding(.top, 12).padding(.bottom, 4)

            if rows.isEmpty {
                Text(store.loading ? "불러오는 중이에요" : "아직 받은 알림이 없어요")
                    .font(.system(size: 15)).foregroundStyle(HN.sub)
                    .frame(maxWidth: .infinity).padding(.vertical, 24)
            }
            LazyVStack(spacing: 0) {
                ForEach(rows) { item in
                    NavigationLink(value: item.id) {
                        AlertRow(item: item, status: store.status(item), owner: store.owner(item), verdict: store.verdict(item), read: store.isRead(item))
                    }
                    .buttonStyle(.plain)
                    .rowActions(item)
                    if item.id != rows.last?.id { Divider().overlay(HN.line) }
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.top, 10)
    }
}

struct CategoryCard: View {
    let kind: AlertKind?
    let count: Int
    let selected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 1) {
                Image(kind?.iconAsset ?? "icon_all")
                    .resizable().scaledToFit()
                    .frame(width: 40, height: 40)
                    .padding(.leading, -4).padding(.top, -4)
                Spacer(minLength: 0)
                Text("\(count)")
                    .font(.system(size: 24, weight: .heavy))
                    .foregroundStyle(count == 0 ? (selected ? HN.ink : HN.dim)
                                     : kind == .dash ? (selected ? HN.red : HN.redSoft)
                                     : (selected ? HN.blue : HN.blueSoft))
                Text(kind?.short ?? "전체")
                    .font(.system(size: 14, weight: .bold))
                    .foregroundStyle(selected ? HN.ink : Color(hex: 0xE6E9EE))
                    .lineLimit(1).minimumScaleFactor(0.8)
            }
            .padding(12)
            .frame(maxWidth: .infinity, minHeight: 104, alignment: .leading)
            .background(selected ? Color.white : HN.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(kind?.short ?? "전체") " + (kind?.isOpportunity == true ? "새 공고" : "확인할 건") + " \(count)건")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct AlertRow: View {
    let item: HNItem
    let status: ItemStatus
    let owner: String?
    var verdict: Verdict? = nil
    var read = false

    /// 24시간 안에 올라온 건
    private var isNew: Bool {
        !read && status == .waiting && Date.now.timeIntervalSince(item.posted) < 86_400
    }
    /// 3일 안에 마감되는 입찰 (긴급은 아니고, 놓치지 말라는 표시)
    private var closingSoon: Bool {
        status == .waiting && (item.bid?.dday.urgent ?? false)
    }

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            KindIcon(kind: item.kind, urgent: item.urgent && status == .waiting)
            VStack(alignment: .leading, spacing: 5) {
                HStack(spacing: 6) {
                    if let verdict { VerdictTag(verdict: verdict) }
                    if isNew, verdict != .pass { NewBadge() }
                    Text(item.tag)
                        .font(.system(size: 13, weight: .bold))
                        .foregroundStyle(item.urgent && status == .waiting ? HN.redSoft : closingSoon ? HN.amber : HN.sub)
                        .lineLimit(1)
                }
                Text(item.title)
                    .font(.system(size: 17, weight: .bold))
                    .foregroundStyle(status == .done ? HN.sub : .white)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                Text(item.meta)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(Color(hex: 0xC9D0D9))
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if item.kind.isOpportunity, status != .done, let d = item.bid?.dday {
                DdayPill(dday: d)
            } else {
                StatusPill(status: status)
            }
        }
        .padding(.vertical, 16)
        .opacity(verdict == .pass ? 0.4 : 1)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel((isNew ? "새 알림, " : "") + "\(item.tag), \(item.title), \(item.meta), \(status.label)")
    }
}

/// 공고 목록 오른쪽 남은 기간. 3일 안이면 노랑.
struct DdayPill: View {
    let dday: (text: String, urgent: Bool, today: Bool)
    var body: some View {
        let short = dday.today ? "오늘" : dday.text.hasPrefix("내일") ? "내일" : dday.text == "-" ? "상시" : dday.text
        Text(short)
            .font(.system(size: 13, weight: .heavy))
            .monospacedDigit()
            .foregroundStyle(dday.urgent ? HN.ink : Color(hex: 0xE6E9EE))
            .padding(.horizontal, 9).padding(.vertical, 6)
            .background(dday.urgent ? HN.amber : Color.white.opacity(0.1), in: RoundedRectangle(cornerRadius: 9, style: .continuous))
    }
}

/// 새로 들어온 알림 표시
struct NewBadge: View {
    var onLead = false
    var body: some View {
        Text("NEW")
            .font(.system(size: 11, weight: .heavy))
            .foregroundStyle(onLead ? HN.blue : .white)
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(onLead ? Color.white : HN.blue, in: Capsule())
            .accessibilityHidden(true)
    }
}

/// 새 공고 카드 (가로 스크롤). 첫 장은 파란 그라데이션으로 눈에 띄게.
struct FreshCard: View {
    let item: HNItem
    var lead = false

    private var dday: (text: String, urgent: Bool, today: Bool)? { item.bid?.dday }
    private var amount: String { item.bid?.amountText ?? "" }
    private var org: String { item.bid?.org ?? item.source }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                NewBadge(onLead: lead)
                Text(Fmt.ago(item.posted)).font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(lead ? Color.white.opacity(0.85) : HN.sub)
                Spacer(minLength: 0)
                KindIcon(kind: item.kind, size: 34)
            }
            Text(item.title)
                .font(.system(size: 19, weight: .heavy))
                .foregroundStyle(.white)
                .lineLimit(3)
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.top, 12)
            Text(org)
                .font(.system(size: 14, weight: .medium))
                .foregroundStyle(lead ? Color.white.opacity(0.85) : HN.sub)
                .lineLimit(1)
                .padding(.top, 6)
            Spacer(minLength: 14)
            HStack(alignment: .lastTextBaseline) {
                if !amount.isEmpty {
                    Text(amount).font(.system(size: 24, weight: .heavy)).foregroundStyle(.white)
                        .lineLimit(1).minimumScaleFactor(0.7)
                }
                Spacer(minLength: 8)
                if let d = dday {
                    Text(d.text)
                        .font(.system(size: 13, weight: .heavy))
                        .foregroundStyle(lead ? HN.blue : (d.urgent ? HN.ink : .white))
                        .padding(.horizontal, 10).padding(.vertical, 6)
                        .background(lead ? Color.white : (d.urgent ? HN.amber : HN.card2), in: Capsule())
                        .lineLimit(1)
                }
            }
        }
        .padding(18)
        .frame(width: 290, height: 230, alignment: .topLeading)
        .background {
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(lead ? AnyShapeStyle(HN.calmCard) : AnyShapeStyle(HN.card))
        }
        .overlay {
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .strokeBorder(Color.white.opacity(lead ? 0.18 : 0.06), lineWidth: 1)
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel("새 공고, \(item.title), \(org), \(amount), \(dday?.text ?? "")")
    }
}

/// 새로 올라온 공고 가로 카드 (검색 탭 빈 화면에서 사용)
struct FreshSection: View {
    let items: [HNItem]
    var readAll: (() -> Void)? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("새로 올라온 공고").font(.system(size: 20, weight: .heavy))
                Text("\(items.count)").font(.system(size: 20, weight: .heavy)).foregroundStyle(HN.blueSoft)
                Spacer()
                if let readAll {
                    Button("모두 읽음") { withAnimation { readAll() } }
                        .font(.system(size: 14, weight: .bold))
                        .foregroundStyle(HN.blueSoft)
                }
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 20)
            ScrollView(.horizontal) {
                LazyHStack(spacing: 12) {
                    ForEach(Array(items.prefix(10).enumerated()), id: \.element.id) { i, item in
                        NavigationLink(value: item.id) { FreshCard(item: item, lead: i == 0) }
                            .buttonStyle(.plain)
                    }
                }
                .scrollTargetLayout()
                .padding(.horizontal, 16)
            }
            .scrollTargetBehavior(.viewAligned)
            .scrollIndicators(.hidden)
        }
    }
}

/// 목록을 길게 누르면: 열지 않고 고려/별로, 읽음, 팀원에게 보내기
struct RowActions: ViewModifier {
    let item: HNItem
    @Environment(Store.self) private var store
    @Environment(Profile.self) private var profile

    func body(content: Content) -> some View {
        content.contextMenu {
            if item.kind.isOpportunity {
                Button { store.setVerdict(item.id, .consider) } label: {
                    Label(store.verdict(item) == .consider ? "고려 취소" : "고려해 볼게요", systemImage: "star")
                }
                Button { store.setVerdict(item.id, .pass) } label: {
                    Label(store.verdict(item) == .pass ? "별로 취소" : "별로예요", systemImage: "hand.thumbsdown")
                }
            } else if store.status(item) == .waiting {
                Button { store.take(item.id, me: profile.displayName) } label: { Label("내가 볼게요", systemImage: "hand.raised") }
            }
            if !store.isRead(item) {
                Button { store.markRead(item.id) } label: { Label("읽음으로 표시", systemImage: "envelope.open") }
            }
            Menu {
                ForEach(Member.allCases) { m in
                    Button("\(m.name)에게 보내기") { TeamSync.shared.ping(to: m, item: item, from: profile.displayName) }
                }
            } label: { Label("팀원에게 보내기", systemImage: "paperplane") }
            if let url = item.url { ShareLink(item: url) { Label("링크 공유", systemImage: "square.and.arrow.up") } }
        }
    }
}

extension View {
    func rowActions(_ item: HNItem) -> some View { modifier(RowActions(item: item)) }
}
