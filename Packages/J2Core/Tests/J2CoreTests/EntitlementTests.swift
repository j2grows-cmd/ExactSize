import XCTest
@testable import J2Core

final class EntitlementTests: XCTestCase {
    let lifetime = StoreProductDefinition(id: "com.test.app.pro.lifetime", kind: .lifetime)
    let monthly = StoreProductDefinition(id: "com.test.app.pro.monthly", kind: .monthly)
    let annual = StoreProductDefinition(id: "com.test.app.pro.annual", kind: .annual)
    var all: [StoreProductDefinition] { [lifetime, monthly, annual] }
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    var dayAgo: Date { now.addingTimeInterval(-86_400) }
    var inAMonth: Date { now.addingTimeInterval(30 * 86_400) }

    private func tx(_ product: StoreProductDefinition, verified: Bool = true, revoked: Date? = nil, expires: Date? = nil, upgraded: Bool = false) -> TransactionSnapshot {
        TransactionSnapshot(productID: product.id, isVerified: verified, revocationDate: revoked, purchaseDate: now.addingTimeInterval(-100), expirationDate: expires, isUpgraded: upgraded)
    }

    private func status(_ product: StoreProductDefinition, _ state: SubscriptionStatusSnapshot.RenewalState, verified: Bool = true, expires: Date? = nil, grace: Date? = nil, autoRenew: Bool = true) -> SubscriptionStatusSnapshot {
        SubscriptionStatusSnapshot(productID: product.id, state: state, isVerified: verified, expirationDate: expires, gracePeriodExpirationDate: grace, willAutoRenew: autoRenew)
    }

    private func resolve(_ t: [TransactionSnapshot], _ s: [SubscriptionStatusSnapshot] = []) -> Entitlement {
        EntitlementResolver.resolve(transactions: t, statuses: s, products: all, now: now)
    }

    // MARK: Lifetime

    func testLifetimePurchaseGrantsPermanentPro() {
        let result = resolve([tx(lifetime)])
        XCTAssertEqual(result.state, .pro)
        XCTAssertNil(result.expirationDate)
        XCTAssertTrue(result.isLifetime)
    }

    func testUnverifiedNeverGrantsAccess() {
        XCTAssertEqual(resolve([tx(lifetime, verified: false)]).state, .free)
        XCTAssertEqual(resolve([tx(monthly, verified: false, expires: inAMonth)], [status(monthly, .subscribed, verified: false, expires: inAMonth)]).state, .free)
    }

    func testRefundRevokesAndRepurchaseRestores() {
        XCTAssertEqual(resolve([tx(lifetime, revoked: now)]).state, .revoked)
        XCTAssertEqual(resolve([tx(lifetime, revoked: now), tx(lifetime)]).state, .pro)
    }

    func testUnknownAndUpgradedProductsIgnored() {
        XCTAssertEqual(resolve([TransactionSnapshot(productID: "other", isVerified: true, purchaseDate: now)]).state, .free)
        XCTAssertEqual(resolve([tx(monthly, expires: inAMonth, upgraded: true)]).state, .free)
        XCTAssertEqual(resolve([]).state, .free)
    }

    func testLifetimeWinsOverLapsedSubscription() {
        XCTAssertEqual(resolve([tx(monthly, expires: dayAgo), tx(lifetime)], [status(monthly, .expired, expires: dayAgo)]).state, .pro)
        XCTAssertTrue(resolve([tx(lifetime)], [status(monthly, .inBillingRetryPeriod)]).isLifetime)
    }

    // MARK: Subscriptions

    func testActiveSubscriptionGrantsProWithExpiry() {
        let result = resolve([tx(monthly, expires: inAMonth)], [status(monthly, .subscribed, expires: inAMonth, autoRenew: false)])
        XCTAssertEqual(result.state, .pro)
        XCTAssertEqual(result.expirationDate, inAMonth)
        XCTAssertEqual(result.willAutoRenew, false, "auto-renew off still has access until expiry")
        XCTAssertFalse(result.isLifetime)
    }

    func testTransactionAloneGrantsAccessWhenStatusUnavailable() {
        // Offline: currentEntitlements works, subscription status may not load.
        XCTAssertEqual(resolve([tx(annual, expires: inAMonth)]).state, .pro)
    }

    func testLaterExpiryWinsAcrossPlans() {
        let later = now.addingTimeInterval(365 * 86_400)
        let result = resolve([tx(monthly, expires: inAMonth), tx(annual, expires: later)])
        XCTAssertEqual(result.productID, annual.id)
        XCTAssertEqual(result.expirationDate, later)
    }

    func testExpiredSubscription() {
        XCTAssertEqual(resolve([tx(monthly, expires: dayAgo)]).state, .expired)
        XCTAssertEqual(resolve([], [status(monthly, .expired, expires: dayAgo)]).state, .expired)
        XCTAssertFalse(EntitlementState.expired.hasAccess)
    }

    func testGracePeriodKeepsAccessAndFlagsBillingIssue() {
        let graceEnds = now.addingTimeInterval(6 * 86_400)
        let result = resolve([tx(monthly, expires: dayAgo)], [status(monthly, .inGracePeriod, expires: dayAgo, grace: graceEnds)])
        XCTAssertEqual(result.state, .inGracePeriod)
        XCTAssertEqual(result.gracePeriodExpirationDate, graceEnds)
        XCTAssertTrue(result.state.hasAccess)
        XCTAssertTrue(result.state.hasBillingIssue)
    }

