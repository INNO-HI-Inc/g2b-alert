import ActivityKit
import SwiftUI
import WidgetKit

@main
struct HiNowWidgets: WidgetBundle {
    var body: some Widget {
        IncidentLiveActivity()
    }
}

private extension Color {
    init(hex: UInt32) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255)
    }
    static let hnRed = Color(hex: 0xFF5A65)
    static let hnRedDeep = Color(hex: 0xB8243A)
    static let hnBlue = Color(hex: 0x4D8DFF)
    static let hnBlueDeep = Color(hex: 0x2456C9)
}

private func gradient(_ resolved: Bool) -> LinearGradient {
    LinearGradient(colors: resolved ? [.hnBlue, .hnBlueDeep] : [.hnRed, .hnRedDeep], startPoint: .topLeading, endPoint: .bottomTrailing)
}

/// 경과 시간: 대응 중엔 시계처럼 올라가고, 해결되면 걸린 시간으로 멈춘다
private struct Elapsed: View {
    let since: Date
    let state: IncidentAttributes.ContentState
    var body: some View {
        if let end = state.endedAt {
            Text(Duration.seconds(end.timeIntervalSince(since)).formatted(.units(allowed: [.hours, .minutes], width: .narrow)))
        } else {
            Text(timerInterval: since...Date.distantFuture, countsDown: false)
        }
    }
}

struct IncidentLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: IncidentAttributes.self) { ctx in
            LockScreenCard(attributes: ctx.attributes, state: ctx.state)
                .activityBackgroundTint(ctx.state.resolved ? .hnBlueDeep : .hnRedDeep)
                .activitySystemActionForegroundColor(.white)
                .widgetURL(URL(string: "hinow://item/\(ctx.attributes.itemID)"))
        } dynamicIsland: { ctx in
            let done = ctx.state.resolved
            return DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Image(done ? "char_c" : "char_b").resizable().scaledToFit().frame(width: 52, height: 52)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Elapsed(since: ctx.attributes.since, state: ctx.state)
                        .font(.system(size: 26, weight: .heavy)).monospacedDigit()
                        .foregroundStyle(done ? Color.hnBlue : Color.hnRed)
                        .frame(maxWidth: 110, alignment: .trailing)
                }
                DynamicIslandExpandedRegion(.center) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(done ? "해결됨" : "장애 대응 중").font(.system(size: 12, weight: .bold))
                            .foregroundStyle(done ? Color.hnBlue : Color.hnRed)
                        Text(ctx.attributes.title).font(.system(size: 15, weight: .heavy)).lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    Text(done ? "\(ctx.state.owner)님이 해결했어요" : "\(ctx.state.owner)님이 보고 있어요")
                        .font(.system(size: 13)).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            } compactLeading: {
                HStack(spacing: 5) {
                    Circle().fill(done ? Color.hnBlue : Color.hnRed).frame(width: 9, height: 9)
                    Text(ctx.attributes.source).font(.system(size: 13, weight: .bold)).lineLimit(1)
                }
            } compactTrailing: {
                Elapsed(since: ctx.attributes.since, state: ctx.state)
                    .font(.system(size: 13, weight: .bold)).monospacedDigit()
                    .foregroundStyle(done ? Color.hnBlue : Color.hnRed)
                    .frame(maxWidth: 52)
            } minimal: {
                Circle().fill(done ? Color.hnBlue : Color.hnRed).frame(width: 10, height: 10)
            }
            .widgetURL(URL(string: "hinow://item/\(ctx.attributes.itemID)"))
            .keylineTint(done ? .hnBlue : .hnRed)
        }
    }
}

struct LockScreenCard: View {
    let attributes: IncidentAttributes
    let state: IncidentAttributes.ContentState

    var body: some View {
        let done = state.resolved
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 10) {
                Image(done ? "char_c" : "char_b").resizable().scaledToFit().frame(width: 56, height: 56)
                VStack(alignment: .leading, spacing: 2) {
                    Text(done ? "해결됨" : "장애 대응 중").font(.system(size: 12, weight: .bold)).opacity(0.9)
                    Text(attributes.title).font(.system(size: 17, weight: .heavy)).lineLimit(2)
                }
                Spacer(minLength: 4)
                Elapsed(since: attributes.since, state: state)
                    .font(.system(size: 28, weight: .heavy)).monospacedDigit()
                    .multilineTextAlignment(.trailing)
                    .frame(maxWidth: 110, alignment: .trailing)
            }
            HStack(spacing: 4) {
                Capsule().fill(.white).frame(height: 5)
                Capsule().fill(.white).frame(height: 5)
                Capsule().fill(done ? Color.white : Color.white.opacity(0.3)).frame(height: 5)
            }
            HStack {
                Text("발생")
                Spacer()
                Text(done ? "\(state.owner)님이 해결" : "\(state.owner)님 대응 중").fontWeight(.bold).foregroundStyle(.white)
                Spacer()
                Text("해결")
            }
            .font(.system(size: 12))
            .foregroundStyle(.white.opacity(0.75))
        }
        .foregroundStyle(.white)
        .padding(16)
        .background(gradient(done))
    }
}
