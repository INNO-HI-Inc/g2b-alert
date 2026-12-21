import SwiftUI

struct DetailView: View {
    let id: String
    @Environment(Store.self) private var store
    @Environment(Profile.self) private var profile
    @Environment(\.dismiss) private var dismiss
    @State private var safari: URL?
    @State private var sentTo: Member?

    var body: some View {
        if let item = store.item(id) {
            content(item)
        } else {
            ContentUnavailableView("이미 지난 알림이에요", systemImage: "tray", description: Text("마감됐거나 목록에서 빠진 알림이에요."))
                .background(HN.bg)
        }
    }

    private func content(_ item: HNItem) -> some View {
        let status = store.status(item)
        let red = item.urgent && status != .done || (item.kind == .dash && status == .waiting)
        return ScrollView {
            VStack(spacing: 0) {
                // 상태 영역
                VStack(spacing: 0) {
                    Image(status == .done ? "char_c" : red ? "char_b" : "char_a")
                        .resizable().scaledToFit().frame(width: 150, height: 150)
                        .accessibilityHidden(true)
                    Text(bigLabel(item, status)).font(.system(size: 13, weight: .bold)).opacity(0.85)
                    TimelineView(.periodic(from: .now, by: 60)) { ctx in
                        Text(bigValue(item, status, now: ctx.date))
                            .font(.system(size: 60, weight: .heavy))
                            .tracking(-2)
                            .monospacedDigit()
                            .lineLimit(1).minimumScaleFactor(0.5)
                    }
                    Text(item.title)
                        .font(.system(size: 18, weight: .bold))
                        .multilineTextAlignment(.center)
                        .padding(.top, 8)
                        .padding(.horizontal, 24)
                    Text(item.tag).font(.system(size: 14)).opacity(0.85).padding(.top, 4)
                }
                .foregroundStyle(.white)
                .accessibilityElement(children: .combine)

                // 숫자 카드
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible())], spacing: 10) {
                    ForEach(item.metrics.prefix(3), id: \.self) { m in StatTile(label: m.label, value: m.value) }
                }
                .padding(.horizontal, 16)
                .padding(.top, 24)

                // 고려 / 별로
                if item.kind == .bid, status == .waiting {
                    Card(padding: EdgeInsets(top: 16, leading: 14, bottom: 16, trailing: 14)) {
                        Text("이 공고, 어떻게 할까요?")
                            .font(.system(size: 15, weight: .heavy)).foregroundStyle(.white)
                            .padding(.leading, 2).padding(.bottom, 12)
                        VerdictPicker(selected: store.verdict(item)) { store.setVerdict(item.id, $0) }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 10)
                }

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
                    .padding(.horizontal, 16)
                    .padding(.top, 10)
                }

                // 진행 상황
                let ev = store.timeline(item)
                if !ev.isEmpty {
                    Card {
                        ForEach(Array(ev.enumerated()), id: \.offset) { i, e in
                            let last = i == ev.count - 1
                            HStack(spacing: 12) {
                                Circle().fill(last ? (status == .done ? Color(hex: 0x448CFF) : red ? Color(hex: 0xFF5A65) : Color(hex: 0x448CFF)) : Color(hex: 0x4A525E))
                                    .frame(width: 8, height: 8)
                                Text(e.time).font(.system(size: 13)).monospacedDigit().foregroundStyle(HN.sub).frame(width: 44, alignment: .leading)
                                Text(e.text).font(.system(size: 15, weight: last ? .bold : .regular)).foregroundStyle(.white)
                                Spacer(minLength: 0)
                            }
                            .frame(minHeight: 44)
                            if !last { Divider().overlay(HN.line) }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 10)
                }

                if let url = item.url {
                    Button { safari = url } label: {
                        Label(item.kind == .bid ? (item.bid?.isKmong == true ? "크몽에서 의뢰 보기" : "나라장터에서 공고 보기") : "원문 보기", systemImage: "arrow.up.forward.square")
                            .font(.system(size: 15, weight: .bold))
                            .frame(maxWidth: .infinity, minHeight: 50)
                            .foregroundStyle(.white)
                            .background(HN.card, in: RoundedRectangle(cornerRadius: 16, style: .continuous))
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 10)
                }
            }
            .padding(.bottom, 120)
        }
        .scrollIndicators(.hidden)
        .background(alignment: .top) { HN.mood(red).frame(height: 480).ignoresSafeArea() }
        .background(HN.bg)
        .navigationTitle(item.source)
        .navigationBarTitleDisplayMode(.inline)
        .toolbarBackground(.hidden, for: .navigationBar)
        .toolbarColorScheme(.dark, for: .navigationBar)
        .safeAreaInset(edge: .bottom) {
            Group {
                switch status {
                case .waiting, .doing:
                    Button(item.kind == .bid ? "검토 끝났어요" : "해결됐어요") { store.resolve(item.id) }.buttonStyle(PrimaryButtonStyle())
                case .done:
                    Button("나우로 돌아가기") { dismiss() }.buttonStyle(PrimaryButtonStyle(filled: false))
                }
            }
            .padding(.horizontal, 16)
            .padding(.bottom, 8)
        }
        .contextMenu {
            if status != .waiting { Button("대기로 되돌리기") { store.reopen(item.id) } }
        }
        .sheet(item: $safari) { SafariView(url: $0).ignoresSafeArea() }
        .onAppear { store.markRead(item.id) }
    }

    private func bigLabel(_ i: HNItem, _ s: ItemStatus) -> String {
        if s == .done { return "처리 완료" }
        switch i.kind {
        case .bid: return "입찰 마감까지"
        case .dash: return "발생한 지"
        default: return "받은 시각"
        }
    }

    private func bigValue(_ i: HNItem, _ s: ItemStatus, now: Date) -> String {
        if s == .done, let r = store.records[i.id], let t = r.doneAt {
            return Store.duration(t.timeIntervalSince(r.takenAt ?? i.posted))
        }
        switch i.kind {
        case .bid:
            guard let c = i.close else { return "-" }
            let d = i.bid?.dday
            return d?.today == true ? Fmt.hm(c) : (d?.text ?? "-")
        case .dash:
            return Store.duration(now.timeIntervalSince(i.posted))
        default:
            return Fmt.ago(i.posted, now: now)
        }
    }
}
