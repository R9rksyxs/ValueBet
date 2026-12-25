import Foundation

/// Time-weighted Poisson model with the Dixon-Coles low-score correction.
/// Each team has attack and defence strengths relative to its league; the
/// Champions League matches are what tie the leagues to a common scale.
public struct GoalModel: Sendable {
    public struct Settings: Sendable {
        public var decayPerDay = 0.003      // weight halves roughly every 230 days
        public var teamPenalty = 4.0        // pulls teams with little data to their league average
        public var leaguePenalty = 2.0
        public var rho = -0.05
        public var iterations = 250
        public init() {}
    }

    private var base: [League: Double] = [:]
    private var homeAdvantage = 0.25
    private var attack: [Int: Double] = [:]
    private var defence: [Int: Double] = [:]
    private var strength: [String: Double] = [:]
    private var group: [Int: String] = [:]
    public private(set) var matchCount: [Int: Int] = [:]
    private let rho: Double

    public init(matches: [Match], now: Date, settings: Settings = Settings()) {
        rho = settings.rho
        let used = matches.filter { $0.date < now }

        // A team belongs to the domestic league it plays in; clubs seen only in the CL share one group.
        for m in used where m.league != .champions {
            group[m.home.id] = m.league.rawValue
            group[m.away.id] = m.league.rawValue
        }
        for m in used {
            for id in [m.home.id, m.away.id] {
                if group[id] == nil { group[id] = "other" }
                matchCount[id, default: 0] += 1
            }
        }
        for league in League.allCases { base[league] = 0.2 }

        let weights = used.map { exp(-settings.decayPerDay * now.timeIntervalSince($0.date) / 86_400) }

        // Damped diagonal Newton steps on the penalised log-likelihood.
        for _ in 0..<settings.iterations {
            var gBase: [League: Double] = [:], hBase: [League: Double] = [:]
            var gHome = 0.0, hHome = 0.0
            var gAtt: [Int: Double] = [:], hAtt: [Int: Double] = [:]
            var gDef: [Int: Double] = [:], hDef: [Int: Double] = [:]
            var gStr: [String: Double] = [:], hStr: [String: Double] = [:]

            for (m, w) in zip(used, weights) {
                let (lh, la) = rates(home: m.home.id, away: m.away.id, league: m.league)
                let eh = w * (Double(m.homeGoals) - lh)
                let ea = w * (Double(m.awayGoals) - la)
                gBase[m.league, default: 0] += eh + ea
                hBase[m.league, default: 0] += w * (lh + la)
                gHome += eh
                hHome += w * lh
                gAtt[m.home.id, default: 0] += eh
                hAtt[m.home.id, default: 0] += w * lh
                gDef[m.away.id, default: 0] -= eh
                hDef[m.away.id, default: 0] += w * lh
                gAtt[m.away.id, default: 0] += ea
                hAtt[m.away.id, default: 0] += w * la
                gDef[m.home.id, default: 0] -= ea
                hDef[m.home.id, default: 0] += w * la

                let gh = group[m.home.id]!, ga = group[m.away.id]!
                if gh != ga {
                    gStr[gh, default: 0] += eh - ea
                    gStr[ga, default: 0] += ea - eh
                    hStr[gh, default: 0] += w * (lh + la)
                    hStr[ga, default: 0] += w * (lh + la)
                }
            }

            let step = 0.3
            for (k, g) in gBase { base[k]! += step * g / (hBase[k]! + 1e-9) }
            homeAdvantage += step * gHome / (hHome + 1e-9)
            for (k, g) in gAtt {
                attack[k, default: 0] += step * (g - settings.teamPenalty * (attack[k] ?? 0)) / (hAtt[k]! + settings.teamPenalty)
            }
            for (k, g) in gDef {
                defence[k, default: 0] += step * (g - settings.teamPenalty * (defence[k] ?? 0)) / (hDef[k]! + settings.teamPenalty)
            }
            for (k, g) in gStr {
                strength[k, default: 0] += step * (g - settings.leaguePenalty * (strength[k] ?? 0)) / (hStr[k]! + settings.leaguePenalty)
            }
        }
    }

    private func rates(home: Int, away: Int, league: League) -> (Double, Double) {
        let sh = strength[group[home] ?? "other"] ?? 0
        let sa = strength[group[away] ?? "other"] ?? 0
        let mu = base[league] ?? 0.2
        let lh = exp(mu + homeAdvantage + (attack[home] ?? 0) - (defence[away] ?? 0) + sh - sa)
        let la = exp(mu + (attack[away] ?? 0) - (defence[home] ?? 0) + sa - sh)
        return (min(max(lh, 0.05), 6), min(max(la, 0.05), 6))
    }

    public func expectedGoals(home: Int, away: Int, league: League) -> (home: Double, away: Double) {
        let r = rates(home: home, away: away, league: league)
        return (r.0, r.1)
    }

    public func probabilities(home: Int, away: Int, league: League) -> [Selection: Double] {
        let (lh, la) = rates(home: home, away: away, league: league)
        return Self.probabilities(homeRate: lh, awayRate: la, rho: rho)
    }

    public static func probabilities(homeRate lh: Double, awayRate la: Double, rho: Double) -> [Selection: Double] {
        func poisson(_ rate: Double) -> [Double] {
            var values = [exp(-rate)]
            for k in 1...12 { values.append(values[k - 1] * rate / Double(k)) }
            return values
        }
        let ph = poisson(lh), pa = poisson(la)
        var result = Dictionary(uniqueKeysWithValues: Selection.allCases.map { ($0, 0.0) })
        var total = 0.0
        for h in 0...12 {
            for a in 0...12 {
                var tau = 1.0
                if h == 0 && a == 0 { tau = 1 - lh * la * rho }
                else if h == 0 && a == 1 { tau = 1 + lh * rho }
                else if h == 1 && a == 0 { tau = 1 + la * rho }
                else if h == 1 && a == 1 { tau = 1 - rho }
                let p = max(0, ph[h] * pa[a] * tau)
                total += p
                for s in Selection.allCases where s.won(homeGoals: h, awayGoals: a) {
                    result[s]! += p
                }
            }
        }
        return result.mapValues { $0 / total }
    }
}
