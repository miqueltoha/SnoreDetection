//
//  PushNotificationManager.swift
//  SnoreDetection
//
//  Created by Miquel Toha Perera on 17/3/25.
//

import SwiftUI
import UIKit
import UserNotifications

@MainActor
class PushNotificationManager: ObservableObject {
    @Published var deviceToken: String?

    init() {}

    func requestLocalNotificationAuthorization() async -> Bool {
        do {
            let result = try await UNUserNotificationCenter.current().requestAuthorization(
                options: [.alert, .sound, .badge]
            )
            print(result ? "Permís concedit per notificacions locals" : "Permís denegat per notificacions locals")
            if result {
                UIApplication.shared.registerForRemoteNotifications()
            }
            return result
        } catch {
            print("Error demanant permís de notificacions: \(error.localizedDescription)")
            return false
        }
    }

    func updateDeviceToken(_ token: Data) {
        let tokenString = token.map { String(format: "%02x", $0) }.joined()
        deviceToken = tokenString
        print("Token APNs obtingut: \(tokenString)")
    }
}
