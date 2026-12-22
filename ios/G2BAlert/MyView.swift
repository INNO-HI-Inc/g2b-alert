import SwiftUI
import PhotosUI

/// 프로필 동그라미. 캐릭터 · 이니셜 · 내 사진
struct AvatarView: View {
    @Environment(Profile.self) private var profile
    var option: String? = nil
    var size: CGFloat

    var body: some View {
        let o = option ?? profile.avatar
        ZStack {
            switch o {
            case "photo":
                if let p = profile.photo {
                    Image(uiImage: p).resizable().scaledToFill()
                } else {
                    initials(HN.blue)
                }
            case "blue": initials(HN.blue)
            case "red": initials(Color(hex: 0xE8434F))
            default:
                HN.avatarBG
                Image("char_\(o)").resizable().scaledToFit()
                    .frame(width: size * 1.7, height: size * 1.7)
                    .offset(x: size * 0.15, y: size * 0.29)
            }
        }
        .frame(width: size, height: size)
        .clipShape(Circle())
        .accessibilityHidden(true)
    }

    private func initials(_ c: Color) -> some View {
        ZStack {
            c
            Text(profile.initials).font(.system(size: size * 0.3, weight: .bold)).foregroundStyle(.white)
        }
    }
}

/// 프로필 고르기: 캐릭터 4 + 이니셜 2, 사진이 있으면 사진이 맨 앞
struct AvatarPicker: View {
    @Environment(Profile.self) private var profile
    var size: CGFloat
    var columns: Int

    private var options: [String] {
        let base = ["a", "c", "d", "b", "blue", "red"]
        return profile.photo != nil ? ["photo"] + base.dropLast() : base
    }

    var body: some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: columns), spacing: 16) {
            ForEach(options, id: \.self) { o in
                let on = profile.avatar == o
                Button { profile.avatar = o } label: {
                    AvatarView(option: o, size: size)
                        .padding(3)
                        .overlay(Circle().stroke(on ? Color.white : .clear, lineWidth: 2))
                }
                .buttonStyle(.plain)
                .accessibilityLabel(o == "photo" ? "내 사진" : "프로필 \((options.firstIndex(of: o) ?? 0) + 1)")
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }
}

struct PhotoButton: View {
    @Environment(Profile.self) private var profile
    @State private var item: PhotosPickerItem?

    var body: some View {
        let label = profile.photo == nil ? "사진에서 가져오기" : "다른 사진 고르기"
        PhotosPicker(selection: $item, matching: .images) {
            Label(label, systemImage: "camera")
                .font(.system(size: 15, weight: .bold))
                .foregroundStyle(.white)
                .frame(maxWidth: .infinity, minHeight: 48)
                .background(Color(hex: 0x2A3039), in: RoundedRectangle(cornerRadius: 16, style: .continuous))
        }
        .onChange(of: item) { _, new in
            guard let new else { return }
            Task {
                if let data = try? await new.loadTransferable(type: Data.self) { profile.setPhoto(data) }
                item = nil
            }
        }
    }
}

struct MyView: View {
    @Environment(Store.self) private var store
    @Environment(Profile.self) private var profile
    @EnvironmentObject private var push: Push
    @Environment(\.openURL) private var openURL
    @State private var sheet = false
    @State private var editingName = false
    @State private var draft = ""

