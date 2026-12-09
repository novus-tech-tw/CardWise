import Foundation

/// Anonymous product analytics sent to PostHog's capture API.
///
/// Mirrors Orbit's collector: no SDK, no autocapture, no screen recording, no
/// feature flags, no stored identifier. Each process gets a random identity
/// that lives only in memory, so PostHog's unique users are app launches, not
/// people. Only the fixed events and bounded values below can be sent. Wallet
/// data (card names or ids, amounts, merchants, categories, receipts,
/// locations, notes) and error text never are.
///
/// Collection runs only when all of these hold: a project token is compiled in
/// (`AppConfig.postHogProjectToken`), the build is Release and not under
/// XCTest, and the user has not turned off Settings > Usage analytics and
/// crash reports.
enum AnalyticsEvent: Equatable, Sendable {
    enum SpendingSource: String, Sendable { case manual, recommend, receipt }
    enum ScanResult: String, Sendable { case success, failed }

    case appOpened
    case onboardingCompleted
    case cardAdded
    case spendingLogged(source: SpendingSource)
    case receiptScanFinished(result: ScanResult)

    var name: String {
        switch self {
        case .appOpened: "app_opened"
        case .onboardingCompleted: "onboarding_completed"
        case .cardAdded: "card_added"
        case .spendingLogged: "spending_logged"
        case .receiptScanFinished: "receipt_scan_finished"
        }
    }

    /// Event-specific properties. Every value is a fixed string.
    var properties: [String: AnalyticsValue] {
        switch self {
        case .appOpened, .onboardingCompleted, .cardAdded:
            [:]
        case .spendingLogged(let source):
            ["source": .string(source.rawValue)]
        case .receiptScanFinished(let result):
            ["result": .string(result.rawValue)]
        }
    }
}

enum AnalyticsValue: Equatable, Sendable {
    case string(String)
    case bool(Bool)

    var json: Any {
        switch self {
        case .string(let value): value
        case .bool(let value): value
        }
    }
}

/// Sends one event per request. Implemented by URLSession in the app and by a
/// recorder in tests.
protocol AnalyticsTransport: Sendable {
    func send(_ request: URLRequest) async
    func cancelAll() async
}

struct URLSessionAnalyticsTransport: AnalyticsTransport {
    let session: URLSession

    static func make() -> URLSessionAnalyticsTransport {
        let config = URLSessionConfiguration.ephemeral
        config.timeoutIntervalForRequest = 3
        config.timeoutIntervalForResource = 3
        config.httpCookieStorage = nil
        config.httpShouldSetCookies = false
        config.urlCache = nil
        config.waitsForConnectivity = false
        return URLSessionAnalyticsTransport(session: URLSession(configuration: config))
    }

    func send(_ request: URLRequest) async {
        // Failures are dropped: no retries, nothing awaits the result.
        _ = try? await session.data(for: request)
    }

    func cancelAll() async {
        for task in await session.allTasks { task.cancel() }
    }
}

/// Reads whether collection may run. Separated so tests can drive each gate.
struct AnalyticsGate: Sendable {
    var token: String
    var isReleaseBuild: Bool
    var userEnabled: @Sendable () -> Bool

    var allowsCollection: Bool {
        !token.isEmpty && isReleaseBuild && userEnabled()
    }

    /// Release builds outside XCTest. Shared with `CrashReporting`.
    static var isReleaseBuild: Bool {
        #if DEBUG
        false
        #else
        NSClassFromString("XCTestCase") == nil
        #endif
    }
}

