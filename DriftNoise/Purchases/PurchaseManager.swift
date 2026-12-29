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
}

enum PurchaseEntitlementResolution: Equatable {
    case unknown
    case resolving
    case resolved
}

@MainActor
final class PurchaseManager: NSObject, ObservableObject, PurchasesDelegate {
    @Published private(set) var isConfigured = false
    @Published private(set) var isPro = false
    @Published private(set) var isLoading = false
    @Published private(set) var lifetimePackage: Package?
    @Published private(set) var purchaseState: PurchaseFlowState = .idle
    @Published private(set) var entitlementResolution: PurchaseEntitlementResolution = .unknown
    @Published private var offeringsIssue: PurchaseIssue?
    @Published private var statusIssue: PurchaseIssue?
    @Published private var operationIssue: PurchaseIssue?

    private var entitlementID = "Drift Pro"
    private var didConfigure = false
    private var debugEntitlementOverride = false
    private var storeOperationInProgress = false
    private var statusRefreshInProgress = false
    private var needsRefreshAfterStoreOperation = false
    private var latestCustomerInfoRequestDate: Date?
    private let cachedProKey = "drift.purchase.cachedLifetimePro"

    override init() {
        super.init()
        isPro = UserDefaults.standard.bool(forKey: cachedProKey)
    }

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
        guard isConfigured, !debugEntitlementOverride else { return }
        isLoading = true
        offeringsIssue = nil
        defer { isLoading = false }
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

    func refreshStatus() async {
        guard isConfigured, !debugEntitlementOverride else { return }
        if storeOperationInProgress {
            needsRefreshAfterStoreOperation = true
            return
        }
        guard !statusRefreshInProgress else { return }
        statusRefreshInProgress = true
        entitlementResolution = .resolving
        defer { statusRefreshInProgress = false }
        do {
            let info = try await Purchases.shared.customerInfo(fetchPolicy: .fetchCurrent)
            apply(info)
        } catch {
            entitlementResolution = isPro ? .resolved : .unknown
            statusIssue = .from(error, fallback: .statusUnavailable)
        }
    }

    @discardableResult
    func purchaseLifetime() async -> PurchaseOutcome {
        if debugEntitlementOverride { return .purchased }
        guard isConfigured else {
            purchaseState = .failed
            return .failed
        }
        guard let package = lifetimePackage else {
            await loadOfferings()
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
        guard await beginStoreOperationWhenReady() else {
            return .failed(statusRefreshInProgress ? .refreshing : .busy)
        }
        operationIssue = nil
        isLoading = true
        defer {
            isLoading = false
            finishStoreOperation()
        }
        do {
            let info = try await Purchases.shared.restorePurchases()
            apply(info)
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
        guard await beginStoreOperationWhenReady() else {
            operationIssue = statusRefreshInProgress ? .refreshing : .busy
            purchaseState = .failed
            return .failed
        }
        isLoading = true
        purchaseState = .purchasing
        DiagnosticLog.shared.record("purchase.started")
        operationIssue = nil
        defer {
            isLoading = false
            finishStoreOperation()
        }
        do {
            let result = try await Purchases.shared.purchase(package: package)
            if result.userCancelled {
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
            guard isPro else {
                operationIssue = .restoreNeeded
                purchaseState = .failed
                return .failed
            }
            purchaseState = .owned
            return .purchased
        } catch ErrorCode.purchaseCancelledError {
            purchaseState = .idle
            DiagnosticLog.shared.record("purchase.cancelled")
            return .cancelled
        } catch ErrorCode.paymentPendingError {
            purchaseState = .pending
            DiagnosticLog.shared.record("purchase.pending")
            return .pending
        } catch {
            operationIssue = .from(error, fallback: .purchaseFailed)
            purchaseState = .failed
            DiagnosticLog.shared.record("purchase.failed")
            return .failed
        }
    }

    private func apply(_ info: CustomerInfo) {
        if let latestCustomerInfoRequestDate,
           info.requestDate < latestCustomerInfoRequestDate {
            return
        }
        latestCustomerInfoRequestDate = info.requestDate
        statusIssue = nil
        isPro = info.entitlements[entitlementID]?.isActive == true
        if isPro { operationIssue = nil }
        UserDefaults.standard.set(isPro, forKey: cachedProKey)
        entitlementResolution = .resolved
        purchaseState = isPro ? .owned : (purchaseState == .owned ? .idle : purchaseState)
    }

    private func beginStoreOperationWhenReady() async -> Bool {
        for _ in 0..<60 where statusRefreshInProgress {
            try? await Task.sleep(for: .milliseconds(50))
        }
        guard !storeOperationInProgress, !statusRefreshInProgress else { return false }
        storeOperationInProgress = true
        return true
    }

    private func finishStoreOperation() {
        guard storeOperationInProgress else { return }
        storeOperationInProgress = false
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
