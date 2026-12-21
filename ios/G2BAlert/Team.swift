import SwiftUI
import FirebaseAuth
import FirebaseFirestore

/// 팀원 4명. 색은 빨·노·초·파.
enum Member: String, CaseIterable, Identifiable {
    case minwoo = "민우", junhak = "준학", byungmin = "병민", minsu = "민수"
    var id: String { rawValue }
    var name: String { rawValue }

    var color: Color {
        switch self {
        case .minwoo: Color(hex: 0xFF5A65)
        case .junhak: Color(hex: 0xFFC83D)
        case .byungmin: Color(hex: 0x2FCB7A)
        case .minsu: Color(hex: 0x4D8DFF)
        }
    }
    /// 칩 위 글자색 (노랑·초록 위엔 어두운 글자)
    var ink: Color { self == .junhak || self == .byungmin ? HN.ink : .white }

    static func named(_ s: String?) -> Member? { s.flatMap { Member(rawValue: $0) } }
}

/// 담당·처리 상태를 Firestore `assignments` 컬렉션으로 팀 전체와 실시간 공유한다.
/// 문서 id = 알림 id, 필드 = status, owner, takenAt, doneAt.
@MainActor
final class TeamSync {
    static let shared = TeamSync()
    private var listener: ListenerRegistration?
    private var db: Firestore { Firestore.firestore() }
    private(set) var online = false
    static let configured = Bundle.main.path(forResource: "GoogleService-Info", ofType: "plist") != nil

    /// 익명 로그인 후 구독 시작. Firebase 설정이 없으면 기기 저장만 쓴다.
    func start(store: Store) {
        guard Self.configured, listener == nil else { return }
        Task {
            do {
                if Auth.auth().currentUser == nil { _ = try await Auth.auth().signInAnonymously() }
                listener = db.collection("assignments").addSnapshotListener { snap, _ in
                    guard let snap else { return }
                    var next: [String: StatusRecord] = [:]
                    for doc in snap.documents {
                        let d = doc.data()
                        guard let raw = d["status"] as? String, let st = ItemStatus(rawValue: raw) else { continue }
                        next[doc.documentID] = StatusRecord(
                            status: st,
                            owner: d["owner"] as? String ?? "",
                            takenAt: (d["takenAt"] as? Timestamp)?.dateValue(),
                            doneAt: (d["doneAt"] as? Timestamp)?.dateValue())
                    }
                    Task { @MainActor in
                        self.online = true
                        store.records = next
                    }
                }
            } catch {
                online = false
            }
        }
    }

    func write(_ id: String, _ r: StatusRecord?) {
        guard Self.configured else { return }
        let ref = db.collection("assignments").document(id)
        guard let r else { ref.delete(); return }
        var d: [String: Any] = ["status": r.status.rawValue, "owner": r.owner, "updatedAt": FieldValue.serverTimestamp()]
        d["takenAt"] = r.takenAt.map(Timestamp.init(date:)) ?? NSNull()
        d["doneAt"] = r.doneAt.map(Timestamp.init(date:)) ?? NSNull()
        ref.setData(d)
    }
}

/// 담당자 칩 4개. 누르면 그 사람이 맡는다.
struct AssigneePicker: View {
    let selected: Member?
    let pick: (Member) -> Void

    var body: some View {
        HStack(spacing: 8) {
            ForEach(Member.allCases) { m in
                let on = selected == m
                Button { pick(m) } label: {
                    HStack(spacing: 6) {
                        Circle().fill(on ? m.ink : m.color).frame(width: 10, height: 10)
                        Text(m.name).font(.system(size: 16, weight: .heavy))
                    }
                    .frame(maxWidth: .infinity, minHeight: 48)
                    .foregroundStyle(on ? m.ink : .white)
                    .background(on ? m.color : HN.card2, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .overlay {
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(m.color.opacity(on ? 0 : 0.55), lineWidth: 1.5)
                    }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("\(m.name)에게 맡기기")
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
    }
}

/// 목록에 붙는 작은 담당자 표시
struct OwnerTag: View {
    let name: String
    var done = false
    var body: some View {
        let m = Member.named(name)
        HStack(spacing: 5) {
            Circle().fill(m?.color ?? HN.sub).frame(width: 8, height: 8)
            Text(done ? "\(name) 처리" : "\(name) 담당").font(.system(size: 14, weight: .bold))
                .foregroundStyle(m?.color ?? HN.sub)
        }
    }
}
