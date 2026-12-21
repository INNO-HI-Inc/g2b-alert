import Foundation
import Observation

@Observable
@MainActor
final class BidStore {
    static let feedURL = URL(string: "https://khwee2000.github.io/g2b-alert/bids.json")!
    private static let cacheURL = URL.cachesDirectory.appending(path: "bids.json")
    private static let starKey = "starredBids"

    var bids: [Bid] = []
    var loading = false
    var error: String?
    var lastLoaded: Date?
    var starred: Set<String> = Set(UserDefaults.standard.stringArray(forKey: starKey) ?? []) {
        didSet { UserDefaults.standard.set(Array(starred), forKey: Self.starKey) }
    }

    init() {
        if let data = try? Data(contentsOf: Self.cacheURL),
           let cached = try? JSONDecoder().decode([Bid].self, from: data) {
            bids = cached
        }
    }

    func load() async {
        loading = true
        defer { loading = false }
        do {
            var req = URLRequest(url: Self.feedURL)
            req.cachePolicy = .reloadIgnoringLocalCacheData
            let (data, resp) = try await URLSession.shared.data(for: req)
            guard (resp as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
            bids = try JSONDecoder().decode([Bid].self, from: data)
            try? data.write(to: Self.cacheURL)
            lastLoaded = .now
            error = nil
        } catch {
            self.error = "공고를 불러오지 못했습니다. 아래로 당겨 다시 시도해 주세요."
        }
    }

    func toggleStar(_ bid: Bid) {
        if starred.contains(bid.no) { starred.remove(bid.no) } else { starred.insert(bid.no) }
    }
}
