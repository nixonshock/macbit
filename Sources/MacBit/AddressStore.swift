import Foundation
import Combine

struct WatchedAddress: Codable, Identifiable, Equatable {
    var address: String
    var label: String

    var id: String { address }
}

struct AddressLedger: Decodable {
    let funded_txo_sum: Double
    let spent_txo_sum: Double
    let tx_count: Int
}

struct AddressStats: Decodable {
    let chain_stats: AddressLedger
    let mempool_stats: AddressLedger

    var balanceSats: Double {
        chain_stats.funded_txo_sum - chain_stats.spent_txo_sum
            + mempool_stats.funded_txo_sum - mempool_stats.spent_txo_sum
    }

    var txCount: Int {
        chain_stats.tx_count + mempool_stats.tx_count
    }

    var pending: Int {
        mempool_stats.tx_count
    }
}

final class AddressDraft: ObservableObject {
    @Published var address = ""
    @Published var label = ""
}

/// Polls each watched address and alerts when its transaction count moves. The
/// first sighting of an address is a silent baseline — otherwise adding a busy
/// address would fire an alert immediately and mean nothing.
final class AddressStore: ObservableObject {
    @Published private(set) var addresses: [WatchedAddress] = []
    @Published private(set) var stats: [String: AddressStats] = [:]
    @Published private(set) var lastError: String?

    private var lastTxCount: [String: Int] = [:]
    private var lastBalance: [String: Double] = [:]
    private var timer: Timer?

    init() {
        load()
        startIfNeeded()
    }

    // MARK: - List

    func add(_ raw: String, label: String) {
        let address = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard address.count >= 14, address.count <= 100 else { return }
        guard !addresses.contains(where: { $0.address == address }) else { return }
        let name = label.trimmingCharacters(in: .whitespacesAndNewlines)
        addresses.append(WatchedAddress(address: address, label: name.isEmpty ? AddressStore.short(address) : name))
        save()
        startIfNeeded()
        refresh()
    }

    func remove(_ address: String) {
        addresses.removeAll { $0.address == address }
        stats[address] = nil
        lastTxCount[address] = nil
        lastBalance[address] = nil
        save()
        startIfNeeded()
    }

    static func short(_ address: String) -> String {
        guard address.count > 14 else { return address }
        return String(address.prefix(6)) + "\u{2026}" + String(address.suffix(4))
    }

    // MARK: - Polling

    /// Only runs while there is something to watch and the alert is on.
    func startIfNeeded() {
        let wanted = !addresses.isEmpty && UserDefaults.standard.bool(forKey: Prefs.addressAlert)
        if wanted {
            if timer == nil { start() }
        } else {
            stop()
        }
    }

    func start() {
        timer?.invalidate()
        let created = Timer(timeInterval: 60, repeats: true) { [weak self] _ in
            self?.refresh()
        }
        RunLoop.main.add(created, forMode: .common)
        timer = created
        refresh()
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    func refresh() {
        let list = addresses
        guard !list.isEmpty else { return }
        Task {
            var updated: [String: AddressStats] = [:]
            var failures = 0
            for item in list {
                do {
                    updated[item.address] = try await API.addressStats(item.address)
                } catch {
                    failures += 1
                }
            }
            await MainActor.run {
                self.apply(updated, failures: failures, list: list)
            }
        }
    }

    private func apply(_ updated: [String: AddressStats], failures: Int, list: [WatchedAddress]) {
        let wantsAlerts = UserDefaults.standard.bool(forKey: Prefs.addressAlert)

        for (address, stat) in updated {
            if let previous = lastTxCount[address], stat.txCount > previous, wantsAlerts {
                let previousBalance = lastBalance[address] ?? stat.balanceSats
                let delta = stat.balanceSats - previousBalance
                let label = list.first(where: { $0.address == address })?.label ?? AddressStore.short(address)
                let balance = Fmt.sats(Int(stat.balanceSats.rounded()))
                let body: String
                if delta > 0 {
                    body = "Received " + Fmt.sats(Int(delta.rounded())) + " \u{00B7} balance " + balance
                } else if delta < 0 {
                    body = "Sent " + Fmt.sats(Int((-delta).rounded())) + " \u{00B7} balance " + balance
                } else {
                    body = "New transaction \u{00B7} balance " + balance
                }
                Alerts.shared.post(title: label, body: body)
            }
            lastTxCount[address] = stat.txCount
            lastBalance[address] = stat.balanceSats
        }

        stats.merge(updated) { _, new in new }
        lastError = failures > 0 ? "Couldn't refresh \(failures) address(es)." : nil
    }

    // MARK: - Persistence

    private func save() {
        guard let data = try? JSONEncoder().encode(addresses) else { return }
        UserDefaults.standard.set(data, forKey: Prefs.watchedAddresses)
    }

    private func load() {
        guard let data = UserDefaults.standard.data(forKey: Prefs.watchedAddresses),
              let decoded = try? JSONDecoder().decode([WatchedAddress].self, from: data) else { return }
        addresses = decoded
    }
}
