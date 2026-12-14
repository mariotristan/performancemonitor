import Testing
@testable import PerformanceAppCore

@Suite("Wi-Fi name")
struct WiFiNameTests {
    @Test func aNameIsShownWhenMacOSGivesOne() {
        for auth in [LocationAuthorization.authorized, .notDetermined, .denied] {
            #expect(WiFiName.state(onWiFi: true, ssid: "HomeNet", authorization: auth) == .name("HomeNet"))
        }
    }

    @Test func notOnWiFiShowsNothing() {
        #expect(WiFiName.state(onWiFi: false, ssid: nil, authorization: .notDetermined) == .notOnWiFi)
        #expect(WiFiName.state(onWiFi: false, ssid: "Old", authorization: .authorized) == .notOnWiFi)
    }

    @Test func noNameAndNeverAskedOffersToAsk() {
        #expect(WiFiName.state(onWiFi: true, ssid: nil, authorization: .notDetermined) == .canRequest)
        #expect(WiFiName.state(onWiFi: true, ssid: "", authorization: .notDetermined) == .canRequest)
    }

    @Test func noNameAndRefusedPointsToSystemSettings() {
        #expect(WiFiName.state(onWiFi: true, ssid: nil, authorization: .denied) == .blocked)
    }

    @Test func allowedButNoNameIsJustUnknown() {
        // A hidden network, or a name macOS has not provided yet: do not nag.
        #expect(WiFiName.state(onWiFi: true, ssid: nil, authorization: .authorized) == .unknown)
    }

    @Test func aBlankNameIsNotAName() {
        #expect(WiFiName.state(onWiFi: true, ssid: "  ", authorization: .authorized) == .unknown)
    }
}
