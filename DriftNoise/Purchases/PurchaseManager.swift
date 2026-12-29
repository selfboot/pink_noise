import Combine
import Foundation
import RevenueCat

// Resolve the message at display time so a language change also updates past failures.
enum PurchaseIssue: Equatable {
    case optionsUnavailable
    case statusUnavailable
    case purchaseFailed
    case restoreFailed
    case connection
    case restricted
    case restoreNeeded
    case busy
    case refreshing

    static func from(_ error: Error, fallback: Self) -> Self {
        switch error as? ErrorCode {
        case .networkError, .offlineConnectionError, .productRequestTimedOut, .apiEndpointBlockedError:
            return .connection
        case .purchaseNotAllowedError, .insufficientPermissionsError:
            return .restricted
        case .productAlreadyPurchasedError where fallback == .purchaseFailed:
            return .restoreNeeded
        case .operationAlreadyInProgressForProductError:
            return .busy
        default:
            return error is URLError ? .connection : fallback
        }
    }

    var message: String {
        switch self {
        case .optionsUnavailable:
            AppLocalization.string("Purchase options are unavailable. Please try again later.")
        case .statusUnavailable:
            AppLocalization.string("We couldn’t check your purchase status. Please try again later.")
        case .purchaseFailed:
            AppLocalization.string("We couldn’t complete your purchase. Please try again later.")
        case .restoreFailed:
            AppLocalization.string("We couldn’t restore your purchases. Please try again later.")
        case .connection:
            AppLocalization.string("Couldn’t connect to the store. Check your internet connection and try again.")
        case .restricted:
            AppLocalization.string("In-app purchases are restricted. Check your device and account settings.")
        case .restoreNeeded:
            AppLocalization.string("You’ve already purchased Pro. Try restoring your purchase to unlock it.")
        case .busy:
            AppLocalization.string("Another purchase operation is already in progress.")
        case .refreshing:
            AppLocalization.string("Purchase status is still refreshing. Please try again.")
        }
    }
}

enum RestoreResult: Equatable {
    case restored
    case nothingToRestore
    case failed(PurchaseIssue)

    var message: String {
        switch self {
        case .restored: AppLocalization.string("Drift Pro was restored.")
        case .nothingToRestore: AppLocalization.string("No active Drift Pro purchase was found.")
        case .failed(let issue): issue.message
        }
    }
}

enum PurchaseOutcome: Equatable {
    case purchased
    case cancelled
    case pending
    case failed
}

enum PurchaseFlowState: Equatable {
    case idle
    case purchasing
    case pending
    case owned
    case failed

    /// A missing entitlement alone cannot distinguish a declined request from
    /// one still waiting for approval. Only an explicit check allows a retry.
    func applyingEntitlement(
        active: Bool,
        requestDate: Date,
        latestRequestDate: Date?,
        userRequestedCheck: Bool
    ) -> Self? {
        if let latestRequestDate {
            guard requestDate >= latestRequestDate else { return nil }
            if requestDate == latestRequestDate, self == .owned, !active { return nil }
        }
        if active { return .owned }
        if self == .owned || (self == .pending && userRequestedCheck) { return .idle }
        return self
    }

    func outcomeWithoutOrdering(isPro: Bool) -> PurchaseOutcome? {
        if isPro { return .purchased }
        switch self {
        case .owned: return .purchased
        case .pending: return .pending
        case .purchasing: return .failed
        case .idle, .failed: return nil
        }
    }
}

enum PurchaseEntitlementResolution: Equatable {
    case unknown
    case resolving
    case resolved
}

enum PurchaseStoreOperation: Equatable {
    case purchase
    case restore
}

@MainActor
final class PurchaseManager: NSObject, ObservableObject, PurchasesDelegate {
    private enum StoreOperationStartResult {
        case ready
        case failed(PurchaseIssue)
    }

    @Published private(set) var isConfigured = false
    @Published private(set) var isPro = false
    @Published private(set) var isLoadingOfferings = false
    @Published private(set) var statusRefreshInProgress = false
    @Published private(set) var storeOperation: PurchaseStoreOperation?
    @Published private var offeringsIssue: PurchaseIssue?
    @Published private var statusIssue: PurchaseIssue?
    @Published private(set) var lifetimePackage: Package?
    @Published private(set) var purchaseState: PurchaseFlowState = .idle
    @Published private(set) var entitlementResolution: PurchaseEntitlementResolution = .unknown
    @Published private var operationIssue: PurchaseIssue?

    private var entitlementID = "Drift Pro"
    private var didConfigure = false
    private var debugEntitlementOverride = false
    private var needsRefreshAfterStoreOperation = false
    private var latestCustomerInfoRequestDate: Date?
    private let cachedProKey = "drift.purchase.cachedLifetimePro"

