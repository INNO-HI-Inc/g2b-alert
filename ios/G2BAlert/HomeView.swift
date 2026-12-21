import SwiftUI

struct HomeView: View {
    @Environment(Store.self) private var store
    @Environment(Profile.self) private var profile
    @Binding var tab: Tab
    @State private var filter: AlertKind?

    private var urgent: [HNItem] { store.urgentWaiting }
    private var top: HNItem? { urgent.first }
    private var allDone: Bool { store.waiting().isEmpty && !store.items.isEmpty }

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
            Text("이노하이").font(.system(size: 17, weight: .bold))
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
                    Text(top?.tag ?? "급한 알림 없음")
                        .font(.system(size: 14, weight: .bold))
                        .padding(.horizontal, 11).padding(.vertical, 6)
                        .background(Color.white.opacity(0.2), in: Capsule())
                    Text("\(urgent.count)")
                        .font(.system(size: 96, weight: .heavy))
                        .tracking(-4)
                        .padding(.top, 6)
                        .contentTransition(.identity)
                    Text(top != nil ? "긴급 알림이 있어요" : "급한 알림이 없어요")
                        .font(.system(size: 21, weight: .heavy))
                        .padding(.top, 2)
                    Text(top?.title ?? "대기 \(store.waiting().count)건은 천천히 봐도 돼요")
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
                if let top {
                    Button("내가 볼게요") { store.take(top.id, me: profile.displayName) }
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
                CategoryCard(kind: nil, count: store.waiting().count, selected: filter == nil) { filter = nil }
                ForEach([AlertKind.dash, .bid, .notice]) { k in
                    CategoryCard(kind: k, count: store.waiting(k).count, selected: filter == k) { filter = k }
                }
            }
            Text("숫자는 아직 처리하지 않은 대기 건이에요")
                .font(.system(size: 12)).foregroundStyle(HN.sub)
                .padding(.leading, 4)
        }
        .padding(.horizontal, 16)
        .padding(.top, 22)
    }

    // MARK: 목록

    private var listCard: some View {
        let rows: [HNItem] = allDone ? store.doneToday : store.items.filter { filter == nil || $0.kind == filter }
        let title = allDone ? "오늘 처리한 일" : (filter?.label ?? "모든 알림")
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
                        AlertRow(item: item, status: store.status(item), owner: store.owner(item))
                    }
                    .buttonStyle(.plain)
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
                    .foregroundStyle(count > 0 ? (selected ? HN.red : HN.redSoft) : (selected ? HN.ink : HN.dim))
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
        .accessibilityLabel("\(kind?.short ?? "전체") 대기 \(count)건")
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

struct AlertRow: View {
    let item: HNItem
    let status: ItemStatus
    let owner: String?

    /// 24시간 안에 올라온 건
    private var isNew: Bool {
        status == .waiting && Date.now.timeIntervalSince(item.posted) < 86_400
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
                    if isNew { NewBadge() }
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
                Text(owner.map { status == .done ? "\($0)님 처리" : "\($0)님 보는 중" } ?? item.meta)
                    .font(.system(size: 14, weight: .medium))
                    .foregroundStyle(Color(hex: 0xC9D0D9))
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            StatusPill(status: status)
        }
        .padding(.vertical, 16)
        .padding(.horizontal, isNew ? 10 : 0)
        .background(isNew ? Color(hex: 0x2B6BE6, alpha: 0.12) : .clear, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        .padding(.horizontal, isNew ? -10 : 0)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityLabel((isNew ? "새 알림, " : "") + "\(item.tag), \(item.title), \(item.meta), \(status.label)")
    }
}

/// 새로 들어온 알림 표시
struct NewBadge: View {
    var body: some View {
        Text("NEW")
            .font(.system(size: 11, weight: .heavy))
            .foregroundStyle(.white)
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(HN.blue, in: Capsule())
            .accessibilityHidden(true)
    }
}
