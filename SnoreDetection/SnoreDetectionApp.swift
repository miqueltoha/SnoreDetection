//
//  SnoreDetectionApp.swift
//  SnoreDetection
//
//  Created by Miquel Toha Perera on 17/3/25.
//

import SwiftUI
import UIKit
import UserNotifications
import FirebaseCore
import FirebaseMessaging

final class AppDelegate: NSObject, UIApplicationDelegate, UNUserNotificationCenterDelegate, MessagingDelegate {
    func application(
        _ application: UIApplication,
        didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]? = nil
    ) -> Bool {
        UNUserNotificationCenter.current().delegate = self
        Messaging.messaging().delegate = self

        return true
    }

    func application(
        _ application: UIApplication,
        didRegisterForRemoteNotificationsWithDeviceToken deviceToken: Data
    ) {
        Messaging.messaging().apnsToken = deviceToken
        let token = deviceToken.map { String(format: "%02x", $0) }.joined()
        print("✅ Token APNs obtingut: \(token)")
        NotificationCenter.default.post(
            name: Notification.Name("DidRegisterForRemoteNotifications"),
            object: deviceToken
        )
    }

    func application(
        _ application: UIApplication,
        didFailToRegisterForRemoteNotificationsWithError error: Error
    ) {
        print("❌ Error registrant APNs: \(error.localizedDescription)")
    }

    func messaging(_ messaging: Messaging, didReceiveRegistrationToken fcmToken: String?) {
        guard let fcmToken else {
            print("❌ Firebase no ha retornat cap token FCM")
            return
        }

        print("✅ Token FCM obtingut: \(fcmToken)")
        NotificationCenter.default.post(
            name: Notification.Name("DidReceiveFCMToken"),
            object: fcmToken
        )
    }

    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound, .badge])
    }
}

@main
struct SnoreDetectionApp: App {
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @StateObject private var appState = AppState()
    @StateObject private var sleepDataManager = SleepDataManager()
    @StateObject private var soundCatalogService = SoundCatalogService()
    @StateObject private var soundPlaybackManager = SoundPlaybackManager()
    @StateObject private var firebaseAuthService = FirebaseAuthService()
    @StateObject private var subscriptionManager = SubscriptionManager()
    @StateObject var toastManager = ToastManager()
    @Environment(\.scenePhase) private var scenePhase
    @State private var didSyncCurrentSession = false
    let persistenceController = PersistenceController.shared

    init() {
        FirebaseApp.configure()

        if #available(iOS 16.2, *) {
            LiveActivityManager.shared.endAllActivitiesImmediately()
        }
    }

    var body: some Scene {
        WindowGroup {
            ContentView()
                .environmentObject(appState)
                .environmentObject(sleepDataManager)
                .environmentObject(soundCatalogService)
                .environmentObject(soundPlaybackManager)
                .environmentObject(firebaseAuthService)
                .environmentObject(subscriptionManager)
                .environmentObject(toastManager)
                .task {
                    await firebaseAuthService.signInAndSyncDebugProfile()
                    syncCurrentSessionIfNeeded()
                }
                .onChange(of: scenePhase) { newPhase in
                    if newPhase == .active {
                        syncCurrentSessionIfNeeded()
                    } else if newPhase == .background {
                        didSyncCurrentSession = false
                    }
                }
                .onReceive(NotificationCenter.default.publisher(for: Notification.Name("DidReceiveFCMToken"))) { notification in
                    guard let token = notification.object as? String else {
                        return
                    }

                    Task {
                        await firebaseAuthService.receiveFCMToken(token)
                    }
                }
                .environment(\.managedObjectContext, persistenceController.container.viewContext)
                .onAppear {
                    NotificationCenter.default.addObserver(
                        forName: Notification.Name("DidRegisterForRemoteNotifications"),
                        object: nil,
                        queue: .main
                    ) { notification in
                        if let token = notification.object as? Data {
                            appState.pushNotificationManager.updateDeviceToken(token)
                        }
                    }
                }
                .onReceive(NotificationCenter.default.publisher(for: UIApplication.willTerminateNotification)) { _ in
                    if #available(iOS 16.2, *) {
                        LiveActivityManager.shared.endAllActivitiesImmediately()
                    }
                }
        }
    }

    private func syncCurrentSessionIfNeeded() {
        guard !didSyncCurrentSession else {
            return
        }

        didSyncCurrentSession = true
        Task { @MainActor in
            await subscriptionManager.refreshEntitlement()
            await firebaseAuthService.updateSession(subscription: subscriptionManager.subscriptionMetadata)
        }
    }
}
