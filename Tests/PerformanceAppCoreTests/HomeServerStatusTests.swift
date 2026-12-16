import Testing
import Foundation
@testable import PerformanceAppCore

@Suite("Home server")
struct HomeServerStatusTests {
    @Test func redirectsAreNeverFollowed() {
        let from = URL(string: "http://192.168.1.10:32400/identity")!
        #expect(!HomeServerRules.allowsRedirect(from: from, to: URL(string: "https://other.example/x")!))
        #expect(!HomeServerRules.allowsRedirect(from: from, to: URL(string: "http://192.168.1.10:32400/login")!))
    }

    private let sensors = """
    coretemp-isa-0000
    Adapter: ISA adapter
    Package id 0:
      temp1_input: 51.000
      temp1_max: 100.000
    Core 0:
      temp2_input: 49.000
      temp2_max: 100.000
    Core 1:
      temp3_input: 53.000
    acpitz-acpi-0
    Adapter: ACPI interface
    temp1:
      temp1_input: 27.800
      temp1_crit: 119.000
    """

    private let dockerBlock = """
    cosmos-db|mongo:8|restarting|Restarting (1) 53 seconds ago
    files|filebrowser/filebrowser|running|Up 6 days (healthy)
    speed|lscr.io/linuxserver/speedtest-tracker:latest|running|Up 6 days
    web|nginx:1.27|running|Up 2 hours (unhealthy)
    paused-one|alpine|paused|Up 1 hour (Paused)
    old|gcr.io/k8s-minikube/kicbase:v0.0.48|exited|Exited (255) 3 months ago
    odd|alpine|created|Created
    """

    private func output(sensors: String? = nil, docker: String? = nil, df: Bool = true) -> String {
        var s = """
        ##host
        media-box
        ##uptime
        547656.16 1328475.30
        ##loadavg
        1.64 1.74 1.73 5/688 2140765
        ##nproc
        4
        ##meminfo
        MemTotal:       15735148 kB
        MemAvailable:   12701228 kB

        """
        if df {
            s += """
            ##df
            Filesystem         1-blocks         Used   Available Capacity Mounted on
            /dev/sda2      250901458944 183112712192 54969118720      77% /

            """
        }
        if let sensors { s += "##sensors\n\(sensors)\n" }
        if let docker { s += "##docker\n\(docker)\n" }
        return s
    }

    @Test func parsesTheCapturedOutput() throws {
        let r = try #require(HomeServerProbe.parse(output(sensors: sensors, docker: dockerBlock)))
        #expect(r.hostname == "media-box")
        #expect(r.uptimeSeconds == 547656)
        #expect(r.load1 == 1.64)
        #expect(r.cores == 4)
        #expect(r.memoryTotalBytes == 15735148 * 1024)
        #expect(r.memoryAvailableBytes == 12701228 * 1024)
        #expect(r.diskTotalBytes == 250901458944)
        #expect(r.diskUsedBytes == 183112712192)
        #expect(r.temperatureC == 51.0)
        #expect(r.containers.count == 7)
        #expect(r.containers[0].name == "cosmos-db")
        #expect(r.containers[0].image == "mongo:8")
        #expect(r.containers[0].state == .restarting)
        #expect(r.containers[1].state == .running)
        #expect(r.containers[1].health == .healthy)
        #expect(r.containers[2].health == .none)
        #expect(r.containers[3].health == .unhealthy)
        #expect(r.containers[4].state == .paused)
        #expect(r.containers[5].state == .exited)
        #expect(r.containers[5].status == "Exited (255) 3 months ago")
        #expect(r.containers[6].state == .other)
        #expect(r.containers[1].id == "files")
        #expect(abs(r.diskUsedFraction - 0.7298) < 0.001)
        #expect(abs(r.memoryUsedFraction - 0.1929) < 0.001)
    }

    @Test func temperatureFallsBackToTheHottestSensor() throws {
        let s = """
        coretemp-isa-0000
        Core 0:
          temp2_input: 49.000
        Core 1:
          temp3_input: 53.500
        acpitz-acpi-0
        temp1:
          temp1_input: 27.800
        """
        let r = try #require(HomeServerProbe.parse(output(sensors: s)))
        #expect(r.temperatureC == 53.5)
    }

    @Test func temperatureIsNilWithoutSensors() throws {
        #expect(try #require(HomeServerProbe.parse(output())).temperatureC == nil)
        #expect(try #require(HomeServerProbe.parse(output(sensors: ""))).temperatureC == nil)
    }

    @Test func missingDockerSectionGivesNoContainers() throws {
        #expect(try #require(HomeServerProbe.parse(output())).containers.isEmpty)
    }

    @Test func garbageDockerLinesAreIgnored() throws {
        let docker = "Cannot connect to the Docker daemon\na|b|c\nfiles|img|running|Up 1 day\na|b|c|d|e\n"
        let r = try #require(HomeServerProbe.parse(output(docker: docker)))
        #expect(r.containers.map(\.name) == ["files"])
    }

    @Test func unhealthyBeatsHealthy() throws {
        let r = try #require(HomeServerProbe.parse(output(docker: "x|img|running|Up 1 hour (unhealthy)")))
        #expect(r.containers.first?.health == .unhealthy)
    }

