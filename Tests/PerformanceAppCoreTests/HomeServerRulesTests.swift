import Testing
import Foundation
@testable import PerformanceAppCore

@Suite("Home server rules")
struct HomeServerRulesTests {
    private func box(_ name: String, _ state: ContainerState, _ health: ContainerHealth = .none) -> HomeServerContainer {
        HomeServerContainer(name: name, image: "img", state: state, health: health, status: "")
    }

    @Test func hostAndUserValidation() {
        for h in ["192.168.1.10", "media-box.local"] { #expect(HomeServerRules.isValidHost(h)) }
        for h in ["", "-oProxyCommand=x", "a b", "x;y", "-x"] { #expect(!HomeServerRules.isValidHost(h)) }
        #expect(HomeServerRules.isValidUser("alex"))
        for u in ["", "root;rm", "-x", "1abc", "a b"] { #expect(!HomeServerRules.isValidUser(u)) }
    }

    @Test func servicesParseNameAndUrl() {
        let s = HomeServerRules.services(fromSettingsText: "Plex | http://192.168.1.10:32400/identity", host: "192.168.1.10")
        #expect(s.count == 1)
        #expect(s.first?.name == "Plex")
        #expect(s.first?.url.absoluteString == "http://192.168.1.10:32400/identity")
    }

    @Test func servicesRejectOtherHostsAndSchemes() {
        let text = "A | file:///etc/passwd\nB | http://evil.example/x\nC | HTTP://MEDIA-BOX.local/x\nD | ftp://media-box.local/"
        let s = HomeServerRules.services(fromSettingsText: text, host: "media-box.LOCAL")
        #expect(s.map(\.name) == ["C"])
    }

    @Test func servicesIgnoreCommentsBlankAndDuplicates() {
        let text = "# note\n\nA | http://media-box/1\nA | http://media-box/2\nno bar here\n B | https://media-box/3"
        let s = HomeServerRules.services(fromSettingsText: text, host: "media-box")
        #expect(s.map(\.name) == ["A", "B"])
        #expect(s.first?.url.absoluteString == "http://media-box/1")
    }

    @Test func servicesAreCappedAtEight() {
        let text = (1...12).map { "S\($0) | http://media-box/\($0)" }.joined(separator: "\n")
        #expect(HomeServerRules.services(fromSettingsText: text, host: "media-box").count == 8)
    }

    @Test func plexIdentityGivesUpWithVersion() {
        let body = Data(#"{"MediaContainer":{"version":"1.42.2.10156-f737b826c"}}"#.utf8)
        #expect(HomeServerRules.check(statusCode: 200, milliseconds: 12, body: body)
                == .up(milliseconds: 12, version: "1.42.2.10156-f737b826c"))
    }

    @Test func a401StillCountsAsUp() {
        #expect(HomeServerRules.check(statusCode: 401, milliseconds: 5, body: Data()) == .up(milliseconds: 5, version: nil))
    }

    @Test func a500OrNoReplyIsDown() {
        #expect(HomeServerRules.check(statusCode: 500, milliseconds: 5, body: Data()) == .down)
        #expect(HomeServerRules.check(statusCode: 503, milliseconds: 5, body: Data()) == .down)
        #expect(HomeServerRules.check(statusCode: nil, milliseconds: 0, body: Data()) == .down)
    }

    @Test func containersOrderProblemsFirst() {
        let ordered = HomeServerRules.orderedContainers([
            box("zeta", .running), box("Alpha", .running), box("stopped", .exited),
            box("sick", .running, .unhealthy), box("loop", .restarting), box("paused", .paused)
        ])
        #expect(ordered.map(\.name) == ["loop", "sick", "paused", "stopped", "Alpha", "zeta"])
    }

    @Test func severityThresholds() {
        let R = HomeServerRules.self
        #expect(R.severity(loadPerCore: 0.99) == .good)
        #expect(R.severity(loadPerCore: 1.0) == .elevated)
        #expect(R.severity(loadPerCore: 2.0) == .critical)
        #expect(R.severity(memoryUsedFraction: 0.84) == .good)
        #expect(R.severity(memoryUsedFraction: 0.85) == .elevated)
        #expect(R.severity(memoryUsedFraction: 0.95) == .critical)
        #expect(R.severity(diskUsedFraction: 0.84) == .good)
        #expect(R.severity(diskUsedFraction: 0.85) == .elevated)
        #expect(R.severity(diskUsedFraction: 0.95) == .critical)
        #expect(R.severity(temperatureC: 74.9) == .good)
        #expect(R.severity(temperatureC: 75) == .elevated)
        #expect(R.severity(temperatureC: 90) == .critical)
    }

    @Test func loadPerCoreNeverDividesByZero() {
        func reading(cores: Int) -> HomeServerReading {
            HomeServerReading(hostname: "media-box", uptimeSeconds: 1, load1: 3, cores: cores,
                              memoryTotalBytes: 0, memoryAvailableBytes: 0, diskTotalBytes: 0, diskUsedBytes: 0,
                              temperatureC: nil, containers: [])
        }
        #expect(reading(cores: 4).loadPerCore == 0.75)
        #expect(reading(cores: 0).loadPerCore == 3)
        #expect(reading(cores: -2).loadPerCore == 3)
    }

    @Test func visibleRowsKeepsTheMoreLine() {
        let all = HomeServerRules.visibleRows(available: 1000, serviceCount: 3, containerCount: 4)
        #expect(all.services == 3 && all.containers == 4)
        // 2 headers (46) + 7 rows (154) = 200 fits exactly; one less cuts off and needs the more line.
        let cut = HomeServerRules.visibleRows(available: 199, serviceCount: 3, containerCount: 4)
        let used = 46 + Double(cut.services + cut.containers) * 22 + 19
        #expect(used <= 199)
        #expect(cut.services == 3)
        #expect(cut.containers < 4 && cut.containers >= 1)
    }

    @Test func visibleRowsNeverNegative() {
        for avail in [-50.0, 0, 10, 30, 60, 100] {
            for (s, c) in [(0, 0), (3, 0), (0, 5), (4, 6)] {
                let r = HomeServerRules.visibleRows(available: avail, serviceCount: s, containerCount: c)
                #expect(r.services >= 0 && r.containers >= 0 && r.services <= s && r.containers <= c)
            }
        }
        let r = HomeServerRules.visibleRows(available: 110, serviceCount: 8, containerCount: 5)
        #expect(r.containers >= 1)
    }

    @Test func visibleRowsPinnedCases() {
        func r(_ a: Double, _ s: Int, _ c: Int) -> [Int] {
            let x = HomeServerRules.visibleRows(available: a, serviceCount: s, containerCount: c)
            return [x.services, x.containers]
        }
        #expect(r(108, 8, 5) == [3, 0])
        #expect(r(109, 8, 5) == [1, 1])
        #expect(r(110, 8, 5) == [1, 1])
        #expect(r(50, 3, 2) == [1, 0])
        #expect(r(30, 3, 2) == [1, 0])
        #expect(r(50, 0, 4) == [0, 1])
        #expect(r(10, 0, 4) == [0, 0])
    }

    @Test func visibleRowsSweep() {
        func fit(_ room: Double) -> Int { max(Int((room - 23) / 22), 0) }
        for avail in stride(from: 0.0, through: 400, by: 1) {
            for (s, c) in [(0, 0), (1, 1), (3, 0), (0, 5), (3, 2), (8, 5), (4, 12), (8, 0)] {
                let r = HomeServerRules.visibleRows(available: avail, serviceCount: s, containerCount: c)
                #expect(r.services >= 0 && r.containers >= 0 && r.services <= s && r.containers <= c)
                let all = (s > 0 ? 23.0 : 0) + (c > 0 ? 23 : 0) + Double(s + c) * 22
                if all <= avail { #expect(r.services == s && r.containers == c); continue }
                let used = (r.services > 0 ? 23.0 : 0) + (r.containers > 0 ? 23 : 0) + Double(r.services + r.containers) * 22
                if r.services + r.containers > 1 { #expect(used + 19 <= avail) }
                if s > 0 { #expect(r.services >= 1) }
                if s > 0, r.containers == 0 {
                    #expect(r.services == min(s, max(fit(avail - 19), 1)))
                }
                if s > 0, r.services < min(s, max(fit(avail - 19), 1)) { #expect(r.containers >= 1) }
            }
        }
    }

    @Test func sshArgumentsAreExactAndHardened() {
        let a = HomeServerRules.sshArguments(user: "alex", host: "192.168.1.10", keyPath: "/k/id", script: "echo hi")
        #expect(Array(a.suffix(2)) == ["alex@192.168.1.10", "echo hi"])
        #expect(a.starts(with: ["-i", "/k/id"]))
        #expect(a.contains("-T"))
        let options = zip(a, a.dropFirst()).filter { $0.0 == "-o" }.map(\.1)
        for o in ["BatchMode=yes", "ConnectTimeout=5", "StrictHostKeyChecking=yes", "IdentitiesOnly=yes",
                  "ForwardAgent=no", "ForwardX11=no", "ClearAllForwardings=yes", "PermitLocalCommand=no",
                  "RemoteCommand=none", "ControlMaster=no", "ControlPath=none", "UpdateHostKeys=no"] {
            #expect(options.contains(o), "missing \(o)")
        }
        #expect(!a.contains { $0.contains("accept-new") })
        #expect(!a.contains("-F"))
    }

    @Test func visibleRowsIgnoresNaN() {
        #expect(HomeServerRules.visibleRows(available: .nan, serviceCount: 3, containerCount: 3) == (0, 0))
    }
}
