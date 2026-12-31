import Foundation
import StoreKit

@MainActor
final class SubscriptionManager: ObservableObject {
    static let monthlyProductID = "com.toha.healthysleep.premium.monthly"

    @Published private(set) var monthlyProduct: Product?
    @Published private(set) var isPremium = false
    @Published private(set) var isLoading = false
    @Published var errorMessage: String?

    private var transactionUpdatesTask: Task<Void, Never>?

    init() {
        transactionUpdatesTask = Task {
            await observeTransactionUpdates()
        }

        Task {
            await loadProduct()
            await refreshEntitlement()
        }
    }

    deinit {
        transactionUpdatesTask?.cancel()
    }

    func loadProduct() async {
        do {
            let products = try await Product.products(for: [Self.monthlyProductID])
            monthlyProduct = products.first

            if monthlyProduct == nil {
                errorMessage = "La subscripció encara no està disponible."
            }
        } catch {
            errorMessage = "No s'ha pogut carregar la subscripció."
            print("❌ Error carregant StoreKit: \(error.localizedDescription)")
        }
    }

    func purchaseMonthlySubscription() async -> Bool {
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        if monthlyProduct == nil {
            await loadProduct()
        }

        guard let monthlyProduct else {
            return false
        }

        do {
            let result = try await monthlyProduct.purchase()

            switch result {
            case .success(let verificationResult):
                let transaction = try checkVerified(verificationResult)
                await transaction.finish()
                await refreshEntitlement()
                return isPremium

            case .userCancelled:
                return false

            case .pending:
                errorMessage = "La compra està pendent de confirmació."
                return false

            @unknown default:
                return false
            }
        } catch {
            errorMessage = "No s'ha pogut completar la compra."
            print("❌ Error comprant la subscripció: \(error.localizedDescription)")
            return false
        }
    }

    func refreshEntitlement() async {
        var hasPremiumEntitlement = false

        for await verificationResult in Transaction.currentEntitlements {
            guard let transaction = try? checkVerified(verificationResult) else {
                continue
            }

            if transaction.productID == Self.monthlyProductID {
                hasPremiumEntitlement = true
            }
        }

        isPremium = hasPremiumEntitlement
    }

    private func observeTransactionUpdates() async {
        for await verificationResult in Transaction.updates {
            guard let transaction = try? checkVerified(verificationResult) else {
                continue
            }

            await transaction.finish()
            await refreshEntitlement()
        }
    }

    private func checkVerified<T>(_ result: VerificationResult<T>) throws -> T {
        switch result {
        case .unverified:
            throw SubscriptionError.failedVerification
        case .verified(let signedType):
            return signedType
        }
    }
}

private enum SubscriptionError: Error {
    case failedVerification
}
