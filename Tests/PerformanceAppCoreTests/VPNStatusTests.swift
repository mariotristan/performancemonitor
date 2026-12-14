import Testing
import Foundation
@testable import PerformanceAppCore

@Suite("VPN status")
struct VPNStatusTests {
    private let gp = "com.paloaltonetworks.GlobalProtect.client"
    private let ns = "com.netskope.client.Netskope-Client"

    @Test func theCatalogHasTheTwoClientsByTheirRealBundleIds() {
        let ids = Dictionary(uniqueKeysWithValues: VPNClients.known.map { ($0.name, $0.bundleIdentifiers) })
        #expect(ids["GlobalProtect"] == [gp])
        #expect(ids["Netskope"] == [ns])
        #expect(VPNClients.known.count == 2)
    }

    @Test func aRunningInstalledClientIsRunning() {
        let s = VPNSummary.make(installed: [gp, ns], running: [gp], tunnels: [])
        #expect(s.clients.map(\.client.name) == ["GlobalProtect", "Netskope"])
        #expect(s.clients.map(\.isRunning) == [true, false])
    }

    @Test func aClientThatIsNotInstalledIsLeftOut() {
        let s = VPNSummary.make(installed: [ns], running: [ns], tunnels: [])
        #expect(s.clients.map(\.client.name) == ["Netskope"])
    }

    @Test func aRunningClientCountsEvenIfTheInstallCheckMissedIt() {
        let s = VPNSummary.make(installed: [], running: [gp], tunnels: [])
        #expect(s.clients.map(\.client.name) == ["GlobalProtect"])
        #expect(s.clients.first?.isRunning == true)
    }

    @Test func unknownAppsAreIgnored() {
        let s = VPNSummary.make(installed: ["com.example.other"], running: ["com.example.other"], tunnels: [])
        #expect(s.clients.isEmpty)
    }

    @Test func nothingInstalledMeansNoClients() {
        let s = VPNSummary.make(installed: [], running: [], tunnels: [])
        #expect(s.clients.isEmpty)
        #expect(!s.hasTunnel)
    }

    @Test func tunnelsAreSortedNaturallyAndDeduplicated() {
        let t = [VPNTunnel(name: "utun10", address: "10.0.0.2"),
                 VPNTunnel(name: "utun2", address: "10.0.0.3"),
                 VPNTunnel(name: "utun2", address: "10.0.0.3")]
        let s = VPNSummary.make(installed: [], running: [], tunnels: t)
        #expect(s.tunnels.map(\.name) == ["utun2", "utun10"])
        #expect(s.hasTunnel)
    }

    @Test func onlyVpnInterfacesBecomeTunnels() {
        let ifaces = [LocalInterface(name: "en0", address: "192.168.1.5", kind: .wifi),
                      LocalInterface(name: "utun4", address: "10.1.2.3", kind: .vpn),
                      LocalInterface(name: "en5", address: "192.168.2.5", kind: .ethernet)]
        let t = VPNSummary.tunnels(from: ifaces)
        #expect(t == [VPNTunnel(name: "utun4", address: "10.1.2.3")])
    }
}
