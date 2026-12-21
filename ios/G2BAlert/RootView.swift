import SwiftUI
import SafariServices

enum Tab: String, CaseIterable {
    case now = "나우", schedule = "일정", search = "검색", my = "MY"
    var symbol: String {
        switch self {
        case .now: "bell"
        case .schedule: "calendar"
        case .search: "magnifyingglass"
        case .my: "person"
        }
    }
}

struct RootView: View {
    @AppStorage("onboarded") private var onboarded = false
    @AppStorage("teamUnlocked") private var unlocked = false

    var body: some View {
        Group {
            if !unlocked {
                LockView { unlocked = true }
            } else if onboarded {
                MainView()
            } else {
                OnboardingView { onboarded = true }
            }
        }
        .background(HN.bg)
    }
}

struct MainView: View {
    @Environment(Store.self) private var store
    @EnvironmentObject private var push: Push
    @Environment(\.scenePhase) private var scenePhase

    #if DEBUG
    // 스크린샷용: -startTab search 처럼 실행 인자로 시작 탭 지정
    @State private var tab: Tab = {
        let a = ProcessInfo.processInfo.arguments
        if let i = a.firstIndex(of: "-startTab"), i + 1 < a.count, let t = Tab.allCases.first(where: { "\($0)" == a[i + 1] }) { return t }
        return .now
    }()
    #else
    @State private var tab: Tab = .now
    #endif
    @State private var nowPath: [String] = []
    @State private var schedulePath: [String] = []
    @State private var searchPath: [String] = []

    var body: some View {
        ZStack(alignment: .bottom) {
            Group {
                switch tab {
                case .now:
                    NavigationStack(path: $nowPath) {
                        HomeView(tab: $tab).withDetail()
                    }
                case .schedule:
                    NavigationStack(path: $schedulePath) {
                        ScheduleView().withDetail()
                    }
                case .search:
                    NavigationStack(path: $searchPath) {
                        SearchView().withDetail()
                    }
                case .my:
                    NavigationStack { MyView() }
                }
            }
            .safeAreaInset(edge: .bottom) { Color.clear.frame(height: 76) }

            // 목록이 탭바 밑으로 들어갈 때 겹쳐 보이지 않게
            LinearGradient(colors: [HN.bg.opacity(0), HN.bg], startPoint: .top, endPoint: .center)
                .frame(height: 120)
                .ignoresSafeArea()
                .allowsHitTesting(false)

            PillTabBar(tab: $tab)
                .padding(.bottom, 8)
        }
        .background(HN.bg)
        .task { TeamSync.shared.start(store: store); await store.load() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await store.load(); await push.refreshAuthorization() } }
        }
        .onOpenURL { url in
            // hinow://item/<id> (잠금화면 장애 카드)
            if url.scheme == "hinow", url.host() == "item" { push.pendingID = url.lastPathComponent }
        }
        .onChange(of: push.pendingID) { _, id in
            guard let id else { return }
            tab = .now
            nowPath = [id]
            push.pendingID = nil
        }
    }
}

/// 화면 위에 떠 있는 알약 탭바
struct PillTabBar: View {
    @Binding var tab: Tab

    var body: some View {
        HStack(spacing: 2) {
            ForEach(Tab.allCases, id: \.self) { t in
                let on = t == tab
                Button { tab = t } label: {
                    HStack(spacing: 6) {
                        Image(systemName: t.symbol).font(.system(size: 17, weight: .semibold))
                        if on { Text(t.rawValue).font(.system(size: 14, weight: .bold)).fixedSize() }
                    }
                    .padding(.horizontal, on ? 16 : 13)
                    .frame(height: 44)
                    .foregroundStyle(on ? HN.ink : HN.sub)
                    .background(on ? Color.white : Color.clear, in: Capsule())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(t.rawValue)
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(.horizontal, 8)
        .frame(height: 60)
        .background(Color(hex: 0x262B33, alpha: 0.94), in: Capsule())
        .overlay(Capsule().stroke(Color(hex: 0x343B46), lineWidth: 1))
        .shadow(color: .black.opacity(0.45), radius: 15, y: 10)
    }
}

extension View {
    func withDetail() -> some View {
        navigationDestination(for: String.self) { id in DetailView(id: id) }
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