actor ProductAnalytics {
    static let enabledKey = "usageAnalyticsEnabled"
    static let sessionIdle: TimeInterval = 30 * 60
    static let sessionMaximum: TimeInterval = 24 * 60 * 60
    static let maxInFlight = 8

    static let shared = ProductAnalytics(
        gate: AnalyticsGate(
            token: AppConfig.postHogProjectToken,
            isReleaseBuild: AnalyticsGate.isReleaseBuild,
            userEnabled: { ProductAnalytics.isUserEnabled() }),
        host: AppConfig.postHogHost,
        transport: URLSessionAnalyticsTransport.make())

    /// The Settings switch. On unless the user turned it off.
    static func isUserEnabled(_ defaults: UserDefaults = .standard) -> Bool {
        defaults.object(forKey: enabledKey) as? Bool ?? true
    }

    /// Fire-and-forget from any caller; never awaited by product code.
    nonisolated static func capture(_ event: AnalyticsEvent) {
        Task { await shared.capture(event) }
    }

    /// Called when the Settings switch changes. Turning it off drops the
    /// identity and cancels requests already in flight.
    nonisolated static func preferenceChanged(enabled: Bool) {
        Task { await shared.preferenceChanged(enabled: enabled) }
    }

    private let gate: AnalyticsGate
    private let host: URL
    private let transport: any AnalyticsTransport
    private let now: @Sendable () -> Date
    private let staticProperties: [String: AnalyticsValue]

    private var distinctID: String?
    private var sessionID: String?
    private var sessionStart = Date.distantPast
    private var lastEvent = Date.distantPast
    private var inFlight = 0

    init(gate: AnalyticsGate, host: URL, transport: any AnalyticsTransport,
         now: @escaping @Sendable () -> Date = { Date() },
         bundle: Bundle = .main) {
        self.gate = gate
        self.host = host
        self.transport = transport
        self.now = now
        self.staticProperties = Self.staticProperties(bundle: bundle)
    }

    func capture(_ event: AnalyticsEvent) async {
        guard gate.allowsCollection else {
            if gate.token.isEmpty == false, !gate.userEnabled() { reset() }
            return
        }
        guard inFlight < Self.maxInFlight else { return }
        guard let request = makeRequest(event) else { return }
        inFlight += 1
        await transport.send(request)
        inFlight -= 1
    }

    func preferenceChanged(enabled: Bool) async {
        guard !enabled else { return }
        reset()
        await transport.cancelAll()
    }

    /// Builds the capture request, rotating the session as needed. Internal
    /// for tests.
    func makeRequest(_ event: AnalyticsEvent) -> URLRequest? {
        let date = now()
        let identity = currentIdentity(at: date)
        var properties = staticProperties
        for (key, value) in event.properties { properties[key] = value }
        var json: [String: Any] = properties.mapValues(\.json)
        json["$session_id"] = identity.session
        // Anonymous events: no person profile is created or updated.
        json["$process_person_profile"] = false
        let body: [String: Any] = [
            "api_key": gate.token,
            "event": event.name,
            "distinct_id": identity.distinct,
            "timestamp": ISO8601DateFormatter().string(from: date),
            "properties": json,
        ]
        guard let data = try? JSONSerialization.data(withJSONObject: body) else { return nil }
        var request = URLRequest(url: host.appendingPathComponent("i/v0/e/"))
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.httpShouldHandleCookies = false
        request.timeoutInterval = 3
        request.httpBody = data
        return request
    }

    private func currentIdentity(at date: Date) -> (distinct: String, session: String) {
        let distinct = distinctID ?? UUID().uuidString.lowercased()
        distinctID = distinct
        let expired = sessionID == nil
            || date.timeIntervalSince(lastEvent) > Self.sessionIdle
            || date.timeIntervalSince(sessionStart) > Self.sessionMaximum
            || date < lastEvent  // the clock moved backwards
        if expired {
            sessionID = Self.uuidV7(at: date)
            sessionStart = date
        }
        lastEvent = date
        return (distinct, sessionID!)
    }

    private func reset() {
        distinctID = nil
        sessionID = nil
        sessionStart = .distantPast
        lastEvent = .distantPast
    }

    private static func staticProperties(bundle: Bundle) -> [String: AnalyticsValue] {
        let info = bundle.infoDictionary ?? [:]
        let os = ProcessInfo.processInfo.operatingSystemVersion
        // TestFlight builds carry a sandbox receipt; keep their events apart.
        let environment = bundle.appStoreReceiptURL?.lastPathComponent == "sandboxReceipt" ? "testflight" : "production"
        return [
            "$lib": .string("cardwise-ios"),
            "$os": .string("iOS"),
            "$os_version": .string("\(os.majorVersion).\(os.minorVersion)"),
            "$device_type": .string("Mobile"),
            "$app_version": .string(info["CFBundleShortVersionString"] as? String ?? "unknown"),
            "$app_build": .string(info["CFBundleVersion"] as? String ?? "unknown"),
            "app_language": .string(bundle.preferredLocalizations.first ?? "unknown"),
            "environment": .string(environment),
        ]
    }

    /// PostHog aggregates sessions only when `$session_id` is a UUIDv7 whose
    /// leading 48 bits are the session's start time in milliseconds.
    static func uuidV7(at date: Date) -> String {
        var bytes = [UInt8](repeating: 0, count: 16)
        for index in 0..<16 { bytes[index] = UInt8.random(in: 0...255) }
        let millis = UInt64(max(0, date.timeIntervalSince1970 * 1000))
        for index in 0..<6 { bytes[index] = UInt8((millis >> (8 * UInt64(5 - index))) & 0xff) }
        bytes[6] = (bytes[6] & 0x0f) | 0x70
        bytes[8] = (bytes[8] & 0x3f) | 0x80
        let hex = bytes.map { String(format: "%02x", $0) }.joined()
        let parts = [hex.prefix(8), hex.dropFirst(8).prefix(4), hex.dropFirst(12).prefix(4),
                     hex.dropFirst(16).prefix(4), hex.dropFirst(20)]
        return parts.joined(separator: "-")
    }
}
