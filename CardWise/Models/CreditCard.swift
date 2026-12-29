import Foundation

enum RewardConstants {
    static let defaultPointsValueCPP = 0.01
}

enum CardNetwork: String, Codable, CaseIterable {
    case visa
    case mastercard
    case amex
    case discover

    var displayName: String {
        switch self {
        case .visa: return "Visa"
        case .mastercard: return "Mastercard"
        case .amex: return "Amex"
        case .discover: return "Discover"
        }
    }
}

enum RewardType: String, Codable, CaseIterable {
    case cashback
    case points
    case miles

    var displayName: String {
        switch self {
        case .cashback: return String(localized: "Cash Back")
        case .points: return String(localized: "Points")
        case .miles: return String(localized: "Miles")
        }
    }
}

enum CreditCadence: String, Codable, CaseIterable {
    case monthly, quarterly, semiannual, annual

    var displayName: String {
        switch self {
        case .monthly: return String(localized: "month", comment: "Statement credit period, lowercase noun")
        case .quarterly: return String(localized: "quarter", comment: "Statement credit period, lowercase noun")
        case .semiannual: return String(localized: "6 months", comment: "Statement credit period, lowercase noun")
        case .annual: return String(localized: "year", comment: "Statement credit period, lowercase noun")
        }
    }

    var periodsPerYear: Int {
        switch self {
        case .monthly: return 12
        case .quarterly: return 4
        case .semiannual: return 2
        case .annual: return 1
        }
    }
}

struct StatementCredit: Codable, Identifiable, Equatable {
    let id: String
    let description: String
    let amount: Double               // amount per period
    let cadence: CreditCadence
    let category: SpendingCategory?  // optional, for icon/grouping

    var annualizedAmount: Double { amount * Double(cadence.periodsPerYear) }
}

struct CategoryReward: Codable, Identifiable, Equatable {
    var id: String { "\(category.rawValue)|\(multiplier)|\(note ?? "")" }
    let category: SpendingCategory
    let multiplier: Double  // e.g., 3.0 for 3x or 3%
    let isPercentage: Bool  // true for cashback %, false for points multiplier
    let cap: Double?        // spending cap (e.g., $1,500)
    let capPeriod: CapPeriod?
    var note: String?

    var requiresPurchaseConfirmation: Bool {
        guard let note, !note.isEmpty, [.travel, .hotels, .airlines, .dining, .wholesale].contains(category) else { return false }
        return !["Travel purchases", "Restaurants"].contains(note)
    }

    var displayMultiplier: String {
        if isPercentage {
            return "\(multiplier.formatted(.number.precision(.fractionLength(0...2))))%"
        } else {
            return "\(multiplier.formatted(.number.precision(.fractionLength(0...2))))x"
        }
    }
}

struct RotatingCategory: Codable, Identifiable, Equatable {
    var id: String { "\(year)-Q\(quarter)" }
    let quarter: Int
    let year: Int
    let categories: [SpendingCategory]
    let multiplier: Double
    let isPercentage: Bool
    let cap: Double?
    let activationRequired: Bool

    var displayMultiplier: String {
        if isPercentage {
            return "\(multiplier.formatted(.number.precision(.fractionLength(0...2))))%"
        } else {
            return "\(multiplier.formatted(.number.precision(.fractionLength(0...2))))x"
        }
    }

    static func currentQuarter() -> Int {
        let month = Calendar.current.component(.month, from: Date())
        return ((month - 1) / 3) + 1
    }

    static func currentYear() -> Int {
        Calendar.current.component(.year, from: Date())
    }
}

struct SelectableConfig: Codable, Equatable {
    let maxSelections: Int           // how many categories can be selected
    let availableCategories: [SpendingCategory]
    let multiplier: Double
    let isPercentage: Bool
    let cap: Double?
    let capPeriod: CapPeriod?
}

/// Sign-up bonus configuration
struct SignUpBonus: Codable, Equatable {
    let bonusAmount: Double       // e.g., 60000 points or $200
    let bonusType: RewardType     // points, miles, or cashback
    let spendRequirement: Double  // e.g., $4000
    let timeframeDays: Int        // e.g., 90 days
    let description: String       // e.g., "60,000 points after $4,000 in 3 months"

    var formattedBonus: String {
        switch bonusType {
        case .cashback:
            return "$\(Int(bonusAmount))"
        case .points:
            return String(localized: "\(Int(bonusAmount).formatted()) points", comment: "Sign-up bonus amount in reward points, e.g. 60,000 points")
        case .miles:
            return String(localized: "\(Int(bonusAmount).formatted()) miles", comment: "Sign-up bonus amount in airline miles, e.g. 60,000 miles")
        }
    }
}

