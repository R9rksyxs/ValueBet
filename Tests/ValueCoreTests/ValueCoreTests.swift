import XCTest
@testable import ValueCore

final class ValueCoreTests: XCTestCase {
    let now = Date(timeIntervalSince1970: 1_800_000_000)

    func team(_ id: Int) -> Team { Team(id: id, name: "T\(id)", shortName: "T\(id)") }

    func season() -> [Match] {
        var matches: [Match] = []
        var n = 0
        for round in 0..<6 {
            for h in 1...6 {
                for a in 1...6 where h != a {
                    n += 1
                    // Team 1 is clearly the strongest, team 6 the weakest.
                    let hg = max(0, (a - h + 3) / 2), ag = max(0, (h - a + 1) / 2)
                    matches.append(Match(id: n, league: .laliga, date: now.addingTimeInterval(-Double(n + round) * 86_400),
                                         home: team(h), away: team(a), homeGoals: hg, awayGoals: ag))
                }
            }
        }
        return matches
    }

    func testProbabilitiesAddUp() {
        let p = GoalModel.probabilities(homeRate: 1.6, awayRate: 1.1, rho: -0.05)
        for market in Selection.markets {
            XCTAssertEqual(market.reduce(0) { $0 + p[$1]! }, 1, accuracy: 1e-9)
        }
        XCTAssertGreaterThan(p[.home]!, p[.away]!)
    }

    func testStrongTeamIsFavourite() {
        let model = GoalModel(matches: season(), now: now)
        let p = model.probabilities(home: 1, away: 6, league: .laliga)
        XCTAssertGreaterThan(p[.home]!, 0.65)
        XCTAssertLessThan(model.probabilities(home: 6, away: 1, league: .laliga)[.home]!, 0.3)
    }

    func testMarginIsRemoved() {
        let fair = ValueFinder.fairProbabilities([.over25: 1.9, .under25: 1.9], market: [.over25, .under25])!
        XCTAssertEqual(fair[.over25]!, 0.5, accuracy: 1e-9)
        XCTAssertNil(ValueFinder.fairProbabilities([.over25: 1.9], market: [.over25, .under25]))
    }

    func testOnlyValuePicksSurvive() {
        var settings = ValueSettings()
        settings.modelWeight = 1
        let picks = ValueFinder.picks(
            fixtureId: "x", matchId: 1, league: .laliga, kickoff: now, home: "A", away: "B",
            model: [.home: 0.5, .draw: 0.25, .away: 0.25],
            books: ["a": [.home: 2.2, .draw: 3.2, .away: 3.4], "b": [.home: 2.0, .draw: 3.3, .away: 3.6]],
            settings: settings)
        XCTAssertEqual(picks.map(\.selection), [.home])
        XCTAssertEqual(picks[0].bookmaker, "a")
        XCTAssertEqual(picks[0].edge, 0.1, accuracy: 1e-9)
    }

    func testTeamNames() {
        XCTAssertEqual(TeamNames.similarity("FC Internazionale Milano", "Inter Milan"), 1)
        XCTAssertGreaterThan(TeamNames.similarity("Real Sociedad de Fútbol", "Real Sociedad"), 0.6)
        XCTAssertGreaterThan(TeamNames.similarity("Brighton & Hove Albion FC", "Brighton"), 0.55)
        XCTAssertLessThan(TeamNames.similarity("Real Madrid CF", "Real Sociedad"), 0.55)
        XCTAssertLessThan(TeamNames.similarity("Manchester United FC", "Manchester City"), 0.55)
    }
}
