import Foundation
import HealthKit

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
            print("No s'ha pogut autoritzar HealthKit: \(error.localizedDescription)")
            return false
        }
    }

    func logLatestSleepData(last hours: Double = 24) async {
        guard isHealthDataAvailable else {
            print("HealthKit no està disponible en aquest dispositiu")
            return
        }

        guard let sleepType = HKObjectType.categoryType(forIdentifier: .sleepAnalysis) else {
            print("No s'ha pogut obtenir el tipus sleepAnalysis")
            return
        }

        let endDate = Date()
        let startDate = endDate.addingTimeInterval(-hours * 60 * 60)
        let predicate = HKQuery.predicateForSamples(
            withStart: startDate,
            end: endDate,
            options: []
        )
        let sortDescriptors = [
            NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: true)
        ]

        do {
            let samples: [HKCategorySample] = try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<[HKCategorySample], Error>) in
                let query = HKSampleQuery(
                    sampleType: sleepType,
                    predicate: predicate,
                    limit: 200,
                    sortDescriptors: sortDescriptors
                ) { _, results, error in
                    if let error {
                        continuation.resume(throwing: error)
                    } else {
                        continuation.resume(returning: (results as? [HKCategorySample]) ?? [])
                    }
                }
                healthStore.execute(query)
            }

            print("HealthKit: dades de son disponibles en les últimes \(Int(hours)) hores: \(samples.count) mostres")

            if samples.isEmpty {
                print("HealthKit: no hi ha fases de son disponibles en aquest interval")
                return
            }

            for sample in samples {
                let stage = sleepStageName(for: sample.value)
                let duration = sample.endDate.timeIntervalSince(sample.startDate) / 60
                let durationText = duration.formatted(.number.precision(.fractionLength(1)))
                print(
                    "HealthKit son: \(stage) · " +
                    "\(sample.startDate.formatted(date: .abbreviated, time: .shortened)) → " +
                    "\(sample.endDate.formatted(date: .abbreviated, time: .shortened)) · " +
                    "\(durationText) min"
                )
            }
        } catch {
            print("No s'han pogut consultar les dades de son de HealthKit: \(error.localizedDescription)")
        }
    }

    func logMostRecentSleepDay(searchingLastDays: Int = 30) async {
        guard isHealthDataAvailable else {
            print("HealthKit no està disponible en aquest dispositiu")
            return
        }

        guard let sleepType = HKObjectType.categoryType(forIdentifier: .sleepAnalysis) else {
            print("No s'ha pogut obtenir el tipus sleepAnalysis")
            return
        }

        let calendar = Calendar.current
        let endDate = Date()
        let searchStartDate = calendar.date(
            byAdding: .day,
            value: -searchingLastDays,
            to: endDate
        ) ?? endDate.addingTimeInterval(-30 * 24 * 60 * 60)

        let predicate = HKQuery.predicateForSamples(
            withStart: searchStartDate,
            end: endDate,
            options: []
        )
        let sortDescriptors = [
            NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: false)
        ]

        do {
            let samples: [HKCategorySample] = try await withCheckedThrowingContinuation {
                (continuation: CheckedContinuation<[HKCategorySample], Error>) in
                let query = HKSampleQuery(
                    sampleType: sleepType,
                    predicate: predicate,
                    limit: 500,
                    sortDescriptors: sortDescriptors
                ) { _, results, error in
                    if let error {
                        continuation.resume(throwing: error)
                    } else {
                        continuation.resume(returning: (results as? [HKCategorySample]) ?? [])
                    }
                }
                healthStore.execute(query)
            }

            guard let latestSample = samples.first else {
                print("HealthKit: no s'han trobat dades de son en els últims \(searchingLastDays) dies")
                return
            }

            let latestDay = calendar.startOfDay(for: latestSample.startDate)
            let nextDay = calendar.date(byAdding: .day, value: 1, to: latestDay) ?? latestDay
            let latestDaySamples = samples.filter {
                $0.startDate < nextDay && $0.endDate >= latestDay
            }.sorted {
                $0.startDate < $1.startDate
            }

            print(
                "HealthKit: darrer dia amb dades de son: " +
                "\(latestDay.formatted(date: .complete, time: .omitted)) " +
                "(\(latestDaySamples.count) mostres)"
            )

            for sample in latestDaySamples {
                let stage = sleepStageName(for: sample.value)
                let duration = sample.endDate.timeIntervalSince(sample.startDate) / 60
                let durationText = duration.formatted(.number.precision(.fractionLength(1)))
                print(
                    "HealthKit son: \(stage) · " +
                    "\(sample.startDate.formatted(date: .abbreviated, time: .shortened)) → " +
                    "\(sample.endDate.formatted(date: .abbreviated, time: .shortened)) · " +
                    "\(durationText) min"
                )
            }

            let sleepStart = latestDaySamples.map(\.startDate).min() ?? latestDay
            let sleepEnd = latestDaySamples.map(\.endDate).max() ?? nextDay
            await logHeartRate(from: sleepStart, to: sleepEnd, sleepSamples: latestDaySamples)
        } catch {
            print("No s'han pogut consultar les dades de son de HealthKit: \(error.localizedDescription)")
        }
    }

    private func logHeartRate(
        from startDate: Date,
        to endDate: Date,
        sleepSamples: [HKCategorySample]
    ) async {
        guard let heartRateType = HKObjectType.quantityType(forIdentifier: .heartRate) else {
            print("HealthKit: no s'ha pogut obtenir el tipus de freqüència cardíaca")
            return
        }

        let predicate = HKQuery.predicateForSamples(
            withStart: startDate,
            end: endDate,
            options: []
        )
        let sortDescriptors = [
            NSSortDescriptor(key: HKSampleSortIdentifierStartDate, ascending: true)
        ]

        do {
            let samples: [HKQuantitySample] = try await withCheckedThrowingContinuation {
                (continuation: CheckedContinuation<[HKQuantitySample], Error>) in
                let query = HKSampleQuery(
                    sampleType: heartRateType,
                    predicate: predicate,
                    limit: 500,
                    sortDescriptors: sortDescriptors
                ) { _, results, error in
                    if let error {
                        continuation.resume(throwing: error)
                    } else {
                        continuation.resume(returning: (results as? [HKQuantitySample]) ?? [])
                    }
                }
                healthStore.execute(query)
            }

            guard !samples.isEmpty else {
                print("HealthKit: no hi ha pulsacions registrades durant aquesta nit")
                return
            }

            let unit = HKUnit(from: "count/min")
            let values = samples.map { $0.quantity.doubleValue(for: unit) }
            let numberFormatter = FloatingPointFormatStyle<Double>.number
                .precision(.fractionLength(1))

            logHeartRateSummary(
                title: "nit sencera",
                values: values,
                numberFormatter: numberFormatter
            )

            for sleepSample in sleepSamples {
                let phaseSamples = samples.filter {
                    $0.startDate < sleepSample.endDate &&
                    $0.endDate > sleepSample.startDate
                }

                guard !phaseSamples.isEmpty else { continue }

                let phaseValues = phaseSamples.map {
                    $0.quantity.doubleValue(for: unit)
                }

                logHeartRateSummary(
                    title: sleepStageName(for: sleepSample.value),
                    values: phaseValues,
                    numberFormatter: numberFormatter
                )
            }
        } catch {
            print(
                "No s'han pogut consultar les pulsacions de HealthKit: " +
                "\(error.localizedDescription)"
            )
        }
    }

    private func logHeartRateSummary(
        title: String,
        values: [Double],
        numberFormatter: FloatingPointFormatStyle<Double>
    ) {
        guard !values.isEmpty else { return }

        let minimum = values.min() ?? 0
        let maximum = values.max() ?? 0
        let average = values.reduce(0, +) / Double(values.count)

        print(
            "HealthKit pulsacions [\(title)]: \(values.count) mostres · " +
            "mín \(minimum.formatted(numberFormatter)) bpm · " +
            "mitjana \(average.formatted(numberFormatter)) bpm · " +
            "màx \(maximum.formatted(numberFormatter)) bpm"
        )
    }

    private func sleepStageName(for rawValue: Int) -> String {
        if #available(iOS 16.0, *) {
            switch rawValue {
            case HKCategoryValueSleepAnalysis.inBed.rawValue:
                return "En llit"
            case HKCategoryValueSleepAnalysis.awake.rawValue:
                return "Despert"
            case HKCategoryValueSleepAnalysis.asleepCore.rawValue:
                return "Core"
            case HKCategoryValueSleepAnalysis.asleepDeep.rawValue:
                return "Deep"
            case HKCategoryValueSleepAnalysis.asleepREM.rawValue:
                return "REM"
            case HKCategoryValueSleepAnalysis.asleepUnspecified.rawValue:
                return "Son no especificat"
            default:
                return "Valor desconegut (\(rawValue))"
            }
        }

        switch rawValue {
        case HKCategoryValueSleepAnalysis.inBed.rawValue:
            return "En llit"
        case HKCategoryValueSleepAnalysis.awake.rawValue:
            return "Despert"
        default:
            return "Son (iOS 15)"
        }
    }
}
