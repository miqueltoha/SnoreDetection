import AVFAudio
import SwiftUI

struct ActivationCarouselView: View {
    let onComplete: () -> Void

    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var subscriptionManager: SubscriptionManager

    @AppStorage("onboardingBirthYear") private var birthYear = 1990
    @AppStorage("onboardingWeight") private var weight = 70.0
    @AppStorage("onboardingHeight") private var height = 170.0
    @State private var bedtime = UserDefaults.standard.object(forKey: "onboardingBedtime") as? Date ?? Date()

    @State private var selectedPage = 0
    @State private var isRequestingPermission = false

    private let subscriptionPage = 9

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color(red: 0.08, green: 0.01, blue: 0.18), Color.purple.opacity(0.9)],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()

            VStack(spacing: 0) {
                HStack {
                    if selectedPage > 0 {
                        Button("Enrere") {
                            withAnimation { selectedPage -= 1 }
                        }
                        .foregroundStyle(.white.opacity(0.8))
                    }

                    Spacer()

                    Text("\(selectedPage + 1)/\(subscriptionPage + 1)")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.white.opacity(0.7))
                }
                .padding(.horizontal, 24)
                .padding(.top, 16)

                ScrollView {
                    pageContent
                        .padding(.horizontal, 24)
                        .padding(.top, 28)
                        .padding(.bottom, 24)
                }

                Button(action: handlePrimaryAction) {
                    if isRequestingPermission || subscriptionManager.isLoading {
                        ProgressView()
                            .tint(.black)
                            .frame(maxWidth: .infinity)
                    } else {
                        Text(primaryButtonTitle)
                            .font(.headline)
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 16)
                    }
                }
                .buttonStyle(.borderedProminent)
                .tint(.white)
                .foregroundStyle(.black)
                .controlSize(.large)
                .disabled(isRequestingPermission || subscriptionManager.isLoading)
                .padding(.horizontal, 24)
                .padding(.bottom, 24)
            }
        }
        .preferredColorScheme(.dark)
        .onChange(of: bedtime) { newValue in
            UserDefaults.standard.set(newValue, forKey: "onboardingBedtime")
        }
    }

    @ViewBuilder
    private var pageContent: some View {
        switch selectedPage {
        case 0:
            InformationPage(
                systemImage: "moon.zzz.fill",
                title: "Benvingut a Healthy Sleep",
                message: "El teu assistent de son per entendre millor el descans, els roncs i els sons de la nit.",
                accentColor: .orange
            )
        case 1:
            InformationPage(
                systemImage: "lock.shield.fill",
                title: "Respectem la teva privacitat",
                message: "Les dades de son es processen al teu dispositiu i només se sincronitzen amb iCloud si tu ho decideixes.",
                accentColor: .purple
            )
        case 2:
            ProfilePage(
                birthYear: $birthYear,
                weight: $weight,
                height: $height
            )
        case 3:
            BedtimePage(bedtime: $bedtime)
        case 4:
            PermissionPage(
                systemImage: "heart.fill",
                title: "Salut d’Apple",
                message: "Pots permetre l’accés a les dades de son i salut per complementar l’anàlisi.",
                isOptional: true
            )
        case 5:
            PermissionPage(
                systemImage: "bell.badge.fill",
                title: "No et perdis els informes",
                message: "Healthy Sleep pot avisar-te quan hi hagi conclusions i informes importants.",
                isOptional: true
            )
        case 6:
            PermissionPage(
                systemImage: "mic.fill",
                title: "Descobreix els sons de la nit",
                message: "El micròfon és necessari per gravar i analitzar roncs, converses i altres sons mentre dorms.",
                isOptional: false
            )
        case 7:
            InformationPage(
                systemImage: "icloud.and.arrow.up.fill",
                title: "Les teves dades, sempre disponibles",
                message: "CloudKit permet sincronitzar les dades de Core Data entre els teus dispositius Apple sense crear cap compte a Healthy Sleep.",
                accentColor: .cyan
            )
        case 8:
            SafetyPage()
        default:
            SubscriptionPage(
                priceText: subscriptionManager.monthlyProduct?.displayPrice ?? "—",
                isPremium: subscriptionManager.isPremium,
                errorMessage: subscriptionManager.errorMessage
            )
        }
    }

    private var primaryButtonTitle: String {
        if selectedPage == subscriptionPage {
            return subscriptionManager.isPremium ? "Continuar" : "Començar la prova gratuïta"
        }

        return selectedPage == 0 ? "Començar" : "Continuar"
    }

    private func handlePrimaryAction() {
        guard selectedPage < subscriptionPage else {
            if subscriptionManager.isPremium {
                onComplete()
                return
            }

            Task {
                let didSubscribe = await subscriptionManager.purchaseMonthlySubscription()
                if didSubscribe {
                    onComplete()
                }
            }
            return
        }

        switch selectedPage {
        case 4:
            requestHealthKit()
        case 5:
            requestNotifications()
        case 6:
            requestMicrophone()
        default:
            advance()
        }
    }

    private func advance() {
        withAnimation(.easeInOut(duration: 0.25)) {
            selectedPage += 1
        }
    }

    private func requestHealthKit() {
        isRequestingPermission = true
        Task {
            let healthKitManager = HealthKitManager()
            _ = await healthKitManager.requestReadAuthorization()
            isRequestingPermission = false
            advance()
        }
    }

    private func requestNotifications() {
        isRequestingPermission = true
        Task {
            _ = await appState.pushNotificationManager.requestLocalNotificationAuthorization()
            isRequestingPermission = false
            advance()
        }
    }

    private func requestMicrophone() {
        isRequestingPermission = true
        AVAudioSession.sharedInstance().requestRecordPermission { _ in
            Task { @MainActor in
                isRequestingPermission = false
                advance()
            }
        }
    }
}