    override init() {
        super.init()
        isPro = UserDefaults.standard.bool(forKey: cachedProKey)
    }

    var isPurchasing: Bool { storeOperation == .purchase }
    var isRestoring: Bool { storeOperation == .restore }
    var isLoading: Bool { isLoadingOfferings || storeOperation != nil }
    var hasPendingStoreResult: Bool { storeOperation != nil || purchaseState == .pending }

    var localizedPrice: String {
        lifetimePackage?.storeProduct.localizedPriceString
            ?? AppLocalization.string(isConfigured && offeringsIssue == nil ? "Loading price…" : "Price unavailable")
    }

    var errorMessage: String? {
        guard isConfigured else { return PurchaseIssue.optionsUnavailable.message }
        return (operationIssue ?? offeringsIssue ?? statusIssue)?.message
    }

    func configure() {
        let info = Bundle.main.infoDictionary ?? [:]
        let apiKey = (info["RevenueCatAPIKey"] as? String) ?? ""
        let configuredEntitlementID = (info["RevenueCatEntitlementID"] as? String) ?? "Drift Pro"
        configure(apiKey: apiKey, entitlementID: configuredEntitlementID)
    }

    func configure(apiKey: String, entitlementID configuredEntitlementID: String) {
        guard !didConfigure else { return }
        didConfigure = true

        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("-driftProUnlocked") {
            debugEntitlementOverride = true
            isConfigured = true
            isPro = true
            purchaseState = .owned
            entitlementResolution = .resolved
            return
        }
        #endif

        entitlementID = configuredEntitlementID

        guard Self.isValidPublicSDKKey(apiKey) else {
            isConfigured = false
            isPro = false
            entitlementResolution = .resolved
            return
        }

        #if DEBUG
        Purchases.logLevel = .debug
        #else
        Purchases.logLevel = .info
        #endif
        Purchases.configure(withAPIKey: apiKey)
        Purchases.shared.delegate = self
        isConfigured = true
        entitlementResolution = .resolving

        Task { @MainActor [weak self] in
            guard let self else { return }
            await refreshStatus()
            await loadOfferings()
        }
    }

    func loadOfferings() async {
        guard isConfigured, !debugEntitlementOverride, !isLoadingOfferings else { return }
        isLoadingOfferings = true
        offeringsIssue = nil
        defer { isLoadingOfferings = false }
        do {
            let offerings = try await Purchases.shared.offerings()
            let packages = offerings.current?.availablePackages ?? []
            lifetimePackage = packages.first { package in
                package.packageType == .lifetime || Self.isLifetimePackage(
                    packageIdentifier: package.identifier,
                    productIdentifier: package.storeProduct.productIdentifier
                )
            }
            if lifetimePackage == nil {
                offeringsIssue = .optionsUnavailable
            }
        } catch {
            offeringsIssue = .from(error, fallback: .optionsUnavailable)
        }
    }

    func refreshStatus(recheckPending: Bool = false) async {
        guard isConfigured, !debugEntitlementOverride else { return }
        if recheckPending {
            guard purchaseState == .pending, storeOperation == nil else { return }
            operationIssue = nil
        }
        if storeOperation != nil {
            needsRefreshAfterStoreOperation = true
            return
        }
        guard !statusRefreshInProgress else { return }
        let previousRequest = latestCustomerInfoRequestDate
        statusRefreshInProgress = true
        entitlementResolution = .resolving
        defer { statusRefreshInProgress = false }
        do {
            let info = try await Purchases.shared.customerInfo(fetchPolicy: .fetchCurrent)
            apply(info, userRequestedCheck: recheckPending)
        } catch {
            // Preserve any newer delegate result received during the fetch.
            guard previousRequest == latestCustomerInfoRequestDate else { return }
            entitlementResolution = isPro ? .resolved : .unknown
            statusIssue = .from(error, fallback: .statusUnavailable)
        }
    }

    @discardableResult
    func purchaseLifetime() async -> PurchaseOutcome {
        if debugEntitlementOverride { return .purchased }
        if let outcome = purchaseState.outcomeWithoutOrdering(isPro: isPro) { return outcome }
        guard isConfigured else {
            purchaseState = .failed
            return .failed
        }
        guard let package = lifetimePackage else {
            await loadOfferings()
            if let outcome = purchaseState.outcomeWithoutOrdering(isPro: isPro) { return outcome }
            guard let package = lifetimePackage else {
                purchaseState = .failed
                return .failed
            }
            return await purchase(package)
        }
        return await purchase(package)
    }