struct CreditCard: Identifiable, Codable, Equatable {
    let id: String
    let name: String
    let issuer: String
    let network: CardNetwork
    let annualFee: Double
    let rewardType: RewardType
    let baseReward: Double           // base reward rate (e.g., 1.0 for 1%)
    let baseIsPercentage: Bool
    let categoryRewards: [CategoryReward]
    let rotatingCategories: [RotatingCategory]?
    let selectableConfig: SelectableConfig?
    let signUpBonus: SignUpBonus?    // Optional sign-up bonus
    let imageColor: String           // hex color for card display (fallback)
    let imageURL: String?            // URL for card image
    let lastUpdated: Date?           // Optional: set by Firestore on upload
    var credits: [StatementCredit]? = nil   // optional + default keeps memberwise init call sites working

    var annualizedCreditTotal: Double { credits?.reduce(0) { $0 + $1.annualizedAmount } ?? 0 }
    var netAnnualFee: Double { annualFee - annualizedCreditTotal }

    var displayBaseReward: String {
        if baseIsPercentage {
            return "\(baseReward.formatted(.number.precision(.fractionLength(0...2))))%"
        } else {
            return "\(baseReward.formatted(.number.precision(.fractionLength(0...2))))x"
        }
    }
}

// User's card in wallet with personal settings
struct UserCard: Identifiable, Codable, Equatable {
    let id: String
    let cardId: String
    var nickname: String?
    var selectedCategories: [SpendingCategory]?
    var creditLimit: Double?          // User's credit limit for this card
    var currentBalance: Double?       // Optional: track current balance
    var customSignUpBonus: SignUpBonus?
    var signUpBonusStartDate: Date?   // When user started tracking sign-up bonus
    var signUpBonusAchieved: Bool     // Whether bonus has been achieved
    var activatedRotatingQuarters: [String]?  // quarter keys ("2026-Q3") the user has activated; optional for pre-feature decoding
    var isPinned: Bool?
    var merchantOffers: [MerchantOffer]?
    /// Actual fee totals entered by the user, keyed by calendar year; absent means unknown.
    var annualFeesPaid: [String: Double]?
    let addedDate: Date

    init(card: CreditCard, nickname: String? = nil, creditLimit: Double? = nil, trackSignUpBonus: Bool = false) {
        self.id = UUID().uuidString
        self.cardId = card.id
        self.nickname = nickname
        self.selectedCategories = nil
        self.creditLimit = creditLimit
        self.currentBalance = nil
        self.customSignUpBonus = nil
        self.signUpBonusStartDate = trackSignUpBonus ? Date() : nil
        self.signUpBonusAchieved = false
        self.activatedRotatingQuarters = nil
        self.addedDate = Date()
    }

    // MARK: - Rotating category activation

    private static func quarterKey(quarter: Int, year: Int) -> String { "\(year)-Q\(quarter)" }

    func hasActivatedRotating(quarter: Int, year: Int) -> Bool {
        activatedRotatingQuarters?.contains(Self.quarterKey(quarter: quarter, year: year)) ?? false
    }

    mutating func setRotatingActivated(_ activated: Bool, quarter: Int, year: Int) {
        let key = Self.quarterKey(quarter: quarter, year: year)
        var keys = activatedRotatingQuarters ?? []
        if activated {
            if !keys.contains(key) { keys.append(key) }
        } else {
            keys.removeAll { $0 == key }
        }
        activatedRotatingQuarters = keys.isEmpty ? nil : keys
    }

    // Credit utilization percentage
    var utilization: Double? {
        guard let limit = creditLimit, let balance = currentBalance, limit > 0 else {
            return nil
        }
        return (balance / limit) * 100
    }

    var formattedUtilization: String? {
        guard let util = utilization else { return nil }
        return String(format: "%.0f%%", util)
    }

    // Sign-up bonus tracking
    var isTrackingSignUpBonus: Bool {
        signUpBonusStartDate != nil && !signUpBonusAchieved
    }

    func signUpBonus(for card: CreditCard) -> SignUpBonus? { customSignUpBonus ?? card.signUpBonus }

    func signUpBonusDeadline(for card: CreditCard) -> Date? {
        guard let startDate = signUpBonusStartDate,
              let bonus = signUpBonus(for: card) else { return nil }
        return Calendar.current.date(byAdding: .day, value: bonus.timeframeDays, to: startDate)
    }

    func daysRemainingForBonus(for card: CreditCard) -> Int? {
        guard let deadline = signUpBonusDeadline(for: card) else { return nil }
        return max(0, Int(ceil(deadline.timeIntervalSinceNow / 86400)))
    }
}
