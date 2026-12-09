import Foundation
import Sentry

/// Crash reports through Sentry, limited to what a stack trace needs.
///
/// Off unless a DSN is compiled in (`AppConfig.sentryDSN`), the build is
/// Release and not under XCTest, and Settings > Usage analytics and crash
/// reports is on (the same switch as `ProductAnalytics`). Everything that
/// could carry wallet data or identify a person is disabled or removed before
/// sending: breadcrumbs (UI and network breadcrumbs could carry merchant
/// names, amounts or URLs), performance tracing, failed-request capture,
/// screenshots, view hierarchy, logs, session tracking (which keeps an
/// installation id) and the SDK's default user.
enum CrashReporting {
    /// Starts at launch when allowed. Changing the switch takes effect on the
    /// next launch for starting, immediately for stopping.
    static func startIfAllowed(dsn: String = AppConfig.sentryDSN) {
        guard allowsStart(dsn: dsn) else { return }
        SentrySDK.start { options in
            configure(options, dsn: dsn)
        }
    }

    /// Stops new reports when the switch turns off.
    /// `close()` flushes and can block, so it runs off the main thread.
    static func preferenceChanged(enabled: Bool) {
        guard !enabled else { return }
        Task.detached(priority: .utility) {
            if SentrySDK.isEnabled { SentrySDK.close() }
        }
    }

    static func allowsStart(dsn: String, isReleaseBuild: Bool = AnalyticsGate.isReleaseBuild,
                            userEnabled: Bool = ProductAnalytics.isUserEnabled()) -> Bool {
        isReleaseBuild && !dsn.isEmpty && userEnabled
    }

    static func configure(_ options: Options, dsn: String) {
        options.dsn = dsn
        options.environment = Bundle.main.appStoreReceiptURL?.lastPathComponent == "sandboxReceipt"
            ? "testflight" : "production"
        options.sendDefaultPii = false
        options.maxBreadcrumbs = 0
        options.enableAutoBreadcrumbTracking = false
        options.enableNetworkBreadcrumbs = false
        options.enableCaptureFailedRequests = false
        options.enableNetworkTracking = false
        options.enableAutoPerformanceTracing = false
        options.enableUserInteractionTracing = false
        options.enableFileIOTracing = false
        options.enableCoreDataTracing = false
        options.tracesSampleRate = 0
        options.attachScreenshot = false
        options.attachViewHierarchy = false
        options.enableLogs = false
        options.enableAutoSessionTracking = false
        options.beforeBreadcrumb = { _ in nil }
        options.beforeSend = { event in scrub(event) }
    }

    /// Context keys kept, per section: technical details only. Anything else,
    /// including `device_app_hash` (a per-installation hash), `app_id`, the
    /// time zone and battery state, is removed.
    static let keptContextKeys: [String: Set<String>] = [
        "device": ["family", "model", "model_id", "arch", "simulator", "memory_size", "free_memory",
                   "usable_memory", "processor_count", "orientation", "thermal_state",
                   "screen_width_pixels", "screen_height_pixels"],
        "os": ["name", "version", "build", "kernel_version", "rooted"],
        "app": ["app_name", "app_version", "app_build", "build_type", "app_start_time",
                "in_foreground", "is_active"],
        "culture": ["locale", "is_24_hour_format"],
    ]

    /// Removes identifying fields and free text the SDK copied from an error,
    /// a crash message or exception user info, and redacts what remains.
    static func scrub(_ event: Event) -> Event {
        event.user = nil
        event.breadcrumbs = nil
        event.request = nil
        event.serverName = nil
        event.extra = nil
        event.tags = nil
        event.error = nil
        event.context = event.context.map { sections in
            sections.compactMap { name, values -> (String, [String: Any])? in
                guard let keys = keptContextKeys[name] else { return nil }
                return (name, values.filter { keys.contains($0.key) })
            }.reduce(into: [:]) { $0[$1.0] = $1.1 }
        }
        if let message = event.message {
            event.message = SentryMessage(formatted: redact(message.formatted))
        }
        event.exceptions?.forEach { exception in
            exception.value = exception.value.map(redact)
            // Raw crash_info messages (fatalError/precondition text) land here.
            exception.mechanism?.data = nil
            exception.mechanism?.desc = exception.mechanism?.desc.map(redact)
        }
        event.threads?.forEach { $0.name = $0.name.map(redact) }
        return event
    }

    /// Replaces URLs, email-like text and runs of six or more digits (such as
    /// card or account numbers read from a receipt) in free text.
    static func redact(_ text: String) -> String {
        var result = text
        // Ordered: a URL can contain an @ or a long number.
        let patterns: [(String, String)] = [
            (#"[A-Za-z][A-Za-z0-9+.-]*://\S+"#, "[url]"),
            (#"[^\s@]+@[^\s@]+\.[^\s@]+"#, "[email]"),
            (#"\d{6,}"#, "[number]"),
        ]
        for (pattern, replacement) in patterns {
            result = result.replacingOccurrences(of: pattern, with: replacement, options: .regularExpression)
        }
        return String(result.prefix(500))
    }
}
