import SwiftUI

struct OnboardingView: View {
    @Environment(Profile.self) private var profile
    @EnvironmentObject private var push: Push
    let finish: () -> Void
    @State private var step = 0

    var body: some View {
        ZStack(alignment: .top) {
            Rectangle()
                .fill(step == 0 ? AnyShapeStyle(HN.mood(false)) : step == 3 ? AnyShapeStyle(HN.mood(true)) : AnyShapeStyle(HN.dimBlue))
                .frame(height: step == 0 || step == 3 ? 560 : 300)
                .ignoresSafeArea()
            VStack(alignment: .leading, spacing: 0) {
                if step > 0 { progress }
                Group {
                    switch step {
                    case 0: intro
                    case 1: nameStep
                    case 2: kindsStep
                    default: allowStep
                    }
                }
                .foregroundStyle(.white)
                Spacer(minLength: 0)
                bottom
            }
        }
        .background(HN.bg)
    }

    private var progress: some View {
        HStack(spacing: 8) {
            Button { step -= 1 } label: { Image(systemName: "chevron.left").font(.system(size: 20, weight: .semibold)).frame(width: 44, height: 44) }
                .foregroundStyle(.white)
                .accessibilityLabel("뒤로")
            HStack(spacing: 4) {
                ForEach(1...3, id: \.self) { i in
                    Capsule().fill(i <= step ? Color.white : Color.white.opacity(0.22)).frame(height: 4)
                }
            }
            .accessibilityElement()
            .accessibilityLabel("3단계 중 \(step)단계")
        }
        .padding(.leading, 8).padding(.trailing, 20)
    }

    private let title: (String) -> Text = { Text($0).font(.system(size: 26, weight: .heavy)) }

    // 1 소개
    private var intro: some View {
        VStack(alignment: .leading, spacing: 0) {
            Image("char_a").resizable().scaledToFit().frame(width: 160, height: 160).padding(.leading, -16).accessibilityHidden(true)
            Text("팀이 놓치면 안 되는 것만,\n지금 알려 드려요").font(.system(size: 30, weight: .heavy)).lineSpacing(4).padding(.top, 8)
            Text("누가 보고 있는지도 함께 보여서\n같은 일을 두 번 하지 않아요.").font(.system(size: 16)).lineSpacing(4).opacity(0.86).padding(.top, 10)
            VStack(spacing: 8) {
                sample(.dash, "대시보드 · 긴급", "반디온 센서 신호가 끊겼어요", "방금", urgent: true)
                sample(.bid, "입찰 · 오늘 마감", "IT 개발 용역 입찰 공고", "10분 전")
                sample(.notice, "사내 공지", "연말 정산 서류 제출 안내", "09:00")
            }
            .padding(.top, 28)
            .accessibilityHidden(true)
        }
        .padding(.horizontal, 20)
        .padding(.top, 24)
    }

