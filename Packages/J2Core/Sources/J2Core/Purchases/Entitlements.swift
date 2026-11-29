import Foundation

// MARK: - Products

/// The kinds of App Store product the template supports.
public enum ProductKind: String, Codable, Sendable, CaseIterable {
    /// Non-consumable, one-time "lifetime" unlock.
    case lifetime
    /// Auto-renewable subscription, one-month period.
    case monthly
    /// Auto-renewable subscription, one-year period.
    case annual

    public var isSubscription: Bool { self != .lifetime }
}

/// A product the app sells, as configured in `AppConfiguration`.
public struct StoreProductDefinition: Hashable, Sendable {
    public var id: String
    public var kind: ProductKind

    public init(id: String, kind: ProductKind) {
        self.id = id
        self.kind = kind
    }
}

// MARK: - Snapshots (StoreKit-free, so the policy is testable on Linux)

/// A platform-neutral view of a StoreKit `Transaction`.
public struct TransactionSnapshot: Equatable, Sendable {
    public var productID: String
    public var isVerified: Bool
    public var revocationDate: Date?
    public var purchaseDate: Date
    /// Set for auto-renewable subscriptions.
    public var expirationDate: Date?
    public var isUpgraded: Bool

    public init(productID: String, isVerified: Bool, revocationDate: Date? = nil, purchaseDate: Date, expirationDate: Date? = nil, isUpgraded: Bool = false) {
        self.productID = productID
        self.isVerified = isVerified
        self.revocationDate = revocationDate
        self.purchaseDate = purchaseDate
        self.expirationDate = expirationDate
        self.isUpgraded = isUpgraded
    }
}

/// A platform-neutral view of `Product.SubscriptionInfo.Status`.
public struct SubscriptionStatusSnapshot: Equatable, Sendable {
    /// Mirrors `Product.SubscriptionInfo.RenewalState`.
    public enum RenewalState: String, Codable, Sendable {
        case subscribed
        case expired
        case inBillingRetryPeriod
        case inGracePeriod
        case revoked
    }

    public var productID: String
    public var state: RenewalState
    /// Both the transaction and the renewal info verified.
    public var isVerified: Bool
    public var expirationDate: Date?
    public var gracePeriodExpirationDate: Date?
    public var willAutoRenew: Bool

    public init(productID: String, state: RenewalState, isVerified: Bool, expirationDate: Date? = nil, gracePeriodExpirationDate: Date? = nil, willAutoRenew: Bool = true) {
        self.productID = productID
        self.state = state
        self.isVerified = isVerified
        self.expirationDate = expirationDate
        self.gracePeriodExpirationDate = gracePeriodExpirationDate
        self.willAutoRenew = willAutoRenew
    }
}

// MARK: - Result

public enum EntitlementState: String, Codable, Sendable, Equatable {
    /// Never purchased (or nothing found for this Apple Account).
    case free
    /// Active lifetime purchase or subscription.
    case pro
    /// Renewal failed but Apple's billing grace period is active: keep access, ask the user to update payment.
    case inGracePeriod
    /// Renewal failed and there's no (or no remaining) grace period: access is suspended while Apple retries billing.
    case billingRetry
    /// A subscription ran out.
    case expired
    /// A purchase was refunded or revoked by Apple.
    case revoked

    /// Whether paid features are unlocked.
    public var hasAccess: Bool { self == .pro || self == .inGracePeriod }
    /// Kept for source compatibility with lifetime-only apps.
    public var isPro: Bool { hasAccess }
    /// The user can fix this by updating their payment method.
    public var hasBillingIssue: Bool { self == .inGracePeriod || self == .billingRetry }
}

public struct Entitlement: Codable, Equatable, Sendable {
    public var state: EntitlementState
    /// The product that grants (or last granted) access.
    public var productID: String?
    /// End of the current subscription period. `nil` for lifetime purchases.
    public var expirationDate: Date?
    public var gracePeriodExpirationDate: Date?
    /// `false` when the user has turned off auto-renew (access continues until `expirationDate`).
    public var willAutoRenew: Bool?

    public init(state: EntitlementState, productID: String? = nil, expirationDate: Date? = nil, gracePeriodExpirationDate: Date? = nil, willAutoRenew: Bool? = nil) {
        self.state = state
        self.productID = productID
        self.expirationDate = expirationDate
        self.gracePeriodExpirationDate = gracePeriodExpirationDate
        self.willAutoRenew = willAutoRenew
    }

