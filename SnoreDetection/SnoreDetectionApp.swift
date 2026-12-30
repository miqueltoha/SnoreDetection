//
//  SnoreDetectionApp.swift
//  SnoreDetection
//
//  Created by Miquel Toha Perera on 17/3/25.
//

import SwiftUI
import UIKit

@main
struct SnoreDetectionApp: App {
  @StateObject private var appState = AppState()
  @StateObject private var sleepDataManager = SleepDataManager()
  @StateObject private var soundCatalogService = SoundCatalogService()
  @StateObject private var soundPlaybackManager = SoundPlaybackManager()
  @StateObject var toastManager = ToastManager()
  let persistenceController = PersistenceController.shared

  init() {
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
        .environmentObject(toastManager)
        .environment(\.managedObjectContext, persistenceController.container.viewContext)
        .onAppear {
          NotificationCenter.default.addObserver(forName: Notification.Name("DidRegisterForRemoteNotifications"), object: nil, queue: .main) { notification in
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
}
