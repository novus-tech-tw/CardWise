import Foundation
import Sentry
import Testing
@testable import CardWise

@Suite
struct CrashReportingTests {
    @Test func redactsURLsEmailsAndLongNumbers() {
        let text = "GET https://raw.githubusercontent.com/x/cards.json?id=1234567890 failed for a.b@example.com card 4111111111111111 code 404"
        let redacted = CrashReporting.redact(text)
        #expect(!redacted.contains("githubusercontent"))
        #expect(!redacted.contains("1234567890"))
        #expect(!redacted.contains("4111111111111111"))
        #expect(!redacted.contains("example.com"))
        #expect(redacted.contains("[url]") && redacted.contains("[email]") && redacted.contains("[number]"))
        #expect(redacted.contains("code 404"))
        #expect(CrashReporting.redact(String(repeating: "a", count: 900)).count == 500)
    }

    @Test func scrubRemovesIdentifyingFields() {
        let event = Event(level: .error)
        event.user = User(userId: "installation-id")
        event.breadcrumbs = [Breadcrumb(level: .info, category: "http")]
        event.serverName = "device-name"
        event.extra = ["k": "v"]
        event.message = SentryMessage(formatted: "failed https://example.com/x 12345678")
        event.tags = ["merchant": "Some Store"]
        event.context = ["device": ["model": "iPhone17,1", "battery_level": 50],
                         "app": ["app_version": "1.0.24", "device_app_hash": "abc123", "app_id": "uuid"],
                         "culture": ["locale": "en_US", "timezone": "Asia/Taipei"],
                         "user info": ["merchant": "Some Store"]]
        let exception = Exception(value: "card 1234567 not found", type: "SpendingError")
        let mechanism = Mechanism(type: "signal")
        mechanism.data = ["crash_info_messages": "Fatal error: bad merchant Some Store"]
        exception.mechanism = mechanism
        event.exceptions = [exception]
        let scrubbed = CrashReporting.scrub(event)
        #expect(scrubbed.user == nil)
        #expect(scrubbed.breadcrumbs == nil)
        #expect(scrubbed.serverName == nil)
        #expect(scrubbed.extra == nil)
        #expect(scrubbed.message?.formatted == "failed [url] [number]")
        #expect(scrubbed.exceptions?.first?.value == "card [number] not found")
        #expect(scrubbed.exceptions?.first?.type == "SpendingError")
        #expect(scrubbed.exceptions?.first?.mechanism?.data == nil)
        #expect(scrubbed.exceptions?.first?.mechanism?.type == "signal")
        #expect(scrubbed.tags == nil)
        #expect(scrubbed.context?.keys.sorted() == ["app", "culture", "device"])
        #expect(scrubbed.context?["app"]?.keys.sorted() == ["app_version"])
        #expect(scrubbed.context?["device"]?.keys.sorted() == ["model"])
        #expect(scrubbed.context?["culture"]?.keys.sorted() == ["locale"])
    }

    @Test func optionsDisableEverythingBeyondCrashes() {
        let options = Options()
        CrashReporting.configure(options, dsn: "https://public@example.ingest.sentry.io/1")
        #expect(options.sendDefaultPii == false)
        #expect(options.maxBreadcrumbs == 0)
        #expect(options.enableAutoBreadcrumbTracking == false)
        #expect(options.enableNetworkBreadcrumbs == false)
        #expect(options.enableCaptureFailedRequests == false)
        #expect(options.enableNetworkTracking == false)
        #expect(options.enableAutoPerformanceTracing == false)
        #expect(options.attachScreenshot == false)
        #expect(options.attachViewHierarchy == false)
        #expect(options.enableLogs == false)
        #expect(options.enableAutoSessionTracking == false)
        #expect(options.isTracingEnabled == false)
    }

    @Test func debugBuildsNeverStart() {
        // Tests run a Debug build: even with a DSN and the switch on, nothing starts.
        #expect(!CrashReporting.allowsStart(dsn: "https://public@example.ingest.sentry.io/1", userEnabled: true))
    }

    @Test func everyGateMustAllowStart() {
        let dsn = "https://public@example.ingest.sentry.io/1"
        #expect(CrashReporting.allowsStart(dsn: dsn, isReleaseBuild: true, userEnabled: true))
        #expect(!CrashReporting.allowsStart(dsn: "", isReleaseBuild: true, userEnabled: true))
        #expect(!CrashReporting.allowsStart(dsn: dsn, isReleaseBuild: false, userEnabled: true))
        #expect(!CrashReporting.allowsStart(dsn: dsn, isReleaseBuild: true, userEnabled: false))
    }
}
