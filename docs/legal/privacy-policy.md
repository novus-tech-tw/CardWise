# CardWise Privacy Policy

_Last Updated: 2026-12-08_

## Introduction

CardWise ("we," "our," or "us") is committed to protecting your privacy. This Privacy Policy explains how we handle your information when you use our mobile application. CardWise is a free app with no backend servers. Your cards, spending records and other personal data never leave your device or your own iCloud account. The only information that leaves your device for us is the anonymous usage analytics and crash reports described below, sent through PostHog and Sentry, which you can turn off.

## Information We Do NOT Collect

CardWise does not collect, transmit, or store any personal data on our servers because we have no servers. Specifically, we do not:

- Collect your name, email address, or account credentials.
- Link to or access your bank accounts or credit card accounts.
- Transmit your spending records, card details, merchants, receipts, location or any other personal data to us or any third party.
- Use advertising networks or tracking technologies, or sell or share data for advertising.

## Information Stored On Your Device

All data you enter into CardWise — including your card names, reward configurations, and spending records — is stored exclusively on your device using Apple's standard local storage. This data is only accessible to you.

CardWise does not collect actual card numbers, CVVs, account passwords, or any sensitive financial credentials. You add card names and reward categories for recommendation purposes only.

## iCloud Sync

If you choose to enable iCloud on your device, your CardWise data may sync across your personal Apple devices through Apple's CloudKit private database. This sync occurs entirely within your own iCloud account and is governed by Apple's iCloud terms and privacy policy. We — the CardWise developer — have no access to your iCloud data at any time.

## Camera and Photo Library

CardWise may request access to your camera or photo library solely to scan receipts using on-device OCR (Apple's Vision framework). Receipt images are processed entirely on your device and are never uploaded, stored beyond the scan session, or shared with anyone.

You can revoke camera or photo access at any time in your device's Settings app.

## Location

If you open Nearby, CardWise asks for your location while the app is in use. The location is used once per search to ask Apple Maps for stores around you, then discarded. It is never saved, synced or sent to us. You can turn location access off at any time in your device's Settings app.

## Card Reward Database

The credit card reward information displayed in CardWise (bonus categories, earn rates, etc.) is bundled directly in the app as reference data. It is not personal information and does not originate from your accounts. Always verify current reward terms directly with your card issuer, as terms can change.

## Usage Analytics and Crash Reports

To find out which features work and where the app fails, CardWise sends two kinds of anonymous diagnostics. Both are on by default and both stop when you turn off **Settings → Privacy → Usage analytics and crash reports**.

- **App events**, sent to PostHog: a fixed list of moments such as the app opening, onboarding finishing, a card being added, a spending entry being saved (with whether it was entered by hand, from a recommendation or from a receipt) and a receipt scan succeeding or failing. Each event carries the app version, iOS version, interface language and whether it came from a TestFlight build.
- **Crash reports**, sent to Sentry: the stack trace of a crash and technical device details such as the device model, iOS version, memory, language and region setting, and app version. Before a report is sent, CardWise removes breadcrumbs, network request details, screenshots, user fields, tags and crash messages, and masks web addresses, email addresses and long numbers in the remaining error text.

App events never contain your wallet data. CardWise does not put which cards you hold, card names, amounts, merchants, categories, notes, receipt images or text, or your location into either kind of diagnostic, and it removes the places in a crash report where such text could end up; a crash report's error description is the only free text left, and it is masked as described. No identifier that persists across launches is sent: app events use a random identifier that lives only in memory and is replaced each time the app starts, and crash reports carry none. We therefore cannot tell which person or device a diagnostic came from, and we cannot look up or delete a particular person's diagnostics. Like any internet request, they reveal your IP address to the receiving service. Development builds send nothing. Turning the switch off stops new diagnostics; a crash report already waiting to be sent may still go out.

PostHog (product analytics) and Sentry (crash reports) receive these diagnostics only while the switch is on. They are not linked to you and are not used for tracking or advertising.

## No Tracking or Advertising

CardWise contains no advertising and does not track you across apps or websites. Apart from the anonymous diagnostics above, we do not use any third-party SDKs that collect information.

## Children's Privacy

CardWise is not directed to children under the age of 13. We do not collect personal information; the anonymous diagnostics described above do not identify anyone.

## Your Rights

Because we do not collect or store your personal data on any server, there is nothing for us to access, correct, export, or delete on your behalf. Anonymous diagnostics carry no identifier, so they cannot be matched to you. All your CardWise data resides on your own device and iCloud account, where you have full control. You can delete your data at any time from within the app (Settings → Clear All Data) or by deleting the app.

## Changes to This Policy

We may update this Privacy Policy from time to time to reflect changes in the app. We will update the "Last Updated" date at the top of this policy when changes are made.

## Contact Us

If you have questions about this Privacy Policy, please contact us at:

Email: richie.liu+cardwise@novustech.tw
