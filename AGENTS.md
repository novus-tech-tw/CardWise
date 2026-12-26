# AGENTS.md

This file provides shared guidance to AI coding agents working in this repository.

## Project Overview

CardWise is an iOS app that helps users maximize credit card rewards by recommending the best card for each purchase. Features include:
- Credit card reward tracking (fixed, rotating, selectable categories)
- Smart card recommendations based on merchant/category
- Spending tracking and analytics
- Support for US credit card issuers

The app is **free and local-first** — no accounts, no CardWise-operated backend. User data
lives on-device via SwiftData and syncs across the user's own devices through CloudKit
(private database, with a local-only fallback when iCloud is unavailable). Note: sync in
TestFlight/App Store builds requires the CloudKit schema to be deployed to Production in
the CloudKit Console. The app makes three kinds of read-only network calls of its own: a card-catalog
refresh from GitHub raw (`RemoteCatalogService`), an App Store version check against
`itunes.apple.com` (`AppUpdateChecker`), and card-art image downloads from the issuer URLs in
`cards.json` (`CardImageLoader` in `Utils/Extensions.swift`). The opt-in Nearby screen additionally
asks Apple Maps (`MKLocalPointsOfInterestRequest`) for places around a one-shot, when-in-use location; the
location is never stored or sent anywhere else. Live Activities are started locally with no
push token. Release builds also send anonymous usage analytics (PostHog) and crash reports
(Sentry); see "Analytics and crash reports" below. The credit-card reward database ships bundled with
the app (`CardWise/Resources/cards.json`) and is refreshed weekly by the `Scripts/` pipeline.

## Tech Stack

- **Platform**: iOS 17+ (iPhone only)
- **UI Framework**: SwiftUI
- **Architecture**: MVVM
- **Persistence**: SwiftData + CloudKit (private database) via `CloudStore`, local fallback
- **Project generation**: XcodeGen (`project.yml` is the source of truth)
- **Language**: Swift 5.9
- **Dependencies**: one SPM package, `sentry-cocoa` (pinned exact in `project.yml`, app
  target only). No Firebase/Plaid/StoreKit; PostHog is called over HTTP without an SDK.

## Build and Development

