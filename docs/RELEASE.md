# Releasing CardWise

## Automated TestFlight build (GitHub Actions + fastlane)

**Every push to `main`** builds the app and uploads a new build to TestFlight / App Store
Connect (`.github/workflows/ios-release.yml` → `fastlane beta`). The build number
auto-increments; the marketing version comes from `MARKETING_VERSION` in `project.yml`.
Submission for review is a separate, manually triggered workflow (see below); nothing submits on push.

```bash
# normal change: just merge/push to main → CI builds and uploads automatically.

# shipping a new App Store version: bump the version first, then push.
#   edit project.yml → MARKETING_VERSION: "1.0.1"
git commit -am "release: 1.0.1" && git push origin main
```

You can also trigger a build by hand from **Actions → iOS Release (TestFlight) → Run workflow**
(`workflow_dispatch`).

### Submitting for review (Actions → ASC prepare + submit)

1. Wait for the build to finish processing. **Actions → ASC status → Run workflow** is a
   read-only probe that prints recent versions, builds (with `processingState`) and review
   submissions; the build must be `VALID`.
2. **Actions → ASC prepare + submit → Run workflow** (from `main`) with the marketing
   version, the build number and the release notes (use the version's highlights from
   `CardWise/Models/ReleaseNotes.swift`). Leave **submit** unchecked: the run creates the
   App Store version if needed (release type: automatic after approval), sets What's New on
   every language and attaches the build. This is reversible.
3. Check the log, then run it again with **submit** checked. The script refuses a build
   that is not `VALID` or belongs to another version, and refuses any review submission it
   does not recognize. **replace_in_review** withdraws the same version from Waiting for
   Review first, to swap its build.
4. Store listing copy, screenshots and age rating stay in App Store Connect
   (`AppStore/AppStoreMetadata.md`, localized copy in `AppStore/store-listing.json`); the
   workflow only touches What's New.

The scripts live in `Scripts/asc/` (ported from the Orbit app) and are unit-tested in
`Scripts/tests/` by the `python-tests` CI job. Regenerate the dependency lock with
`uv pip compile --universal --python-version 3.12 --generate-hashes requirements-asc.in -o requirements-asc.txt` run inside `Scripts/asc/`.

### One-time setup — GitHub repo secrets

You must create these yourself (they are credentials; they cannot be generated for you).
Add them under **Settings → Secrets and variables → Actions**:

| Secret | What it is | How to get it |
|--------|------------|---------------|
| `ASC_KEY_ID` | App Store Connect API key ID | App Store Connect → Users and Access → Integrations → App Store Connect API → generate a key (Admin/App Manager). Copy the Key ID. |
| `ASC_ISSUER_ID` | API issuer ID | Same page, shown above the keys list. |
| `ASC_KEY_P8_BASE64` | the `.p8` key file, base64 | Download the `.p8` once, then `base64 -i AuthKey_XXXX.p8 \| pbcopy`. |
| `DIST_CERT_P12_BASE64` | Apple Distribution cert + private key | In Xcode/Keychain export your "Apple Distribution" identity as `.p12`, then `base64 -i dist.p12 \| pbcopy`. |
| `DIST_CERT_PASSWORD` | password for the `.p12` | Whatever you set on export (use a non-empty one). |

Notes:
- The App ID (`studio.tmj.cardwise`) + widget (`studio.tmj.cardwise.widget`) and their
  capabilities are already registered.
- Build number is auto-set to `latest TestFlight build + 1`.
- **Signing flow:** both *archive* and *export* sign **manually** against the imported
  Apple Distribution cert (`DIST_CERT_P12_BASE64`) + App Store profiles fetched by `sigh`
  (`update_code_signing_settings(use_automatic_signing: false)` in the `beta` lane; no
  `-allowProvisioningUpdates`). This was changed deliberately: automatic/cloud signing kept
  hitting certificate-cap ("certificate exhaustion") and cloud-signing-permission errors in CI.
  Don't "fix" it back to automatic signing.
- **Runner / Xcode requirement:** the workflow runs on **`macos-26`** and selects Xcode 26.x
  because Xcode 26.3's `altool` cannot generate an App Store Connect JWT. Related: the upload
  step calls **`xcrun altool --upload-app` directly** (with the `.p8` written to a temp dir)
  instead of fastlane's `upload_to_testflight`, which mishandled the API key on that toolchain.
- The API key needs the **App Manager** (or Admin) role, and the Distribution cert in
  `DIST_CERT_P12_BASE64` must belong to Team `K434CK85HW`.

## What's New (release notes)

Edit `CardWise/Models/ReleaseNotes.swift` — prepend a `ReleaseNote` for the new version. It is
shown once automatically after users update, and is reachable any time from Settings → What's New.

## Manual fallback

Archive in Xcode (Product → Archive) with automatic signing, then distribute to App Store Connect.
