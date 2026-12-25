import Foundation
import ValueCore

struct Upcoming: Codable {
    let id: Int
    let league: League
    let date: Date
    let home: Team
    let away: Team
}

struct SeasonData: Codable {
    var finished: [Match] = []
    var upcoming: [Upcoming] = []
}

struct APIError: LocalizedError {
    let message: String
    var status = 0
    var errorDescription: String? { message }
}

/// Client for football-data.org (free plan: 10 requests per minute).
struct FootballData {
    let key: String

    private struct Response: Decodable {
        struct Side: Decodable { let id: Int?; let name: String?; let shortName: String? }
        struct Goals: Decodable { let home: Int?; let away: Int? }
        struct Score: Decodable { let fullTime: Goals?; let regularTime: Goals? }
        struct Item: Decodable {
            let id: Int
            let utcDate: Date
            let status: String
            let homeTeam: Side
            let awayTeam: Side
            let score: Score?
        }
        let matches: [Item]
    }

    func season(_ league: League, year: Int) async throws -> SeasonData {
        let url = URL(string: "https://api.football-data.org/v4/competitions/\(league.rawValue)/matches?season=\(year)")!
        var request = URLRequest(url: url)
        request.setValue(key, forHTTPHeaderField: "X-Auth-Token")
        var (data, response) = try await URLSession.shared.data(for: request)
        if (response as? HTTPURLResponse)?.statusCode == 429 {
            try await Task.sleep(nanoseconds: 60_000_000_000)
            (data, response) = try await URLSession.shared.data(for: request)
        }
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard status == 200 else {
            throw APIError(message: "football-data.org respondió \(status) para \(league.name). Revisa la clave.", status: status)
        }
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        var result = SeasonData()
        for item in try decoder.decode(Response.self, from: data).matches {
            // Knockout fixtures without a known opponent have no team id yet.
            guard let h = item.homeTeam.id, let a = item.awayTeam.id else { continue }
            let home = Team(id: h, name: item.homeTeam.name ?? "?", shortName: item.homeTeam.shortName ?? item.homeTeam.name ?? "?")
            let away = Team(id: a, name: item.awayTeam.name ?? "?", shortName: item.awayTeam.shortName ?? item.awayTeam.name ?? "?")
            if item.status == "FINISHED" {
                // Bets settle on 90 minutes, so extra time and penalties are left out.
                guard let goals = item.score?.regularTime ?? item.score?.fullTime,
                      let hg = goals.home, let ag = goals.away else { continue }
                result.finished.append(Match(id: item.id, league: league, date: item.utcDate, home: home, away: away,
                                             homeGoals: hg, awayGoals: ag))
            } else if item.status == "SCHEDULED" || item.status == "TIMED" {
                result.upcoming.append(Upcoming(id: item.id, league: league, date: item.utcDate, home: home, away: away))
            }
        }
        return result
    }
}
