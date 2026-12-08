import Foundation

/// Parses the "Equipos semilla" field: IPv4 addresses separated by commas (spaces and semicolons also accepted).
public enum SeedParser {
    public enum Failure: Error, Equatable, Sendable {
        case empty
        case invalid([String])
    }

    public static func parse(_ text: String) -> Result<[IPv4Address], Failure> {
        let parts = text.split(whereSeparator: { ",; \n\t".contains($0) }).map(String.init)
        guard !parts.isEmpty else { return .failure(.empty) }
        var seeds: [IPv4Address] = []
        var invalid: [String] = []
        for part in parts {
            if let ip = IPv4Address(part) { if !seeds.contains(ip) { seeds.append(ip) } } else { invalid.append(part) }
        }
        return invalid.isEmpty ? .success(seeds) : .failure(.invalid(invalid))
    }

    public static func format(_ seeds: [IPv4Address]) -> String { seeds.map(\.description).joined(separator: ", ") }
}