    public static let free = Entitlement(state: .free)
    public var isLifetime: Bool { state == .pro && expirationDate == nil && productID != nil }
}

// MARK: - Policy

public enum EntitlementResolver {
    /// Resolves access from StoreKit data.
    ///
    /// Rules, in order:
    /// 1. A verified, unrevoked lifetime purchase always wins.
    /// 2. A verified subscription that is `subscribed` (or a verified, unexpired,
    ///    unrevoked subscription transaction) grants `.pro`.
    /// 3. `inGracePeriod` (with time left) grants `.inGracePeriod`.
    /// 4. Otherwise report the most actionable problem: billing retry, then
    ///    revocation, then expiry.
    /// Unverified data never grants access. Upgraded transactions are ignored.
    public static func resolve(transactions: [TransactionSnapshot],
                               statuses: [SubscriptionStatusSnapshot] = [],
                               products: [StoreProductDefinition],
                               now: Date = Date()) -> Entitlement {
        let kinds = Dictionary(products.map { ($0.id, $0.kind) }, uniquingKeysWith: { first, _ in first })
        let verified = transactions.filter { $0.isVerified && kinds[$0.productID] != nil && !$0.isUpgraded }
        let verifiedStatuses = statuses.filter { $0.isVerified && kinds[$0.productID] != nil }

        // 1. Lifetime.
        if let lifetime = verified.first(where: { kinds[$0.productID] == .lifetime && $0.revocationDate == nil }) {
            return Entitlement(state: .pro, productID: lifetime.productID)
        }

        // 2. Active subscription.
        if let active = verifiedStatuses
            .filter({ $0.state == .subscribed && ($0.expirationDate.map { $0 > now } ?? true) })
            .max(by: { ($0.expirationDate ?? .distantFuture) < ($1.expirationDate ?? .distantFuture) }) {
            return Entitlement(state: .pro, productID: active.productID, expirationDate: active.expirationDate, willAutoRenew: active.willAutoRenew)
        }
        if let active = verified
            .filter({ kinds[$0.productID]?.isSubscription == true && $0.revocationDate == nil && ($0.expirationDate.map { $0 > now } ?? false) })
            .max(by: { $0.expirationDate! < $1.expirationDate! }) {
            let status = verifiedStatuses.first { $0.productID == active.productID }
            return Entitlement(state: .pro, productID: active.productID, expirationDate: active.expirationDate, willAutoRenew: status?.willAutoRenew)
        }

        // 3. Grace period.
        if let grace = verifiedStatuses.first(where: { $0.state == .inGracePeriod && ($0.gracePeriodExpirationDate.map { $0 > now } ?? true) }) {
            return Entitlement(state: .inGracePeriod, productID: grace.productID, expirationDate: grace.expirationDate,
                               gracePeriodExpirationDate: grace.gracePeriodExpirationDate, willAutoRenew: grace.willAutoRenew)
        }

        // 4. Problems.
        if let retry = verifiedStatuses.first(where: { $0.state == .inBillingRetryPeriod || $0.state == .inGracePeriod }) {
            return Entitlement(state: .billingRetry, productID: retry.productID, expirationDate: retry.expirationDate, willAutoRenew: retry.willAutoRenew)
        }
        if let revoked = verified.first(where: { $0.revocationDate != nil }) {
            return Entitlement(state: .revoked, productID: revoked.productID)
        }
        if let revoked = verifiedStatuses.first(where: { $0.state == .revoked }) {
            return Entitlement(state: .revoked, productID: revoked.productID)
        }
        if let expired = verifiedStatuses.first(where: { $0.state == .expired }) {
            return Entitlement(state: .expired, productID: expired.productID, expirationDate: expired.expirationDate, willAutoRenew: false)
        }
        if let lapsed = verified.filter({ kinds[$0.productID]?.isSubscription == true && $0.expirationDate != nil })
            .max(by: { $0.expirationDate! < $1.expirationDate! }) {
            return Entitlement(state: .expired, productID: lapsed.productID, expirationDate: lapsed.expirationDate, willAutoRenew: false)
        }
        return .free
    }

