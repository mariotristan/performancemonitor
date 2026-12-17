import Testing
import Foundation
@testable import PerformanceAppCore

@Suite struct HomeServerDiskPreferencesTests {
    let disks = [HomeServerDisk(mount: "/", totalBytes: 100, usedBytes: 50),
                 HomeServerDisk(mount: "/mnt/backup", totalBytes: 100, usedBytes: 99),
                 HomeServerDisk(mount: "/data", totalBytes: 200, usedBytes: 20)]

    @Test func noPreferencesShowsEverything() {
        let rows = DiskPreferences().rows(for: disks)
        #expect(rows.map(\.mount) == ["/", "/mnt/backup", "/data"])
        #expect(rows.map(\.label) == ["/", "/mnt/backup", "/data"])
        #expect(rows[1].usedFraction == 0.99)
    }

    @Test func hidingOneRemovesIt() {
        let p = DiskPreferences(hiddenMounts: ["/mnt/backup"])
        #expect(p.rows(for: disks).map(\.mount) == ["/", "/data"])
    }

    @Test func hidingAllShowsRoot() {
        let p = DiskPreferences(hiddenMounts: ["/", "/mnt/backup", "/data"])
        #expect(p.rows(for: disks).map(\.mount) == ["/"])
        let noRoot = Array(disks.dropFirst())
        #expect(p.rows(for: noRoot).map(\.mount) == ["/mnt/backup"])
        #expect(p.rows(for: []).isEmpty)
    }

    @Test func renameAppliesAndBlankFallsBack() {
        var p = DiskPreferences()
        p.setName("  Backup  ", for: "/mnt/backup")
        #expect(p.rows(for: disks)[1].label == "Backup")
        p.setName("   ", for: "/mnt/backup")
        #expect(p.rows(for: disks)[1].label == "/mnt/backup")
        let manual = DiskPreferences(names: ["/data": " "])
        #expect(manual.rows(for: disks)[2].label == "/data")
    }

    @Test func absentMountsAreKept() {
        var p = DiskPreferences()
        p.setHidden(true, for: "/mnt/usb")
        p.setName("Photos", for: "/mnt/photos")
        let known = p.knownMounts(present: disks)
        #expect(known.map(\.mount) == ["/", "/mnt/backup", "/data", "/mnt/photos", "/mnt/usb"])
        #expect(known.map(\.isPresent) == [true, true, true, false, false])
        #expect(p.rows(for: disks).count == 3)
        p.setHidden(false, for: "/mnt/usb")
        #expect(!p.isHidden("/mnt/usb"))
    }

    @Test func codableRoundTrip() throws {
        let p = DiskPreferences(hiddenMounts: ["/a"], names: ["/b": "B"])
        let back = try JSONDecoder().decode(DiskPreferences.self, from: JSONEncoder().encode(p))
        #expect(back == p)
    }
}
