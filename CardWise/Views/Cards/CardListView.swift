import SwiftUI

struct CardListView: View {
    @EnvironmentObject var cardViewModel: CardViewModel
    @State private var showingAddCard = false
    @State private var selectedCard: UserCard?

    var body: some View {
        NavigationStack {
            Group {
                if cardViewModel.userCards.isEmpty {
                    // Empty state
                    VStack {
                        Spacer()
                        AppEmptyState(
                            icon: "creditcard",
                            title: String(localized: "No Cards Yet"),
                            message: String(localized: "Add your credit cards to get started and find the best card for every purchase.")
                        )
                        Button("Add Your First Card") {
                            attemptAddCard()
                        }
                        .buttonStyle(PrimaryButtonStyle())
                        .padding(.horizontal, 32)
                        Spacer()
                    }
                    .screenBackground()
                } else {
                    ScrollView {
                        VStack(spacing: 12) {
                            ForEach(cardViewModel.sortedUserCards) { userCard in
                                if let card = cardViewModel.getCard(for: userCard) {
                                    CardRow(userCard: userCard, card: card,
                                            openCard: { selectedCard = userCard },
                                            togglePin: { cardViewModel.togglePin(for: userCard) })
                                        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
                                            Button(role: .destructive) {
                                                if let index = cardViewModel.userCards.firstIndex(where: { $0.id == userCard.id }) {
                                                    deleteCards(at: IndexSet(integer: index))
                                                }
                                            } label: {
                                                Label("Delete", systemImage: "trash")
                                            }
                                        }
                                }
                            }
                        }
                        .padding()
                    }
                    .screenBackground()
                }
            }
            .navigationTitle("My Cards")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        attemptAddCard()
                    } label: {
                        Image(systemName: "plus")
                            .foregroundStyle(Theme.accent)
                    }
                }
            }
            .sheet(isPresented: $showingAddCard) {
                AddCardView()
            }
            .sheet(item: $selectedCard) { userCard in
                if let card = cardViewModel.getCard(for: userCard) {
                    CardDetailView(userCard: userCard, card: card)
                }
            }
        }
    }

    private func attemptAddCard() {
        showingAddCard = true
    }

    private func deleteCards(at offsets: IndexSet) {
        for index in offsets {
            cardViewModel.removeCard(cardViewModel.userCards[index])
        }
    }
}

struct CardRow: View {
    let userCard: UserCard
    let card: CreditCard
    let openCard: () -> Void
    let togglePin: () -> Void

    var body: some View {
        HStack(spacing: 8) {
            Button(action: openCard) {
                HStack(spacing: 12) {
                    // Card visual
                    CardImageView(
                        imageURL: card.imageURL,
                        fallbackColor: card.imageColor,
                        width: 60,
                        height: 40,
                        cornerRadius: 8
                    )

                    VStack(alignment: .leading, spacing: 4) {
                        Text(userCard.nickname ?? card.name)
                            .font(.app(.headline, weight: .semibold))
                            .foregroundStyle(Theme.textPrimary)
                            .multilineTextAlignment(.leading)
                            .lineLimit(2)
                        Text(card.issuer)
                            .font(.app(.caption))
                            .foregroundStyle(Theme.textSecondary)

                        // Show key benefits
                        HStack(spacing: 6) {
                            if !card.categoryRewards.isEmpty {
                                let topReward = card.categoryRewards.max(by: { $0.multiplier < $1.multiplier })
                                if let reward = topReward {
                                    HStack(spacing: 4) {
                                        Text(reward.displayMultiplier)
                                            .font(.app(.caption2))
                                            .fontWeight(.semibold)
                                            .foregroundStyle(Theme.success)
                                        Text(reward.category.displayName)
                                            .font(.app(.caption2))
                                            .foregroundStyle(Theme.success)
                                    }
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(Theme.success.opacity(0.12))
                                    .clipShape(Capsule())
                                }
                            }

                            if card.rotatingCategories != nil {
                                Text("Rotating")
                                    .font(.app(.caption2))
                                    .foregroundStyle(Theme.warning)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(Theme.warning.opacity(0.12))
                                    .clipShape(Capsule())
                            }

                            if card.selectableConfig != nil {
                                Text("Selectable")
                                    .font(.app(.caption2))
                                    .foregroundStyle(Theme.accent)
                                    .padding(.horizontal, 8)
                                    .padding(.vertical, 3)
                                    .background(Theme.accentSoft())
                                    .clipShape(Capsule())
                            }
                        }
                    }

                    Spacer()

                }
                .contentShape(Rectangle())
            }.buttonStyle(.plain)
            Button(action: togglePin) {
                Image(systemName: userCard.isPinned == true ? "pin.fill" : "pin")
                    .foregroundStyle(Theme.accent)
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel(userCard.isPinned == true ? "Unpin \(card.name)" : "Pin \(card.name)")
            .accessibilityAddTraits(userCard.isPinned == true ? [.isSelected] : [])
        }
        .padding(.vertical, 8)
        .sectionCard()
    }
}

struct AddCardView: View {
    @Environment(\.dismiss) var dismiss
    @EnvironmentObject var cardViewModel: CardViewModel
    @State private var searchText = ""
    @State private var nickname = ""
    @State private var creditLimitText = ""
    @State private var selectedCard: CreditCard?

