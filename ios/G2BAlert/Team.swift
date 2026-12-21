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

    /// 이 사람 폰이 받는 FCM 토픽
    var key: String { "\(self)" }
    var topic: String { "hinow-to-\(key)" }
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
                            doneAt: (d["doneAt"] as? Timestamp)?.dateValue(),
                            verdict: (d["verdict"] as? String).flatMap(Verdict.init(rawValue:)))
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

    /// 팀원에게 "이 공고 봐 주세요" 알림. pings 문서를 만들면 Cloud Function이 푸시를 보낸다.
    func ping(to m: Member, item: HNItem, from: String) {
        guard Self.configured else { return }
        db.collection("pings").addDocument(data: [
            "to": m.key,
            "toName": m.name,
            "from": from,
            "itemId": item.id,
            "kind": item.kind.rawValue,
            "title": item.title,
            "tag": item.tag,
            "createdAt": FieldValue.serverTimestamp(),
        ])
    }

    func write(_ id: String, _ r: StatusRecord?) {
        guard Self.configured else { return }
        let ref = db.collection("assignments").document(id)
        guard let r else { ref.delete(); return }
        var d: [String: Any] = ["status": r.status.rawValue, "owner": r.owner, "updatedAt": FieldValue.serverTimestamp()]
        d["takenAt"] = r.takenAt.map(Timestamp.init(date:)) ?? NSNull()
        d["doneAt"] = r.doneAt.map(Timestamp.init(date:)) ?? NSNull()
        d["verdict"] = r.verdict?.rawValue ?? NSNull()
        ref.setData(d)
    }
}

/// 팀원 칩 4개 (알림 보내기 · 내 이름 고르기)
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

/// 고려 / 별로 두 버튼
struct VerdictPicker: View {
    let selected: Verdict?
    let pick: (Verdict) -> Void

    var body: some View {
        HStack(spacing: 8) {
            button(.consider, "고려해 볼게요", "star.fill", HN.amber, HN.ink)
            button(.pass, "별로예요", "hand.thumbsdown.fill", Color(hex: 0x8A94A3), .white)
        }
    }

    private func button(_ v: Verdict, _ title: String, _ icon: String, _ color: Color, _ ink: Color) -> some View {
        let on = selected == v
        return Button { pick(v) } label: {
            HStack(spacing: 6) {
                Image(systemName: icon).font(.system(size: 15, weight: .bold))
                Text(title).font(.system(size: 16, weight: .heavy))
            }
            .frame(maxWidth: .infinity, minHeight: 50)
            .foregroundStyle(on ? ink : color)
            .background(on ? color : HN.card2, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(color.opacity(on ? 0 : 0.5), lineWidth: 1.5)
            }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// 목록용 작은 표시
struct VerdictTag: View {
    let verdict: Verdict
    var body: some View {
        HStack(spacing: 3) {
            Image(systemName: verdict == .consider ? "star.fill" : "hand.thumbsdown.fill").font(.system(size: 10, weight: .bold))
            Text(verdict.label).font(.system(size: 11, weight: .heavy))
        }
        .foregroundStyle(verdict == .consider ? HN.ink : .white)
        .padding(.horizontal, 6).padding(.vertical, 2)
        .background(verdict == .consider ? HN.amber : Color(hex: 0x5A6370), in: Capsule())
    }
}
