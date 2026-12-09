import Foundation
import Testing
@testable import CardWise

private actor RecordingTransport: AnalyticsTransport {
    private(set) var requests: [URLRequest] = []
    private(set) var cancelled = 0
    private var gate: CheckedContinuation<Void, Never>?
    private var holding = false

    func hold() { holding = true }
    func release() { holding = false; gate?.resume(); gate = nil }

    func send(_ request: URLRequest) async {
        requests.append(request)
        if holding { await withCheckedContinuation { gate = $0 } }
    }
    func cancelAll() async { cancelled += 1 }
}

private final class TestClock: @unchecked Sendable {
    var date = Date(timeIntervalSince1970: 1_800_000_000)
}

private final class Switch: @unchecked Sendable {
    var on = true
}

private func makeAnalytics(token: String = "phc_test", release: Bool = true,
                           enabled: Switch = Switch(), clock: TestClock = TestClock(),
                           transport: RecordingTransport) -> ProductAnalytics {
    ProductAnalytics(
        gate: AnalyticsGate(token: token, isReleaseBuild: release, userEnabled: { enabled.on }),
        host: URL(string: "https://us.i.posthog.com")!,
        transport: transport, now: { clock.date })
}

private func body(_ request: URLRequest) throws -> [String: Any] {
    let data = try #require(request.httpBody)
    let object = try JSONSerialization.jsonObject(with: data)
    return try #require(object as? [String: Any])
}

private func properties(_ request: URLRequest) throws -> [String: Any] {
    let json = try body(request)
    return try #require(json["properties"] as? [String: Any])
}

@Suite struct ProductAnalyticsTests {
    @Test func everyGateMustAllowCollection() async {
        for (token, release, enabled) in [("", true, true), ("phc_test", false, true), ("phc_test", true, false)] {
            let transport = RecordingTransport()
            let toggle = Switch(); toggle.on = enabled
            let analytics = makeAnalytics(token: token, release: release, enabled: toggle, transport: transport)
            await analytics.capture(.appOpened)
            #expect(await transport.requests.isEmpty)
        }
        let transport = RecordingTransport()
        await makeAnalytics(transport: transport).capture(.appOpened)
        #expect(await transport.requests.count == 1)
    }

    @Test func requestFollowsTheCaptureContract() async throws {
        let transport = RecordingTransport()
        await makeAnalytics(transport: transport)
            .capture(.spendingLogged(source: .receipt))
        let request = try #require(await transport.requests.first)
        #expect(request.url?.absoluteString == "https://us.i.posthog.com/i/v0/e/")
        #expect(request.httpMethod == "POST")
        #expect(request.value(forHTTPHeaderField: "Content-Type") == "application/json")
        #expect(request.httpShouldHandleCookies == false)
        #expect(request.timeoutInterval == 3)
        let json = try body(request)
        #expect(json["api_key"] as? String == "phc_test")
        #expect(json["event"] as? String == "spending_logged")
        #expect((json["distinct_id"] as? String)?.isEmpty == false)
        #expect(json["timestamp"] as? String == "2027-01-15T08:00:00Z")
        let props = try properties(request)
        #expect(props["source"] as? String == "receipt")
        #expect(props["$process_person_profile"] as? Bool == false)
        #expect(props["$lib"] as? String == "cardwise-ios")
    }

    /// Only the documented keys can leave the device.
    @Test func propertiesAreAnAllowlist() async throws {
        let allowed: Set<String> = ["$lib", "$os", "$os_version", "$device_type", "$app_version", "$app_build",
                                    "app_language", "environment", "$session_id", "$process_person_profile",
                                    "source", "result"]
        let events: [AnalyticsEvent] = [
            .appOpened, .onboardingCompleted, .cardAdded,
            .spendingLogged(source: .manual), .spendingLogged(source: .recommend),
            .spendingLogged(source: .receipt),
            .receiptScanFinished(result: .success), .receiptScanFinished(result: .failed),
        ]
        let transport = RecordingTransport()
        let analytics = makeAnalytics(transport: transport)
        for event in events { await analytics.capture(event) }
        let requests = await transport.requests
        #expect(requests.count == events.count)
        for request in requests {
            let json = try body(request)
            #expect(Set(json.keys) == ["api_key", "event", "distinct_id", "timestamp", "properties"])
            let keys = Set(try properties(request).keys)
            #expect(keys.isSubset(of: allowed))
        }
    }

