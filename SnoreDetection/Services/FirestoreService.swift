//
//  FirestoreService.swift
//  SnoreDetection
//

import FirebaseFirestore
import Foundation
import UIKit

@MainActor
final class FirestoreService {
    private let db = Firestore.firestore()

    func saveDebugProfile(userId: String) async {
        let data: [String: Any] = [
            "userId": userId,
            "name": "Debug user",
            "language": Locale.preferredLanguages.first ?? Locale.current.identifier,
            "appVersion": Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "unknown",
            "osVersion": ProcessInfo.processInfo.operatingSystemVersionString,
            "createdAt": FieldValue.serverTimestamp(),
            "lastActiveAt": FieldValue.serverTimestamp()
        ]

        do {
            try await db.collection("users").document(userId).setData(data, merge: true)
            print("✅ Perfil escrit a Firestore: users/\(userId)")
        } catch {
            print("❌ Error escrivint perfil a Firestore: \(error.localizedDescription)")
        }
    }

    func saveDevice(userId: String, fcmToken: String) async {
        let deviceId = UIDevice.current.identifierForVendor?.uuidString ?? "current-device"
        let data: [String: Any] = [
            "fcmToken": fcmToken,
            "tokenUpdatedAt": FieldValue.serverTimestamp(),
            "notificationsEnabled": true,
            "appVersion": Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "unknown",
            "osVersion": ProcessInfo.processInfo.operatingSystemVersionString,
            "language": Locale.preferredLanguages.first ?? Locale.current.identifier,
            "timeZone": TimeZone.current.identifier,
            "lastActiveAt": FieldValue.serverTimestamp()
        ]

        do {
            try await db.collection("users")
                .document(userId)
                .collection("devices")
                .document(deviceId)
                .setData(data, merge: true)

            print("✅ Dispositiu escrit a Firestore: users/\(userId)/devices/\(deviceId)")
        } catch {
            print("❌ Error escrivint dispositiu a Firestore: \(error.localizedDescription)")
        }
    }

    func updateSession(userId: String, subscription: [String: Any]) async {
        let data: [String: Any] = [
            "subscription": subscription,
            "lastActiveAt": FieldValue.serverTimestamp()
        ]

        do {
            try await db.collection("users").document(userId).setData(data, merge: true)
            print("✅ Sessió actualitzada a Firestore: users/\(userId)")
        } catch {
            print("❌ Error actualitzant la sessió a Firestore: \(error.localizedDescription)")
        }
    }

    func deleteUser(userId: String) async -> Bool {
        do {
            let devices = try await db.collection("users")
                .document(userId)
                .collection("devices")
                .getDocuments()

            for device in devices.documents {
                try await device.reference.delete()
            }

            try await db.collection("users").document(userId).delete()
            print("✅ Dades de l’usuari eliminades de Firestore: users/\(userId)")
            return true
        } catch {
            print("❌ Error eliminant l’usuari de Firestore: \(error.localizedDescription)")
            return false
        }
    }

    func updateProfile(userId: String, profile: [String: Any]) async -> Bool {
        let data: [String: Any] = [
            "profile": profile,
            "lastActiveAt": FieldValue.serverTimestamp()
        ]

        do {
            try await db.collection("users").document(userId).setData(data, merge: true)
            print("✅ Perfil actualitzat a Firestore: users/\(userId)")
            return true
        } catch {
            print("❌ Error actualitzant el perfil a Firestore: \(error.localizedDescription)")
            return false
        }
    }

    func saveOnboarding(
        userId: String,
        profile: [String: Any],
        permissions: [String: Any],
        subscription: [String: Any]
    ) async -> Bool {
        let data: [String: Any] = [
            "profile": profile,
            "permissions": permissions,
            "subscription": subscription,
            "onboardingVersion": 1,
            "onboardingCompletedAt": FieldValue.serverTimestamp(),
            "lastActiveAt": FieldValue.serverTimestamp()
        ]

        do {
            try await db.collection("users").document(userId).setData(data, merge: true)
            print("✅ Onboarding escrit a Firestore: users/\(userId)")
            return true
        } catch {
            print("❌ Error escrivint onboarding a Firestore: \(error.localizedDescription)")
            return false
        }
    }
}
