import Foundation

/// A single version's user-facing release notes, bundled in the app.
struct ReleaseNote: Identifiable, Equatable {
    let version: String
    let highlights: [String]
    var id: String { version }
}

/// Bundled "What's New" content. Edit `all` each release (newest first).
enum ReleaseNotes {
    static let all: [ReleaseNote] = [
        ReleaseNote(version: "1.0.7", highlights: [
            "CardWise now sends anonymous usage data and crash reports to help us find and fix problems.",
            "Both are on by default. To turn them off, go to Settings → Privacy → Usage analytics and crash reports."
        ]),
        ReleaseNote(version: "1.0.6", highlights: [
            "Shopping Mode keeps your best card on the Lock Screen and in the Dynamic Island while you shop.",
            "Nearby shows the best card for stores around you. Your location is never saved.",
            "New Siri actions: start or end Shopping Mode, unused credits, upcoming deadlines and this quarter's bonus categories."
        ]),
        ReleaseNote(version: "1.0.4", highlights: [
            "Enhanced merchant & category search with natural language keywords and instant suggestions.",
            "Smarter reward engine with automatic fallback for related categories.",
            "Redesigned, searchable 2-column category selector with polished UI.",
            "Fixed reward category matching and updated rotating category database."
        ]),
        ReleaseNote(version: "1.0.3", highlights: [
            "See every card's statement credits and your net annual fee in card detail.",
            "New home summary shows credits you haven't used yet — don't let them expire.",
            "Card reward data refreshed and corrected across the catalog."
        ]),
        ReleaseNote(version: "1.0.2", highlights: [
            "Track statement credit usage, including partial amounts.",
            "Card database now updates itself between App Store releases."
        ]),
        ReleaseNote(version: "1.0.0", highlights: [
            "Welcome to CardWise — find the best card for every purchase.",
            "Add your cards and get instant recommendations by merchant.",
            "Track your spending and the rewards you actually earn."
        ])
    ]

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
