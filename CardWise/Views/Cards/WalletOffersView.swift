import SwiftUI

struct WalletOffersView: View {
    @EnvironmentObject var cardViewModel: CardViewModel
    var initialDestination: WalletOfferDestination?
    @State private var scope = WalletOfferScope.current
    @State private var walletID: String?
    @State private var search = ""
    @State private var destination: WalletOfferDestination?
    @State private var openedInitialDestination = false

    var body: some View {
        TimelineView(.periodic(from: .now, by: 60)) { timeline in
            let matches = WalletOfferQuery.inventory(userCards: cardViewModel.userCards, catalog: cardViewModel.allCards,
                                                      scope: scope, walletID: walletID, now: timeline.date)
            let query = search.trimmingCharacters(in: .whitespacesAndNewlines)
            let visible = matches.filter { match in
                query.isEmpty || [match.offer.merchant, match.offer.title, match.cardName].contains { $0.localizedStandardContains(query) }
            }
            List {
                Section {
                    Picker("Status", selection: $scope) {
                        ForEach(WalletOfferScope.allCases) { Text($0.localizedTitle).tag($0) }
                    }
                    .accessibilityIdentifier("offer-status-filter")
                    Picker("Card", selection: $walletID) {
                        Text("All cards").tag(String?.none)
                        ForEach(cardViewModel.sortedUserCards) { wallet in
                            Text(cardName(wallet)).tag(Optional(wallet.id))
                        }
                    }
                    .accessibilityIdentifier("offer-card-filter")
                }
                Section {
                    if visible.isEmpty {
                        Text(query.isEmpty ? scope.emptyMessage : String(localized: "No offers match your search."))
                            .foregroundStyle(.secondary)
                    }
                    ForEach(visible) { match in
                        Button { destination = match.destination } label: {
                            VStack(alignment: .leading, spacing: 4) {
                                MerchantOfferRow(offer: match.offer)
                                Text(match.cardName).font(.caption).foregroundStyle(.secondary)
                            }.frame(maxWidth: .infinity, alignment: .leading)
                        }.tint(Theme.textPrimary)
                            .accessibilityIdentifier(match.id)
                    }
                } header: {
                    Text(scope.countHeader(visible.count))
                } footer: {
                    Text("Current offers exclude used, expired and archived entries. Activation and savings are confirmed by you; check issuer terms before purchasing.")
                }
                Section("Manage Offers by Card") {
                    if cardViewModel.userCards.isEmpty { Text("Add a card before entering an offer.") }
                    ForEach(cardViewModel.sortedUserCards) { wallet in
                        NavigationLink(cardName(wallet)) { MerchantOffersView(userCard: wallet) }
                    }
                }
            }
        }
        .navigationTitle("Your Offers")
        .searchable(text: $search, placement: .navigationBarDrawer(displayMode: .always), prompt: "Merchant, offer or card")
        .onChange(of: cardViewModel.userCards.map(\.id)) { _, ids in
            if let walletID, !ids.contains(walletID) { self.walletID = nil }
        }
        .onAppear {
            if !openedInitialDestination, let initialDestination {
                openedInitialDestination = true
                destination = initialDestination
            }
        }
        .navigationDestination(item: $destination) { target in
            if let wallet = cardViewModel.userCards.first(where: { $0.id == target.walletID }),
               (wallet.merchantOffers ?? []).contains(where: { $0.id == target.offerID }) {
                MerchantOffersView(userCard: wallet, initialOfferID: target.offerID)
            } else {
                ContentUnavailableView("Offer Unavailable", systemImage: "tag",
                                       description: Text("This offer or card is no longer in your wallet."))
            }
        }
    }

    private func cardName(_ wallet: UserCard) -> String {
        wallet.nickname ?? cardViewModel.getCard(for: wallet)?.name ?? String(localized: "Saved card")
    }
}

// Whole phrases per status (raw values stay as identifiers) so translations do not
// have to assemble a sentence from an English adjective.
private extension WalletOfferScope {
    var localizedTitle: String {
        switch self {
        case .current: return String(localized: "Current", comment: "Offer status filter: offers that can still be used")
        case .used: return String(localized: "Used", comment: "Offer status filter: offers already redeemed")
        case .expired: return String(localized: "Expired", comment: "Offer status filter")
        case .archived: return String(localized: "Archived", comment: "Offer status filter")
        }
    }

    var emptyMessage: String {
        switch self {
        case .current: return String(localized: "No current offers for these cards.")
        case .used: return String(localized: "No used offers for these cards.")
        case .expired: return String(localized: "No expired offers for these cards.")
        case .archived: return String(localized: "No archived offers for these cards.")
        }
    }

    func countHeader(_ count: Int) -> String {
        switch self {
        case .current: return count == 1 ? String(localized: "1 current offer") : String(localized: "\(count) current offers")
        case .used: return count == 1 ? String(localized: "1 used offer") : String(localized: "\(count) used offers")
        case .expired: return count == 1 ? String(localized: "1 expired offer") : String(localized: "\(count) expired offers")
        case .archived: return count == 1 ? String(localized: "1 archived offer") : String(localized: "\(count) archived offers")
        }
    }
}
