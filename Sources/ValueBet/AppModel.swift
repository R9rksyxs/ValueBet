import Foundation
import ValueCore

struct Tracked: Codable, Identifiable {
    var id: String { pick.id }
    let pick: Pick
    var won: Bool?
}

struct Priced: Identifiable {
    var id: String { fixture.id }
    let fixture: OddsFixture
    let match: Upcoming
    let goals: (home: Double, away: Double)
    let probabilities: [Selection: Double]
    let reliable: Bool
}

@MainActor
final class AppModel: ObservableObject {
    @Published var statsKey = Keychain.read("football-data")
    @Published var oddsKey = Keychain.read("oddspapi")
    @Published var settings = Disk.load(ValueSettings.self, "settings") ?? ValueSettings() {
        didSet { Disk.save(settings, "settings"); findPicks() }
    }
    @Published var picks: [Pick] = []
    @Published var priced: [Priced] = []
    @Published var unmatched: [String] = []
    @Published var tracked = Disk.load([Tracked].self, "tracked") ?? []
    @Published var reliability: Reliability?
    @Published var status = ""
    @Published var error = ""
    @Published var busy = false
    @Published var requests = 0

    private var data = SeasonData()
    private var fixtures: [OddsFixture] = Disk.load([OddsFixture].self, "odds") ?? []

    private var monthKey: String {
        let c = Calendar.current.dateComponents([.year, .month], from: Date())
        return "requests-\(c.year!)-\(c.month!)"
    }

    init() {
        requests = UserDefaults.standard.integer(forKey: monthKey)
    }

    var oddsDate: Date? { UserDefaults.standard.object(forKey: "oddsDate") as? Date }

    func saveKeys() {
        statsKey = statsKey.trimmingCharacters(in: .whitespacesAndNewlines)
        oddsKey = oddsKey.trimmingCharacters(in: .whitespacesAndNewlines)
        Keychain.write("football-data", statsKey)
        Keychain.write("oddspapi", oddsKey)
    }

    /// Statistics are free to refresh; odds spend the monthly quota only when asked.
    func refresh(includingOdds: Bool) async {
        if busy { return }
        if statsKey.isEmpty || oddsKey.isEmpty {
            error = "Pon tus dos claves en Ajustes."
            return
        }
        busy = true
        error = ""
        defer { busy = false; status = "" }
        do {
            try await loadStatistics()
            if includingOdds { try await loadOdds() }
            status = "Calculando…"
            await price()
            settle()
        } catch {
            self.error = error.localizedDescription
        }
    }

    private func loadStatistics() async throws {
        let c = Calendar.current.dateComponents([.year, .month], from: Date())
        let current = c.month! >= 7 ? c.year! : c.year! - 1
        let client = FootballData(key: statsKey)
        var all = SeasonData()
        for year in [current, current - 1] {
            for league in League.allCases {
                let name = "season-\(league.rawValue)-\(year)"
                let maxAge: TimeInterval = year == current ? 6 * 3600 : 30 * 86_400
                var season = Disk.load(SeasonData.self, name, maxAge: maxAge)
                if season == nil {
                    status = "Descargando \(league.name) \(year)…"
                    try await Task.sleep(nanoseconds: 6_500_000_000)
                    do {
                        season = try await client.season(league, year: year)
                    } catch let failure as APIError where year != current && (failure.status == 403 || failure.status == 404) {
                        season = SeasonData()  // the free plan may not include past seasons
                    }
                    Disk.save(season!, name)
                }
                all.finished += season!.finished
                if year == current { all.upcoming += season!.upcoming }
            }
        }
        data = all
    }

    private func loadOdds() async throws {
        status = "Pidiendo cuotas…"
        let month = monthKey
        let client = OddsPapi(key: oddsKey) { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                self.requests += 1
                UserDefaults.standard.set(self.requests, forKey: month)
            }
        }
        var tournaments = Disk.load([String: Int].self, "tournaments")
            .map { saved in Dictionary(uniqueKeysWithValues: saved.compactMap { k, v in League(rawValue: k).map { ($0, v) } }) }
        if tournaments == nil {
            tournaments = try await client.tournaments()
            Disk.save(Dictionary(uniqueKeysWithValues: tournaments!.map { ($0.key.rawValue, $0.value) }), "tournaments")
        }
        var markets = Disk.load([String: [String: Selection]].self, "markets")
        if markets == nil {
            markets = try await client.markets()
            Disk.save(markets!, "markets")
        }
        fixtures = try await client.odds(tournaments: tournaments!, markets: markets!)
        Disk.save(fixtures, "odds")
        UserDefaults.standard.set(Date(), forKey: "oddsDate")
    }

    private func price() async {
        let finished = data.finished, upcoming = data.upcoming, fixtures = self.fixtures
        let minimum = settings.minTeamMatches
        let now = Date()
        let work = Task.detached { () -> ([Priced], [String], Reliability?) in
            let model = GoalModel(matches: finished, now: now)
            var priced: [Priced] = []
            var unmatched: [String] = []
            for fixture in fixtures where fixture.kickoff > now {
                let scored = upcoming
                    .filter { $0.league == fixture.league && abs($0.date.timeIntervalSince(fixture.kickoff)) < 36 * 3600 }
                    .map { ($0, TeamNames.similarity($0.home, fixture.home), TeamNames.similarity($0.away, fixture.away)) }
                    .filter { min($0.1, $0.2) >= 0.55 }
                guard let match = scored.max(by: { $0.1 + $0.2 < $1.1 + $1.2 })?.0 else {
                    unmatched.append("\(fixture.home) – \(fixture.away)")
                    continue
                }
                let reliable = min(model.matchCount[match.home.id] ?? 0, model.matchCount[match.away.id] ?? 0) >= minimum
                priced.append(Priced(fixture: fixture, match: match,
                                     goals: model.expectedGoals(home: match.home.id, away: match.away.id, league: match.league),
                                     probabilities: model.probabilities(home: match.home.id, away: match.away.id, league: match.league),
                                     reliable: reliable))
            }
            return (priced, unmatched, Reliability.evaluate(finished, now: now))
        }
        (priced, unmatched, reliability) = await work.value
        findPicks()
    }

    private func findPicks() {
        picks = priced.filter(\.reliable).flatMap { item in
            ValueFinder.picks(fixtureId: item.fixture.id, matchId: item.match.id, league: item.match.league,
                              kickoff: item.fixture.kickoff, home: item.match.home.shortName, away: item.match.away.shortName,
                              model: item.probabilities, books: item.fixture.books, settings: settings)
        }
        .filter { $0.kickoff > Date() }
        .sorted { $0.edge > $1.edge }
    }

    func track(_ pick: Pick) {
        guard !tracked.contains(where: { $0.id == pick.id }) else { return }
        tracked.insert(Tracked(pick: pick), at: 0)
        Disk.save(tracked, "tracked")
    }

    func remove(_ item: Tracked) {
        tracked.removeAll { $0.id == item.id }
        Disk.save(tracked, "tracked")
    }

    private func settle() {
        let results = Dictionary(data.finished.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        for i in tracked.indices where tracked[i].won == nil {
            if let match = results[tracked[i].pick.matchId] {
                tracked[i].won = tracked[i].pick.selection.won(homeGoals: match.homeGoals, awayGoals: match.awayGoals)
            }
        }
        Disk.save(tracked, "tracked")
    }
}