    /// Lifetime-only convenience.
    public static func resolve(_ transactions: [TransactionSnapshot], productIDs: Set<String>) -> EntitlementState {
        resolve(transactions: transactions, products: productIDs.map { StoreProductDefinition(id: $0, kind: .lifetime) }).state
    }

    public static func resolve(_ transactions: [TransactionSnapshot], productID: String) -> EntitlementState {
        resolve(transactions, productIDs: [productID])
    }
}

// MARK: - Offline cache

/// Last known entitlement, persisted so the app starts in the right state
/// offline and before StoreKit responds. StoreKit stays the source of truth:
/// the cache is replaced whenever a fresh verification completes.
public struct EntitlementCache: Codable, Equatable, Sendable {
    public var state: EntitlementState
    public var verifiedAt: Date
    public var productID: String?
    public var expirationDate: Date?
    public var gracePeriodExpirationDate: Date?

    /// How long past a cached subscription's expiry the app keeps access while
    /// it can't reach StoreKit (a renewal may simply not have synced yet).
    public static let offlineRenewalAllowance: TimeInterval = 3 * 86_400
    public static let defaultStorageKey = "j2.entitlement.cache.v1"

    public init(state: EntitlementState, verifiedAt: Date, productID: String? = nil, expirationDate: Date? = nil, gracePeriodExpirationDate: Date? = nil) {
        self.state = state
        self.verifiedAt = verifiedAt
        self.productID = productID
        self.expirationDate = expirationDate
        self.gracePeriodExpirationDate = gracePeriodExpirationDate
    }

    public init(_ entitlement: Entitlement, verifiedAt: Date) {
        self.init(state: entitlement.state, verifiedAt: verifiedAt, productID: entitlement.productID,
                  expirationDate: entitlement.expirationDate, gracePeriodExpirationDate: entitlement.gracePeriodExpirationDate)
    }

    /// The state to use at launch, before StoreKit answers. Lifetime access
    /// never lapses; subscription access lapses after its period (plus a short
    /// offline allowance) or when its grace period ends.
    public func effectiveState(now: Date = Date()) -> EntitlementState {
        switch state {
        case .pro:
            if let expirationDate, now > expirationDate.addingTimeInterval(Self.offlineRenewalAllowance) { return .expired }
            return .pro
        case .inGracePeriod:
            if let gracePeriodExpirationDate, now > gracePeriodExpirationDate { return .billingRetry }
            return .inGracePeriod
        default:
            return state
        }
    }

    public static func decode(_ data: Data?) -> EntitlementCache? {
        guard let data else { return nil }
        return try? JSONDecoder().decode(EntitlementCache.self, from: data)
    }

    public func encoded() -> Data? { try? JSONEncoder().encode(self) }
}

// MARK: - Gating

/// A feature the app can place behind the paid tier.
public protocol PaidFeature: CaseIterable, Hashable, Identifiable, Sendable {
    var title: String { get }
    var detail: String { get }
    var symbolName: String { get }
}

/// Central purchase policy.
///
/// Gating only ever blocks *creating* paid-tier content or using paid tools.
/// Existing data stays viewable, editable, deletable and included in backups
/// after a refund, an expired subscription or on a new device, and
/// backup/restore is never gated.
///
/// Free apps use `FeatureGate(state: .free, premiumFeatures: [])` with no
/// limits, which allows everything.
public struct FeatureGate<Feature: Hashable & Sendable>: Equatable, Sendable {
    public var state: EntitlementState
    public var premiumFeatures: Set<Feature>

    public init(state: EntitlementState, premiumFeatures: Set<Feature>) {
        self.state = state
        self.premiumFeatures = premiumFeatures
    }

    public var hasAccess: Bool { state.hasAccess }

    public func allows(_ feature: Feature) -> Bool {
        !premiumFeatures.contains(feature) || hasAccess
    }

    /// Count-limited creation. `freeLimit == nil` means unlimited.
    public func canCreate(existingCount: Int, freeLimit: Int?) -> Bool {
        guard let freeLimit else { return true }
        return hasAccess || existingCount < freeLimit
    }

    /// Backups are a data-safety feature, never a paid feature.
    public func canCreateBackup() -> Bool { true }
    public func canRestoreBackup() -> Bool { true }
}
