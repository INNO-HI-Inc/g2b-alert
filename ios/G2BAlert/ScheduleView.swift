import SwiftUI

struct ScheduleView: View {
    @Environment(Store.self) private var store
    @State private var weekOffset = 0
    @State private var day = Fmt.calendar.startOfDay(for: .now)
    /// 제안서 담당자용: 고려한 건 마감만 보기
    @AppStorage("scheduleConsiderOnly") private var considerOnly = false

    private func dayItems(_ d: Date) -> [HNItem] {
        store.deadlines(on: d).filter { store.verdict($0) != .pass && (!considerOnly || store.verdict($0) == .consider) }
    }

    private var cal: Calendar { Fmt.calendar }
    private var weekStart: Date {
        let start = cal.dateInterval(of: .weekOfYear, for: .now)!.start
        return cal.date(byAdding: .weekOfYear, value: weekOffset, to: start)!
    }
    private var days: [Date] { (0..<7).map { cal.date(byAdding: .day, value: $0, to: weekStart)! } }
    private var weekCount: Int { days.reduce(0) { $0 + dayItems($1).count } }

    private var weekTitle: String {
        if weekOffset == 0 { return "이번 주" }
        if weekOffset == 1 { return "다음 주" }
        if weekOffset == -1 { return "지난주" }
        return Fmt.md(weekStart) + " 주"
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                HStack(alignment: .bottom) {
                    VStack(alignment: .leading, spacing: 4) {
                        HStack(spacing: 2) {
                            Button { weekOffset -= 1; day = days[0] } label: { Image(systemName: "chevron.left").frame(width: 32, height: 32) }
                                .accessibilityLabel("이전 주")
                            Text(weekTitle).font(.system(size: 15, weight: .semibold))
                            Button { weekOffset += 1; day = days[0] } label: { Image(systemName: "chevron.right").frame(width: 32, height: 32) }
                                .accessibilityLabel("다음 주")
                        }
                        .padding(.leading, -8)
                        .opacity(0.9)
                        Text("마감 \(weekCount)건").font(.system(size: 30, weight: .heavy)).tracking(-1)
                        if let n = store.nextDeadline {
                            Text("가장 가까운 건 " + (n.bid?.dday.text ?? Fmt.mdhm(n.close)))
                                .font(.system(size: 15)).opacity(0.88)
                        }
                    }
                    Spacer()
                    Image("char_a").resizable().scaledToFit().frame(width: 112, height: 112).padding(.bottom, -10)
                        .accessibilityHidden(true)
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 20)
                .padding(.top, 12)

                // 주간 달력
                HStack(spacing: 2) {
                    ForEach(days, id: \.self) { d in
                        let on = cal.isDate(d, inSameDayAs: day)
                        let has = !dayItems(d).isEmpty
                        Button { day = d } label: {
                            VStack(spacing: 3) {
                                Text(d.formatted(.dateTime.weekday(.narrow).locale(Locale(identifier: "ko_KR")))).font(.system(size: 12)).opacity(0.75)
                                Text("\(cal.component(.day, from: d))").font(.system(size: 17, weight: .heavy))
                                Circle().fill(has ? (on ? HN.ink : (cal.isDateInToday(d) ? HN.redSoft : HN.blueSoft)) : .clear).frame(width: 5, height: 5)
                            }
                            .frame(maxWidth: .infinity, minHeight: 66)
                            .foregroundStyle(on ? HN.ink : Color(hex: 0xC8CED6))
                            .background(on ? Color.white : .clear, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(Fmt.day(d)), 마감 \(dayItems(d).count)건")
                        .accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
                .padding(.horizontal, 8).padding(.vertical, 10)
                .background(HN.card, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                .padding(.horizontal, 16)
                .padding(.top, 20)

                // 보기 전환: 전체 / 고려한 것만
                HStack(spacing: 8) {
                    chip("전체", on: !considerOnly) { considerOnly = false }
                    chip("고려한 것만", icon: "star.fill", on: considerOnly) { considerOnly = true }
                    Spacer()
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)

                // 그날 마감
                let list = dayItems(day)
                VStack(spacing: 10) {
                    if list.isEmpty {
                        Text(considerOnly ? "이날 마감인 고려 건은 없어요" : "이날은 마감이 없어요")
                            .font(.system(size: 15)).foregroundStyle(HN.sub)
                            .frame(maxWidth: .infinity).padding(22)
                            .background(HN.card, in: RoundedRectangle(cornerRadius: 24, style: .continuous))
                    }
                    ForEach(list) { item in
                        NavigationLink(value: item.id) { DeadlineCard(item: item, status: store.status(item), verdict: store.verdict(item)) }
                            .buttonStyle(.plain)
                            .rowActions(item)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.top, 10)
            }
            .padding(.bottom, 24)
        }
        .scrollIndicators(.hidden)
        .refreshable { await store.load() }
        .background(alignment: .top) { HN.mood(false).frame(height: 440).ignoresSafeArea() }
        .background(HN.bg)
        .toolbar(.hidden, for: .navigationBar)
    }

    private func chip(_ title: String, icon: String? = nil, on: Bool, _ action: @escaping () -> Void) -> some View {
        Button { withAnimation(.snappy) { action() } } label: {
            HStack(spacing: 5) {
                if let icon { Image(systemName: icon).font(.system(size: 12, weight: .bold)) }
                Text(title).font(.system(size: 14, weight: .bold))
            }
            .padding(.horizontal, 14).frame(height: 36)
            .foregroundStyle(on ? HN.ink : Color(hex: 0xC8CED6))
            .background(on ? Color.white : HN.card, in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

struct DeadlineCard: View {
    let item: HNItem
    let status: ItemStatus
    var verdict: Verdict? = nil

    private var label: String {
        if let b = item.bid, b.isKmong { return "\(b.kind) · 모집 마감" }
        return "\(item.kind.label) · \(Fmt.hm(item.close)) 마감"
    }

    var body: some View {
        let hot = item.urgent && status != .done
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    if let verdict { VerdictTag(verdict: verdict) }
                    Text(label)
                    Spacer()
                    Text(status == .waiting ? (item.bid?.dday.text.components(separatedBy: " ").first ?? "") : status.label)
                        .foregroundStyle(hot ? .white : HN.blueSoft)
                }
                .font(.system(size: 13, weight: .bold))
                .foregroundStyle(hot ? Color.white.opacity(0.88) : HN.sub)
                Text(item.title).font(.system(size: 18, weight: .heavy)).foregroundStyle(.white).lineLimit(2)
                Text(item.meta).font(.system(size: 14)).foregroundStyle(hot ? Color.white.opacity(0.88) : HN.sub).lineLimit(1)
            }
        }
        .padding(18)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: 24, style: .continuous)
                .fill(hot ? AnyShapeStyle(HN.urgentCard) : AnyShapeStyle(HN.card))
        }
        .overlay {
            if verdict == .consider {
                RoundedRectangle(cornerRadius: 24, style: .continuous).strokeBorder(HN.amber.opacity(0.6), lineWidth: 1.5)
            }
        }
        .accessibilityElement(children: .combine)
    }
}
