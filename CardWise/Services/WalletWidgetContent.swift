import Foundation

enum WalletWidgetContent {
    static func sections(snapshot: ShortcutRecommendation.Snapshot, usages: [CreditUsage],
                         favorites: [FavoritePurchase], purchase: PurchaseContext, now: Date) -> [WalletWidgetSection] {
        let userCards = snapshot.userCards
        let catalog = snapshot.catalog
        let categories = categoryRows(snapshot: snapshot, favorites: favorites, purchase: purchase, now: now)
        let offers = WalletOfferQuery.matches(userCards: userCards, catalog: catalog, amount: purchase.amount, now: now).map { match in
            WalletWidgetRow(id: match.id, title: match.offer.merchant, subtitle: "\(match.cardName) · \(match.offer.title)",
                            value: String(localized: "Through \(match.offer.expiresAt.addingTimeInterval(-1).formatted(date: .abbreviated, time: .omitted))", comment: "Offer valid through this date"),
                            url: match.destination.url)
        }
        let deadlines = UpcomingActions.items(userCards: userCards, catalog: catalog, usages: usages,
                                             spendings: snapshot.spendings, now: now).map { action in
            return WalletWidgetRow(id: action.id, title: action.title, subtitle: action.cardName,
                                   value: action.displayDate.formatted(date: .abbreviated, time: .omitted), url: URL(string: "cardwise://deadlines"))
        }
        let credits = creditRows(userCards: userCards, catalog: catalog, usages: usages, now: now)
        let annualFees = userCards.reduce(0.0) { total, wallet in
            total + (catalog.first { $0.id == wallet.cardId }?.annualFee ?? 0)
        }
        let summary = [
            WalletWidgetRow(id: "cards", title: String(localized: "Saved cards"), subtitle: String(localized: "Your wallet"),
                            value: "\(userCards.count)", url: URL(string: "cardwise://cards")),
            WalletWidgetRow(id: "fees", title: String(localized: "Annual fees"), subtitle: String(localized: "Current catalog rates"),
                            value: annualFees.formatted(.currency(code: "USD")), url: URL(string: "cardwise://cards"))
        ]
        return [
            WalletWidgetSection(kind: .categories, title: String(localized: "Best Cards by Category"), emptyMessage: String(localized: "Add cards in CardWise to compare rewards."), rows: categories),
            WalletWidgetSection(kind: .offers, title: String(localized: "Saved Offers"), emptyMessage: String(localized: "No current saved offers. Enter offers from your issuer in CardWise."), rows: offers),
            WalletWidgetSection(kind: .deadlines, title: String(localized: "Coming Up"), emptyMessage: String(localized: "No upcoming card actions."), rows: deadlines),
            WalletWidgetSection(kind: .credits, title: String(localized: "Unused Credits"), emptyMessage: String(localized: "No unused statement credits this period."), rows: credits),
            WalletWidgetSection(kind: .summary, title: String(localized: "Wallet Summary"), emptyMessage: String(localized: "Add cards in CardWise."), rows: summary)
        ]
    }

    private static func categoryRows(snapshot: ShortcutRecommendation.Snapshot, favorites: [FavoritePurchase],
                                     purchase: PurchaseContext, now: Date) -> [WalletWidgetRow] {
        let settings = snapshot.settings
        let defaults: [SpendingCategory] = [.dining, .grocery, .gas, .travel, .onlineShopping, .drugstore]
        var seen = Set<SpendingCategory>()
        let categories = (favorites.map(\.category) + defaults).filter { seen.insert($0).inserted }
        return categories.compactMap { category in
            guard let best = RecommendationEngine.shared.getRecommendations(
                for: category, amount: purchase.amount, userCards: snapshot.userCards, allCards: snapshot.catalog,
                spendings: snapshot.spendings, settings: settings, asOf: now, purchaseConditions: purchase.conditions
            ).first else { return nil }
            var link = URLComponents()
            link.scheme = "cardwise"
            link.host = "recommend"
            link.queryItems = [URLQueryItem(name: "category", value: category.rawValue),
                               URLQueryItem(name: "amount", value: String(purchase.amount))]
            return WalletWidgetRow(id: category.rawValue, title: category.displayName,
                                   subtitle: best.userCard.nickname ?? best.card.name,
                                   value: String(localized: "\(best.formattedEstimatedReward) est. on \(purchase.amount.formatted(.currency(code: "USD")))", comment: "Estimated reward on a purchase amount, e.g. $2.00 est. on $50.00"),
                                   url: link.url)
        }
    }

    private static func creditRows(userCards: [UserCard], catalog: [CreditCard], usages: [CreditUsage], now: Date) -> [WalletWidgetRow] {
        CardViewModel.unusedCredits(userCards: userCards, catalog: catalog, usages: usages, asOf: now).map { item in
            WalletWidgetRow(id: item.id, title: item.credit.description,
                            subtitle: String(localized: "\(item.cardName) · resets \(item.resetDate.formatted(date: .abbreviated, time: .omitted))"),
                            value: String(localized: "\(item.remaining.formatted(.currency(code: "USD"))) left"), url: URL(string: "cardwise://credits"))
        }
    }
}
