import SwiftUI

/// 하이나우 디자인 토큰 (캔버스 "★ A×B 믹스" 기준)
enum HN {
    static let bg = Color(hex: 0x0F1216)
    static let card = Color(hex: 0x1B1F26)
    static let card2 = Color(hex: 0x262B33)
    static let line = Color(hex: 0x262B33)
    static let sub = Color(hex: 0xAAB3BE)
    static let dim = Color(hex: 0x6F7987)
    static let ink = Color(hex: 0x191F28)
    static let red = Color(hex: 0xD92D3A)
    static let redSoft = Color(hex: 0xFF7A83)
    static let redPill = Color(hex: 0xFFA3A9)
    static let blue = Color(hex: 0x2B6BE6)
    static let blueSoft = Color(hex: 0x9CC1FF)
    static let avatarBG = Color(hex: 0xDFE9FF)
    /// 마감 임박(긴급 아님) 강조색
    static let amber = Color(hex: 0xFFC25C)

    /// 화면 맨 위 상태 색: 급한 건이 있으면 빨강, 없으면 파랑. 아래로 갈수록 어두운 바탕에 묻힌다.
    static func mood(_ urgent: Bool) -> LinearGradient {
        let top = urgent ? Color(hex: 0xFF6B73) : Color(hex: 0x5B97FF)
        let mid = urgent ? Color(hex: 0xE0394B) : Color(hex: 0x2B6BE6)
        return LinearGradient(stops: [.init(color: top, location: 0), .init(color: mid, location: 0.38), .init(color: bg, location: 1)],
                              startPoint: .top, endPoint: .bottom)
    }

    /// 온보딩·MY처럼 조용한 화면의 옅은 파랑
    static let dimBlue = LinearGradient(colors: [Color(hex: 0x2B6BE6, alpha: 0.55), bg.opacity(0)], startPoint: .top, endPoint: .bottom)

    static let urgentCard = LinearGradient(colors: [Color(hex: 0xFF5A65), Color(hex: 0xC9283A)], startPoint: .topLeading, endPoint: .bottomTrailing)
    static let calmCard = LinearGradient(colors: [Color(hex: 0x4D8DFF), Color(hex: 0x2456C9)], startPoint: .topLeading, endPoint: .bottomTrailing)
}

extension Color {
    init(hex: UInt32, alpha: Double = 1) {
        self.init(.sRGB,
                  red: Double((hex >> 16) & 0xFF) / 255,
                  green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255,
                  opacity: alpha)
    }
}

// MARK: - 공통 컴포넌트

/// 흰 주 버튼 (어두운 바탕 위)
struct PrimaryButtonStyle: ButtonStyle {
    var filled = true
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 17, weight: .heavy))
            .frame(maxWidth: .infinity, minHeight: 56)
            .foregroundStyle(filled ? HN.ink : .white)
            .background(filled ? Color.white : HN.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
            .opacity(configuration.isPressed ? 0.85 : 1)
    }
}

/// 색 영역 위의 반투명 보조 버튼
struct GlassButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 15, weight: .bold))
            .foregroundStyle(.white)
            .padding(.horizontal, 18)
            .frame(minHeight: 54)
            .background(Color.white.opacity(configuration.isPressed ? 0.28 : 0.2), in: RoundedRectangle(cornerRadius: 18, style: .continuous))
    }
}

struct Card<Content: View>: View {
    var padding: EdgeInsets = EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16)
    @ViewBuilder var content: Content
    var body: some View {
        VStack(alignment: .leading, spacing: 0) { content }
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(HN.card, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
    }
}

struct StatusPill: View {
    let status: ItemStatus
    var body: some View {
        Text(status.label)
            .font(.system(size: 13, weight: .heavy))
            .foregroundStyle(status == .waiting ? Color(hex: 0xE6E9EE) : status == .doing ? HN.blueSoft : HN.sub)
            .padding(.horizontal, 9).padding(.vertical, 6)
            .background(status == .waiting ? Color.white.opacity(0.1) : status == .doing ? Color(hex: 0x448CFF, alpha: 0.16) : HN.card2,
                        in: RoundedRectangle(cornerRadius: 9, style: .continuous))
    }
}

/// 3D 종류 아이콘 (힉스필드)
struct KindIcon: View {
    let kind: AlertKind
    var urgent = false
    var size: CGFloat = 48
    var body: some View {
        Image(kind.iconAsset)
            .resizable().scaledToFit()
            .frame(width: size * 0.83, height: size * 0.83)
            .frame(width: size, height: size)
            .background(urgent ? Color(hex: 0xE8434F, alpha: 0.28) : HN.card2, in: RoundedRectangle(cornerRadius: size / 3, style: .continuous))
            .accessibilityHidden(true)
    }
}

struct StatTile: View {
    let label: String
    let value: String
    var color: Color = .white
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.system(size: 13)).foregroundStyle(HN.sub)
            Text(value).font(.system(size: 22, weight: .heavy)).foregroundStyle(color)
                .lineLimit(1).minimumScaleFactor(0.6)
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(HN.card, in: RoundedRectangle(cornerRadius: 20, style: .continuous))
        .accessibilityElement(children: .combine)
    }
}