    @Test func sessionRotatesAfterIdleMaximumAndClockJump() async throws {
        let clock = TestClock()
        let transport = RecordingTransport()
        let analytics = makeAnalytics(clock: clock, transport: transport)
        func session() async throws -> String {
            await analytics.capture(.appOpened)
            let last = try #require(await transport.requests.last)
            let props = try properties(last)
            return try #require(props["$session_id"] as? String)
        }
        let first = try await session()
        clock.date += 60
        #expect(try await session() == first)
        clock.date += ProductAnalytics.sessionIdle + 1
        let afterIdle = try await session()
        #expect(afterIdle != first)
        clock.date -= 5
        let afterJump = try await session()
        #expect(afterJump != afterIdle)
        for _ in 0..<50 { clock.date += 29 * 60; _ = try await session() }
        #expect(try await session() != afterJump)
        let ids = try await transport.requests.map { try body($0)["distinct_id"] as? String }
        #expect(Set(ids).count == 1)
    }

    @Test func sessionIDIsUUIDv7WithItsStartTime() throws {
        let date = Date(timeIntervalSince1970: 1_800_000_000.123)
        let id = ProductAnalytics.uuidV7(at: date)
        #expect(UUID(uuidString: id) != nil)
        let hex = id.replacingOccurrences(of: "-", with: "")
        #expect(UInt64(hex.prefix(12), radix: 16) == 1_800_000_000_123)
        #expect(Array(hex)[12] == "7")
        #expect("89ab".contains(Array(hex)[16]))
    }

    @Test func turningOffDropsIdentityAndCancels() async throws {
        let toggle = Switch()
        let transport = RecordingTransport()
        let analytics = makeAnalytics(enabled: toggle, transport: transport)
        await analytics.capture(.appOpened)
        let first = try #require(await transport.requests.first)
        let before = try body(first)["distinct_id"] as? String
        toggle.on = false
        await analytics.preferenceChanged(enabled: false)
        await analytics.capture(.appOpened)
        #expect(await transport.requests.count == 1)
        #expect(await transport.cancelled == 1)
        toggle.on = true
        await analytics.capture(.appOpened)
        let last = try #require(await transport.requests.last)
        let after = try body(last)["distinct_id"] as? String
        #expect(after != before)
    }

    @Test func dropsEventsBeyondTheInFlightLimit() async {
        let transport = RecordingTransport()
        await transport.hold()
        let analytics = makeAnalytics(transport: transport)
        let tasks = (0..<(ProductAnalytics.maxInFlight + 4)).map { _ in
            Task { await analytics.capture(.appOpened) }
        }
        while await transport.requests.count < ProductAnalytics.maxInFlight { await Task.yield() }
        for _ in 0..<100 { await Task.yield() }
        #expect(await transport.requests.count == ProductAnalytics.maxInFlight)
        await transport.release()
        for task in tasks { task.cancel() }
    }

    @Test func eventNamesAreFixed() {
        #expect([AnalyticsEvent.appOpened, .onboardingCompleted, .cardAdded,
                 .spendingLogged(source: .manual), .receiptScanFinished(result: .failed)].map(\.name)
                == ["app_opened", "onboarding_completed", "card_added", "spending_logged", "receipt_scan_finished"])
    }

    @Test func compiledEndpointsAreTheCardWiseProjects() {
        #expect(AppConfig.postHogProjectToken.hasPrefix("phc_"))
        #expect(AppConfig.postHogHost.absoluteString == "https://us.i.posthog.com")
        #expect(AppConfig.sentryDSN.hasPrefix("https://"))
        #expect(AppConfig.sentryDSN.hasSuffix("/4512569169936384"))
    }

    @Test func preferenceDefaultsToOn() {
        let suite = "cardwise.test.analytics." + UUID().uuidString
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        #expect(ProductAnalytics.isUserEnabled(defaults))
        defaults.set(false, forKey: ProductAnalytics.enabledKey)
        #expect(!ProductAnalytics.isUserEnabled(defaults))
    }
}