private struct InformationPage: View {
    let systemImage: String
    let title: String
    let message: String
    let accentColor: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            Spacer(minLength: 80)

            Image(systemName: systemImage)
                .font(.system(size: 62, weight: .semibold))
                .foregroundStyle(accentColor)
                .frame(width: 132, height: 132)
                .background(accentColor.opacity(0.18))
                .clipShape(Circle())
                .accessibilityHidden(true)

            Text(title)
                .font(.largeTitle.bold())
                .foregroundStyle(.white)

            Text(message)
                .font(.title3)
                .foregroundStyle(.white.opacity(0.8))
                .fixedSize(horizontal: false, vertical: true)

            Spacer(minLength: 120)
        }
    }
}

private struct ProfilePage: View {
    @Binding var birthYear: Int
    @Binding var weight: Double
    @Binding var height: Double

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            PageHeader(systemImage: "person.crop.circle.badge.checkmark", title: "Anàlisi personalitzat", message: "Algunes dades bàsiques ens ajuden a contextualitzar millor els resultats.")

            Group {
                Stepper("Any de naixement: \(birthYear)", value: $birthYear, in: 1920...2010)
                Stepper("Pes: \(weight, specifier: "%.0f") kg", value: $weight, in: 30...250, step: 1)
                Stepper("Alçada: \(height, specifier: "%.0f") cm", value: $height, in: 100...230, step: 1)
            }
            .padding()
            .background(.white.opacity(0.1))
            .clipShape(RoundedRectangle(cornerRadius: 16))

            Spacer(minLength: 120)
        }
    }
}

private struct BedtimePage: View {
    @Binding var bedtime: Date

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            PageHeader(systemImage: "bed.double.fill", title: "Hora de dormir", message: "A quina hora acostumes a anar a dormir?")

            DatePicker("Hora habitual", selection: $bedtime, displayedComponents: .hourAndMinute)
                .datePickerStyle(.wheel)
                .labelsHidden()
                .frame(maxWidth: .infinity)
                .background(.white.opacity(0.1))
                .clipShape(RoundedRectangle(cornerRadius: 16))

            Text("Les sessions que finalitzin després d’aquesta hora es mostraran al dia següent.")
                .font(.headline)
                .foregroundStyle(.orange)

            Spacer(minLength: 100)
        }
    }
}

private struct PermissionPage: View {
    let systemImage: String
    let title: String
    let message: String
    let isOptional: Bool

    var body: some View {
        InformationPage(
            systemImage: systemImage,
            title: title,
            message: message + (isOptional ? " Pots continuar sense activar-lo." : ""),
            accentColor: isOptional ? .orange : .pink
        )
    }
}

private struct SafetyPage: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            PageHeader(systemImage: "heart.fill", title: "La teva seguretat importa", message: "Abans de continuar, tingues en compte:")

            SafetyRow(text: "Tots els resultats són estimacions.")
            SafetyRow(text: "Healthy Sleep no és una aplicació mèdica i no diagnostica cap malaltia.")
            SafetyRow(text: "Consulta un professional sanitari si tens qualsevol preocupació.")

            Spacer(minLength: 100)
        }
    }
}

private struct SafetyRow: View {
    let text: String

    var body: some View {
        Label(text, systemImage: "checkmark")
            .font(.title3)
            .foregroundStyle(.white)
            .tint(.pink)
    }
}

private struct PageHeader: View {
    let systemImage: String
    let title: String
    let message: String

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            Image(systemName: systemImage)
                .font(.system(size: 58, weight: .semibold))
                .foregroundStyle(.orange)
                .frame(width: 120, height: 120)
                .background(.white.opacity(0.12))
                .clipShape(Circle())
                .accessibilityHidden(true)

            Text(title)
                .font(.largeTitle.bold())
                .foregroundStyle(.white)

            Text(message)
                .font(.title3)
                .foregroundStyle(.white.opacity(0.8))
        }
    }
}

private struct SubscriptionPage: View {
    let priceText: String
    let isPremium: Bool
    let errorMessage: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 22) {
            PageHeader(
                systemImage: "crown.fill",
                title: "Comença la prova gratuïta",
                message: "Gaudeix de totes les funcions avançades de Healthy Sleep."
            )

            VStack(alignment: .leading, spacing: 12) {
                Label("7 dies de prova gratuïta", systemImage: "checkmark.circle.fill")
                Label("Després, \(priceText) al mes", systemImage: "creditcard.fill")
                Label("La subscripció es renova automàticament", systemImage: "arrow.clockwise")
                Label("T’avisarem abans que acabi la prova", systemImage: "bell.fill")
            }
            .font(.headline)
            .foregroundStyle(.white)
            .padding()
            .background(.white.opacity(0.12))
            .clipShape(RoundedRectangle(cornerRadius: 18))

            Text("Pots cancel·lar-la en qualsevol moment des de la configuració del teu Apple ID.")
                .font(.footnote)
                .foregroundStyle(.white.opacity(0.7))

            if let errorMessage, !errorMessage.isEmpty {
                Text(errorMessage)
                    .foregroundStyle(.red)
            }

            Spacer(minLength: 80)
        }
    }
}
