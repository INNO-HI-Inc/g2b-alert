import ActivityKit
import Foundation

/// "내가 볼게요"를 누르면 장애 카드를 띄우고, "해결됐어요"에 파랗게 바꾼 뒤 15분 뒤 내린다.
enum IncidentActivity {
    @MainActor
    static func start(_ item: HNItem, owner: String) {
        guard item.kind == .dash, ActivityAuthorizationInfo().areActivitiesEnabled else { return }
        guard !Activity<IncidentAttributes>.activities.contains(where: { $0.attributes.itemID == item.id }) else { return }
        let attributes = IncidentAttributes(itemID: item.id, title: item.title, source: item.source, since: item.posted)
        let state = IncidentAttributes.ContentState(owner: owner, resolved: false, endedAt: nil)
        _ = try? Activity.request(attributes: attributes, content: .init(state: state, staleDate: nil))
    }

    static func end(_ id: String) {
        for activity in Activity<IncidentAttributes>.activities where activity.attributes.itemID == id {
            let state = IncidentAttributes.ContentState(owner: activity.content.state.owner, resolved: true, endedAt: .now)
            Task { await activity.end(.init(state: state, staleDate: nil), dismissalPolicy: .after(.now + 15 * 60)) }
        }
    }
}
