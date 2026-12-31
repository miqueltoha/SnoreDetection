//
//  SettingsView.swift
//  SnoreDetection
//

import SwiftUI
import StoreKit
import UIKit

struct SettingsView: View {
    @EnvironmentObject private var firebaseAuthService: FirebaseAuthService
    @EnvironmentObject private var subscriptionManager: SubscriptionManager
    @Environment(\.openURL) private var openURL

    @State private var showDeleteConfirmation = false
    @State private var isDeletingAccount = false
    @State private var settingsMessage: String?

    var body: some View {
        NavigationView {
            Form {
                Section {
                    NavigationLink {
                        ProfileView()
                    } label: {
                        Label {
                            VStack(alignment: .leading, spacing: 3) {
                                Text("Perfil")
                                Text("Nom, pes, alçada i any de naixement")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        } icon: {
                            Image(systemName: "person.fill")
                        }
                    }

                    Button {
                        openAppSettings()
                    } label: {
                        Label("Permisos", systemImage: "lock.shield")
                    }
                } header: {
                    Text("Les meves dades")
                }

                Section {
                    Button {
                        openPrivacyPolicy()
                    } label: {
                        Label("Veure privacitat", systemImage: "hand.raised")
                    }

                    Button {
                        restorePurchases()
                    } label: {
                        HStack {
                            Label("Restaurar compres", systemImage: "arrow.clockwise")
                            Spacer()

                            if subscriptionManager.isLoading {
                                ProgressView()
                            }
                        }
                    }
                    .disabled(subscriptionManager.isLoading)

                    Button(role: .destructive) {
                        showDeleteConfirmation = true
                    } label: {
                        Label("Eliminar compte", systemImage: "trash")
                    }
                    .disabled(isDeletingAccount)
                } header: {
                    Text("Privacitat i compres")
                }

                Section {
                    HStack {
                        Text("Versió")
                        Spacer()
                        Text(appVersion)
                            .foregroundStyle(.secondary)
                    }

                    Button {
                        openSupportEmail()
                    } label: {
                        Label("Ajuda i contacte", systemImage: "envelope")
                    }

                    Button {
                        requestAppReview()
                    } label: {
                        Label("Valorar Healthy Sleep", systemImage: "star")
                    }
                } header: {
                    Text("Sobre Healthy Sleep")
                }

                if let settingsMessage {
                    Section {
                        Text(settingsMessage)
                            .font(.footnote)
                            .foregroundStyle(settingsMessage.hasPrefix("No") ? .red : .green)
                    }
                }
            }
            .navigationTitle("Configuració")
            .alert("Eliminar compte?", isPresented: $showDeleteConfirmation) {
                Button("Eliminar definitivament", role: .destructive) {
                    deleteAccount()
                }
                Button("Cancel·lar", role: .cancel) {}
            } message: {
                Text("S’eliminaran les dades associades al teu identificador anònim. Aquesta acció no es pot desfer.")
            }
        }
    }

    private var appVersion: String {
        Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "—"
    }

    private func restorePurchases() {
        settingsMessage = nil

        Task { @MainActor in
            let didRestore = await subscriptionManager.restorePurchases()
            settingsMessage = didRestore
                ? "Compres sincronitzades"
                : "No s’han pogut restaurar les compres"
        }
    }

    private func deleteAccount() {
        isDeletingAccount = true
        settingsMessage = nil

        Task { @MainActor in
            let didDelete = await firebaseAuthService.deleteAccount()
            isDeletingAccount = false

            if didDelete {
                PersistenceController.shared.deleteAllData()
                UserDefaults.standard.clearUserData()
                settingsMessage = "Compte eliminat"
            } else {
                settingsMessage = "No s’ha pogut eliminar el compte"
            }
        }
    }

    private func openPrivacyPolicy() {
        guard let url = PrivacyPolicyURL.current else {
            return
        }

        openURL(url)
    }

    private func openSupportEmail() {
        guard let url = URL(string: "mailto:miquelt@live.com") else {
            return
        }

        openURL(url)
    }

    private func requestAppReview() {
        guard let windowScene = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .first(where: { $0.activationState == .foregroundActive }) else {
            return
        }

        SKStoreReviewController.requestReview(in: windowScene)
    }

    private func openAppSettings() {
        guard let settingsURL = URL(string: UIApplication.openSettingsURLString) else {
            return
        }

        UIApplication.shared.open(settingsURL)
    }
}
