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

    @Test func tunnelInterfacesAreRecognisedByName() {
        for n in ["utun0", "utun12", "ppp0", "ipsec0"] { #expect(VPNTunnels.isTunnelInterface(n), "\(n)") }
        for n in ["en0", "lo0", "bridge100", "awdl0", "llw0", "gif0", "tun0", ""] { #expect(!VPNTunnels.isTunnelInterface(n), "\(n)") }
    }

    @Test func onlyRealAddressesCountAsATunnel() {
        #expect(VPNTunnels.isUsableAddress("10.1.2.3"))
        #expect(VPNTunnels.isUsableAddress("100.64.0.7"))
        #expect(!VPNTunnels.isUsableAddress("169.254.12.1"))   // self-assigned, not a VPN address
        #expect(!VPNTunnels.isUsableAddress("0.0.0.0"))
        #expect(!VPNTunnels.isUsableAddress(""))
    }
}
