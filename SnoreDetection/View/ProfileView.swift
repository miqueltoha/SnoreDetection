//
//  ProfileView.swift
//  SnoreDetection
//

import SwiftUI

struct ProfileView: View {
    @EnvironmentObject private var firebaseAuthService: FirebaseAuthService

    @AppStorage("onboardingNickname") private var nickname = ""
    @AppStorage("onboardingBirthYear") private var birthYear = 1990
    @AppStorage("onboardingWeightKg") private var weightKg = 70.0
    @AppStorage("onboardingHeightCm") private var heightCm = 170.0
    @AppStorage("onboardingWeightUnit") private var weightUnit = "kg"
    @AppStorage("onboardingHeightUnit") private var heightUnit = "cm"

    @State private var isSaving = false
    @State private var saveMessage: String?

    private var currentYear: Int {
        Calendar.current.component(.year, from: Date())
    }

    var body: some View {
        Form {
            Section {
                TextField("Nom o sobrenom", text: $nickname)
                    .textInputAutocapitalization(.words)
            } header: {
                Text("Com et podem anomenar?")
            }

            Section {
                MeasurementRow(
                    title: "Pes",
                    valueText: weightBinding.wrappedValue.formatted(
                        .number.precision(.fractionLength(0))
                    ),
                    units: ["kg", "lb"],
                    selectedUnit: $weightUnit,
                    decrement: { adjustWeight(by: -1) },
                    increment: { adjustWeight(by: 1) }
                )

                MeasurementRow(
                    title: "Alçada",
                    valueText: heightBinding.wrappedValue.formatted(
                        .number.precision(.fractionLength(heightUnit == "cm" ? 0 : 1))
                    ),
                    units: ["cm", "ft"],
                    selectedUnit: $heightUnit,
                    decrement: { adjustHeight(by: -1) },
                    increment: { adjustHeight(by: 1) }
                )
            } header: {
                Text("Mesures")
            }

            Section {
                Picker("Any de naixement", selection: $birthYear) {
                    ForEach(1920...currentYear, id: \.self) { year in
                        Text(String(year)).tag(year)
                    }
                }
            } header: {
                Text("Any de naixement")
            }

            Section {
                Button {
                    saveProfile()
                } label: {
                    HStack {
                        Spacer()

                        if isSaving {
                            ProgressView()
                        } else {
                            Text("Guardar canvis")
                                .fontWeight(.semibold)
                        }

                        Spacer()
                    }
                }
                .disabled(isSaving)

                if let saveMessage {
                    Text(saveMessage)
                        .font(.footnote)
                        .foregroundStyle(saveMessage.hasPrefix("Perfil") ? .green : .red)
                }
            }
        }
        .navigationTitle("Perfil")
        .navigationBarTitleDisplayMode(.inline)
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

    private func adjustWeight(by amount: Double) {
        let nextValue = weightBinding.wrappedValue + amount
        let range: ClosedRange<Double> = weightUnit == "kg" ? 30...250 : 66...551
        weightBinding.wrappedValue = min(max(nextValue, range.lowerBound), range.upperBound)
    }

    private func adjustHeight(by amount: Double) {
        let nextValue = heightBinding.wrappedValue + (heightUnit == "cm" ? amount : amount / 10)
        let range: ClosedRange<Double> = heightUnit == "cm" ? 100...230 : 3.3...7.5
        heightBinding.wrappedValue = min(max(nextValue, range.lowerBound), range.upperBound)
    }

    private func saveProfile() {
        isSaving = true
        saveMessage = nil

        Task { @MainActor in
            let didSave = await firebaseAuthService.updateProfile(profile: [
                "nickname": nickname,
                "birthYear": birthYear,
                "weightKg": weightKg,
                "heightCm": heightCm,
                "weightUnit": weightUnit,
                "heightUnit": heightUnit
            ])

            isSaving = false
            saveMessage = didSave
                ? "Perfil actualitzat"
                : "No s’han pogut sincronitzar els canvis"
        }
    }
}

private struct MeasurementRow: View {
    let title: String
    let valueText: String
    let units: [String]
    @Binding var selectedUnit: String
    let decrement: () -> Void
    let increment: () -> Void

    var body: some View {
        VStack(spacing: 8) {
            HStack {
                Text(title)

                Spacer()

                Button(action: decrement) {
                    Image(systemName: "minus")
                        .frame(width: 30, height: 30)
                }
                .buttonStyle(.bordered)

                Text(valueText)
                    .font(.body.monospacedDigit())
                    .frame(minWidth: 48)

                Button(action: increment) {
                    Image(systemName: "plus")
                        .frame(width: 30, height: 30)
                }
                .buttonStyle(.bordered)
            }

            Picker("Unitat de \(title.lowercased())", selection: $selectedUnit) {
                ForEach(units, id: \.self) { unit in
                    Text(unit).tag(unit)
                }
            }
            .pickerStyle(.segmented)
        }
    }
}