    var filteredCards: [CreditCard] {
        let available = cardViewModel.availableCardsToAdd
        if searchText.isEmpty {
            return available
        }

        // Common issuer abbreviations
        let issuerAliases: [String: [String]] = [
            "American Express": ["amex", "ae"],
            "Bank of America": ["bofa", "boa"],
            "Capital One": ["cap1", "c1"],
            "Wells Fargo": ["wf"],
            "US Bank": ["usb"]
        ]

        // Common card name abbreviations
        let cardAliases: [String: [String]] = [
            // Chase
            "Chase Freedom Flex": ["cff", "freedom flex"],
            "Chase Freedom Unlimited": ["cfu", "freedom unlimited"],
            "Chase Freedom Rise": ["cfr", "freedom rise"],
            "Chase Sapphire Preferred": ["csp", "sapphire preferred"],
            "Chase Sapphire Reserve": ["csr", "sapphire reserve"],
            "Ink Business Preferred": ["cip", "ink preferred"],
            "Ink Business Unlimited": ["ciu", "ink unlimited"],
            "Ink Business Cash": ["cic", "ink cash"],
            // Amex
            "American Express Gold Card": ["amex gold", "gold card"],
            "American Express Platinum Card": ["amex platinum", "amex plat", "platinum card"],
            "Blue Cash Preferred": ["bcp"],
            "Blue Cash Everyday": ["bce"],
            "American Express Green Card": ["amex green", "green card"],
            // Citi
            "Citi Double Cash": ["cdc", "double cash"],
            "Citi Custom Cash": ["ccc", "custom cash"],
            "Citi Premier": ["citi premier"],
            // Capital One
            "Capital One Venture X": ["venture x", "vx"],
            "Capital One Venture": ["venture"],
            "Capital One Savor": ["savor"],
            "Capital One SavorOne": ["savorone"],
            // Discover
            "Discover it Cash Back": ["discover it", "dit"],
            // Wells Fargo
            "Wells Fargo Active Cash": ["wf active cash", "active cash"],
            "Wells Fargo Autograph": ["wf autograph", "autograph"],
            // US Bank
            "US Bank Altitude Go": ["altitude go"],
            "US Bank Altitude Reserve": ["altitude reserve", "uar"],
            "US Bank Cash+": ["cash plus", "cash+"]
        ]

        return available.filter { card in
            let searchLower = searchText.lowercased().trimmingCharacters(in: .whitespaces)

            // Check name and issuer
            if card.name.localizedCaseInsensitiveContains(searchText) ||
               card.issuer.localizedCaseInsensitiveContains(searchText) {
                return true
            }

            // Check issuer aliases
            if let aliases = issuerAliases[card.issuer] {
                for alias in aliases where searchLower.contains(alias) {
                    return true
                }
            }

            // Check card name aliases
            if let aliases = cardAliases[card.name] {
                for alias in aliases where searchLower == alias || searchLower.contains(alias) {
                    return true
                }
            }

            // Check reward categories (e.g. dining, travel, groceries, amazon)
            if card.categoryRewards.contains(where: {
                $0.category.displayName.localizedCaseInsensitiveContains(searchLower) ||
                $0.category.rawValue.localizedCaseInsensitiveContains(searchLower)
            }) {
                return true
            }

            // Check rotating categories
            if let rotating = card.rotatingCategories {
                for rot in rotating where rot.categories.contains(where: {
                    $0.displayName.localizedCaseInsensitiveContains(searchLower) ||
                    $0.rawValue.localizedCaseInsensitiveContains(searchLower)
                }) {
                    return true
                }
            }

            // Check selectable categories
            if let selectable = card.selectableConfig {
                if selectable.availableCategories.contains(where: {
                    $0.displayName.localizedCaseInsensitiveContains(searchLower) ||
                    $0.rawValue.localizedCaseInsensitiveContains(searchLower)
                }) {
                    return true
                }
            }

            // Check reward type ("cashback", "points", "miles")
            if card.rewardType.displayName.localizedCaseInsensitiveContains(searchLower) ||
               card.rewardType.rawValue.localizedCaseInsensitiveContains(searchLower) {
                return true
            }

            return false
        }
    }

