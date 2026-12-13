import Foundation

enum APIError: Error {
    case badURL
    case badStatus(Int)
    case badPayload
}

/// No API keys, no backend of ours: mempool.space for network data, CoinGecko for
/// price (with mempool.space prices as a fallback when CoinGecko rate-limits).
enum API {
    private static let session: URLSession = {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 12
        config.timeoutIntervalForResource = 20
        config.httpAdditionalHeaders = ["User-Agent": "MacBit/0.1 (macOS)"]
        return URLSession(configuration: config)
    }()

    private static func data(_ urlString: String) async throws -> Data {
        guard let url = URL(string: urlString) else { throw APIError.badURL }
        let (data, response) = try await session.data(from: url)
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            throw APIError.badStatus(http.statusCode)
        }
        return data
    }

    private static func decode<T: Decodable>(_ urlString: String, as type: T.Type) async throws -> T {
        let raw = try await data(urlString)
        return try JSONDecoder().decode(T.self, from: raw)
    }

    static func recentBlock() async throws -> BlockSummary {
        let blocks = try await decode("https://mempool.space/api/blocks", as: [BlockSummary].self)
        guard let tip = blocks.first else { throw APIError.badPayload }
        return tip
    }

    /// Fees as mempool.space shows them: medianFee of the first projected block is
    /// the "next block" number on the site, then ~30 min and ~1 h from the 3rd and
    /// 6th projections. Economy comes from the recommended ladder.
    static func recommendedFees() async throws -> FeeEstimates {
        let blocks = try await decode(
            "https://mempool.space/api/v1/fees/mempool-blocks",
            as: [ProjectedBlock].self
        )
        guard let next = blocks.first else { throw APIError.badPayload }
        let ladder = try? await decode(
            "https://mempool.space/api/v1/fees/recommended",
            as: RecommendedFees.self
        )
        func median(_ index: Int) -> Double {
            blocks.indices.contains(index) ? blocks[index].medianFee : next.medianFee
        }
        return FeeEstimates(
            fastest: next.medianFee,
            halfHour: median(2),
            hour: median(5),
            economy: Double(ladder?.economyFee ?? 1)
        )
    }

    static func mempool() async throws -> MempoolStats {
        try await decode("https://mempool.space/api/mempool", as: MempoolStats.self)
    }

    /// alternative.me, public and keyless. The index is published daily, so a
    /// fifteen day window changes once a day and an hourly fetch is plenty.
    static func fearGreed(days: Int = 15) async throws -> [FngPoint] {
        let url = "https://api.alternative.me/fng/?limit=\(days)&format=json"
        return try await decode(url, as: FngResponse.self).points
    }

    static func miningStats() async throws -> MiningStats {
        try await decode("https://mempool.space/api/v1/mining/hashrate/3d", as: MiningStats.self)
    }

    static func difficultyAdjustment() async throws -> DifficultyAdjustment {
        try await decode("https://mempool.space/api/v1/difficulty-adjustment", as: DifficultyAdjustment.self)
    }

    static func addressStats(_ address: String) async throws -> AddressStats {
        try await decode("https://mempool.space/api/address/\(address)", as: AddressStats.self)
    }

    /// The 50 most recent transactions for an address. Worth ~90 KB, so it is only
    /// requested when a confirmation is detected, never on the polling timer.
    static func addressTransactions(_ address: String) async throws -> [AddressTx] {
        try await decode("https://mempool.space/api/address/\(address)/txs", as: [AddressTx].self)
    }

    /// One point per block (~10 minutes) for the last 24 hours, with fee rates at
    /// percentiles. `avgFee_90` is the fast lane without the single-transaction
    /// outliers that live in avgFee_100.
    /// Five minute price history from CoinGecko, used to fill the chart window
    /// after the app has been closed for a while.
    static func priceRange(currency: String, hours: Double = 4) async throws -> [PriceSample] {
        let to = Int(Date().timeIntervalSince1970)
        let from = to - Int(hours * 3600) - 600
        let code = currency.lowercased()
        let payload = try await decode(
            "https://api.coingecko.com/api/v3/coins/bitcoin/market_chart/range?vs_currency=\(code)&from=\(from)&to=\(to)",
            as: CoinGeckoRange.self
        )
        return payload.prices.compactMap { row in
            guard row.count >= 2, row[1] > 0 else { return nil }
            return PriceSample(t: row[0] / 1000, p: row[1])
        }
    }

    private struct CoinGeckoRange: Decodable {
        let prices: [[Double]]
    }

    static func feeRateHistory(period: String = "24h") async throws -> [FeeRatePoint] {
        try await decode("https://mempool.space/api/v1/mining/blocks/fee-rates/\(period)", as: [FeeRatePoint].self)
    }

    /// Per-block median fee for the past week (~107 KB). Fetched at most once an
    /// hour and only for context, never for the live rate.
    static func weeklyFeeMedians() async throws -> [Double] {
        let points = try await decode("https://mempool.space/api/v1/mining/blocks/fee-rates/1w", as: [FeeWeekPoint].self)
        return points.map { $0.avgFee_50 }
    }

    // MARK: - Price

    private struct CoinGeckoQuote: Decodable {
        let bitcoin: [String: Double]
    }

    private struct MempoolPrices: Decodable {
        let USD: Double?
        let EUR: Double?
        let GBP: Double?
        let JPY: Double?
        let CAD: Double?
        let CHF: Double?
        let AUD: Double?

        func value(for code: String) -> Double? {
            switch code {
            case "USD": return USD
            case "EUR": return EUR
            case "GBP": return GBP
            case "JPY": return JPY
            case "CAD": return CAD
            case "CHF": return CHF
            case "AUD": return AUD
            default: return nil
            }
        }
    }

    private static func coinGeckoQuote(_ url: String, lower: String, currency: String) async -> PriceSnapshot? {
        guard let quote = try? await decode(url, as: CoinGeckoQuote.self),
              let value = quote.bitcoin[lower], value > 0 else { return nil }
        return PriceSnapshot(
            fiatPerBtc: value,
            change24h: quote.bitcoin[lower + "_24h_change"],
            currency: currency,
            source: "CoinGecko"
        )
    }

    static func price(currency: String) async throws -> PriceSnapshot {
        let lower = currency.lowercased()
        let list = Currencies.codes.map { $0.lowercased() }.joined(separator: ",")
        let url = "https://api.coingecko.com/api/v3/simple/price?ids=bitcoin&vs_currencies=\(list)&include_24hr_change=true"

        if let quote = await coinGeckoQuote(url, lower: lower, currency: currency) {
            return quote
        }
        // CoinGecko rate limits in bursts; a single retry clears most of them. Without
        // it the app fell back to mempool.space, which has no 24h figure, and a
        // switched-on "24h change" segment silently vanished.
        try? await Task.sleep(nanoseconds: 1_500_000_000)
        if let quote = await coinGeckoQuote(url, lower: lower, currency: currency) {
            return quote
        }

        // Fallback: mempool.space price feed. No 24h change, no MYR/SGD.
        let prices = try await decode("https://mempool.space/api/v1/prices", as: MempoolPrices.self)
        guard let value = prices.value(for: currency), value > 0 else { throw APIError.badPayload }
        return PriceSnapshot(fiatPerBtc: value, change24h: nil, currency: currency, source: "mempool.space")
    }
}