    @Test func listsEveryRealDisk() throws {
        let df = """
        Filesystem 1-blocks Used Available Capacity Mounted on
        /dev/sdb1 4000000000000 1000000000000 3000000000000 25% /mnt/data
        /dev/sda2 250901458944 183112712192 54969118720 77% /
        /dev/sda1 536870912 6000000 530000000 2% /boot/efi
        /dev/sda2 250901458944 183112712192 54969118720 77% /var/lib/docker/x
        /dev/sdc1 8000000000000 2000000000000 6000000000000 25% /mnt/My Backup
        """
        let out = output().replacingOccurrences(of: "/dev/sda2      250901458944 183112712192 54969118720      77% /\n", with: df + "\n")
            .replacingOccurrences(of: "Filesystem         1-blocks         Used   Available Capacity Mounted on\n", with: "")
        let r = try #require(HomeServerProbe.parse(out))
        #expect(r.disks.map(\.mount) == ["/", "/mnt/data", "/mnt/My Backup"])
        #expect(r.diskTotalBytes == 250901458944)
    }

    @Test func readsTheExtraDetails() throws {
        let extra = """
        ##os
        PRETTY_NAME="Debian GNU/Linux 12 (bookworm)"
        ##kernel
        6.1.0-18-amd64
        ##cpu
        model name\t: Intel(R) N100
        ##ip
        192.168.1.10 172.17.0.1
        """
        let out = output(sensors: sensors, docker: dockerBlock) + extra + "\n"
            + "##meminfo\nSwapTotal: 1000 kB\nSwapFree: 400 kB\n"
        let d = try #require(HomeServerProbe.parse(out)).details
        #expect(d.osName == "Debian GNU/Linux 12 (bookworm)")
        #expect(d.kernel == "6.1.0-18-amd64")
        #expect(d.cpuModel == "Intel(R) N100")
        #expect(d.load5 == 1.74 && d.load15 == 1.73)
        #expect(d.addresses == ["192.168.1.10", "172.17.0.1"])
        #expect(!d.sensors.isEmpty)
    }

    @Test func missingRequiredSectionIsNil() {
        #expect(HomeServerProbe.parse(output(df: false)) == nil)
    }

    @Test func emptyOrGarbageOutputIsNil() {
        #expect(HomeServerProbe.parse("") == nil)
        #expect(HomeServerProbe.parse("hello\nworld") == nil)
        #expect(HomeServerProbe.parse("##host\n##uptime\nabc\n##df\nx") == nil)
    }

    @Test func fractionsNeverDivideByZero() {
        let r = HomeServerReading(hostname: "h", uptimeSeconds: 0, load1: 0, cores: 1,
                                  memoryTotalBytes: 0, memoryAvailableBytes: 0,
                                  diskTotalBytes: 0, diskUsedBytes: 0,
                                  temperatureC: nil, containers: [])
        #expect(r.memoryUsedFraction == 0)
        #expect(r.diskUsedFraction == 0)
    }

    @Test func scriptIsReadOnly() {
        let s = HomeServerProbe.script
        // The only redirection allowed is silencing errors.
        let stripped = s.replacingOccurrences(of: "2>/dev/null", with: "")
        for bad in ["rm ", ">", "sudo", "restart", "stop", "kill", "docker run"] {
            #expect(!stripped.contains(bad), "script must not contain \(bad)")
        }
        for marker in ["##host", "##os", "##uptime", "##loadavg", "##nproc", "##meminfo", "##df", "##sensors", "##docker"] {
            #expect(s.contains("echo \"\(marker)\""))
        }
    }

    @Test func readsTheDistro() throws {
        let ubuntu = try #require(HomeServerDistro.parse(["PRETTY_NAME=\"Ubuntu 24.04.1 LTS\"", "ID=ubuntu", "ID_LIKE=debian"]))
        #expect(ubuntu.logo == "ubuntu")
        #expect(ubuntu.name == "Ubuntu 24.04.1 LTS")
        #expect(HomeServerDistro.parse(["ID=fedora"])?.logo == "fedora")
        #expect(HomeServerDistro.parse(["ID=rocky", "ID_LIKE=\"rhel centos fedora\""])?.logo == "rockylinux")
        // A derivative nobody listed falls back to its family, then to plain Linux.
        #expect(HomeServerDistro.parse(["ID=zorin", "ID_LIKE=\"ubuntu debian\""])?.logo == "ubuntu")
        #expect(HomeServerDistro.parse(["ID=weirdos"])?.logo == "linux")
        #expect(HomeServerDistro.parse(["NAME=x"]) == nil)
        #expect(HomeServerDistro.parse([]) == nil)
    }

    @Test func distroRidesAlongInTheProbeOutput() throws {
        let out = output().replacingOccurrences(of: "##uptime", with: "##os\nPRETTY_NAME=\"Debian GNU/Linux 12\"\nID=debian\n##uptime")
        #expect(try #require(HomeServerProbe.parse(out)).distro?.logo == "debian")
        #expect(try #require(HomeServerProbe.parse(output())).distro == nil)
    }
}
