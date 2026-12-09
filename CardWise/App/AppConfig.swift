import Foundation

/// Compiled-in endpoints for anonymous diagnostics. Both values are public and
/// write-only by design: they ship in the app bundle and cannot read data.
enum AppConfig {
    /// PostHog project token (`phc_...`). Empty turns product analytics off
    /// (see `ProductAnalytics`).
    /// Project "cardwise" (id 802412) in the PostHog US organization "Novus Tech".
    /// The trailing marker exempts this one line from the gitleaks scan, whose
    /// generic rule cannot tell a public client token from a secret.
    static let postHogProjectToken = "phc_qgJXvhUYkJJnaYFqBKoRJVH3Afr76WWnze5Arfq8CCNL" // gitleaks:allow
    static let postHogHost = URL(string: "https://us.i.posthog.com")!

    /// Sentry DSN for crash reports. Public by design, like the token above.
    /// Empty turns crash reporting off (see `CrashReporting`).
    /// Project `cardwise` in the Sentry organization `novus-iy`.
    static let sentryDSN = "https://72cd475df77a4a2d8ea6ce36bb11de91@o4512049557340160.ingest.us.sentry.io/4512569169936384" // gitleaks:allow
}
