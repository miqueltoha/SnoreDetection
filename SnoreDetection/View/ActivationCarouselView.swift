import SwiftUI

struct ActivationCarouselView: View {
    let onComplete: () -> Void

    @State private var selectedPage = 0

    private let pages: [ActivationPage] = [
        ActivationPage(
            systemImage: "moon.zzz.fill",
            title: "Benvingut a Healthy Sleep",
            message: "T’ajudarem a entendre millor el teu son, els roncs i les possibles pauses respiratòries.",
            color: .indigo
        ),
        ActivationPage(
            systemImage: "person.crop.circle.fill",
            title: "Personalitzarem el seguiment",
            message: "Més endavant podrem afegir la teva informació i preferències per oferir-te resultats més útils.",
            color: .blue
        ),
        ActivationPage(
            systemImage: "mic.fill",
            title: "Prepararem els permisos",
            message: "El micròfon, les notificacions i altres permisos ens permetran detectar sons i avisar-te quan sigui necessari.",
            color: .pink
        ),
        ActivationPage(
            systemImage: "sparkles",
            title: "Tot a punt per començar",
            message: "Les dades de cada sessió es guardaran de forma segura per poder consultar-les i analitzar-les més endavant.",
            color: .purple
        )
    ]

    var body: some View {
        VStack(spacing: 0) {
            TabView(selection: $selectedPage) {
                ForEach(Array(pages.enumerated()), id: \.element.id) { index, page in
                    ActivationPageView(page: page)
                        .tag(index)
                        .padding(.horizontal, 24)
                }
            }
            .tabViewStyle(.page(indexDisplayMode: .always))
            .animation(.easeInOut, value: selectedPage)

            Button(action: advance) {
                Text(selectedPage == pages.count - 1 ? "Començar" : "Continuar")
                    .font(.headline)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 15)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .padding(.horizontal, 24)
            .padding(.bottom, 24)
        }
        .background(Color(.systemGroupedBackground))
        .ignoresSafeArea(edges: .bottom)
    }

    private func advance() {
        guard selectedPage < pages.count - 1 else {
            onComplete()
            return
        }

        withAnimation {
            selectedPage += 1
        }
    }
}

private struct ActivationPage: Identifiable {
    let id = UUID()
    let systemImage: String
    let title: String
    let message: String
    let color: Color
}

private struct ActivationPageView: View {
    let page: ActivationPage

    var body: some View {
        VStack(spacing: 28) {
            Spacer()

            Image(systemName: page.systemImage)
                .font(.system(size: 64, weight: .semibold))
                .foregroundStyle(page.color)
                .frame(width: 132, height: 132)
                .background(page.color.opacity(0.14))
                .clipShape(Circle())
                .accessibilityHidden(true)

            VStack(spacing: 14) {
                Text(page.title)
                    .font(.largeTitle.bold())
                    .multilineTextAlignment(.center)

                Text(page.message)
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer()
            Spacer()
        }
        .accessibilityElement(children: .combine)
    }
}
