import Foundation
import Combine

struct Headline: Identifiable, Equatable {
    let title: String
    let link: String

    var id: String { link }
}

/// Bitcoin Magazine's RSS feed, trimmed to the last five headlines and rotated so
/// one line in the notch HUD cycles through them. Fetch every 10 minutes; the
/// feed is ~90 KB.
final class NewsStore: ObservableObject {
    @Published private(set) var items: [Headline] = []
    @Published private(set) var index = 0

    private var fetchTimer: Timer?
    private var rotateTimer: Timer?
    private var lastFetch: Date?
    private var manualUntil: Date?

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
        var request = URLRequest(url: url)
        request.timeoutInterval = 20
        request.setValue("MacBit/0.6 (macOS)", forHTTPHeaderField: "User-Agent")
        lastFetch = Date()

        Task {
            do {
                let (data, _) = try await URLSession.shared.data(for: request)
                let parsed = NewsStore.parse(data)
                await MainActor.run {
                    guard !parsed.isEmpty else { return }
                    let previousFirst = self.items.first?.id
                    self.items = Array(parsed.prefix(5))
                    if self.items.first?.id != previousFirst {
                        self.index = 0
                    }
                }
            } catch {
                // A dead feed must not disturb the numbers above it.
            }
        }
    }

    static func parse(_ data: Data) -> [Headline] {
        let delegate = RSSParser()
        let parser = XMLParser(data: data)
        parser.delegate = delegate
        parser.parse()
        return delegate.items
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
        } else if inItem && elementName == "title" {
            capturing = "title"
        } else if inItem && elementName == "link" {
            capturing = "link"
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
                items.append(Headline(title: cleanTitle, link: cleanLink))
            }
            inItem = false
            capturing = ""
        } else if elementName == "title" || elementName == "link" {
            capturing = ""
        }
    }
}
