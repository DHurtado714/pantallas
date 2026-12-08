import Foundation

extension OfficeScene {
    /// The same scene reduced to some screen keys (used by "Reintentar").
    public func restricted(to keys: Set<String>) -> OfficeScene {
        var copy = self
        copy.assignments = assignments.filter { keys.contains($0.key) }
        return copy
    }
}

extension SceneResult {
    /// Keys of the screens that did not change (candidates for "Reintentar").
    public var failedKeys: Set<String> { Set(rows.filter { $0.state != .changed }.map(\.screenKey)) }

    /// Folds the result of a retry into this one: retried rows are replaced, the rest are kept.
    /// The undo batch keeps the ORIGINAL `previous` of every host (a retry only adds hosts not seen before).
    public func merged(withRetry retry: SceneResult) -> SceneResult {
        let retried = Dictionary(retry.rows.map { ($0.screenKey, $0) }, uniquingKeysWith: { $1 })
        var rows = self.rows.map { retried[$0.screenKey] ?? $0 }
        let known = Set(rows.map(\.screenKey))
        rows += retry.rows.filter { !known.contains($0.screenKey) }
        let seen = Set(batch.requests.map(\.host))
        var merged = batch
        merged.requests += retry.batch.requests.filter { !seen.contains($0.host) }
        return SceneResult(rows: rows, batch: merged)
    }
}

/// "hace menos de 1 min", "hace 3 min", "hace 2 h" for the menu bar panel.
public func relativeAge(from date: Date, to now: Date = Date()) -> String {
    let seconds = max(0, Int(now.timeIntervalSince(date)))
    if seconds < 60 { return "hace menos de 1 min" }
    let minutes = seconds / 60
    if minutes < 60 { return "hace \(minutes) min" }
    let hours = minutes / 60
    if hours < 24 { return "hace \(hours) h" }
    return "hace \(hours / 24) d"
}
