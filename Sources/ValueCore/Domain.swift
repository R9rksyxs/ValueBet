import Foundation

public enum League: String, Codable, CaseIterable, Sendable {
    case premier = "PL", laliga = "PD", serieA = "SA", bundesliga = "BL1", ligue1 = "FL1", champions = "CL"

    public var name: String {
        switch self {
        case .premier: return "Premier League"
        case .laliga: return "LaLiga"
        case .serieA: return "Serie A"
        case .bundesliga: return "Bundesliga"
        case .ligue1: return "Ligue 1"
        case .champions: return "Champions League"
        }
    }
}

public struct Team: Codable, Hashable, Sendable {
    public let id: Int
    public let name: String
    public let shortName: String
    public init(id: Int, name: String, shortName: String) {
        self.id = id; self.name = name; self.shortName = shortName
    }
}

public struct Match: Codable, Sendable {
    public let id: Int
    public let league: League
    public let date: Date
    public let home: Team
    public let away: Team
    public let homeGoals: Int
    public let awayGoals: Int
    public init(id: Int, league: League, date: Date, home: Team, away: Team, homeGoals: Int, awayGoals: Int) {
        self.id = id; self.league = league; self.date = date
        self.home = home; self.away = away
        self.homeGoals = homeGoals; self.awayGoals = awayGoals
    }
}

public enum Selection: String, Codable, CaseIterable, Sendable {
    case home, draw, away, over25, under25, bttsYes, bttsNo

    public var label: String {
        switch self {
        case .home: return "Gana local (1)"
        case .draw: return "Empate (X)"
        case .away: return "Gana visitante (2)"
        case .over25: return "Más de 2,5 goles"
        case .under25: return "Menos de 2,5 goles"
        case .bttsYes: return "Marcan ambos: sí"
        case .bttsNo: return "Marcan ambos: no"
        }
    }

    /// Selections that together cover every result of one market.
    public static let markets: [[Selection]] = [[.home, .draw, .away], [.over25, .under25], [.bttsYes, .bttsNo]]

    public func won(homeGoals h: Int, awayGoals a: Int) -> Bool {
        switch self {
        case .home: return h > a
        case .draw: return h == a
        case .away: return h < a
        case .over25: return h + a > 2
        case .under25: return h + a < 3
        case .bttsYes: return h > 0 && a > 0
        case .bttsNo: return h == 0 || a == 0
        }
    }
}