    private func sample(_ k: AlertKind, _ tag: String, _ t: String, _ time: String, urgent: Bool = false) -> some View {
        HStack(spacing: 12) {
            KindIcon(kind: k, urgent: urgent)
            VStack(alignment: .leading, spacing: 2) {
                Text(tag).font(.system(size: 12, weight: .bold)).foregroundStyle(urgent ? HN.redSoft : HN.sub)
                Text(t).font(.system(size: 16, weight: .bold)).lineLimit(1)
            }
            Spacer()
            Text(time).font(.system(size: 12)).foregroundStyle(HN.sub).frame(maxHeight: .infinity, alignment: .top)
        }
        .padding(14)
        .background(HN.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .fixedSize(horizontal: false, vertical: true)
    }

    // 2 이름과 프로필
    private var nameStep: some View {
        @Bindable var profile = profile
        return VStack(alignment: .leading, spacing: 0) {
            Text("팀에서 뭐라고\n부르면 될까요?").font(.system(size: 26, weight: .heavy)).lineSpacing(4)
            Text("이름").font(.system(size: 14, weight: .semibold)).foregroundStyle(HN.sub).padding(.top, 24)
            TextField("", text: $profile.name, prompt: Text("예: 김이노").foregroundStyle(HN.dim))
                .font(.system(size: 22, weight: .bold))
                .textContentType(.name)
                .padding(.vertical, 12)
                .overlay(alignment: .bottom) { Rectangle().fill(profile.name.isEmpty ? Color(hex: 0x3A414C) : .white).frame(height: 2) }
            Text("프로필").font(.system(size: 14, weight: .semibold)).foregroundStyle(HN.sub).padding(.top, 26)
            AvatarPicker(size: 46, columns: 6).padding(.top, 12)
            PhotoButton().padding(.top, 14)
            Text("팀원에게는 이렇게 보여요").font(.system(size: 14, weight: .semibold)).foregroundStyle(HN.sub).padding(.top, 22)
            HStack(spacing: 10) {
                AvatarView(size: 34)
                (Text("\(profile.displayName)님").bold() + Text("이 보는 중")).font(.system(size: 15))
                Spacer()
                StatusPill(status: .doing)
            }
            .padding(.horizontal, 16).padding(.vertical, 14)
            .background(HN.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
            .padding(.top, 10)
        }
        .padding(.horizontal, 24)
        .padding(.top, 20)
    }

    // 3 받을 알림
    private var kindsStep: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("어떤 알림을\n받을까요?").font(.system(size: 26, weight: .heavy)).lineSpacing(4).padding(.horizontal, 8)
            Text("나중에 MY에서 언제든 바꿀 수 있어요.").font(.system(size: 15)).foregroundStyle(HN.sub).padding(.top, 8).padding(.horizontal, 8)
            Card { KindToggles() }.padding(.top, 18)
        }
        .padding(.horizontal, 16)
        .padding(.top, 20)
    }

    // 4 알림 허용
    private var allowStep: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text("급한 건,\n집중 모드여도 울려요").font(.system(size: 26, weight: .heavy)).lineSpacing(4)
            Text("알림을 켜 두면 이렇게 잠금화면에 바로 떠요.").font(.system(size: 15)).opacity(0.86).padding(.top, 8)
            VStack(spacing: -6) {
                Image("char_b").resizable().scaledToFit().frame(width: 170, height: 170).accessibilityHidden(true)
                LockNotificationSample()
            }
            .frame(maxWidth: .infinity)
            .padding(.top, 30)
        }
        .padding(.horizontal, 24)
        .padding(.top, 20)
    }

    private var bottom: some View {
        VStack(spacing: 4) {
            switch step {
            case 1:
                Button("다음") { step = 2 }.buttonStyle(PrimaryButtonStyle(filled: !profile.name.trimmingCharacters(in: .whitespaces).isEmpty))
                    .disabled(profile.name.trimmingCharacters(in: .whitespaces).isEmpty)
            case 3:
                Button("알림 허용하기") { Task { await push.requestPermission(); finish() } }.buttonStyle(PrimaryButtonStyle())
                Button("나중에 할게요") { finish() }
                    .font(.system(size: 15, weight: .semibold)).foregroundStyle(HN.sub).frame(height: 48)
            default:
                Button(step == 0 ? "시작하기" : "다음") { step += 1 }.buttonStyle(PrimaryButtonStyle())
            }
        }
        .padding(.horizontal, 16)
        .padding(.bottom, 8)
    }
}

/// 잠금화면 알림 미리보기 (온보딩용)
struct LockNotificationSample: View {
    var body: some View {
        HStack(spacing: 10) {
            Image("icon_dash").resizable().scaledToFit().frame(width: 30, height: 30)
                .frame(width: 40, height: 40)
                .background(LinearGradient(colors: [.white, Color(hex: 0xE6EEFC)], startPoint: .top, endPoint: .bottom), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            VStack(alignment: .leading, spacing: 1) {
                Label("시간 민감", systemImage: "clock").font(.system(size: 11, weight: .semibold)).foregroundStyle(HN.red)
                Text("긴급 · 반디온 센서 신호 없음").font(.system(size: 15, weight: .heavy)).foregroundStyle(HN.ink)
                Text("30분째 끊겼어요. 아직 아무도 안 봤어요.").font(.system(size: 13)).foregroundStyle(Color(hex: 0x4E5968))
            }
            Spacer(minLength: 0)
        }
        .padding(12)
        .background(Color(hex: 0xF5F6F8, alpha: 0.95), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
        .shadow(color: .black.opacity(0.35), radius: 15, y: 12)
        .accessibilityElement(children: .combine)
    }
}