    func restore() async -> RestoreResult {
        if debugEntitlementOverride { return .restored }
        guard isConfigured else {
            return .failed(.optionsUnavailable)
        }
        if case .failed(let issue) = await beginStoreOperationWhenReady(.restore) {
            return .failed(issue)
        }
        operationIssue = nil
        defer {
            finishStoreOperation()
        }
        do {
            let info = try await Purchases.shared.restorePurchases()
            apply(info, userRequestedCheck: true)
            return isPro ? .restored : .nothingToRestore
        } catch {
            let issue = PurchaseIssue.from(error, fallback: .restoreFailed)
            operationIssue = issue
            return .failed(issue)
        }
    }

    nonisolated func purchases(_ purchases: Purchases, receivedUpdated customerInfo: CustomerInfo) {
        Task { @MainActor [weak self] in self?.apply(customerInfo) }
    }

    private func purchase(_ package: Package) async -> PurchaseOutcome {
        guard case .ready = await beginStoreOperationWhenReady(.purchase) else {
            return .failed
        }
        defer {
            finishStoreOperation()
        }
        // A delegate update can grant access while the offer or a foreground
        // refresh is still loading. Recheck after the last suspension point.
        if let outcome = purchaseState.outcomeWithoutOrdering(isPro: isPro) { return outcome }
        purchaseState = .purchasing
        DiagnosticLog.shared.record("purchase.started")
        operationIssue = nil
        do {
            let result = try await Purchases.shared.purchase(package: package)
            if result.userCancelled {
                if isPro { return .purchased }
                purchaseState = .idle
                DiagnosticLog.shared.record("purchase.cancelled")
                return .cancelled
            }
            apply(result.customerInfo)
            if isPro {
                purchaseState = .owned
                DiagnosticLog.shared.record("purchase.completed")
                return .purchased
            }
            if result.transaction == nil {
                purchaseState = .pending
                DiagnosticLog.shared.record("purchase.pending")
                return .pending
            }
            operationIssue = .restoreNeeded
            purchaseState = .failed
            return .failed
        } catch ErrorCode.purchaseCancelledError {
            if isPro { return .purchased }
            purchaseState = .idle
            DiagnosticLog.shared.record("purchase.cancelled")
            return .cancelled
        } catch ErrorCode.paymentPendingError {
            if isPro { return .purchased }
            purchaseState = .pending
            DiagnosticLog.shared.record("purchase.pending")
            return .pending
        } catch {
            if isPro { return .purchased }
            operationIssue = .from(error, fallback: .purchaseFailed)
            purchaseState = .failed
            DiagnosticLog.shared.record("purchase.failed")
            return .failed
        }
    }

    private func apply(_ info: CustomerInfo, userRequestedCheck: Bool = false) {
        let active = info.entitlements[entitlementID]?.isActive == true
        guard let state = purchaseState.applyingEntitlement(
            active: active,
            requestDate: info.requestDate,
            latestRequestDate: latestCustomerInfoRequestDate,
            userRequestedCheck: userRequestedCheck
        ) else {
            // A more recent response has already resolved access.
            entitlementResolution = .resolved
            return
        }
        latestCustomerInfoRequestDate = info.requestDate
        statusIssue = nil
        if active { operationIssue = nil }
        isPro = active
        UserDefaults.standard.set(isPro, forKey: cachedProKey)
        entitlementResolution = .resolved
        purchaseState = state
    }

    private func beginStoreOperationWhenReady(_ operation: PurchaseStoreOperation) async -> StoreOperationStartResult {
        guard storeOperation == nil else {
            operationIssue = .busy
            return .failed(.busy)
        }
        // Reserve the operation before awaiting status so repeated taps cannot
        // start competing purchases or restores during that wait.
        storeOperation = operation
        for _ in 0..<60 where statusRefreshInProgress {
            do {
                try await Task.sleep(for: .milliseconds(50))
            } catch {
                finishStoreOperation()
                return .failed(operation == .purchase ? .purchaseFailed : .restoreFailed)
            }
        }
        guard !statusRefreshInProgress else {
            statusIssue = .refreshing
            finishStoreOperation()
            return .failed(.refreshing)
        }
        return .ready
    }

    private func finishStoreOperation() {
        guard storeOperation != nil else { return }
        storeOperation = nil
        guard needsRefreshAfterStoreOperation else { return }
        needsRefreshAfterStoreOperation = false
        Task { @MainActor [weak self] in await self?.refreshStatus() }
    }

    nonisolated static func isValidPublicSDKKey(_ key: String) -> Bool {
        key.hasPrefix("appl_")
            && key.count > 10
            && !key.lowercased().contains("placeholder")
            && !key.lowercased().contains("your_")
    }

    nonisolated static func isLifetimePackage(
        packageIdentifier: String,
        productIdentifier: String
    ) -> Bool {
        let identifiers = "\(packageIdentifier) \(productIdentifier)".lowercased()
        return identifiers.contains("lifetime") || identifiers.contains("forever")
    }
}
