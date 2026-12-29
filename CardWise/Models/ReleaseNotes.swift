import Foundation

/// A single version's user-facing release notes, bundled in the app.
struct ReleaseNote: Identifiable, Equatable {
    let version: String
    let highlights: [String]
    var id: String { version }
}

/// Bundled "What's New" content. Edit `all` each release (newest first).
enum ReleaseNotes {
    static var all: [ReleaseNote] {
        [
            ReleaseNote(version: "1.0.8", highlights: [
                String(localized: "CardWise and its widgets now support 14 languages, including right-to-left layouts for Arabic.")
            ]),
            ReleaseNote(version: "1.0.7", highlights: [
                String(localized: "CardWise now sends anonymous usage data and crash reports to help us find and fix problems."),
                String(localized: "Both are on by default. To turn them off, go to Settings → Privacy → Usage analytics and crash reports.")
            ]),
            ReleaseNote(version: "1.0.6", highlights: [
                String(localized: "Shopping Mode keeps your best card on the Lock Screen and in the Dynamic Island while you shop."),
                String(localized: "Nearby shows the best card for stores around you. Your location is never saved."),
                String(localized: "New Siri actions: start or end Shopping Mode, unused credits, upcoming deadlines and this quarter's bonus categories.")
            ]),
            ReleaseNote(version: "1.0.4", highlights: [
                String(localized: "Enhanced merchant & category search with natural language keywords and instant suggestions."),
                String(localized: "Smarter reward engine with automatic fallback for related categories."),
                String(localized: "Redesigned, searchable 2-column category selector with polished UI."),
                String(localized: "Fixed reward category matching and updated rotating category database.")
            ]),
            ReleaseNote(version: "1.0.3", highlights: [
                String(localized: "See every card's statement credits and your net annual fee in card detail."),
                String(localized: "New home summary shows credits you haven't used yet — don't let them expire."),
                String(localized: "Card reward data refreshed and corrected across the catalog.")
            ]),
            ReleaseNote(version: "1.0.2", highlights: [
                String(localized: "Track statement credit usage, including partial amounts."),
                String(localized: "Card database now updates itself between App Store releases.")
            ]),
            ReleaseNote(version: "1.0.0", highlights: [
                String(localized: "Welcome to CardWise — find the best card for every purchase."),
                String(localized: "Add your cards and get instant recommendations by merchant."),
                String(localized: "Track your spending and the rewards you actually earn.")
            ])
        ]
    }

    static func note(for version: String) -> ReleaseNote? {
        all.first { $0.version == version }
    }

    /// The most recent note (used by the Settings "What's New" entry).
    static var latest: ReleaseNote? { all.first }
}

/// Decides which release notes to surface on launch. Pure so it can be unit tested.
enum WhatsNew {
    /// Notes for versions in the half-open-then-closed range `(lastSeen, current]`.
    /// Returns `[]` for fresh installs (empty `lastSeen`) or when the app has not been upgraded.
    static func notesToPresent(lastSeen: String, current: String) -> [ReleaseNote] {
        guard !lastSeen.isEmpty, AppVersion.isNewer(current, than: lastSeen) else { return [] }
        return ReleaseNotes.all.filter {
            AppVersion.isNewer($0.version, than: lastSeen) &&
            AppVersion.compare($0.version, current) != .orderedDescending
        }
    }
}
