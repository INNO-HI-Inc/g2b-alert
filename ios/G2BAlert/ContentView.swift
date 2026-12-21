import SwiftUI
import SafariServices

enum SortKey: String, CaseIterable, Identifiable {
    case posted = "최근 공고순"
    case close = "마감 임박순"
    case price = "금액 큰 순"
    var id: String { rawValue }
}

struct ContentView: View {
    @Environment(BidStore.self) private var store
    @EnvironmentObject private var push: Push
    @Environment(\.scenePhase) private var scenePhase

    @State private var query = ""
    @State private var sort: SortKey = .posted
    @State private var onlyOpen = true
    @State private var onlyStarred = false
    @State private var safariURL: URL?
    @State private var showSettings = false

    private var visible: [Bid] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        var list = store.bids.filter { b in
            if onlyOpen && b.isClosed { return false }
            if onlyStarred && !store.starred.contains(b.no) { return false }
            if q.isEmpty { return true }
            return "\(b.title) \(b.org) \(b.ntceOrg) \(b.cls)".lowercased().contains(q)
        }
        switch sort {
        case .posted: list.sort { $0.posted > $1.posted }
        case .close: list.sort { ($0.close.isEmpty ? "9" : $0.close) < ($1.close.isEmpty ? "9" : $1.close) }
        case .price: list.sort { $0.amount > $1.amount }
        }
        return list
    }

    var body: some View {
        NavigationStack {
            List {
                if let err = store.error {
                    Label(err, systemImage: "wifi.exclamationmark")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Section {
                    ForEach(visible) { bid in
                        BidRow(bid: bid, starred: store.starred.contains(bid.no))
                            .contentShape(Rectangle())
                            .onTapGesture { safariURL = URL(string: bid.url) }
                            .swipeActions(edge: .trailing) {
                                Button { store.toggleStar(bid) } label: {
                                    Label("관심", systemImage: store.starred.contains(bid.no) ? "star.slash" : "star")
                                }.tint(.orange)
                            }
                            .contextMenu {
                                Button { store.toggleStar(bid) } label: {
                                    Label(store.starred.contains(bid.no) ? "관심 해제" : "관심 공고", systemImage: "star")
                                }
                                if let url = URL(string: bid.url) {
                                    ShareLink(item: url, subject: Text(bid.title), message: Text(bid.title)) {
                                        Label("공유", systemImage: "square.and.arrow.up")
                                    }
                                }
                            }
                    }
                } header: {
                    Text("\(visible.count)건").textCase(nil)
                }
            }
            .listStyle(.plain)
            .overlay {
                if visible.isEmpty && !store.loading {
                    ContentUnavailableView(
                        onlyStarred ? "관심 공고가 없어요" : "조건에 맞는 공고가 없어요",
                        systemImage: onlyStarred ? "star" : "doc.text.magnifyingglass",
                        description: Text(onlyStarred ? "공고를 왼쪽으로 밀어 관심 공고로 표시하세요." : "검색어나 필터를 바꿔 보세요.")
                    )
                }
            }
            .searchable(text: $query, prompt: "공고명, 기관명 검색")
            .refreshable { await store.load() }
            .navigationTitle("IT 입찰공고")
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    Button { showSettings = true } label: {
                        Image(systemName: push.configured && push.authorized && push.enabled ? "bell.fill" : "bell.slash")
                    }
                    .accessibilityLabel("알림 설정")
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Picker("정렬", selection: $sort) {
                            ForEach(SortKey.allCases) { Text($0.rawValue).tag($0) }
                        }
                        Toggle("마감 전만", isOn: $onlyOpen)
                        Toggle("관심 공고만", isOn: $onlyStarred)
                    } label: {
                        Image(systemName: "line.3.horizontal.decrease.circle")
                    }
                    .accessibilityLabel("정렬 및 필터")
                }
            }
        }
        .sheet(item: $safariURL) { url in
            SafariView(url: url).ignoresSafeArea()
        }
        .sheet(isPresented: $showSettings) {
            SettingsView().environmentObject(push)
        }
        .task { await store.load() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                Task { await store.load(); await push.refreshAuthorization() }
            }
        }
        .onChange(of: push.pendingURL) { _, url in
            guard let url else { return }
            safariURL = url
            push.pendingURL = nil
        }
    }
}

struct BidRow: View {
    let bid: Bid
    let starred: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .top, spacing: 8) {
                Text(bid.title)
                    .font(.body.weight(.semibold))
                    .foregroundStyle(bid.isClosed ? .secondary : .primary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                let d = bid.dday
                Text(d.text)
                    .font(.caption.weight(.bold))
                    .padding(.horizontal, 8).padding(.vertical, 3)
                    .background(d.urgent ? Color.red.opacity(0.12) : Color.accentColor.opacity(0.12), in: Capsule())
                    .foregroundStyle(bid.isClosed ? .gray : (d.urgent ? .red : .accentColor))
            }
            HStack(spacing: 6) {
                if starred { Image(systemName: "star.fill").foregroundStyle(.orange) }
                if bid.isNew { Tag(text: "NEW", color: .green) }
                if !bid.kind.isEmpty && bid.kind != "등록공고" { Tag(text: bid.kind, color: .orange) }
                if !bid.cls.isEmpty { Tag(text: bid.cls, color: .gray) }
            }
            .font(.caption2)
            Text("\(bid.org) · \(bid.amountText)")
                .font(.subheadline)
            Text("마감 \(bid.shortClose) · \(bid.regions.joined(separator: ", "))")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
        .accessibilityElement(children: .combine)
    }
}

struct Tag: View {
    let text: String
    let color: Color
    var body: some View {
        Text(text)
            .lineLimit(1)
            .padding(.horizontal, 6).padding(.vertical, 2)
            .background(color.opacity(0.12), in: RoundedRectangle(cornerRadius: 4))
            .foregroundStyle(color == .gray ? .secondary : color)
    }
}

struct SettingsView: View {
    @EnvironmentObject private var push: Push
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if !push.configured {
                        Label("푸시 설정 파일(GoogleService-Info.plist)이 앱에 없어 알림을 받을 수 없습니다.", systemImage: "exclamationmark.triangle")
                            .foregroundStyle(.orange)
                    } else if !push.authorized {
                        Button("아이폰 설정에서 알림 허용하기") {
                            openURL(URL(string: UIApplication.openNotificationSettingsURLString)!)
                        }
                    } else {
                        Toggle("새 공고 알림 받기", isOn: Binding(get: { push.enabled }, set: { push.setEnabled($0) }))
                    }
                } footer: {
                    Text("용역 · IT 개발/구축 · 참가가능지역 서울·전국 공고가 새로 올라오면 30분 안에 알려 드립니다.")
                }
                Section("데이터") {
                    LabeledContent("출처", value: "조달청 나라장터 OpenAPI")
                    LabeledContent("버전", value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "-")
                }
            }
            .navigationTitle("알림 설정")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { Button("완료") { dismiss() } }
            .task { await push.refreshAuthorization() }
        }
    }
}

struct SafariView: UIViewControllerRepresentable {
    let url: URL
    func makeUIViewController(context: Context) -> SFSafariViewController { SFSafariViewController(url: url) }
    func updateUIViewController(_ vc: SFSafariViewController, context: Context) {}
}

extension URL: @retroactive Identifiable {
    public var id: String { absoluteString }
}
