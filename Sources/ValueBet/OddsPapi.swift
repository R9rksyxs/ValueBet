import Foundation
import ValueCore

struct OddsFixture: Codable {
    let id: String
    let league: League
    let kickoff: Date
    let home: String
    let away: String
    var books: [String: Prices]
}

/// Client for OddsPapi v4 (free plan: 250 requests per month, so calls are counted and cached).
final class OddsPapi {
    static let bookmakers = ["bet365.es", "winamax.es"]

    private let key: String
    private let onRequest: () -> Void

    init(key: String, onRequest: @escaping () -> Void) {
        self.key = key
        self.onRequest = onRequest
    }

    private func get(_ path: String, _ query: [String: String]) async throws -> Any {
        var parts = URLComponents(string: "https://api.oddspapi.io/v4/" + path)!
        parts.queryItems = query.map { URLQueryItem(name: $0.key, value: $0.value) }
            + [URLQueryItem(name: "apiKey", value: key)]
        for attempt in 1...3 {
            try await Task.sleep(nanoseconds: 1_500_000_000)
            let (data, response) = try await URLSession.shared.data(from: parts.url!)
            onRequest()
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            if status == 200 { return try JSONSerialization.jsonObject(with: data) }
            if status == 429 && attempt < 3 {
                try await Task.sleep(nanoseconds: 4_000_000_000)
                continue
            }
            let body = String(data: data.prefix(200), encoding: .utf8) ?? ""
            throw APIError(message: "OddsPapi respondió \(status) en \(path): \(body)", status: status)
        }
        throw APIError(message: "OddsPapi no responde")
    }

    private func list(_ json: Any) -> [[String: Any]] { json as? [[String: Any]] ?? [] }

    private func int(_ value: Any?) -> Int? { (value as? NSNumber)?.intValue ?? (value as? String).flatMap { Int($0) } }

    func tournaments() async throws -> [League: Int] {
        // IDs used if the names cannot be recognised in the response.
        var ids: [League: Int] = [.premier: 17, .laliga: 8, .serieA: 23, .bundesliga: 35, .ligue1: 34, .champions: 7]
        let wanted: [League: (String, [String])] = [
            .premier: ("england", ["premier league"]),
            .laliga: ("spain", ["laliga", "la liga"]),
            .serieA: ("italy", ["serie a"]),
            .bundesliga: ("germany", ["bundesliga"]),
            .ligue1: ("france", ["ligue 1"]),
            .champions: ("international clubs", ["uefa champions league"]),
        ]
        for item in list(try await get("tournaments", ["sportId": "10"])) {
            guard let id = int(item["tournamentId"]),
                  let name = (item["tournamentName"] as? String)?.lowercased(),
                  let category = (item["categoryName"] as? String)?.lowercased() else { continue }
            for (league, target) in wanted where category == target.0 && target.1.contains(name) {
                ids[league] = id
            }
        }
        return ids
    }

    /// Market id -> outcome id -> selection, for the three markets the model prices.
    func markets() async throws -> [String: [String: Selection]] {
        var result: [String: [String: Selection]] = [
            "101": ["101": .home, "102": .draw, "103": .away],
            "104": ["104": .bttsYes, "105": .bttsNo],
        ]
        for market in list(try await get("markets", ["sportId": "10"])) {
            guard let id = int(market["marketId"]),
                  (market["marketName"] as? String)?.lowercased() == "over under full time",
                  (market["handicap"] as? NSNumber)?.doubleValue == 2.5 else { continue }
            var outcomes: [String: Selection] = [:]
            for outcome in list(market["outcomes"] ?? []) {
                guard let oid = int(outcome["outcomeId"]), let name = (outcome["outcomeName"] as? String)?.lowercased() else { continue }
                if name == "over" { outcomes[String(oid)] = .over25 }
                if name == "under" { outcomes[String(oid)] = .under25 }
            }
            result[String(id)] = outcomes
        }
        return result
    }

    private func date(_ value: Any?) -> Date? {
        guard let text = value as? String else { return nil }
        let plain = ISO8601DateFormatter()
        if let d = plain.date(from: text) { return d }
        plain.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return plain.date(from: text)
    }

    /// Upcoming fixtures of the next nine days with the prices of both bookmakers (5 requests).
    func odds(tournaments: [League: Int], markets: [String: [String: Selection]]) async throws -> [OddsFixture] {
        let day = ISO8601DateFormatter()
        let now = Date()
        let leagueById = Dictionary(uniqueKeysWithValues: tournaments.map { ($0.value, $0.key) })
        let response = try await get("fixtures", [
            "sportId": "10", "statusId": "0",
            "from": day.string(from: now), "to": day.string(from: now.addingTimeInterval(9 * 86_400)),
        ])
        var fixtures: [String: OddsFixture] = [:]
        for item in list(response) {
            guard let id = item["fixtureId"] as? String,
                  let tournament = int(item["tournamentId"]), let league = leagueById[tournament],
                  let home = item["participant1Name"] as? String, let away = item["participant2Name"] as? String,
                  let kickoff = date(item["startTime"]) else { continue }
            fixtures[id] = OddsFixture(id: id, league: league, kickoff: kickoff, home: home, away: away, books: [:])
        }
        if fixtures.isEmpty { return [] }

        let ids = League.allCases.compactMap { tournaments[$0] }.map(String.init)
        for bookmaker in Self.bookmakers {
            for start in stride(from: 0, to: ids.count, by: 5) {
                let chunk = ids[start..<min(start + 5, ids.count)].joined(separator: ",")
                let events = try await get("odds-by-tournaments",
                                           ["tournamentIds": chunk, "bookmaker": bookmaker, "verbosity": "3"])
                for event in list(events) {
                    guard let id = event["fixtureId"] as? String, fixtures[id] != nil,
                          let book = (event["bookmakerOdds"] as? [String: Any])?[bookmaker] as? [String: Any],
                          book["suspended"] as? Bool != true,
                          let bookMarkets = book["markets"] as? [String: Any] else { continue }
                    var prices: Prices = [:]
                    for (marketId, outcomeMap) in markets {
                        guard let outcomes = (bookMarkets[marketId] as? [String: Any])?["outcomes"] as? [String: Any] else { continue }
                        for (outcomeId, selection) in outcomeMap {
                            guard let players = (outcomes[outcomeId] as? [String: Any])?["players"] as? [String: Any],
                                  let player = players["0"] as? [String: Any],
                                  player["active"] as? Bool != false,
                                  let price = (player["price"] as? NSNumber)?.doubleValue, price > 1 else { continue }
                            prices[selection] = price
                        }
                    }
                    if !prices.isEmpty { fixtures[id]!.books[bookmaker] = prices }
                }
            }
        }
        return fixtures.values.sorted { $0.kickoff < $1.kickoff }
    }
}
