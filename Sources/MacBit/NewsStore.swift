import Foundation
import Combine

struct Headline: Identifiable, Equatable, Codable {
    let title: String
    let link: String
    /// Publication time from the feed. Optional because items saved by older builds
    /// have no date, and because a feed can omit it.
    var date: Date? = nil

    var id: String { link }
}

/// Bitcoin Magazine's RSS feed. The feed itself only carries the 10 newest items,
/// so the last 20 are accumulated across fetches, deduped by link and persisted —
/// a refresh that returns 10 headlines must not throw away yesterday's ten. One
/// line in the notch HUD cycles through them; the list panel shows all of them.
final class NewsStore: ObservableObject {
    /// How many headlines are kept. Older ones are purged on every refresh.
    static let maxItems = 20

    @Published private(set) var items: [Headline] = []
    @Published private(set) var index = 0
    /// When the feed last answered successfully — not when a request was started,
    /// so a failing feed cannot look fresh.
    @Published private(set) var lastFetch: Date?
    @Published private(set) var lastError: String?
    @Published private(set) var isFetching = false

    private let key = "newsItems"
    private let lastFetchKey = "newsLastFetch"
    private var fetchTimer: Timer?
    private var rotateTimer: Timer?
    private var manualUntil: Date?
    /// Timestamps of headline notifications in the last hour, the flood guard.
    private var notifiedAt: [Date] = []

    init() {
        load()
        if let stamp = UserDefaults.standard.object(forKey: lastFetchKey) as? Date {
            lastFetch = stamp
        }
    }

    /// Notch mode only. Turning it off tears both timers down.
    func setActive(_ on: Bool) {
        let wanted = on && UserDefaults.standard.bool(forKey: Prefs.newsInNotch)
        if wanted {
            start()
        } else {
            stop()
        }
    }

    func start() {
        if fetchTimer == nil {
            let fetch = Timer(timeInterval: 600, repeats: true) { [weak self] _ in
                self?.refresh()
            }
            RunLoop.main.add(fetch, forMode: .common)
            fetchTimer = fetch
            if lastFetch == nil || Date().timeIntervalSince(lastFetch ?? .distantPast) > 120 {
                refresh()
            }
        }
        if rotateTimer == nil {
            let rotate = Timer(timeInterval: 6, repeats: true) { [weak self] _ in
                self?.rotate()
            }
            RunLoop.main.add(rotate, forMode: .common)
            rotateTimer = rotate
        }
    }

    func stop() {
        fetchTimer?.invalidate()
        fetchTimer = nil
        rotateTimer?.invalidate()
        rotateTimer = nil
    }

    private func rotate() {
        guard items.count > 1 else { return }
        // Manual arrows win for 90 seconds — nothing is worse than a headline
        // rotating away while it is being read.
        if let until = manualUntil, Date() < until { return }
        index = (index + 1) % items.count
    }

    func goNext() {
        guard !items.isEmpty else { return }
        index = (index + 1) % items.count
        manualUntil = Date().addingTimeInterval(90)
    }

    func goPrevious() {
        guard !items.isEmpty else { return }
        index = (index - 1 + items.count) % items.count
        manualUntil = Date().addingTimeInterval(90)
    }

