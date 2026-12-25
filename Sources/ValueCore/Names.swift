import Foundation

/// Matches team names between the statistics provider and the odds provider.
public enum TeamNames {
    static let noise: Set<String> = ["fc", "cf", "afc", "sc", "ac", "as", "ud", "cd", "rc", "rcd", "sv", "vfl",
                                     "vfb", "tsg", "ssc", "us", "ss", "ca", "sd", "club", "de", "calcio",
                                     "1", "04", "05", "09", "1846", "1899", "1901", "1907", "1909", "1910", "29"]
    static let aliases: [String: String] = [
        "internazionale milano": "inter", "inter milan": "inter",
        "paris saint germain": "psg", "paris sg": "psg",
        "atletico madrid": "atletico", "atletico": "atletico", "atleti": "atletico",
        "manchester united": "man united", "man utd": "man united",
        "manchester city": "man city",
        "wolverhampton wanderers": "wolves", "wolverhampton": "wolves",
        "bayern munchen": "bayern", "bayern munich": "bayern",
        "borussia monchengladbach": "gladbach", "monchengladbach": "gladbach",
        "athletic bilbao": "athletic",
        "olympique marseille": "marseille", "olympique lyonnais": "lyon", "olympique lyon": "lyon",
        "koln": "cologne", "sporting lisbon": "sporting cp", "sporting portugal": "sporting cp",
    ]

    public static func normalise(_ name: String) -> String {
        let folded = name.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US"))
            .lowercased()
        let words = folded.split { !$0.isLetter && !$0.isNumber }.map(String.init).filter { !noise.contains($0) }
        let joined = words.joined(separator: " ")
        return aliases[joined] ?? joined
    }

    /// 0 (different) to 1 (same).
    public static func similarity(_ a: String, _ b: String) -> Double {
        let x = normalise(a), y = normalise(b)
        if x.isEmpty || y.isEmpty { return 0 }
        if x == y { return 1 }
        let wx = x.split(separator: " "), wy = y.split(separator: " ")
        let (short, long) = wx.count <= wy.count ? (wx, wy) : (wy, wx)
        let hits = short.filter { s in long.contains { l in l == s || (min(l.count, s.count) >= 4 && (l.hasPrefix(s) || s.hasPrefix(l))) } }
        return 0.9 * Double(hits.count) / Double(short.count) * (0.7 + 0.3 * Double(short.count) / Double(long.count))
    }

    /// Best similarity over the long and short names of a team.
    public static func similarity(_ team: Team, _ other: String) -> Double {
        max(similarity(team.name, other), similarity(team.shortName, other))
    }
}
