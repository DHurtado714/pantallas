import Testing
import PantallasKit

@Suite struct NetworkValidatorTests {
    typealias V = NetworkSettingsValidator

    @Test func validOfficeConfig() {
        let r = V.validate(ip: "10.0.0.60", netmask: "255.255.240.0", gateway: "10.0.0.254")
        #expect(r.isValid)
        #expect(r.issues.isEmpty)
        #expect(r.settings?.ip == ip("10.0.0.60"))
    }

    @Test(arguments: ["255.255.240.0", "255.255.255.0", "255.0.0.0", "255.255.255.252", "128.0.0.0", "255.255.255.254"])
    func contiguousMasks(_ text: String) { #expect(V.isContiguousMask(ip(text))) }

    @Test(arguments: ["0.0.0.0", "255.255.255.255", "255.0.255.0", "255.255.241.0", "0.255.255.255", "255.255.240.1", "1.0.0.0"])
    func nonContiguousMasks(_ text: String) { #expect(!V.isContiguousMask(ip(text))) }

    @Test(arguments: ["", "  ", "192.168.99", "10.0.0.256", "192.168.099.1", "a.b.c.d", "10.0.0.1.1"])
    func invalidIP(_ text: String) {
        let r = V.validate(ip: text, netmask: "255.255.240.0", gateway: "10.0.0.254")
        #expect(!r.isValid)
        #expect(r.settings == nil)
        #expect(!r.errors.filter { $0.field == .ip }.isEmpty)
    }

    @Test func invalidMaskAndGatewayText() {
        let r = V.validate(ip: "10.0.0.60", netmask: "255.255", gateway: "x")
        #expect(!r.isValid)
        #expect(!r.issues(for: .netmask).isEmpty)
        #expect(!r.issues(for: .gateway).isEmpty)
    }

    @Test func nonContiguousMaskIsError() {
        let r = V.validate(ip: "10.0.0.60", netmask: "255.0.255.0", gateway: "10.0.0.254")
        #expect(!r.isValid)
        #expect(r.errors.contains { $0.field == .netmask })
    }

    @Test func networkAndBroadcastRejected() {
        #expect(!V.validate(ip: "10.0.0.0", netmask: "255.255.240.0", gateway: "10.0.0.254").isValid)
        #expect(!V.validate(ip: "10.0.15.255", netmask: "255.255.240.0", gateway: "10.0.0.254").isValid)
        #expect(!V.validate(ip: "10.0.0.0", netmask: "255.255.255.0", gateway: "10.0.0.254").isValid)
        #expect(!V.validate(ip: "10.0.0.255", netmask: "255.255.255.0", gateway: "10.0.0.254").isValid)
        // .1.0 and .1.255 are ordinary hosts inside a /20.
        #expect(V.validate(ip: "10.0.1.0", netmask: "255.255.240.0", gateway: "10.0.0.254").isValid)
        #expect(V.validate(ip: "10.0.1.255", netmask: "255.255.240.0", gateway: "10.0.0.254").isValid)
    }

    @Test func gatewayMustBeInSubnet() {
        let r = V.validate(ip: "10.0.0.60", netmask: "255.255.255.0", gateway: "10.0.1.1")
        #expect(!r.isValid)
        #expect(r.errors.contains { $0.field == .gateway })
        #expect(V.validate(ip: "10.0.0.60", netmask: "255.255.240.0", gateway: "10.0.1.1").isValid)
    }

    @Test func gatewayEqualToIPRejected() {
        #expect(!V.validate(ip: "10.0.0.60", netmask: "255.255.240.0", gateway: "10.0.0.60").isValid)
    }

    @Test func gatewayNetworkOrBroadcastRejected() {
        #expect(!V.validate(ip: "10.0.0.60", netmask: "255.255.255.0", gateway: "10.0.0.0").isValid)
        #expect(!V.validate(ip: "10.0.0.60", netmask: "255.255.255.0", gateway: "10.0.0.255").isValid)
    }

    @Test func outsideOfficeIsOnlyAWarning() {
        let r = V.validate(ip: "172.16.0.5", netmask: "255.255.255.0", gateway: "172.16.0.1",
                           office: Subnet("10.0.0.0/20"), usualGateway: IPv4Address("10.0.0.254"))
        #expect(r.isValid)
        #expect(r.warnings.contains { $0.field == .ip })
        #expect(r.warnings.contains { $0.field == .gateway })
    }

    @Test func unusualGatewayWarns() {
        let r = V.validate(ip: "10.0.0.60", netmask: "255.255.240.0", gateway: "10.0.0.1",
                           usualGateway: IPv4Address("10.0.0.254"))
        #expect(r.isValid)
        #expect(r.warnings.map(\.field) == [.gateway])
    }

    @Test func trimsWhitespace() {
        #expect(V.validate(ip: " 10.0.0.60 ", netmask: "255.255.240.0 ", gateway: "10.0.0.254").isValid)
    }

    @Test func noWarningsWhenFieldHasError() {
        let r = V.validate(ip: "bad", netmask: "255.255.240.0", gateway: "bad")
        #expect(r.warnings.isEmpty)
    }
}
