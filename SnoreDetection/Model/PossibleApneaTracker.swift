import Foundation

struct PossibleApneaEvent: Equatable, Sendable {
    let startTime: Date
    let endTime: Date
    let recoveryLabel: String
    let recoveryConfidence: Double

    var duration: TimeInterval {
        max(0, endTime.timeIntervalSince(startTime))
    }
}

final class PossibleApneaTracker {
    private let minimumPauseDuration: TimeInterval
    private let minimumConfidence: Double
    private let preSnoreWindow: TimeInterval
    private let recoverySnoreWindow: TimeInterval
    private let minimumSnoreCount: Int

    private var preSnoreTimes: [Date] = []
    private var pauseStartTime: Date?
    private var recoverySnoreTimes: [Date] = []
    private var recoveryLabel = ""
    private var recoveryConfidence = 0.0

    init(
        minimumPauseDuration: TimeInterval = 15,
        minimumConfidence: Double = 0.45,
        preSnoreWindow: TimeInterval = 10,
        recoverySnoreWindow: TimeInterval = 8,
        minimumSnoreCount: Int = 2
    ) {
        self.minimumPauseDuration = minimumPauseDuration
        self.minimumConfidence = minimumConfidence
        self.preSnoreWindow = preSnoreWindow
        self.recoverySnoreWindow = recoverySnoreWindow
        self.minimumSnoreCount = minimumSnoreCount
    }

    /// Detecta el patró:
    /// almenys 2 roncs en 10 s -> 15 s sense sons humans ->
    /// almenys 2 roncs en 8 s.
    func consume(
        label: String,
        confidence: Double,
        timestamp: Date
    ) -> PossibleApneaEvent? {
        guard confidence >= minimumConfidence else { return nil }

        if Self.isSnoring(label) {
            return consumeSnore(
                confidence: confidence,
                timestamp: timestamp,
                label: label
            )
        }

        if Self.isHumanSound(label) {
            // Qualsevol so humà durant la pausa invalida l'episodi.
            reset()
            return nil
        }

        // Els sons no humans no interrompen la pausa.
        return nil
    }

    /// No confirma cap episodi al final de la sessió sense roncs de recuperació.
    func finish(at timestamp: Date = Date()) -> PossibleApneaEvent? {
        reset()
        return nil
    }

    func reset() {
        preSnoreTimes.removeAll(keepingCapacity: true)
        pauseStartTime = nil
        recoverySnoreTimes.removeAll(keepingCapacity: true)
        recoveryLabel = ""
        recoveryConfidence = 0
    }

    private func consumeSnore(
        confidence: Double,
        timestamp: Date,
        label: String
    ) -> PossibleApneaEvent? {
        if let pauseStartTime {
            let pauseDuration = timestamp.timeIntervalSince(pauseStartTime)

            if pauseDuration < minimumPauseDuration {
                // Encara no hi ha prou pausa: aquest ronc reinicia la finestra.
                self.pauseStartTime = timestamp
                recoverySnoreTimes.removeAll(keepingCapacity: true)
                return nil
            }

            recoverySnoreTimes.append(timestamp)
            recoverySnoreTimes = recoverySnoreTimes.filter {
                timestamp.timeIntervalSince($0) <= recoverySnoreWindow
            }

            if recoverySnoreTimes.count == 1 {
                recoveryLabel = label
                recoveryConfidence = confidence
                return nil
            }

            if recoverySnoreTimes.count >= minimumSnoreCount {
                let event = PossibleApneaEvent(
                    startTime: pauseStartTime,
                    endTime: timestamp,
                    recoveryLabel: label,
                    recoveryConfidence: confidence
                )
                reset()
                return event
            }

            return nil
        }

        preSnoreTimes.append(timestamp)
        preSnoreTimes = preSnoreTimes.filter {
            timestamp.timeIntervalSince($0) <= preSnoreWindow
        }

        guard preSnoreTimes.count >= minimumSnoreCount else {
            return nil
        }

        // La pausa començarà a comptar després de l'últim ronc de l'episodi.
        pauseStartTime = timestamp
        recoverySnoreTimes.removeAll(keepingCapacity: true)
        return nil
    }

    private static func isSnoring(_ label: String) -> Bool {
        normalized(label) == "snoring"
    }

    private static func isHumanSound(_ label: String) -> Bool {
        let value = normalized(label)

        return [
            "snor", "breath", "breathing", "gasp", "pant", "wheeze", "respiration",
            "cough", "sneeze", "speech", "speaking", "conversation", "talking",
            "sing", "singing", "chant", "rap", "humming", "whisper", "laugh",
            "cry", "baby", "groan", "grunt", "yodel", "mantra"
        ].contains { value.contains($0) }
    }

    private static func normalized(_ label: String) -> String {
        label
            .lowercased()
            .replacingOccurrences(of: "_", with: " ")
            .replacingOccurrences(of: "-", with: " ")
    }
}
