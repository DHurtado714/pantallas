import Foundation
import Testing
@testable import PantallasKit

private func rx(_ address: String, mac: String? = nil, channel ch: String? = nil,
                reachability: Device.Reachability = .online, role: DeviceRole = .rx) -> Device {
    Device(ip: ip(address), role: role, mac: mac, channel: ch.flatMap(Channel.init), reachability: reachability)
}

private func val<T>(_ v: T) -> T { v }

@Suite("Scenes")
struct SceneTests {
    @Test func addTrimsRejectsEmptyAndDedupesNames() {
        var book = SceneBook()
        #expect(val(book.add(name: "   ", assignments: [:])) == nil)
        #expect(val(book.add(name: "  Mañana  ", assignments: [:]))?.name == "Mañana")
        #expect(val(book.add(name: "Mañana", assignments: [:]))?.name == "Mañana 2")
        #expect(val(book.add(name: "Mañana", assignments: [:]))?.name == "Mañana 3")
        let id = book.scenes[0].id
        #expect(!val(book.rename(id: id, to: " ")))
        #expect(val(book.rename(id: id, to: "Evento")))
        #expect(book.scenes[0].name == "Evento")
        #expect(val(book.remove(id: id)))
        #expect(!val(book.remove(id: id)))
    }

    @Test func shortcutIsStolenAndValidated() {
        var book = SceneBook()
        let a = book.add(name: "A", assignments: [:])!, b = book.add(name: "B", assignments: [:])!
        #expect(val(book.setShortcut(id: a.id, shortcut: 2)))
        #expect(book.scene(forShortcut: 2)?.id == a.id)
        #expect(val(book.setShortcut(id: b.id, shortcut: 2)))
        #expect(book.scene(forShortcut: 2)?.id == b.id)
        #expect(book.scenes.first { $0.id == a.id }?.shortcut == nil)
        #expect(!val(book.setShortcut(id: b.id, shortcut: 0)))
        #expect(!val(book.setShortcut(id: b.id, shortcut: 10)))
        #expect(book.scene(forShortcut: 2)?.id == b.id)
        #expect(val(book.setShortcut(id: b.id, shortcut: nil)))
        #expect(book.scene(forShortcut: 2) == nil)
    }

    @Test func updateReplacesAssignments() {
        var book = SceneBook()
        let a = book.add(name: "A", assignments: [:])!
        #expect(val(book.update(id: a.id, assignments: ["K": channel("0001")])))
        #expect(book.scenes[0].assignments == ["K": channel("0001")])
        #expect(!val(book.update(id: "nope", assignments: [:])))
    }

    @Test func captureTakesOnlyOnlineReceiversWithChannel() {
        let devices = [
            rx("10.0.0.53", mac: "020000000001", channel: "0003"),
            rx("10.0.0.54", channel: "0001"),
            rx("10.0.0.55", channel: "0001", reachability: .unreachable),
            rx("10.0.0.56"),
            rx("10.0.0.49", channel: "0003", role: .tx),
        ]
        let scene = OfficeScene.capture(name: " Ahora ", from: devices)
        #expect(scene.name == "Ahora")
        #expect(scene.assignments == ["020000000001": channel("0003"), "ip-10.0.0.54": channel("0001")])
    }

    @Test func planSplitsRequestsAndMissing() {
        let devices = [rx("10.0.0.53", mac: "020000000001", channel: "0003"), rx("10.0.0.54", channel: "0001")]
        let scene = OfficeScene(name: "S", assignments: ["020000000001": channel("0001"), "ip-10.0.0.54": channel("0001"),
                                                    "AAAAAAAAAAAA": channel("0001")])
        let plan = SceneApplier.plan(scene, devices: devices)
        #expect(plan.requests.count == 2)
        #expect(plan.requests.contains(ChannelSwitchRequest(host: ip("10.0.0.53"), previous: channel("0003"))))
        #expect(plan.missing == ["AAAAAAAAAAAA"])
    }

    @Test func applyReportsSuccessPartialFailureAndMissing() async {
        let transport = FakeTransport { host, commands in
            if host == "10.0.0.54" { throw PantallasError.noLoginPrompt(host: host) }
            let target = commands.first { $0.hasPrefix("e e_reconnect::") }!.suffix(4)
            return "lmparam g CH_SELECT_V\n\(target)\n"
        }
        let switcher = ChannelSwitcher(commands: makeCommands(transport))
        let devices = [rx("10.0.0.53", channel: "0003"), rx("10.0.0.54", channel: "0003"),
                       rx("10.0.0.55", channel: "0001")]
        let scene = OfficeScene(name: "S", assignments: [
            "ip-10.0.0.53": channel("0001"), "ip-10.0.0.54": channel("0001"),
            "ip-10.0.0.55": channel("0003"), "ip-10.0.0.99": channel("0003")])
        let result = await SceneApplier.apply(scene, devices: devices, switcher: switcher) { _, _ in }
        #expect(result.totalCount == 4)
        #expect(result.changedCount == 2)
        #expect(result.failedCount == 2)
        #expect(result.rows.first { $0.host == ip("10.0.0.54") }?.state == .noResponse)
        let missing = result.rows.first { $0.screenKey == "ip-10.0.0.99" }
        #expect(missing?.host == nil && missing?.state == .noResponse)
        #expect(result.summary == "2 de 4 pantallas cambiadas · 2 no respondieron")
        #expect(result.batch.requests.count == 3)
        #expect(result.batch.requests.first { $0.host == ip("10.0.0.55") }?.previous == channel("0001"))
    }

    @Test func summaryStrings() {
        func result(_ states: [ScreenOperationState]) -> SceneResult {
            SceneResult(rows: states.enumerated().map {
                SceneResultRow(screenKey: "k\($0.offset)", host: nil, target: channel("0001"), state: $0.element)
            }, batch: SwitchBatch(target: channel("0001"), requests: []))
        }
        #expect(result(Array(repeating: .changed, count: 28)).summary == "28 de 28 pantallas cambiadas")
        #expect(result(Array(repeating: .changed, count: 26) + [.noResponse, .noResponse]).summary
                == "26 de 28 pantallas cambiadas · 2 no respondieron")
        #expect(result([.changed]).summary == "1 de 1 pantalla cambiada")
        #expect(result([.changed, .failed]).summary == "1 de 2 pantallas cambiadas · 1 no respondió")
    }
}
