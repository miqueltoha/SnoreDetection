import ActivityKit
import Foundation

@available(iOS 16.2, *)
@MainActor
final class LiveActivityManager {
    static let shared = LiveActivityManager()

    private var activity: Activity<SnoreLiveActivityAttributes>?
    private var lastUpdate = Date.distantPast
    // Les dades de soroll i l'últim so s'actualitzen com a màxim una vegada per minut.
    // Els esdeveniments importants poden forçar una actualització immediata.
    private let minimumUpdateInterval: TimeInterval = 60

    private init() {}

    func start(
        sessionStart: Date,
        state: SnoreLiveActivityAttributes.ContentState
    ) {
        guard ActivityAuthorizationInfo().areActivitiesEnabled else {
            print("Live Activity no està autoritzada")
            return
        }

        endExistingActivityIfNeeded()

        let content = ActivityContent(
            state: state,
            staleDate: nil
        )

        do {
            activity = try Activity.request(
                attributes: SnoreLiveActivityAttributes(sessionStart: sessionStart),
                content: content,
                pushType: nil
            )
            lastUpdate = .distantPast
            if let activity {
                print("Live Activity iniciada: \(activity.id)")
            }
        } catch {
            activity = nil
            print("No s'ha pogut iniciar la Live Activity: \(error.localizedDescription)")
        }
    }

    func update(
        state: SnoreLiveActivityAttributes.ContentState,
        force: Bool = false
    ) {
        guard let activity else {
            print("Live Activity no disponible per actualitzar")
            return
        }

        let now = Date()
        guard force || now.timeIntervalSince(lastUpdate) >= minimumUpdateInterval else {
            return
        }

        lastUpdate = now
        let content = ActivityContent(
            state: state,
            staleDate: nil
        )

        Task {
            await activity.update(content)
            print("Live Activity actualitzada: \(state.latestSound), RMS=\(state.backgroundNoise)")
        }
    }

    func end(state: SnoreLiveActivityAttributes.ContentState) {
        guard let activity else {
            self.activity = nil
            return
        }

        self.activity = nil
        let content = ActivityContent(
            state: state,
            staleDate: nil
        )

        Task {
            await activity.end(content, dismissalPolicy: .immediate)
            print("Live Activity finalitzada")
        }
    }

    /// Elimina qualsevol Live Activity que hagi quedat activa després que
    /// el procés anterior de l'app fos finalitzat.
    func endAllActivitiesImmediately() {
        let activities = Activity<SnoreLiveActivityAttributes>.activities
        activity = nil

        guard !activities.isEmpty else {
            return
        }

        Task {
            for activity in activities {
                await activity.end(nil, dismissalPolicy: .immediate)
            }
            print("Live Activities antigues eliminades: \(activities.count)")
        }
    }

    private func endExistingActivityIfNeeded() {
        guard let existingActivity = Activity<SnoreLiveActivityAttributes>.activities.first else {
            return
        }

        Task {
            await existingActivity.end(nil, dismissalPolicy: .immediate)
        }
        activity = nil
    }
}