    func testFinishedGracePeriodBecomesBillingRetry() {
        let result = resolve([tx(monthly, expires: dayAgo)], [status(monthly, .inGracePeriod, expires: dayAgo, grace: dayAgo)])
        XCTAssertEqual(result.state, .billingRetry)
        XCTAssertFalse(result.state.hasAccess)
    }

    func testBillingRetryWithoutGraceSuspendsAccess() {
        let result = resolve([tx(monthly, expires: dayAgo)], [status(monthly, .inBillingRetryPeriod, expires: dayAgo)])
        XCTAssertEqual(result.state, .billingRetry)
        XCTAssertFalse(result.state.hasAccess)
        XCTAssertTrue(result.state.hasBillingIssue)
    }

    func testRefundedSubscriptionIsRevoked() {
        XCTAssertEqual(resolve([tx(monthly, revoked: now, expires: inAMonth)]).state, .revoked)
        XCTAssertEqual(resolve([], [status(annual, .revoked)]).state, .revoked)
    }

    func testRenewalAfterLapseRestoresAccess() {
        XCTAssertEqual(resolve([tx(monthly, expires: dayAgo), tx(monthly, expires: inAMonth)]).state, .pro)
    }

    func testLegacyLifetimeAPI() {
        XCTAssertEqual(EntitlementResolver.resolve([tx(lifetime)], productID: lifetime.id), .pro)
        XCTAssertEqual(EntitlementResolver.resolve([tx(lifetime)], productIDs: ["a", lifetime.id]), .pro)
    }

    // MARK: Cache

    func testCacheRoundTripAndCorruption() {
        let cache = EntitlementCache(state: .pro, verifiedAt: Date(timeIntervalSince1970: 1000), productID: "x", expirationDate: inAMonth)
        XCTAssertEqual(EntitlementCache.decode(cache.encoded()), cache)
        XCTAssertNil(EntitlementCache.decode(Data("garbage".utf8)))
        XCTAssertNil(EntitlementCache.decode(nil))
    }

    func testCacheFromOlderVersionDecodes() throws {
        let legacy = Data(#"{"state":"pro","verifiedAt":0}"#.utf8)
        let cache = try XCTUnwrap(EntitlementCache.decode(legacy))
        XCTAssertEqual(cache.effectiveState(now: now), .pro)
    }

    func testCachedLifetimeNeverLapsesOffline() {
        let cache = EntitlementCache(Entitlement(state: .pro, productID: lifetime.id), verifiedAt: now)
        XCTAssertEqual(cache.effectiveState(now: now.addingTimeInterval(10 * 365 * 86_400)), .pro)
    }

    func testCachedSubscriptionLapsesAfterOfflineAllowance() {
        let cache = EntitlementCache(Entitlement(state: .pro, productID: monthly.id, expirationDate: now), verifiedAt: now)
        XCTAssertEqual(cache.effectiveState(now: now.addingTimeInterval(86_400)), .pro, "renewal may not have synced yet")
        XCTAssertEqual(cache.effectiveState(now: now.addingTimeInterval(EntitlementCache.offlineRenewalAllowance + 1)), .expired)
    }

    func testCachedGracePeriodEnds() {
        let cache = EntitlementCache(Entitlement(state: .inGracePeriod, gracePeriodExpirationDate: now), verifiedAt: now)
        XCTAssertEqual(cache.effectiveState(now: dayAgo), .inGracePeriod)
        XCTAssertEqual(cache.effectiveState(now: now.addingTimeInterval(1)), .billingRetry)
    }

    // MARK: Gate

    enum Feature: Hashable, Sendable { case exports, photos, charts }

    func testGateHonoursPremiumSetAndLimits() {
        let free = FeatureGate<Feature>(state: .free, premiumFeatures: [.exports])
        XCTAssertFalse(free.allows(.exports))
        XCTAssertTrue(free.allows(.photos), "features not marked premium are free")
        XCTAssertTrue(free.canCreate(existingCount: 0, freeLimit: 1))
        XCTAssertFalse(free.canCreate(existingCount: 1, freeLimit: 1))
        XCTAssertTrue(free.canCreate(existingCount: 1_000, freeLimit: nil))
        let pro = FeatureGate<Feature>(state: .pro, premiumFeatures: [.exports])
        XCTAssertTrue(pro.allows(.exports))
        XCTAssertTrue(pro.canCreate(existingCount: 99, freeLimit: 1))
        XCTAssertTrue(FeatureGate<Feature>(state: .inGracePeriod, premiumFeatures: [.exports]).allows(.exports))
        XCTAssertFalse(FeatureGate<Feature>(state: .billingRetry, premiumFeatures: [.exports]).allows(.exports))
    }

    func testFreeAppGateAllowsEverything() {
        let gate = FeatureGate<Feature>(state: .free, premiumFeatures: [])
        XCTAssertTrue([Feature.exports, .photos, .charts].allSatisfy(gate.allows))
        XCTAssertTrue(gate.canCreate(existingCount: .max, freeLimit: nil))
    }

    func testBackupsAreNeverGated() {
        for state in [EntitlementState.free, .pro, .inGracePeriod, .billingRetry, .expired, .revoked] {
            let gate = FeatureGate<Feature>(state: state, premiumFeatures: [.exports, .photos, .charts])
            XCTAssertTrue(gate.canCreateBackup(), "\(state)")
            XCTAssertTrue(gate.canRestoreBackup(), "\(state)")
        }
    }
}
