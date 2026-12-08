import Foundation
import Testing
@testable import PantallasKit

@Suite struct SceneSupportTests {
    private let c1 = Channel("0001")!, c3 = Channel("0003")!
    private func ip(_ s: String) -> IPv4Address { IPv4Address(s)! }

    private func result(_ rows: [(String, String?, ScreenOperationState)], previous: [(String, Channel?)]) -> SceneResult {
        SceneResult(
            rows: rows.map { SceneResultRow(screenKey: $0.0, host: $0.1.map(ip), target: c3, state: $0.2) },
            batch: SwitchBatch(target: c3, requests: previous.map { ChannelSwitchRequest(host: ip($0.0), previous: $0.1) }))
    }

    @Test func restrictedKeepsOnlyRequestedKeys() {
        let scene = OfficeScene(name: "x", assignments: ["a": c1, "b": c3, "c": c1])
        #expect(scene.restricted(to: ["a", "c", "zzz"]).assignments == ["a": c1, "c": c1])
    }

    @Test func failedKeysAreEverythingNotChanged() {
        let r = result([("a", "10.0.0.1", .changed), ("b", "10.0.0.2", .noResponse), ("c", nil, .noResponse), ("d", "10.0.0.4", .failed)],
                       previous: [])
        #expect(r.failedKeys == ["b", "c", "d"])
    }

    @Test func mergeReplacesRetriedRowsAndKeepsOriginalPrevious() {
        let first = result([("a", "10.0.0.1", .changed), ("b", "10.0.0.2", .noResponse)],
                           previous: [("10.0.0.1", c1), ("10.0.0.2", c1)])
        let retry = result([("b", "10.0.0.2", .changed), ("z", "10.0.0.9", .changed)],
                           previous: [("10.0.0.2", c3), ("10.0.0.9", c1)])
        let merged = first.merged(withRetry: retry)
        #expect(merged.rows.map(\.screenKey) == ["a", "b", "z"])
        #expect(merged.changedCount == 3)
        #expect(merged.batch.requests.first { $0.host == ip("10.0.0.2") }?.previous == c1)
        #expect(merged.batch.requests.count == 3)
    }

    @Test func relativeAgeBuckets() {
        let now = Date()
        #expect(relativeAge(from: now.addingTimeInterval(-10), to: now) == "hace menos de 1 min")
        #expect(relativeAge(from: now.addingTimeInterval(-60), to: now) == "hace 1 min")
        #expect(relativeAge(from: now.addingTimeInterval(-185), to: now) == "hace 3 min")
        #expect(relativeAge(from: now.addingTimeInterval(-7300), to: now) == "hace 2 h")
        #expect(relativeAge(from: now.addingTimeInterval(30), to: now) == "hace menos de 1 min")
    }
}
