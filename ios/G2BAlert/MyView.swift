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
        let stats = store.weekStats(me: profile.displayName)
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
                    Button("이름 바꾸기") { draft = profile.name; editingName = true }
                        .font(.system(size: 13, weight: .bold))
                        .padding(.horizontal, 12).frame(height: 36)
                        .background(HN.card2, in: Capsule())
                }
                .foregroundStyle(.white)
                .padding(16)
                .background(HN.card, in: RoundedRectangle(cornerRadius: 24, style: .continuous))

                HStack(spacing: 8) {
                    StatTile(label: "이번 주 맡음", value: "\(stats.taken)")
                    StatTile(label: "해결", value: "\(stats.done)", color: HN.blueSoft)
                    StatTile(label: "평균 응답", value: stats.avg)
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
                    LabeledContent("입찰 출처", value: "조달청 나라장터 · 크몽")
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
        .alert("이름 바꾸기", isPresented: $editingName) {
            TextField("이름", text: $draft)
            Button("취소", role: .cancel) {}
            Button("저장") { profile.name = draft }
        } message: { Text("팀원에게 \"○○님이 보는 중\"으로 보여요") }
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
