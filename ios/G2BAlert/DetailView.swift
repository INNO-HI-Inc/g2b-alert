import SwiftUI

struct DetailView: View {
    let id: String
    @Environment(Store.self) private var store
    @Environment(Profile.self) private var profile
    @Environment(\.dismiss) private var dismiss
    @State private var safari: URL?
    @State private var sentTo: Member?
    @State private var appeared = false

    var body: some View {
        if let item = store.item(id) {
            content(item)
        } else if !store.loaded || store.loading {
            // 알림을 눌러 막 들어온 경우: 목록을 받아 오는 중
            VStack(spacing: 14) {
                ProgressView().tint(.white).controlSize(.large)
                Text("알림 내용을 불러오는 중이에요").font(.system(size: 15, weight: .semibold)).foregroundStyle(HN.sub)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(HN.bg)
            .task { if !store.loading { await store.load() } }
        } else {
            ContentUnavailableView {
                Label("이미 지난 알림이에요", systemImage: "tray")
            } description: {
                Text("마감됐거나 목록에서 빠진 알림이에요.")
            } actions: {
                Button("다시 불러오기") { Task { await store.load() } }.buttonStyle(.borderedProminent)
            }
            .background(HN.bg)
        }
    }

    private func content(_ item: HNItem) -> some View {
        let status = store.status(item)
        let red = item.urgent && status != .done
        return ScrollView {
            VStack(spacing: 0) {
                hero(item, status: status)
                    .scaleEffect(appeared ? 1 : 0.94)
                    .opacity(appeared ? 1 : 0)

                VStack(spacing: 10) {
                    if item.kind == .dash { incidentCard(item, status: status) }
                    if !item.summary.isEmpty { SummaryCard(lines: item.summary) }

                    LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible())], spacing: 10) {
                        ForEach(item.metrics.filter { $0.label != "출처" }.prefix(item.kind == .dash ? 3 : 4), id: \.self) { m in StatTile(label: m.label, value: m.value) }
                    }

                    if !item.docs.isEmpty { docsCard(item.docs) }

                    // 알림 보내기
                    if status != .done, store.verdict(item) != .pass {
                        Card(padding: EdgeInsets(top: 16, leading: 14, bottom: 16, trailing: 14)) {
                            HStack {
                                Text("알림 보내기").font(.system(size: 15, weight: .heavy)).foregroundStyle(.white)
                                Spacer()
                                Text(sentTo.map { "\($0.name)님에게 보냈어요" } ?? "누구에게 보낼까요?")
                                    .font(.system(size: 13, weight: .bold))
                                    .foregroundStyle(sentTo?.color ?? HN.sub)
                                    .contentTransition(.opacity)
                            }
                            .padding(.horizontal, 2).padding(.bottom, 12)
                            AssigneePicker(selected: sentTo) { m in
                                TeamSync.shared.ping(to: m, item: item, from: profile.displayName)
                                UINotificationFeedbackGenerator().notificationOccurred(.success)
                                withAnimation { sentTo = m }
                            }
                        }
                    }

                    // 진행 상황
                    let ev = store.timeline(item)
                    if !ev.isEmpty {
                        Card {
                            ForEach(Array(ev.enumerated()), id: \.offset) { i, e in
                                let last = i == ev.count - 1
                                HStack(spacing: 12) {
                                    Circle().fill(last ? (red ? Color(hex: 0xFF5A65) : Color(hex: 0x448CFF)) : Color(hex: 0x4A525E))
                                        .frame(width: 8, height: 8)
                                    Text(e.time).font(.system(size: 13)).monospacedDigit().foregroundStyle(HN.sub).frame(width: 44, alignment: .leading)
                                    Text(e.text).font(.system(size: 15, weight: last ? .bold : .regular)).foregroundStyle(.white)
                                    Spacer(minLength: 0)
                                }
                                .frame(minHeight: 44)
                                if !last { Divider().overlay(HN.line) }
                            }
                        }
                    }

                    if let url = item.url {
                        Button { safari = url } label: {
                            Label(linkLabel(item), systemImage: "arrow.up.forward.square")
                                .font(.system(size: 15, weight: .bold))
                                .frame(maxWidth: .infinity, minHeight: 50)
                                .foregroundStyle(.white)
                                .background(HN.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 22)
                .opacity(appeared ? 1 : 0)
                .offset(y: appeared ? 0 : 24)
            }
            .padding(.bottom, 120)
        }
        .scrollIndicators(.hidden)
        .background(alignment: .top) { HN.mood(red).frame(height: 480).ignoresSafeArea() }
        .background(HN.bg)
        .navigationTitle(item.kind.label)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .safeAreaInset(edge: .bottom) { bottomBar(item, status: status).padding(.horizontal, 16).padding(.bottom, 8) }
        .contextMenu {
            if status != .waiting { Button("대기로 되돌리기") { store.reopen(item.id) } }
        }
        .sheet(item: $safari) { SafariView(url: $0).ignoresSafeArea() }
        .onAppear {
            store.markRead(item.id)
            withAnimation(.spring(response: 0.5, dampingFraction: 0.82)) { appeared = true }
        }
    }

    // MARK: 위쪽 큰 영역

    private func hero(_ item: HNItem, status: ItemStatus) -> some View {
        let red = item.urgent && status != .done
        return VStack(spacing: 0) {
            HStack(spacing: 6) {
                Text(item.tag)
                    .font(.system(size: 13, weight: .bold))
                    .padding(.horizontal, 11).padding(.vertical, 6)
                    .background(Color.white.opacity(0.2), in: Capsule())
                if let v = store.verdict(item) { VerdictTag(verdict: v) }
            }
            Image(status == .done || item.resolved ? "char_c" : red ? "char_b" : "char_a")
                .resizable().scaledToFit().frame(width: 96, height: 96)
                .padding(.top, 6)
                .accessibilityHidden(true)
            Text(bigLabel(item, status)).font(.system(size: 13, weight: .bold)).opacity(0.85)
            TimelineView(.periodic(from: .now, by: 60)) { ctx in
                Text(bigValue(item, status, now: ctx.date))
                    .font(.system(size: 56, weight: .heavy))
                    .tracking(-2)
                    .monospacedDigit()
                    .lineLimit(1).minimumScaleFactor(0.5)
            }
            Text(item.title)
                .font(.system(size: 20, weight: .heavy))
                .multilineTextAlignment(.center)
                .lineLimit(4)
                .padding(.top, 6)
                .padding(.horizontal, 24)
            Text(item.kind == .dash ? Fmt.mdhm(item.posted) + " 감지"
                 : item.kind == .grant ? [item.source, item.bid?.ntceOrg].compactMap { $0 }.joined(separator: " · ") : item.source)
                .font(.system(size: 14)).opacity(0.85).padding(.top, 6)
                .lineLimit(1)
                .padding(.horizontal, 24)
        }
        .foregroundStyle(.white)
        .accessibilityElement(children: .combine)
    }

    // MARK: 대시보드 장애: 원인과 지금 상태

    private func incidentCard(_ item: HNItem, status: ItemStatus) -> some View {
        let owner = store.owner(item)
        let (label, color): (String, Color) = item.resolved ? ("자동 복구됨", Color(hex: 0x2FCB7A))
            : status == .done ? ("해결됨", HN.blueSoft)
            : status == .doing ? ("\(owner ?? "팀원")님이 확인 중", HN.blueSoft)
            : item.urgent ? ("장애 중 · 확인할 사람이 필요해요", HN.redSoft) : ("주의", HN.amber)
        return Card(padding: EdgeInsets(top: 16, leading: 16, bottom: 16, trailing: 16)) {
            HStack(spacing: 8) {
                Circle().fill(color).frame(width: 9, height: 9)
                Text(label).font(.system(size: 14, weight: .heavy)).foregroundStyle(color)
            }
            Text("무슨 일인가요").font(.system(size: 13, weight: .bold)).foregroundStyle(HN.sub).padding(.top, 14)
            Text(item.meta).font(.system(size: 17, weight: .bold)).foregroundStyle(.white).padding(.top, 4)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private func docsCard(_ docs: [BidDoc]) -> some View {
        Card {
            Text("첨부 문서").font(.system(size: 15, weight: .heavy)).foregroundStyle(.white).padding(.top, 12).padding(.bottom, 2)
            ForEach(docs, id: \.self) { d in
                Button { safari = URL(string: d.url) } label: {
                    HStack(spacing: 12) {
                        Image(systemName: "doc.text").font(.system(size: 17, weight: .semibold)).foregroundStyle(HN.blueSoft)
                            .frame(width: 36, height: 36).background(HN.card2, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        Text(d.name).font(.system(size: 15, weight: .semibold)).foregroundStyle(.white).lineLimit(2)
                            .multilineTextAlignment(.leading)
                        Spacer(minLength: 0)
                        Image(systemName: "arrow.down.circle").foregroundStyle(HN.sub)
                    }
                    .frame(minHeight: 52)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                if d != docs.last { Divider().overlay(HN.line) }
            }
        }
    }

    @ViewBuilder
    private func bottomBar(_ item: HNItem, status: ItemStatus) -> some View {
        switch status {
        case .waiting where item.kind == .dash && !item.resolved:
            Button("내가 볼게요") {
                store.take(item.id, me: profile.displayName)
                UINotificationFeedbackGenerator().notificationOccurred(.success)
            }
            .buttonStyle(PrimaryButtonStyle())
        case _ where item.kind.isOpportunity && status != .done:
            // 공고에서 하는 결정은 '고려할지 말지' 하나. 엄지 닿는 곳에 둔다.
            VStack(spacing: 8) {
                Text(store.verdict(item) == .consider ? "마감 3일 전·하루 전 아침에 팀 전체에 다시 알려 드려요"
                     : store.verdict(item) == .pass ? "목록에서 흐리게 보여요. 다시 누르면 취소돼요"
                     : "고려로 두면 마감 전에 팀에 다시 알려 드려요")
                    .font(.system(size: 13, weight: .semibold)).foregroundStyle(HN.sub)
                    .contentTransition(.opacity)
                VerdictPicker(selected: store.verdict(item)) { v in
                    withAnimation { store.setVerdict(item.id, v) }
                    UIImpactFeedbackGenerator(style: .medium).impactOccurred()
                }
            }
            .padding(12)
            .background(HN.card.opacity(0.96), in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(Color.white.opacity(0.06)))
            .shadow(color: .black.opacity(0.4), radius: 14, y: 6)
        case .waiting, .doing:
            Button(item.resolved ? "확인했어요" : "해결됐어요") { store.resolve(item.id) }
                .buttonStyle(PrimaryButtonStyle())
        case .done:
            Button("나우로 돌아가기") { dismiss() }.buttonStyle(PrimaryButtonStyle(filled: false))
        }
    }

    private func linkLabel(_ i: HNItem) -> String {
        guard let b = i.bid else { return i.kind == .dash ? "서비스 열어 보기" : "원문 보기" }
        if b.isKmong { return "크몽에서 의뢰 보기" }
        if b.isGrant { return b.ntceOrg.hasPrefix("K-Startup") ? "K-Startup에서 공고 보기" : "기업마당에서 공고 보기" }
        return "나라장터에서 공고 보기"
    }

    private func bigLabel(_ i: HNItem, _ s: ItemStatus) -> String {
        if i.resolved { return "장애가 이어진 시간" }
        if s == .done { return "처리 완료" }
        switch i.kind {
        case .bid: return i.bid?.isKmong == true ? "모집 마감까지" : "입찰 마감까지"
        case .grant: return "접수 마감까지"
        case .dash: return "장애가 이어진 지"
        default: return "받은 시각"
        }
    }

    private func bigValue(_ i: HNItem, _ s: ItemStatus, now: Date) -> String {
        if i.resolved { return i.metrics.first { $0.label == "장애 시간" }?.value ?? "-" }
        if s == .done, let r = store.records[i.id], let t = r.doneAt {
            return Store.duration(t.timeIntervalSince(r.takenAt ?? i.posted))
        }
        switch i.kind {
        case .bid, .grant:
            guard i.close != nil else { return i.kind == .grant ? "상시" : "-" }
            let d = i.bid?.dday
            return d?.today == true ? Fmt.hm(i.close) : (d?.text ?? "-")
        case .dash:
            return Store.duration(now.timeIntervalSince(i.posted))
        default:
            return Fmt.ago(i.posted, now: now)
        }
    }
}

/// Claude가 원문을 읽고 만든 3줄 요약
struct SummaryCard: View {
    let lines: [Metric]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: "text.alignleft").font(.system(size: 13, weight: .bold))
                Text("3줄 요약").font(.system(size: 15, weight: .heavy))
                Spacer()
                Text("원문을 읽고 정리했어요").font(.system(size: 12, weight: .semibold)).opacity(0.75)
            }
            .foregroundStyle(.white)
            .padding(.bottom, 6)
            ForEach(Array(lines.enumerated()), id: \.offset) { i, l in
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text("\(i + 1)")
                        .font(.system(size: 13, weight: .heavy)).foregroundStyle(HN.blue)
                        .frame(width: 22, height: 22)
                        .background(Color.white, in: Circle())
                        .alignmentGuide(.firstTextBaseline) { $0[VerticalAlignment.center] + 5 }
                    VStack(alignment: .leading, spacing: 3) {
                        Text(l.label).font(.system(size: 13, weight: .bold)).foregroundStyle(Color.white.opacity(0.75))
                        Text(l.value).font(.system(size: 16, weight: .semibold)).foregroundStyle(.white)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.vertical, 9)
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(HN.calmCard, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(Color.white.opacity(0.15), lineWidth: 1))
        .accessibilityElement(children: .combine)
        .accessibilityLabel("3줄 요약. " + lines.map { "\($0.label): \($0.value)" }.joined(separator: ". "))
    }
}