    func refresh() {
        guard let url = URL(string: "https://bitcoinmagazine.com/feed") else { return }
        guard !isFetching else { return }
        isFetching = true
        var request = URLRequest(url: url)
        request.timeoutInterval = 20
        request.setValue("MacBit/0.6 (macOS)", forHTTPHeaderField: "User-Agent")

        Task {
            do {
                let (data, _) = try await URLSession.shared.data(for: request)
                let parsed = NewsStore.parse(data)
                await MainActor.run {
                    self.isFetching = false
                    guard !parsed.isEmpty else {
                        self.lastError = "Feed returned no headlines"
                        return
                    }
                    let wasEmpty = self.items.isEmpty
                    self.lastError = nil
                    self.lastFetch = Date()
                    UserDefaults.standard.set(self.lastFetch, forKey: self.lastFetchKey)
                    let previousFirst = self.items.first?.id
                    let previousIDs = Set(self.items.map { $0.id })
                    // Newest first: what the feed just returned, then whatever we
                    // already had that is no longer in it. Capped at maxItems.
                    var merged = parsed
                    let fresh = Set(parsed.map { $0.id })
                    for item in self.items where !fresh.contains(item.id) {
                        merged.append(item)
                    }
                    // Newest first by publication time when every item has one, so a
                    // stale item can never masquerade as fresh at the top.
                    if merged.allSatisfy({ $0.date != nil }) {
                        merged.sort { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) }
                    }
                    // Anything in the feed we did not already hold is new to the user.
                    let arrived = parsed.filter { !previousIDs.contains($0.id) }
                    self.items = Array(merged.prefix(NewsStore.maxItems))
                    self.save()
                    if !arrived.isEmpty {
                        self.announce(arrived, firstFill: wasEmpty)
                    }
                    if self.items.first?.id != previousFirst {
                        self.index = 0
                    }
                }
            } catch {
                // A dead feed must not disturb the numbers above it, but the settings
                // pane has to be able to say why nothing arrived.
                await MainActor.run {
                    self.isFetching = false
                    self.lastError = "Feed unreachable"
                }
            }
        }
    }

    /// One banner per headline, only when the user asked for it. The hourly ceiling is
    /// theirs to set (0 = as many as arrive), because how much news is too much news
    /// is a preference, not a fact.
    private func announce(_ arrived: [Headline], firstFill: Bool) {
        let defaults = UserDefaults.standard
        guard defaults.bool(forKey: Prefs.newsAlert) else { return }
        // A cold start is not news: filling an empty list would otherwise fire ten
        // banners the moment the app opens.
        guard !firstFill else { return }

        let cutoff = Date().addingTimeInterval(-3600)
        notifiedAt = notifiedAt.filter { $0 > cutoff }
        let limit = defaults.integer(forKey: Prefs.newsAlertPerHour)
        var room = limit > 0 ? limit - notifiedAt.count : Int.max
        guard room > 0 else { return }

        for headline in arrived.sorted(by: { ($0.date ?? .distantPast) > ($1.date ?? .distantPast) }) {
            guard room > 0 else { break }
            room -= 1
            notifiedAt.append(Date())
            Alerts.shared.post(title: "Bitcoin Magazine", body: headline.title)
        }
    }

    static func parse(_ data: Data) -> [Headline] {
        let delegate = RSSParser()
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        parser.parse()
        return delegate.items
    }

    // MARK: - Persistence

    private func save() {
        guard let data = try? JSONEncoder().encode(items) else { return }
        UserDefaults.standard.set(data, forKey: key)
    }

    private func load() {
        guard let data = UserDefaults.standard.data(forKey: key),
              let decoded = try? JSONDecoder().decode([Headline].self, from: data) else { return }
        items = Array(decoded.prefix(NewsStore.maxItems))
    }

    /// The headline to display right now, if any.
    var current: Headline? {
        guard !items.isEmpty, items.indices.contains(index) else { return nil }
        return items[index]
    }
}

final class RSSParser: NSObject, XMLParserDelegate {
    private(set) var items: [Headline] = []

    private var inItem = false
    private var capturing = ""
    private var title = ""
    private var link = ""
    private var pubDate = ""

    private static let rfc822: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm:ss Z"
        return formatter
    }()

    private static let rfc822Short: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "EEE, dd MMM yyyy HH:mm Z"
        return formatter
    }()

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        if elementName == "item" {
            inItem = true
            capturing = ""
            title = ""
            link = ""
            pubDate = ""
        } else if inItem && elementName == "title" {
            capturing = "title"
        } else if inItem && elementName == "link" {
            capturing = "link"
        } else if inItem && elementName == "pubDate" {
            capturing = "pubDate"
        }
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        append(string)
    }

    func parser(_ parser: XMLParser, foundCDATA CDATABlock: Data) {
        if let text = String(data: CDATABlock, encoding: .utf8) {
            append(text)
        }
    }

    private func append(_ string: String) {
        switch capturing {
        case "title": title += string
        case "link": link += string
        case "pubDate": pubDate += string
        default: break
        }
    }

    func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?
    ) {
        if elementName == "item" {
            let cleanTitle = title.trimmingCharacters(in: .whitespacesAndNewlines)
            let cleanLink = link.trimmingCharacters(in: .whitespacesAndNewlines)
            if !cleanTitle.isEmpty && !cleanLink.isEmpty {
                let stamp = pubDate.trimmingCharacters(in: .whitespacesAndNewlines)
                let parsed = RSSParser.rfc822.date(from: stamp) ?? RSSParser.rfc822Short.date(from: stamp)
                items.append(Headline(title: cleanTitle, link: cleanLink, date: parsed))
            }
            inItem = false
            capturing = ""
        } else if elementName == "title" || elementName == "link" || elementName == "pubDate" {
            capturing = ""
        }
    }
}
