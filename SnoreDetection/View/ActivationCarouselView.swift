import AVFAudio
import SwiftUI

struct ActivationCarouselView: View {
    let onComplete: () -> Void

    @EnvironmentObject private var appState: AppState
    @EnvironmentObject private var firebaseAuthService: FirebaseAuthService
    @EnvironmentObject private var subscriptionManager: SubscriptionManager

    @AppStorage("onboardingNickname") private var nickname = ""
    @AppStorage("onboardingBirthYear") private var birthYear = 1990
    @AppStorage("onboardingWeightKg") private var weightKg = 70.0
    @AppStorage("onboardingHeightCm") private var heightCm = 170.0
    @AppStorage("onboardingWeightUnit") private var weightUnit = "kg"
    @AppStorage("onboardingHeightUnit") private var heightUnit = "cm"
    @State private var bedtime = UserDefaults.standard.object(forKey: "onboardingBedtime") as? Date ?? Date()

    @State private var selectedPage = 0
    @State private var isRequestingPermission = false
    @State private var healthKitAuthorized = false
    @State private var notificationsAuthorized = false
    @State private var microphoneAuthorized = false
    @State private var locationAuthorized = false
    @State private var onboardingSyncError: String?

    private let subscriptionPage = 10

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
                        Button {
                            withAnimation { selectedPage -= 1 }
                        } label: {
                            Label("Enrere", systemImage: "chevron.left")
                                .font(.subheadline.weight(.semibold))
                        }
                        .foregroundStyle(.white.opacity(0.85))
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                        .background(.white.opacity(0.12))
                        .clipShape(Capsule())
                    } else {
                        Color.clear
                            .frame(width: 92, height: 36)
                    }

                    Spacer()
                }
                .padding(.horizontal, 24)
                .padding(.top, 16)

                ScrollView {
                    pageContent
                        .padding(.horizontal, 24)
                        .padding(.top, 28)
                        .padding(.bottom, 24)
                }

                if let onboardingSyncError {
                    Text(onboardingSyncError)
                        .font(.footnote)
                        .foregroundStyle(.orange)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 24)
                }

                Button(action: handlePrimaryAction) {
                    if isRequestingPermission || subscriptionManager.isLoading {
                        ProgressView()
                            .tint(.black)
                            .frame(width: 230, height: 22)
                    } else {
                        Text(primaryButtonTitle)
                            .font(.headline)
                            .frame(width: 230)
                            .padding(.vertical, 13)
                    }
                }
                .buttonStyle(.borderedProminent)
                .tint(.white)
                .foregroundStyle(.black)
                .controlSize(.regular)
                .disabled(isRequestingPermission || subscriptionManager.isLoading)
                .padding(.bottom, 20)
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
            PrivacyPage()
        case 2:
            ProfilePage(
                nickname: $nickname,
                birthYear: $birthYear,
                weightKg: $weightKg,
                heightCm: $heightCm,
                weightUnit: $weightUnit,
                heightUnit: $heightUnit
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
            PermissionPage(
                systemImage: "location.fill",
                title: "Meteorologia i altitud",
                message: "Healthy Sleep utilitza la ubicació mentre l’app és en ús per obtenir dades meteorològiques i l’altitud aproximada de la sessió. No fem seguiment continu.",
                isOptional: true
            )
        case 8:
            InformationPage(
                systemImage: "icloud.and.arrow.up.fill",
                title: "Les teves dades, sempre disponibles",
                message: "Pots guardar i sincronitzar les teves dades de Healthy Sleep amb el teu espai privat d’iCloud per recuperar-les quan canviïs de dispositiu Apple, sense crear cap compte a Healthy Sleep.",
                accentColor: .cyan
            )
        case 9:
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
                finishOnboarding()
                return
            }

            Task { @MainActor in
                let didSubscribe = await subscriptionManager.purchaseMonthlySubscription()
                if didSubscribe {
                    finishOnboarding()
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
        case 7:
            requestLocation()
        case 9:
            prepareSubscription()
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
        Task { @MainActor in
            let healthKitManager = HealthKitManager()
            healthKitAuthorized = await healthKitManager.requestReadAuthorization()
            isRequestingPermission = false
            advance()
        }
    }

    private func requestNotifications() {
        isRequestingPermission = true
        Task { @MainActor in
            notificationsAuthorized = await appState.pushNotificationManager.requestLocalNotificationAuthorization()
            isRequestingPermission = false
            advance()
        }
    }

    private func requestMicrophone() {
        isRequestingPermission = true
        AVAudioSession.sharedInstance().requestRecordPermission { granted in
            Task { @MainActor in
                microphoneAuthorized = granted
                isRequestingPermission = false
                advance()
            }
        }
    }

    private func requestLocation() {
        isRequestingPermission = true
        Task { @MainActor in
            locationAuthorized = await LocationWeatherManager.shared.requestWhenInUsePermission()
            isRequestingPermission = false
            advance()
        }
    }

    private func prepareSubscription() {
        isRequestingPermission = true
        onboardingSyncError = nil

        Task { @MainActor in
            let didSave = await saveOnboarding(subscription: [
                "isActive": false,
                "status": "awaitingPurchase"
            ])

            isRequestingPermission = false
            if didSave {
                advance()
            }
        }
    }

    private func finishOnboarding() {
        isRequestingPermission = true
        onboardingSyncError = nil

        Task { @MainActor in
            let didSave = await saveOnboarding(subscription: subscriptionManager.subscriptionMetadata)
            isRequestingPermission = false

            if didSave {
                onComplete()
            }
        }
    }

    private func saveOnboarding(subscription: [String: Any]) async -> Bool {
        let didSave = await firebaseAuthService.saveOnboarding(
            profile: [
                "nickname": nickname,
                "birthYear": birthYear,
                "weightKg": weightKg,
                "heightCm": heightCm,
                "weightUnit": weightUnit,
                "heightUnit": heightUnit,
                "bedtime": bedtime
            ],
            permissions: [
                "healthKit": healthKitAuthorized,
                "notifications": notificationsAuthorized,
                "microphone": microphoneAuthorized,
                "location": locationAuthorized
            ],
            subscription: subscription
        )

        if !didSave {
            onboardingSyncError = "No hem pogut sincronitzar les dades. Comprova la connexió i torna-ho a provar."
        }

        return didSave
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

private struct PrivacyPage: View {
    private let privacyURL = URL(string: "https://healthysleep.toha.cat/privacy/ca/")

    var body: some View {
        VStack(alignment: .leading, spacing: 24) {
            Spacer(minLength: 80)

            Image(systemName: "lock.shield.fill")
                .font(.system(size: 62, weight: .semibold))
                .foregroundStyle(.purple)
                .frame(width: 132, height: 132)
                .background(.purple.opacity(0.18))
                .clipShape(Circle())
                .accessibilityHidden(true)

            Text("Respectem la teva privacitat")
                .font(.largeTitle.bold())
                .foregroundStyle(.white)

            Text("En els propers passos et demanarem permís per accedir a determinada informació, sempre amb l’objectiu d’oferir-te el millor servei. Després podràs gestionar aquests permisos des del menú de configuració del teu iPhone.")
                .font(.title3)
                .foregroundStyle(.white.opacity(0.8))
                .fixedSize(horizontal: false, vertical: true)

            if let privacyURL {
                Link(destination: privacyURL) {
                    Label("Llegir la política de privacitat", systemImage: "arrow.up.right.square")
                        .font(.headline)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                }
                .buttonStyle(.bordered)
                .tint(.white)
            }

            Spacer(minLength: 80)
        }
    }
}

private struct ProfilePage: View {
    @Binding var nickname: String
    @Binding var birthYear: Int
    @Binding var weightKg: Double
    @Binding var heightCm: Double
    @Binding var weightUnit: String
    @Binding var heightUnit: String

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            PageHeader(
                systemImage: "person.crop.circle.badge.checkmark",
                title: "Anàlisi personalitzat",
                message: "Aquestes dades ens ajuden a personalitzar la comunicació i, si escau, l’anàlisi."
            )

            TextField("Nom o sobrenom (opcional)", text: $nickname)
                .textInputAutocapitalization(.words)
                .padding()
                .background(.white.opacity(0.1))
                .clipShape(RoundedRectangle(cornerRadius: 14))

            VStack(spacing: 0) {
                MeasurementRow(
                    title: "Pes",
                    valueText: weightBinding.wrappedValue.formatted(.number.precision(.fractionLength(0))),
                    unit: weightUnit,
                    units: ["kg", "lb"],
                    selectedUnit: $weightUnit,
                    decrement: { adjustWeight(by: -1) },
                    increment: { adjustWeight(by: 1) }
                )

                Divider()
                    .overlay(.white.opacity(0.15))

                MeasurementRow(
                    title: "Alçada",
                    valueText: heightBinding.wrappedValue.formatted(
                        .number.precision(.fractionLength(heightUnit == "cm" ? 0 : 1))
                    ),
                    unit: heightUnit,
                    units: ["cm", "ft"],
                    selectedUnit: $heightUnit,
                    decrement: { adjustHeight(by: -1) },
                    increment: { adjustHeight(by: 1) }
                )
            }
            .padding(.horizontal, 16)
            .background(.white.opacity(0.1))
            .clipShape(RoundedRectangle(cornerRadius: 16))

            VStack(alignment: .leading, spacing: 8) {
                Text("Any de naixement")
                    .font(.subheadline)
                    .foregroundStyle(.white.opacity(0.75))

                Picker("Any de naixement", selection: $birthYear) {
                    ForEach(1920...2010, id: \.self) { year in
                        Text(String(year)).tag(year)
                    }
                }
                .pickerStyle(.wheel)
                .frame(height: 110)
                .clipped()
                .background(.white.opacity(0.1))
                .clipShape(RoundedRectangle(cornerRadius: 14))
            }

            Spacer(minLength: 50)
        }
        .foregroundStyle(.white)
    }

    private func adjustWeight(by amount: Double) {
        let nextValue = weightBinding.wrappedValue + amount
        weightBinding.wrappedValue = min(max(nextValue, weightRange.lowerBound), weightRange.upperBound)
    }

    private func adjustHeight(by amount: Double) {
        let nextValue = heightBinding.wrappedValue + (heightUnit == "cm" ? amount : amount / 10)
        heightBinding.wrappedValue = min(max(nextValue, heightRange.lowerBound), heightRange.upperBound)
    }

    private var weightBinding: Binding<Double> {
        Binding(
            get: { weightUnit == "kg" ? weightKg : weightKg * 2.20462 },
            set: { weightKg = weightUnit == "kg" ? $0 : $0 / 2.20462 }
        )
    }

    private var heightBinding: Binding<Double> {
        Binding(
            get: { heightUnit == "cm" ? heightCm : heightCm / 30.48 },
            set: { heightCm = heightUnit == "cm" ? $0 : $0 * 30.48 }
        )
    }

    private var weightLabel: String {
        let value = weightBinding.wrappedValue
        return "Pes: \(value.formatted(.number.precision(.fractionLength(0)))) \(weightUnit)"
    }

    private var heightLabel: String {
        let value = heightBinding.wrappedValue
        let precision = heightUnit == "cm" ? 0 : 1
        return "Alçada: \(value.formatted(.number.precision(.fractionLength(precision)))) \(heightUnit)"
    }

    private var weightRange: ClosedRange<Double> {
        weightUnit == "kg" ? 30...250 : 66...551
    }

    private var heightRange: ClosedRange<Double> {
        heightUnit == "cm" ? 100...230 : 3.3...7.5
    }

    private var weightStep: Double {
        weightUnit == "kg" ? 1 : 1
    }

    private var heightStep: Double {
        heightUnit == "cm" ? 1 : 0.1
    }
}

private struct MeasurementRow: View {
    let title: String
    let valueText: String
    let unit: String
    let units: [String]
    @Binding var selectedUnit: String
    let decrement: () -> Void
    let increment: () -> Void

    var body: some View {
        VStack(spacing: 8) {
            HStack {
                Text(title)
                    .font(.headline)

                Spacer()

                Button(action: decrement) {
                    Image(systemName: "minus")
                        .frame(width: 32, height: 32)
                }
                .buttonStyle(.bordered)
                .tint(.white.opacity(0.8))

                Text(valueText)
                    .font(.headline.monospacedDigit())
                    .frame(minWidth: 48)

                Button(action: increment) {
                    Image(systemName: "plus")
                        .frame(width: 32, height: 32)
                }
                .buttonStyle(.bordered)
                .tint(.white.opacity(0.8))
            }

            Picker("Unitat de \(title.lowercased())", selection: $selectedUnit) {
                ForEach(units, id: \.self) { unit in
                    Text(unit).tag(unit)
                }
            }
            .pickerStyle(.segmented)
        }
        .padding(.vertical, 12)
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