    var creditLimit: Double? {
        Double(creditLimitText)
    }

    var body: some View {
        NavigationStack {
            VStack {
                if selectedCard == nil {
                    // Card selection
                    List(filteredCards) { card in
                        Button {
                            selectedCard = card
                        } label: {
                            CardSelectionRow(card: card)
                        }
                        .buttonStyle(.plain)
                    }
                    .searchable(text: $searchText, prompt: "Search cards")
                } else if let card = selectedCard {
                    // Card settings input
                    Form {
                        Section {
                            CardSelectionRow(card: card)
                        }

                        Section("Nickname (Optional)") {
                            TextField("e.g., Travel Card", text: $nickname)
                        }

                        Section {
                            HStack {
                                Text(verbatim: "$")
                                TextField("Credit Limit", text: $creditLimitText)
                                    .keyboardType(.numberPad)
                            }
                        } header: {
                            Text("Credit Limit (Optional)")
                        } footer: {
                            Text("Enter your credit limit to track utilization on the dashboard")
                        }

                        Section {
                            Button("Add Card") {
                                cardViewModel.addCard(
                                    card,
                                    nickname: nickname.isEmpty ? nil : nickname,
                                    creditLimit: creditLimit
                                )
                                dismiss()
                            }
                            .frame(maxWidth: .infinity)
                        }
                    }
                }
            }
            .navigationTitle(selectedCard == nil ? "Add Card" : "Card Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if selectedCard != nil {
                        Button("Back") {
                            selectedCard = nil
                            nickname = ""
                            creditLimitText = ""
                        }
                    }
                }
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Cancel") { dismiss() }
                }
            }
        }
    }
}

struct CardSelectionRow: View {
    let card: CreditCard

    var body: some View {
        HStack(spacing: 12) {
            CardImageView(
                imageURL: card.imageURL,
                fallbackColor: card.imageColor,
                width: 50,
                height: 32,
                cornerRadius: 6
            )

            VStack(alignment: .leading, spacing: 2) {
                Text(card.name)
                    .font(.app(.subheadline, weight: .medium))
                    .foregroundStyle(Theme.textPrimary)
                Text(verbatim: "\(card.issuer) | \(card.annualFee == 0 ? String(localized: "No AF", comment: "Short for: no annual fee") : String(localized: "$\(Int(card.annualFee)) AF", comment: "Short for: annual fee of this many dollars"))")
                    .font(.app(.caption))
                    .foregroundStyle(Theme.textSecondary)
            }

            Spacer()

            Text(card.displayBaseReward)
                .font(.app(.caption))
                .foregroundStyle(Theme.textSecondary)
        }
    }
}

struct CardDetailView: View {
    @EnvironmentObject var spendingViewModel: SpendingViewModel
    @Environment(\.dismiss) var dismiss
    @EnvironmentObject var cardViewModel: CardViewModel
    let userCard: UserCard
    let card: CreditCard
    @State private var nickname: String = ""
    @State private var creditLimitText: String = ""
    @State private var currentBalanceText: String = ""
    @State private var selectedCategories: Set<SpendingCategory> = []

