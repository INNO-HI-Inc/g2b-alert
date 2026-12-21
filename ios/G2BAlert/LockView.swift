import SwiftUI
import CryptoKit

/// 팀 공용 입장 코드 화면. 한 번 맞히면 이 기기에서는 다시 묻지 않는다.
/// 코드를 바꾸려면: printf %s "hinow:새코드" | shasum -a 256 결과를 codeHash에 넣는다.
enum TeamLock {
    static let length = 6
    static let codeHash = "e60d260507087cd4e1ee9a4aa87c324ffbbbde597694e74abbae876be5b12c39"

    static func check(_ code: String) -> Bool {
        let digest = SHA256.hash(data: Data("hinow:\(code)".utf8))
        return digest.map { String(format: "%02x", $0) }.joined() == codeHash
    }
}

struct LockView: View {
    let unlock: () -> Void
    @State private var code = ""
    @State private var wrong = false
    @State private var shake: CGFloat = 0

    var body: some View {
        ZStack(alignment: .top) {
            Rectangle().fill(HN.dimBlue).frame(height: 300).ignoresSafeArea()
            VStack(spacing: 0) {
                Image("char_a").resizable().scaledToFit().frame(width: 120, height: 120)
                    .padding(.top, 48).accessibilityHidden(true)
                Text("팀 코드를 입력해 주세요").font(.system(size: 24, weight: .heavy)).padding(.top, 12)
                Text(wrong ? "코드가 맞지 않아요. 다시 입력해 주세요." : "하이나우는 팀원만 쓸 수 있어요.\n코드는 관리자에게 받아 주세요.")
                    .font(.system(size: 15)).multilineTextAlignment(.center).lineSpacing(3)
                    .foregroundStyle(wrong ? HN.redSoft : HN.sub).padding(.top, 8)
                    .accessibilityAddTraits(wrong ? .updatesFrequently : [])

                HStack(spacing: 10) {
                    ForEach(0..<TeamLock.length, id: \.self) { i in
                        Circle()
                            .fill(i < code.count ? Color.white : Color.white.opacity(0.18))
                            .frame(width: 14, height: 14)
                    }
                }
                .modifier(Shake(amount: shake))
                .padding(.top, 32)
                .accessibilityElement()
                .accessibilityLabel("\(TeamLock.length)자리 중 \(code.count)자리 입력됨")

                Spacer(minLength: 16)
                keypad.padding(.horizontal, 32).padding(.bottom, 24)
            }
            .foregroundStyle(.white)
        }
        .background(HN.bg)
    }

    private var keypad: some View {
        let keys = ["1", "2", "3", "4", "5", "6", "7", "8", "9", "", "0", "del"]
        return LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 16), count: 3), spacing: 14) {
            ForEach(keys, id: \.self) { k in
                if k.isEmpty {
                    Color.clear.frame(height: 64)
                } else {
                    Button { tap(k) } label: {
                        Group {
                            if k == "del" { Image(systemName: "delete.left").font(.system(size: 22, weight: .semibold)) }
                            else { Text(k).font(.system(size: 28, weight: .semibold)) }
                        }
                        .frame(maxWidth: .infinity, minHeight: 64)
                        .background(k == "del" ? Color.clear : HN.card, in: Circle().inset(by: -2))
                        .contentShape(Rectangle())
                    }
                    .foregroundStyle(.white)
                    .accessibilityLabel(k == "del" ? "지우기" : k)
                }
            }
        }
    }

    private func tap(_ k: String) {
        if k == "del" { if !code.isEmpty { code.removeLast() }; return }
        guard code.count < TeamLock.length else { return }
        code.append(k)
        wrong = false
        guard code.count == TeamLock.length else { return }
        if TeamLock.check(code) {
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            unlock()
        } else {
            UINotificationFeedbackGenerator().notificationOccurred(.error)
            wrong = true
            withAnimation(.linear(duration: 0.4)) { shake += 1 }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { code = "" }
        }
    }
}

private struct Shake: GeometryEffect {
    var amount: CGFloat
    var animatableData: CGFloat {
        get { amount }
        set { amount = newValue }
    }
    func effectValue(size: CGSize) -> ProjectionTransform {
        ProjectionTransform(CGAffineTransform(translationX: 10 * sin(amount * .pi * 6), y: 0))
    }
}
