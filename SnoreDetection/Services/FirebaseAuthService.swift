//
//  FirebaseAuthService.swift
//  SnoreDetection
//

import FirebaseAuth
import Foundation

@MainActor
final class FirebaseAuthService: ObservableObject {
    @Published private(set) var userId: String?
    @Published private(set) var errorMessage: String?

    private let firestoreService = FirestoreService()
    private var pendingFCMToken: String?

    func signInAndSyncDebugProfile() async {
        do {
            let user: User

            if let currentUser = Auth.auth().currentUser {
                user = currentUser
                print("✅ Usuari Firebase recuperat: \(user.uid)")
            } else {
                let result = try await Auth.auth().signInAnonymously()
                user = result.user
                print("✅ Usuari anònim creat: \(user.uid)")
            }

            userId = user.uid
            errorMessage = nil
            await firestoreService.saveDebugProfile(userId: user.uid)

            if let pendingFCMToken {
                await firestoreService.saveDevice(userId: user.uid, fcmToken: pendingFCMToken)
                self.pendingFCMToken = nil
            }
        } catch {
            errorMessage = error.localizedDescription
            print("❌ Error autenticant amb Firebase: \(error.localizedDescription)")
        }
    }

    func receiveFCMToken(_ token: String) async {
        pendingFCMToken = token

        guard let userId else {
            return
        }

        await firestoreService.saveDevice(userId: userId, fcmToken: token)
        pendingFCMToken = nil
    }

    func updateSession(subscription: [String: Any]) async {
        if userId == nil {
            await signInAndSyncDebugProfile()
        }

        guard let userId else {
            print("❌ No s'ha pogut actualitzar la sessió: falta l'usuari anònim")
            return
        }

        await firestoreService.updateSession(userId: userId, subscription: subscription)
    }

    func updateProfile(profile: [String: Any]) async -> Bool {
        if userId == nil {
            await signInAndSyncDebugProfile()
        }

        guard let userId else {
            print("❌ No s'ha pogut actualitzar el perfil: falta l'usuari anònim")
            return false
        }

        return await firestoreService.updateProfile(userId: userId, profile: profile)
    }

    func deleteAccount() async -> Bool {
        guard let user = Auth.auth().currentUser else {
            return true
        }

        let didDeleteFirestoreData = await firestoreService.deleteUser(userId: user.uid)
        guard didDeleteFirestoreData else {
            return false
        }

        do {
            try await user.delete()
            try Auth.auth().signOut()
            userId = nil
            errorMessage = nil
            return true
        } catch {
            errorMessage = error.localizedDescription
            print("❌ Error eliminant el compte anònim: \(error.localizedDescription)")
            return false
        }
    }

    func saveOnboarding(
        profile: [String: Any],
        permissions: [String: Any],
        subscription: [String: Any]
    ) async -> Bool {
        if userId == nil {
            await signInAndSyncDebugProfile()
        }

        guard let userId else {
            print("❌ No s'ha pogut guardar l'onboarding: falta l'usuari anònim")
            return false
        }

        return await firestoreService.saveOnboarding(
            userId: userId,
            profile: profile,
            permissions: permissions,
            subscription: subscription
        )
    }
}
