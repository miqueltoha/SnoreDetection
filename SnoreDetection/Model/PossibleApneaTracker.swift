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

    private var lastRespiratorySoundTime: Date?
    private var pauseStartTime: Date?

    init(
        minimumPauseDuration: TimeInterval = 10,
        minimumConfidence: Double = 0.45
    ) {
        self.minimumPauseDuration = minimumPauseDuration
        self.minimumConfidence = minimumConfidence
    }

    func consume(
        label: String,
        confidence: Double,
        timestamp: Date
    ) -> PossibleApneaEvent? {
        guard confidence >= minimumConfidence else { return nil }

        if Self.isRespiratorySound(label) {
            let event = makeEventIfNeeded(
                recoveryLabel: label,
                recoveryConfidence: confidence,
                timestamp: timestamp
            )
            lastRespiratorySoundTime = timestamp
            pauseStartTime = nil
            return event
        }

        if pauseStartTime == nil, let lastRespiratorySoundTime {
            pauseStartTime = lastRespiratorySoundTime
        }

        return nil
    }

    func finish(at timestamp: Date = Date()) -> PossibleApneaEvent? {
        guard
            let pauseStartTime,
            timestamp.timeIntervalSince(pauseStartTime) >= minimumPauseDuration
        else {
            reset()
            return nil
        }

        let event = PossibleApneaEvent(
            startTime: pauseStartTime,
            endTime: timestamp,
            recoveryLabel: "Fi del seguiment",
            recoveryConfidence: 0
        )
        reset()
        return event
    }

    func reset() {
        lastRespiratorySoundTime = nil
        pauseStartTime = nil
    }

    private func makeEventIfNeeded(
        recoveryLabel: String,
        recoveryConfidence: Double,
        timestamp: Date
    ) -> PossibleApneaEvent? {
        guard
            let pauseStartTime,
            timestamp.timeIntervalSince(pauseStartTime) >= minimumPauseDuration
        else {
            return nil
        }

        return PossibleApneaEvent(
            startTime: pauseStartTime,
            endTime: timestamp,
            recoveryLabel: recoveryLabel,
            recoveryConfidence: recoveryConfidence
        )
    }

    private static func isRespiratorySound(_ label: String) -> Bool {
        let value = label
            .lowercased()
            .replacingOccurrences(of: "_", with: " ")
            .replacingOccurrences(of: "-", with: " ")

        return [
            "snor", "breath", "breathing", "gasp", "cough", "sneeze",
            "wheeze", "respiration"
        ].contains { value.contains($0) }
    }
}
