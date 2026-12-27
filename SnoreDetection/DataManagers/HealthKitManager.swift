import Foundation
import HealthKit

@MainActor
final class HealthKitManager {
    private let healthStore = HKHealthStore()

    private var readTypes: Set<HKObjectType> {
        var types = Set<HKObjectType>()

        if let sleepAnalysis = HKObjectType.categoryType(forIdentifier: .sleepAnalysis) {
            types.insert(sleepAnalysis)
        }
        if let heartRate = HKObjectType.quantityType(forIdentifier: .heartRate) {
            types.insert(heartRate)
        }
        if let heartRateVariability = HKObjectType.quantityType(
            forIdentifier: .heartRateVariabilitySDNN
        ) {
            types.insert(heartRateVariability)
        }

        return types
    }

    var isHealthDataAvailable: Bool {
        HKHealthStore.isHealthDataAvailable()
    }

    func requestReadAuthorization() async -> Bool {
        guard isHealthDataAvailable else {
            return false
        }

        do {
            try await healthStore.requestAuthorization(toShare: [], read: readTypes)
            return true
        } catch {
            print("No s'ha pogut autoritzar HealthKit: \\(error.localizedDescription)")
            return false
        }
    }
}
