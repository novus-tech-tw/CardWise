import SwiftUI
import UserNotifications

struct SettingsView: View {
    @EnvironmentObject var cardViewModel: CardViewModel
    @EnvironmentObject var spendingViewModel: SpendingViewModel
    @AppStorage("notificationsEnabled") private var notificationsEnabled = true
    @AppStorage("rotatingReminders") private var rotatingReminders = true
    @AppStorage("spendingCapAlerts") private var spendingCapAlerts = true
    @AppStorage("benefitReminders") private var benefitReminders = false
    @AppStorage(ProductAnalytics.enabledKey) private var usageAnalytics = true
    @Environment(\.openURL) private var openURL
    @State private var notificationStatus: UNAuthorizationStatus = .notDetermined
    @State private var showingPrivacyPolicy = false
    @State private var showingTermsOfService = false
    @State private var showingClearDataAlert = false
    @State private var showingWhatsNew = false

    var body: some View {
        NavigationStack {
            List {
                // MARK: About
                Section {
                    HStack {
                        Text("Version")
                            .foregroundStyle(Theme.textPrimary)
                        Spacer()
                        Text(Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0")
                            .foregroundStyle(Theme.textSecondary)
                    }

                    HStack {
                        Text("Cards in Database")
                            .foregroundStyle(Theme.textPrimary)
                        Spacer()
                        Text(verbatim: "\(cardViewModel.allCards.count)")
                            .foregroundStyle(Theme.textSecondary)
                    }

                    Button {
                        showingWhatsNew = true
                    } label: {
                        HStack {
                            Text("What's New")
                                .foregroundStyle(Theme.textPrimary)
                            Spacer()
                            Image(systemName: "chevron.right")
                                .font(.app(.caption))
                                .foregroundStyle(Theme.textSecondary)
                        }
                    }
                } header: {
                    Text("About")
                        .font(.app(.caption))
                        .foregroundStyle(Theme.textSecondary)
                }

                Section("Recommendations") {
                    NavigationLink("Ranking, Point Values & Widgets") { RecommendationSettingsView() }
                    NavigationLink("Saved Merchant Categories") { SavedMerchantCategoriesView() }
                    NavigationLink("Favorites") { FavoritesView() }
                    NavigationLink("Annual Card Value") { AnnualValueView() }
                    NavigationLink("Merchant Offers") { WalletOffersView() }
                    NavigationLink("Siri & Shortcuts") { ShortcutsHelpView() }
                }

                // MARK: Notifications
                Section {
                    Toggle("Enable Notifications", isOn: $notificationsEnabled)
                        .foregroundStyle(Theme.textPrimary)
                        .onChange(of: notificationsEnabled) { _, newValue in
                            if newValue {
                                NotificationService.shared.requestAuthorization { _ in refreshBenefitReminders() }
                            }
                            NotificationService.shared.refreshRotatingReminders(
                                hasRotatingCards: cardViewModel.hasRotatingCards
                            )
                            refreshBenefitReminders()
                        }

                    Toggle("Rotating Category Reminders", isOn: $rotatingReminders)
                        .foregroundStyle(Theme.textPrimary)
                        .disabled(!notificationsEnabled)
                        .onChange(of: rotatingReminders) { _, _ in
                            NotificationService.shared.refreshRotatingReminders(
                                hasRotatingCards: cardViewModel.hasRotatingCards
                            )
                        }

                    Toggle("Benefit Expiry Reminders", isOn: $benefitReminders)
                        .disabled(!notificationsEnabled)
                        .onChange(of: benefitReminders) { _, enabled in
                            refreshBenefitReminders()
                            if enabled { NotificationService.shared.requestAuthorization { _ in refreshBenefitReminders() } }
                        }
                    Text("Reminders 7, 3 and 1 days before unused credits reset. Open CardWise regularly to refresh amounts and upcoming reminders.")
                        .font(.caption)
                        .foregroundStyle(Theme.textSecondary)

                    if notificationsEnabled && notificationStatus == .denied {
                        Button("Enable notifications in iOS Settings") {
                            if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                        }
                        Text("Notifications are blocked by iOS. Allow them in Settings to receive reminders.")
                            .font(.caption).foregroundStyle(Theme.textSecondary)
                    }

                    Toggle("Spending Cap Alerts", isOn: $spendingCapAlerts)
                        .foregroundStyle(Theme.textPrimary)
                        .disabled(!notificationsEnabled)
                } header: {
                    Text("Notifications")
                        .font(.app(.caption))
                        .foregroundStyle(Theme.textSecondary)
                }

                // MARK: Your Data
                Section {
                    HStack {
                        Text("Cards in Wallet")
                            .foregroundStyle(Theme.textPrimary)
                        Spacer()
                        Text(verbatim: "\(cardViewModel.userCards.count)")
                            .foregroundStyle(Theme.textSecondary)
                    }

                    HStack {
                        Text("Spending Records")
                            .foregroundStyle(Theme.textPrimary)
                        Spacer()
                        Text(verbatim: "\(spendingViewModel.spendings.count)")
                            .foregroundStyle(Theme.textSecondary)
                    }

                    HStack {
                        Text("Total Rewards Earned")
                            .foregroundStyle(Theme.textPrimary)
                        Spacer()
                        Text(formatCurrency(spendingViewModel.totalRewardsEarned))
                            .foregroundStyle(Theme.success)
                    }
                } header: {
                    Text("Your Data")
                        .font(.app(.caption))
                        .foregroundStyle(Theme.textSecondary)
                }

                // MARK: Data Management
                Section {
                    Button(role: .destructive) {
                        showingClearDataAlert = true
                    } label: {
                        Text("Clear All Data")
                            .foregroundStyle(Theme.danger)
                    }
                } header: {
                    Text("Data Management")
                        .font(.app(.caption))
                        .foregroundStyle(Theme.textSecondary)
                }

                // MARK: Privacy
                Section {
                    Toggle("Usage analytics and crash reports", isOn: $usageAnalytics)
                        .foregroundStyle(Theme.textPrimary)
                        .accessibilityIdentifier("settings.usageAnalytics")
                        .onChange(of: usageAnalytics) { _, enabled in
                            ProductAnalytics.preferenceChanged(enabled: enabled)
                            CrashReporting.preferenceChanged(enabled: enabled)
                        }
                    Text("Sends anonymous app events, such as opening the app or adding a card, and crash reports. Never your cards, spending, merchants, receipts or location. Not linked to you and not used for ads.")
                        .font(.caption)
                        .foregroundStyle(Theme.textSecondary)
                } header: {
                    Text("Privacy")
                        .font(.app(.caption))
                        .foregroundStyle(Theme.textSecondary)
                }

                // MARK: Support
                Section {
                    if let appReviewURL {
                        Link(destination: appReviewURL) {
                            HStack {
                                settingsRow(icon: "star", label: "Rate on App Store")
                                Spacer()
                                Image(systemName: "arrow.up.right")
                                    .font(.app(.caption))
                                    .foregroundStyle(Theme.textSecondary)
                            }
                        }
                    }

                    Button {
                        showingPrivacyPolicy = true
                    } label: {
                        settingsRow(icon: "hand.raised", label: "Privacy Policy")
                    }

                    Button {
                        showingTermsOfService = true
                    } label: {
                        settingsRow(icon: "doc.text", label: "Terms of Service")
                    }

                    Link(destination: URL(string: "mailto:richie.liu+cardwise@novustech.tw")!) {
                        HStack {
                            settingsRow(icon: "envelope", label: "Contact Support")
                            Spacer()
                            Image(systemName: "arrow.up.right")
                                .font(.app(.caption))
                                .foregroundStyle(Theme.textSecondary)
                        }
                    }
                } header: {
                    Text("Support")
                        .font(.app(.caption))
                        .foregroundStyle(Theme.textSecondary)
                }

                // MARK: Footer branding
                Section {
                    VStack(spacing: 8) {
                        Text(Brand.displayName)
                            .font(.app(.headline, weight: .semibold))
                            .foregroundStyle(Theme.textPrimary)
                        Text("Maximize your credit card rewards")
                            .font(.app(.caption))
                            .foregroundStyle(Theme.textSecondary)
                    }
                    .frame(maxWidth: .infinity)
                    .listRowBackground(Color.clear)
                }
            }
            .scrollContentBackground(.hidden)
            .background(Theme.bg)
            .tint(Theme.accent)
            .navigationTitle("Settings")
            .task { notificationStatus = await NotificationService.shared.checkPermission() }
            .sheet(isPresented: $showingPrivacyPolicy) {
                PrivacyPolicyView()
            }
            .sheet(isPresented: $showingTermsOfService) {
                TermsOfServiceView()
            }
            .sheet(isPresented: $showingWhatsNew) {
                if let latest = ReleaseNotes.latest {
                    WhatsNewView(notes: [latest]) {}
                }
            }
            .alert("Clear All Data", isPresented: $showingClearDataAlert) {
                Button("Cancel", role: .cancel) {}
                Button("Clear", role: .destructive) {
                    cardViewModel.clearAllData()
                    spendingViewModel.clearAllData()
                    RecommendationSettingsStore.shared.reset()
                    QuickAccessStore.shared.reset()
                    MerchantPreferencesStore.shared.reset()
                    RecentPurchaseStore.shared.reset()
                    NotificationService.shared.clearAllNotifications()
                }
            } message: {
                Text("This will delete all your cards, spending records, and preferences. This action cannot be undone.")
            }
        }
    }

    private func refreshBenefitReminders() {
        Task { notificationStatus = await NotificationService.shared.checkPermission() }
        BenefitReminderScheduler.shared.refresh(userCards: cardViewModel.userCards,
                                                catalog: cardViewModel.allCards, usages: cardViewModel.creditUsages)
    }

    // MARK: - Row helper: icon in accentSoft tile + label
    @ViewBuilder
    private func settingsRow(icon: String, label: LocalizedStringKey) -> some View {
        Label {
            Text(label)
                .foregroundStyle(Theme.textPrimary)
        } icon: {
            Image(systemName: icon)
                .foregroundStyle(Theme.accent)
                .frame(width: 28, height: 28)
                .background(Theme.accentSoft())
                .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
    }

    private func formatCurrency(_ value: Double) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        formatter.currencyCode = "USD"
        return formatter.string(from: NSNumber(value: value)) ?? "$0"
    }

    private var appReviewURL: URL? {
        nil
    }
}

#Preview {
    let store = CloudStore.preview()
    return SettingsView()
        .environmentObject(CardViewModel(store: store))
        .environmentObject(SpendingViewModel(store: store))
}
