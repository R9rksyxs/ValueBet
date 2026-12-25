import Foundation

public typealias Prices = [Selection: Double]

public struct ValueSettings: Codable, Sendable, Equatable {
    public var minEdge = 0.05
    public var minProbability = 0.35
    public var maxOdds = 5.0
    /// 1 trusts only the model, 0 only the bookmakers.
    public var modelWeight = 0.5
    public var minTeamMatches = 8
    public init() {}
}

public struct Pick: Codable, Identifiable, Sendable {
    public var id: String { "\(fixtureId)-\(selection.rawValue)" }
    public let fixtureId: String
    public let matchId: Int
    public let league: League
    public let kickoff: Date
    public let home: String
    public let away: String
    public let selection: Selection
    public let bookmaker: String
    public let odds: Double
    public let probability: Double
    public let modelProbability: Double
    public let marketProbability: Double
    public var edge: Double { probability * odds - 1 }
}

public enum ValueFinder {
    /// Removes the bookmaker margin proportionally. Returns nil if any price of the market is missing.
    public static func fairProbabilities(_ prices: Prices, market: [Selection]) -> [Selection: Double]? {
        let implied = market.compactMap { s -> (Selection, Double)? in
            guard let odds = prices[s], odds > 1 else { return nil }
            return (s, 1 / odds)
        }
        guard implied.count == market.count else { return nil }
        let total = implied.reduce(0) { $0 + $1.1 }
        return Dictionary(uniqueKeysWithValues: implied.map { ($0.0, $0.1 / total) })
    }

    public static func picks(fixtureId: String, matchId: Int, league: League, kickoff: Date,
                             home: String, away: String,
                             model: [Selection: Double], books: [String: Prices],
                             settings: ValueSettings) -> [Pick] {
        var found: [Pick] = []
        for market in Selection.markets {
            let fair = books.values.compactMap { fairProbabilities($0, market: market) }
            if fair.isEmpty { continue }
            for selection in market {
                let marketP = fair.reduce(0) { $0 + $1[selection]! } / Double(fair.count)
                guard let modelP = model[selection],
                      let best = books.compactMap({ b in b.value[selection].map { (b.key, $0) } })
                          .max(by: { $0.1 < $1.1 })
                else { continue }
                let p = settings.modelWeight * modelP + (1 - settings.modelWeight) * marketP
                let pick = Pick(fixtureId: fixtureId, matchId: matchId, league: league, kickoff: kickoff,
                                home: home, away: away, selection: selection,
                                bookmaker: best.0, odds: best.1, probability: p,
                                modelProbability: modelP, marketProbability: marketP)
                if pick.edge >= settings.minEdge && p >= settings.minProbability && best.1 <= settings.maxOdds {
                    found.append(pick)
                }
            }
        }
        return found
    }
}

/// Walk-forward check: every match is predicted using only matches played before its week.
public struct Reliability: Sendable {
    public let matches: Int
    public let modelScore: Double     // Brier score of 1X2, lower is better
    public let baselineScore: Double  // same, always predicting the past home/draw/away frequencies

    public static func evaluate(_ all: [Match], now: Date, weeks: Int = 8) -> Reliability? {
        let week = 7.0 * 86_400
        let outcomes: [Selection] = [.home, .draw, .away]
        var count = 0, model = 0.0, baseline = 0.0
        for i in stride(from: weeks, to: 0, by: -1) {
            let start = now.addingTimeInterval(-Double(i) * week)
            let past = all.filter { $0.date < start }
            let test = all.filter { $0.date >= start && $0.date < start.addingTimeInterval(week) }
            if past.count < 100 || test.isEmpty { continue }
            let fitted = GoalModel(matches: past, now: start)
            let freq = outcomes.map { s in
                Double(past.filter { s.won(homeGoals: $0.homeGoals, awayGoals: $0.awayGoals) }.count) / Double(past.count)
            }
            for m in test {
                let p = fitted.probabilities(home: m.home.id, away: m.away.id, league: m.league)
                for (j, s) in outcomes.enumerated() {
                    let y = s.won(homeGoals: m.homeGoals, awayGoals: m.awayGoals) ? 1.0 : 0.0
                    model += pow(p[s]! - y, 2)
                    baseline += pow(freq[j] - y, 2)
                }
                count += 1
            }
        }
        guard count > 0 else { return nil }
        return Reliability(matches: count, modelScore: model / Double(count), baselineScore: baseline / Double(count))
    }
}
