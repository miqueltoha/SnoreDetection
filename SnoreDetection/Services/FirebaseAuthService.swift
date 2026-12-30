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
}