The Xcode project is generated from `project.yml` with [XcodeGen](https://github.com/yonaskolb/XcodeGen):

```bash
brew install xcodegen   # once
xcodegen generate       # regenerate CardWise.xcodeproj after editing project.yml
open CardWise.xcodeproj
```

Run tests from the command line:

```bash
xcodebuild test -project CardWise.xcodeproj -scheme CardWise \
  -destination 'platform=iOS Simulator,name=iPhone 17' CODE_SIGNING_ALLOWED=NO
```

Edit build settings, bundle ids, entitlements and the marketing version in `project.yml`,
**not** in the generated `.xcodeproj`.

## Architecture

```
CardWise/
├── App/                    # App entry point (CardWiseApp.swift), AppConfig,
│                           # ProductAnalytics (PostHog), CrashReporting (Sentry)
├── DesignSystem/           # Shared colors, typography, components
├── Models/                 # Data models
│   ├── CreditCard.swift    # Card, rewards, rotating/selectable configs
│   ├── Spending.swift      # Transaction records
│   ├── SpendingCategory.swift
│   └── Merchant.swift      # Merchant → category mapping
├── Views/                  # SwiftUI views (MVVM View layer)
│   ├── Home/ Cards/ Spending/ Recommend/ Settings/
├── ViewModels/             # State management (CardViewModel, SpendingViewModel)
├── Services/               # Business logic
│   ├── CloudStore.swift        # SwiftData + CloudKit persistence
│   ├── CardCatalog.swift       # Card catalog: cache-first load of cards.json with bundled fallback
│   ├── RemoteCatalogService.swift # Fetches updated cards.json from GitHub raw, validates + caches
│   ├── RecommendationEngine.swift
│   ├── ShoppingActivityController.swift # "Shopping mode" Live Activity (local, no push)
│   ├── NearbyPlaces.swift      # One-shot location + Apple Maps POI search → category
│   ├── SpendingCapTracker.swift    # Per-period category-cap accounting
│   ├── OCRService.swift        # Receipt scanning (Vision)
│   ├── NotificationService.swift
│   ├── AppUpdateChecker.swift  # In-app "update available" nudge (itunes.apple.com lookup)
│   ├── WidgetDataManager.swift # Shares data with the widget via app group
│   ├── SearchHistoryManager.swift  # Recent merchant searches (Keychain-backed)
│   └── KeychainHelper.swift        # Keychain wrapper (WhenUnlockedThisDeviceOnly)
├── Resources/
│   └── cards.json          # Bundled read-only reward database
└── Utils/
    └── Extensions.swift    # Color hex, Date helpers

Shared/                     # Compiled into app + widget: WidgetPayload, Live Activity attributes/intent
CardWiseWidget/             # Home-screen widget + shopping-mode Live Activity (app-extension)
CardWiseTests/              # Unit tests
Scripts/                    # cards.json update pipeline (validator, diff classifier,
                            # pre-push hook, weekly `claude -p` orchestrator + launchd job)
                            # plus one-off asset generators — see Scripts/README.md
fastlane/                   # Release automation (Fastfile → `beta` lane)
```

## Key Components

### RecommendationEngine
Calculates best card for a category considering:
- Fixed category bonuses
- Rotating quarterly categories (activation status)
- User-selectable categories
- Spending caps

### Credit Card Types
- **Fixed categories**: Always earn bonus (e.g., Amex Gold 4x dining)
- **Rotating categories**: Quarterly bonuses requiring activation (e.g., Chase Freedom Flex)
- **Selectable categories**: User-chosen bonus category (e.g., BoA Customized Cash)

## Data Flow

1. User selects category or enters merchant name
2. `MerchantDatabase` maps merchant → category
3. `RecommendationEngine` evaluates all user cards
4. Results sorted by estimated reward value

## Analytics and crash reports

Modelled on Orbit's design. Keep the data minimal; do not widen it without updating the
privacy policy, `PrivacyInfo.xcprivacy` and the App Store privacy answers together.

- **`App/ProductAnalytics.swift`** posts to PostHog's capture API (`/i/v0/e/`) directly: no
  SDK, autocapture, screen recording, feature flags or stored identifier. `distinct_id` is a
  random in-memory UUID per process; `$session_id` is a UUIDv7 rotated after 30 idle minutes,
  24 hours or a backwards clock; `$process_person_profile` is false. Events are a fixed
  enum: `app_opened`, `onboarding_completed`, `card_added`, `spending_logged` (`source`:
  manual/recommend/receipt), `receipt_scan_finished` (`result`: success/failed), plus
  app/OS version, language and `environment` (production/testflight). Never send card ids or
  names, amounts, merchants, categories, notes, receipt text, location or error text.
  `CardWiseTests/ProductAnalyticsTests.swift` pins the property allowlist.
- **`App/CrashReporting.swift`** starts sentry-cocoa with PII, breadcrumbs, tracing, network
  capture, screenshots, view hierarchy, logs and session tracking off; `beforeSend` drops
  user/request/extra/tags/mechanism data, keeps only allowlisted context keys and masks URLs,
  emails and 6+ digit runs. `CardWiseTests/CrashReportingTests.swift` pins this.
- **Gates**: both run only when the token/DSN in `App/AppConfig.swift` is non-empty, the
  build is Release and not under XCTest, and **Settings → Privacy → Usage analytics and
  crash reports** (`usageAnalyticsEnabled`, default on) is on. Debug and simulator test
  runs send nothing. The token and DSN are public, write-only values.
- App Store privacy label: Product Interaction (Analytics), Crash Data (App Functionality),
  Other Diagnostic Data (Analytics, App Functionality); all not linked, not tracking.

## Localization

The app, its widget and the store listing ship in 14 languages: English (source), zh-Hant,
zh-Hans, ja, ko, es, id, ms, vi, th, ru, kk, uz (Latin) and ar (right to left).

- Every user-visible string must be localizable. A literal passed straight to SwiftUI
  (`Text("…")`, `Button("…")`) or to App Intents already is; a literal that becomes a `String`
  must be written as `String(localized: "…")`. Use `Text(verbatim:)` for text with nothing to
  translate. Never display an enum `rawValue`.
- Stay in English by design: card, issuer and merchant names and everything else in
  `cards.json` / `MockData.swift`, the merchant-brand categories, and the body of the in-app
  privacy policy and terms (`LegalView.swift`).
- After changing text run `Scripts/sync_strings.sh`, then add the missing translations
  (`Scripts/README.md`, "Localization"). CI fails when a string is missing in any language.
- There are no plural variants: word counted strings so they read correctly for any number.
- Store listing copy per App Store locale lives in `AppStore/store-listing.json`.

## Public repository: keep internal notes local

This repository is public. Do not commit internal decision records, research, review
ledgers, competitor analysis, implementation logs or planning/spec notes. Keep them in
the local checkout under `docs/research/`, `docs/implementation/` or `docs/superpowers/`
(all git-ignored) or outside the repository. Put durable rules here instead.

## CI / Release

- **`.github/workflows/ci.yml`** — builds and runs tests + SwiftLint on every PR and on
  pushes to non-main branches.
- **`.github/workflows/ios-release.yml`** — on every push to `main`, builds a signed
  App Store archive and uploads a new build to TestFlight / App Store Connect (build number
  auto-increments; marketing version comes from `project.yml`). **Submission for review stays
  manual** in App Store Connect. See `docs/RELEASE.md` for secrets and the signing flow.
