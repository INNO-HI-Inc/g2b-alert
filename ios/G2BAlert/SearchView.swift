import SwiftUI

struct SearchView: View {
    @Environment(Store.self) private var store
    @State private var query = ""
    @FocusState private var focused: Bool

    private var results: [HNItem] {
        let q = query.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return [] }
        return store.items.filter { "\($0.title) \($0.meta) \($0.tag) \($0.source)".lowercased().contains(q) }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                Text("검색").font(.system(size: 26, weight: .heavy)).foregroundStyle(.white)
                    .padding(.horizontal, 20).padding(.top, 12)

                HStack(spacing: 10) {
                    Image(systemName: "magnifyingglass").foregroundStyle(HN.sub)
                    TextField("", text: $query, prompt: Text("공고명, 기관명, 장애 이름").foregroundStyle(HN.dim))
                        .font(.system(size: 17))
                        .foregroundStyle(.white)
                        .focused($focused)
                        .submitLabel(.search)
                    if !query.isEmpty {
                        Button { query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(HN.dim) }
                            .accessibilityLabel("지우기")
                    }
                }
                .padding(.horizontal, 16)
                .frame(height: 54)
                .background(HN.card, in: RoundedRectangle(cornerRadius: 18, style: .continuous))
                .padding(.horizontal, 16)
                .padding(.top, 16)

                if query.isEmpty {
                    Text("받은 알림 \(store.items.count)건에서 찾아요")
                        .font(.system(size: 14)).foregroundStyle(HN.sub)
                        .padding(.horizontal, 20).padding(.top, 14)
                    if !store.fresh.isEmpty {
                        FreshSection(items: store.fresh) { store.markAllRead() }.padding(.top, 24)
                    }
                } else {
                    Card {
                        HStack {
                            Text("검색 결과").font(.system(size: 17, weight: .heavy))
                            Spacer()
                            Text("\(results.count)건").font(.system(size: 13)).foregroundStyle(HN.sub)
                        }
                        .foregroundStyle(.white)
                        .padding(.top, 12).padding(.bottom, 4)
                        if results.isEmpty {
                            Text("맞는 알림이 없어요").font(.system(size: 15)).foregroundStyle(HN.sub)
                                .frame(maxWidth: .infinity).padding(.vertical, 24)
                        }
                        LazyVStack(spacing: 0) {
                            ForEach(results) { item in
                                NavigationLink(value: item.id) {
                                    AlertRow(item: item, status: store.status(item), owner: store.owner(item), verdict: store.verdict(item), read: store.isRead(item))
                                }
                                .buttonStyle(.plain)
                                if item.id != results.last?.id { Divider().overlay(HN.line) }
                            }
                        }
                    }
                    .padding(.horizontal, 16)
                    .padding(.top, 12)
                }
            }
            .padding(.bottom, 24)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(alignment: .top) { HN.dimBlue.frame(height: 300).ignoresSafeArea() }
        .background(HN.bg)
        .toolbar(.hidden, for: .navigationBar)
    }
}
