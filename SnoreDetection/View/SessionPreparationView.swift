import SwiftUI

struct SessionPreparationView: View {
    @Environment(\.dismiss) private var dismiss
    @Binding var selectedTags: Set<SleepContextTag>

    let onStart: () -> Void

    @AppStorage("hasShownHealthKitConsent") private var hasShownHealthKitConsent = false
    @State private var isShowingHealthKitConsent = false
    @State private var isRequestingHealthKit = false
    private let healthKitManager = HealthKitManager()

    var body: some View {
        NavigationView {
            VStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 24) {
                        SessionPreparationHeader()
                        SessionTagGrid(selectedTags: $selectedTags)
                    }
                    .padding()
                }

                Divider()

                SessionPreparationFooter(
                    selectedCount: selectedTags.count,
                    onStart: startTracking
                )
                .padding(.horizontal)
                .padding(.bottom, 8)
                .background(.regularMaterial)
            }
            .navigationTitle("Abans de dormir")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel·la") {
                        dismiss()
                    }
                }
            }
        }
        .sheet(isPresented: $isShowingHealthKitConsent) {
            HealthKitPermissionView(
                isRequesting: isRequestingHealthKit,
                onContinue: requestHealthKitAndStart,
                onSkip: startTrackingWithoutHealthKit
            )
            .interactiveDismissDisabled(isRequestingHealthKit)
        }
    }

    private func startTracking() {
        guard !hasShownHealthKitConsent else {
            startTrackingWithoutHealthKit()
            return
        }

        isShowingHealthKitConsent = true
    }

    private func requestHealthKitAndStart() {
        guard !isRequestingHealthKit else { return }

        isRequestingHealthKit = true
        hasShownHealthKitConsent = true

        Task {
            _ = await healthKitManager.requestReadAuthorization()
            isRequestingHealthKit = false
            isShowingHealthKitConsent = false
            onStart()
            dismiss()
        }
    }

    private func startTrackingWithoutHealthKit() {
        hasShownHealthKitConsent = true
        isShowingHealthKitConsent = false
        onStart()
        dismiss()
    }
}

private struct SessionPreparationHeader: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Com ha anat el dia?")
                .font(.title2.bold())

            Text("Selecciona tot el que pugui haver influït en els teus roncs. Pots continuar sense seleccionar cap opció.")
                .font(.body)
                .foregroundStyle(.secondary)
        }
    }
}

private struct SessionTagGrid: View {
    @Binding var selectedTags: Set<SleepContextTag>

    private let columns = [
        GridItem(.adaptive(minimum: 145), spacing: 12)
    ]

    var body: some View {
        LazyVGrid(columns: columns, spacing: 12) {
            ForEach(SleepContextTag.allCases) { tag in
                SessionTagButton(
                    tag: tag,
                    isSelected: selectedTags.contains(tag),
                    action: { toggle(tag) }
                )
            }
        }
    }

    private func toggle(_ tag: SleepContextTag) {
        if selectedTags.contains(tag) {
            selectedTags.remove(tag)
        } else {
            selectedTags.insert(tag)
        }
    }
}

private struct SessionTagButton: View {
    let tag: SleepContextTag
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            VStack(spacing: 10) {
                Image(systemName: tag.systemImage)
                    .font(.title2)

                Text(tag.title)
                    .font(.subheadline.weight(.semibold))
                    .multilineTextAlignment(.center)
            }
            .frame(maxWidth: .infinity, minHeight: 92)
            .padding(.horizontal, 8)
            .foregroundStyle(isSelected ? Color.white : Color.primary)
            .background(
                isSelected ? Color.blue : Color.secondary.opacity(0.12)
            )
            .clipShape(RoundedRectangle(cornerRadius: 16))
            .overlay {
                RoundedRectangle(cornerRadius: 16)
                    .stroke(
                        isSelected ? Color.blue : Color.secondary.opacity(0.25),
                        lineWidth: 1
                    )
            }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

private struct SessionPreparationFooter: View {
    let selectedCount: Int
    let onStart: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            if selectedCount > 0 {
                Text("\(selectedCount) factors seleccionats")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }

            Button(action: onStart) {
                Label("Comença el seguiment", systemImage: "moon.zzz.fill")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 14)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
        }
        .padding(.top, 8)
    }
}

private struct HealthKitPermissionView: View {
    let isRequesting: Bool
    let onContinue: () -> Void
    let onSkip: () -> Void

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Image(systemName: "heart.text.square.fill")
                        .font(.system(size: 48))
                        .foregroundStyle(.pink)
                        .frame(maxWidth: .infinity)
                        .accessibilityHidden(true)

                    Text("Connecta amb Salut")
                        .font(.title2.bold())
                        .frame(maxWidth: .infinity, alignment: .center)

                    Text("Podem consultar dades de HealthKit per entendre millor la qualitat del son i els roncs.")
                        .font(.body)
                        .foregroundStyle(.secondary)

                    VStack(alignment: .leading, spacing: 12) {
                        PermissionBenefitRow(
                            systemImage: "bed.double.fill",
                            title: "Fases del son",
                            message: "Per relacionar els roncs amb el son profund, REM i altres fases."
                        )
                        PermissionBenefitRow(
                            systemImage: "heart.fill",
                            title: "Freqüència cardíaca",
                            message: "Per afegir context a l’anàlisi de la sessió."
                        )
                    }
                    .padding()
                    .background(Color.secondary.opacity(0.1))
                    .clipShape(RoundedRectangle(cornerRadius: 16))

                    Label {
                        Text("Les dades no s’envien enlloc. Només es fan servir en aquest dispositiu per analitzar el son i els roncs.")
                    } icon: {
                        Image(systemName: "lock.shield.fill")
                            .foregroundStyle(.green)
                    }
                    .font(.subheadline)
                    .foregroundStyle(.secondary)

                    VStack(spacing: 10) {
                        Button(action: onContinue) {
                            if isRequesting {
                                ProgressView()
                                    .frame(maxWidth: .infinity)
                            } else {
                                Text("Permetre accés a Salut")
                                    .frame(maxWidth: .infinity)
                            }
                        }
                        .buttonStyle(.borderedProminent)
                        .controlSize(.large)
                        .disabled(isRequesting)

                        Button("Ara no", action: onSkip)
                            .disabled(isRequesting)
                    }
                    .frame(maxWidth: .infinity)
                }
                .padding()
            }
            .navigationTitle("Privacitat")
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}

private struct PermissionBenefitRow: View {
    let systemImage: String
    let title: String
    let message: String

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: systemImage)
                .foregroundStyle(.pink)
                .frame(width: 24)

            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.subheadline.weight(.semibold))
                Text(message)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }
}