    var body: some View {
        let week = Fmt.calendar.dateInterval(of: .weekOfYear, for: .now)
        let newThisWeek = store.items.filter { $0.kind.isOpportunity && (week?.contains($0.posted) ?? false) }.count
        let incidents = store.items.filter { $0.kind == .dash && $0.urgent && store.status($0) != .done }.count
        ScrollView {
            VStack(alignment: .leading, spacing: 10) {
                Text("MY").font(.system(size: 26, weight: .heavy)).foregroundStyle(.white)
                    .padding(.horizontal, 4).padding(.top, 12).padding(.bottom, 6)

                // 프로필
                HStack(spacing: 14) {
                    Button { sheet = true } label: {
                        AvatarView(size: 56)
                            .overlay(alignment: .bottomTrailing) {
                                Image(systemName: "pencil").font(.system(size: 11, weight: .bold)).foregroundStyle(HN.ink)
                                    .frame(width: 22, height: 22).background(.white, in: Circle()).offset(x: 2, y: 2)
                            }
                    }
                    .accessibilityLabel("프로필 바꾸기")
                    VStack(alignment: .leading, spacing: 2) {
                        Text(profile.displayName).font(.system(size: 18, weight: .heavy))
                        Text("이노하이").font(.system(size: 13)).foregroundStyle(HN.sub)
                    }
                    Spacer()
                    Button(Member.named(profile.name) == nil ? "나 고르기" : "바꾸기") { editingName = true }
                        .font(.system(size: 13, weight: .bold))
                        .padding(.horizontal, 12).frame(height: 36)
                        .background(HN.card2, in: Capsule())
                }
                .foregroundStyle(.white)
                .padding(16)
                .background(HN.card, in: RoundedRectangle(cornerRadius: 24, style: .continuous))

                HStack(spacing: 8) {
                    StatTile(label: "이번 주 새 공고", value: "\(newThisWeek)")
                    StatTile(label: "고려 중", value: "\(store.consideringCount)", color: HN.amber)
                    StatTile(label: "장애", value: "\(incidents)", color: incidents > 0 ? HN.redSoft : HN.blueSoft)
                }

                // 받을 알림
                Card {
                    Text("받을 알림").font(.system(size: 13, weight: .bold)).foregroundStyle(HN.sub).padding(.top, 10)
                    if !push.configured {
                        Text("푸시 설정 파일이 아직 앱에 없어 알림을 받을 수 없어요.").font(.system(size: 13)).foregroundStyle(HN.redSoft).padding(.top, 6)
                    } else if !push.authorized {
                        Button("아이폰 설정에서 알림 허용하기") { openURL(URL(string: UIApplication.openNotificationSettingsURLString)!) }
                            .font(.system(size: 15, weight: .bold)).foregroundStyle(HN.blueSoft).padding(.top, 8)
                    }
                    KindToggles()
                }

                Card {
                    Text("조용한 시간").font(.system(size: 13, weight: .bold)).foregroundStyle(HN.sub).padding(.top, 10)
                    HStack(spacing: 12) {
                        Image("char_d").resizable().scaledToFit().frame(width: 50, height: 50).accessibilityHidden(true)
                        Text("아이폰 집중 모드를 따라요. 대시보드 긴급 장애는 집중 모드 중에도 울려요.")
                            .font(.system(size: 14)).foregroundStyle(.white)
                    }
                    .padding(.vertical, 10)
                }

                Card {
                    LabeledContent("공고 출처", value: "나라장터 · 크몽 · 기업마당 · K-Startup")
                        .padding(.vertical, 12)
                    Divider().overlay(HN.line)
                    LabeledContent("버전", value: Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "-")
                        .padding(.vertical, 12)
                }
                .font(.system(size: 15))
                .foregroundStyle(.white)
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 24)
        }
        .scrollIndicators(.hidden)
        .background(alignment: .top) { HN.dimBlue.frame(height: 320).ignoresSafeArea() }
        .background(HN.bg)
        .toolbar(.hidden, for: .navigationBar)
        .task { await push.refreshAuthorization() }
        .sheet(isPresented: $sheet) { ProfileSheet() }
        .sheet(isPresented: $editingName) {
            // 이름을 직접 쓰면 오타로 '나에게 온 알림'을 못 받는다 → 팀원 중에서 고른다
            VStack(alignment: .leading, spacing: 0) {
                Text("누구세요?").font(.system(size: 22, weight: .heavy)).padding(.top, 28)
                Text("팀원이 보낸 알림이 이 폰으로 와요").font(.system(size: 14)).foregroundStyle(HN.sub).padding(.top, 6)
                AssigneePicker(selected: Member.named(profile.name)) { m in
                    profile.name = m.name
                    push.syncTopics()
                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                    editingName = false
                }
                .padding(.top, 20)
                Spacer()
            }
            .padding(.horizontal, 20)
            .foregroundStyle(.white)
            .presentationDetents([.height(220)])
            .presentationBackground(HN.bg)
        }
    }
}

struct ProfileSheet: View {
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("프로필 고르기").font(.system(size: 20, weight: .heavy)).padding(.top, 24)
            Text("팀원 알림에 이 얼굴이 함께 보여요").font(.system(size: 14)).foregroundStyle(HN.sub).padding(.top, 4)
            AvatarPicker(size: 76, columns: 3).padding(.top, 22)
            PhotoButton().padding(.top, 22)
            Button("완료") { dismiss() }.buttonStyle(PrimaryButtonStyle()).padding(.top, 10)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 20)
        .padding(.bottom, 12)
        .presentationDetents([.medium, .large])
        .presentationDragIndicator(.visible)
        .presentationBackground(HN.card)
    }
}

/// 종류별 알림 켜고 끄기 (= FCM 토픽 구독)
struct KindToggles: View {
    @EnvironmentObject private var push: Push

    var body: some View {
        ForEach(AlertKind.visible) { k in
            HStack(spacing: 12) {
                KindIcon(kind: k)
                VStack(alignment: .leading, spacing: 2) {
                    Text(k.settingTitle).font(.system(size: 16, weight: .bold)).foregroundStyle(.white)
                    Text(k.settingSub).font(.system(size: 13)).foregroundStyle(HN.sub)
                }
                Spacer()
                Toggle(k.settingTitle, isOn: Binding(get: { push.isOn(k) }, set: { push.set(k, on: $0) }))
                    .labelsHidden()
                    .tint(HN.blue)
            }
            .padding(.vertical, 10)
            if k != AlertKind.visible.last { Divider().overlay(HN.line) }
        }
    }
}