    var body: some View {
        NavigationStack {
            Form {
                // Card Info
                Section {
                    HStack {
                        CardImageView(
                            imageURL: card.imageURL,
                            fallbackColor: card.imageColor,
                            width: 100,
                            height: 64,
                            cornerRadius: 12
                        )

                        VStack(alignment: .leading) {
                            Text(card.name)
                                .font(.app(.headline, weight: .semibold))
                                .foregroundStyle(Theme.textPrimary)
                            Text("$\(Int(card.annualFee)) annual fee")
                                .font(.app(.caption))
                                .foregroundStyle(Theme.textSecondary)
                            if card.credits?.isEmpty == false {
                                let net = card.netAnnualFee
                                let netText = net < 0
                                    ? String(localized: "potential credits exceed fee by $\(Int(-net))/yr")
                                    : String(localized: "$\(Int(net))/yr after potential credits")
                                Text("−$\(Int(card.annualizedCreditTotal)) credits · \(netText)")
                                    .font(.app(.caption))
                                    .foregroundStyle(Theme.textSecondary)
                            }
                        }
                    }
                }

                Section {
                    NavigationLink("Merchant Offers") { MerchantOffersView(userCard: userCard) }
                    NavigationLink("Annual Card Value") { AnnualValueView() }
                    Button((cardViewModel.userCards.first { $0.id == userCard.id }?.isPinned == true) ? "Unpin card" : "Pin card") {
                        cardViewModel.togglePin(for: userCard)
                    }
                }

                // Nickname
                Section("Nickname") {
                    TextField("Nickname", text: $nickname)
                }

                // Credit Limit & Balance
                Section {
                    HStack {
                        Text("Credit Limit")
                        Spacer()
                        Text(verbatim: "$")
                        TextField("0", text: $creditLimitText)
                            .keyboardType(.numberPad)
                            .multilineTextAlignment(.trailing)
                            .frame(width: 100)
                    }

                    HStack {
                        Text("Current Balance")
                        Spacer()
                        Text(verbatim: "$")
                        TextField("0", text: $currentBalanceText)
                            .keyboardType(.decimalPad)
                            .multilineTextAlignment(.trailing)
                            .frame(width: 100)
                    }

                    if let limit = Double(creditLimitText), let balance = Double(currentBalanceText), limit > 0 {
                        let utilization = (balance / limit) * 100
                        HStack {
                            Text("Utilization")
                            Spacer()
                            Text(String(format: "%.0f%%", utilization))
                                .foregroundStyle(utilization > 50 ? Theme.danger : (utilization > 30 ? Theme.warning : Theme.success))
                                .fontWeight(.semibold)
                        }
                    }
                } header: {
                    Text("Credit Utilization")
                } footer: {
                    Text("Keep utilization under 30% for best credit score impact")
                }

                // Rewards
                Section("Reward Structure") {
                    HStack {
                        Text("Base Reward")
                        Spacer()
                        Text(card.displayBaseReward)
                            .foregroundStyle(Theme.textSecondary)
                    }

                    ForEach(card.categoryRewards) { reward in
                        HStack {
                            VStack(alignment: .leading, spacing: 3) {
                                Label(reward.category.displayName, systemImage: reward.category.icon)
                                if let note = reward.note {
                                    Text(note).font(.caption2).foregroundStyle(Theme.textSecondary)
                                }
                            }
                            Spacer()
                            VStack(alignment: .trailing) {
                                Text(reward.displayMultiplier)
                                    .foregroundStyle(Theme.success)
                                if let cap = reward.cap {
                                    Text("Cap: $\(Int(cap))/\(reward.capPeriod?.displayName ?? "")")
                                        .font(.app(.caption2))
                                        .foregroundStyle(Theme.textSecondary)
                                }
                            }
                        }
                    }
                }

                // Statement Credits
                if let credits = card.credits, !credits.isEmpty {
                    Section("Statement Credits") {
                        ForEach(credits) { credit in
                            CreditUsageEditor(card: card, credit: credit)
                        }
                    }
                }

                SignUpBonusSection(card: card, userCard: userCard)

                // Rotating Categories
                if let rotating = card.rotatingCategories {
                    Section("Rotating Categories") {
                        if let current = card.rotatingCategory(asOf: Date()), current.activationRequired {
                            Toggle("Activated with issuer for Q\(current.quarter) \(current.year)", isOn: Binding(
                                get: { cardViewModel.getUserCard(byCardId: card.id)?.hasActivatedRotating(quarter: current.quarter, year: current.year) ?? false },
                                set: { cardViewModel.setRotatingActivated(for: userCard, activated: $0) }
                            ))
                        }
                        ForEach(rotating) { rot in
                            VStack(alignment: .leading, spacing: 4) {
                                HStack {
                                    Text("Q\(rot.quarter) \(rot.year)")
                                        .fontWeight(.medium)
                                    Spacer()
                                    Text(rot.displayMultiplier)
                                        .foregroundStyle(Theme.success)
                                }
                                Text(rot.categories.map { $0.displayName }.joined(separator: ", "))
                                    .font(.app(.caption))
                                    .foregroundStyle(Theme.textSecondary)
                            }
                            .padding(.vertical, 4)
                        }
                    }
                }

                // Selectable Categories
                if let config = card.selectableConfig {
                    Section("Select Your Category (\(config.maxSelections) max)") {
                        let suggestions = RecommendationEngine.shared.suggestCategorySelections(
                            userCards: [userCard], allCards: [card], spendingHistory: spendingViewModel.spendings
                        )[userCard.id] ?? []
                        if !suggestions.isEmpty {
                            Button("Use spending-based suggestion") { selectedCategories = Set(suggestions) }
                        }
                        Text("Match these choices with your issuer. Changes here update CardWise only.")
                            .font(.caption).foregroundStyle(Theme.textSecondary)
                        ForEach(config.availableCategories, id: \.self) { category in
                            HStack {
                                Label(category.displayName, systemImage: category.icon)

                                Spacer()

                                if selectedCategories.contains(category) {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(Theme.success)
                                }
                            }
                            .contentShape(Rectangle())
                            .onTapGesture {
                                if selectedCategories.contains(category) {
                                    selectedCategories.remove(category)
                                } else if selectedCategories.count < config.maxSelections {
                                    selectedCategories.insert(category)
                                }
                            }
                        }

                        HStack {
                            Text("Selected category reward")
                            Spacer()
                            Text(verbatim: "\(Int(config.multiplier))\(config.isPercentage ? "%" : "x")")
                                .foregroundStyle(Theme.success)
                        }

                        if let cap = config.cap {
                            HStack {
                                Text("Spending cap")
                                Spacer()
                                Text(verbatim: "$\(Int(cap))/\(config.capPeriod?.displayName ?? "")")
                                    .foregroundStyle(Theme.textSecondary)
                            }
                        }
                    }
                }

                // Delete
                Section {
                    Button(role: .destructive) {
                        cardViewModel.removeCard(userCard)
                        dismiss()
                    } label: {
                        HStack {
                            Spacer()
                            Text("Remove Card")
                            Spacer()
                        }
                    }
                }
            }
            .navigationTitle("Card Details")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Save") {
                        if nickname != (userCard.nickname ?? "") {
                            cardViewModel.updateNickname(for: userCard, nickname: nickname.isEmpty ? nil : nickname)
                        }
                        cardViewModel.updateSelectedCategories(for: userCard, categories: Array(selectedCategories))
                        // Save credit limit and balance
                        let newLimit = Double(creditLimitText)
                        let newBalance = Double(currentBalanceText)
                        cardViewModel.updateCreditLimit(for: userCard, limit: newLimit)
                        cardViewModel.updateBalance(for: userCard, balance: newBalance)
                        dismiss()
                    }
                }
            }
            .onAppear {
                nickname = userCard.nickname ?? ""
                if let limit = userCard.creditLimit {
                    creditLimitText = String(Int(limit))
                }
                if let balance = userCard.currentBalance {
                    currentBalanceText = String(format: "%.2f", balance)
                }
                if let selected = userCard.selectedCategories {
                    selectedCategories = Set(selected)
                }
            }
        }
    }
}

#Preview {
    let store = CloudStore.preview()
    return CardListView()
        .environmentObject(CardViewModel(store: store))
        .environmentObject(SpendingViewModel(store: store))
}
