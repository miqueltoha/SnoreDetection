import SwiftUI

struct SleepHelpView: View {
    @EnvironmentObject private var catalog: SoundCatalogService
    @EnvironmentObject private var playback: SoundPlaybackManager

    @State private var selectedFilter: SleepHelpFilter = .all
    @State private var selectedSound: SleepSound?

    private var visibleSounds: [SleepSound] {
        switch selectedFilter {
        case .all:
            return catalog.sounds
        case .favorites:
            return catalog.sounds.filter { catalog.favoriteIDs.contains($0.id) }
        }
    }

    private var sections: [(category: String, sounds: [SleepSound])] {
        let grouped = Dictionary(grouping: visibleSounds, by: { $0.localizedCategory })
        return grouped.keys.sorted().map { category in
            (category: category, sounds: grouped[category] ?? [])
        }
    }

    var body: some View {
        NavigationView {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    SleepHelpHeader()
                    SleepHelpFilterPicker(selection: $selectedFilter)

                    if catalog.isLoading && catalog.sounds.isEmpty {
                        ProgressView("Carregant contingut…")
                            .frame(maxWidth: .infinity, minHeight: 180)
                    } else if let errorMessage = catalog.errorMessage, catalog.sounds.isEmpty {
                        SleepHelpErrorView(
                            message: errorMessage,
                            retry: {
                                Task {
                                    await catalog.loadCatalog()
                                }
                            }
                        )
                    } else if visibleSounds.isEmpty {
                        SleepHelpEmptyView(
                            isFavorites: selectedFilter == .favorites
                        )
                    } else {
                        ForEach(sections, id: \.category) { section in
                            SleepSoundSection(
                                title: section.category,
                                sounds: section.sounds,
                                isFavorite: { sound in
                                    catalog.favoriteIDs.contains(sound.id)
                                },
                                isPlaying: { sound in
                                    playback.isPlaying(sound)
                                },
                                onFavorite: { sound in
                                    catalog.toggleFavorite(sound)
                                },
                                onPlay: { sound in
                                    playback.togglePlayback(for: sound)
                                },
                                onSelect: { sound in
                                    selectedSound = sound
                                }
                            )
                        }
                    }
                }
                .padding(.vertical, 16)
            }
            .navigationTitle("Ajuda del son")
            .navigationBarTitleDisplayMode(.large)
            .refreshable {
                await catalog.refreshCatalog()
            }
            .task {
                if catalog.sounds.isEmpty {
                    await catalog.loadCatalog()
                }
            }
            .sheet(item: $selectedSound) { sound in
                SleepSoundDetailView(sound: sound)
            }
        }
    }
}

private func formattedDuration(_ seconds: TimeInterval) -> String {
    let formatter = DateComponentsFormatter()
    formatter.allowedUnits = [.minute, .second]
    formatter.zeroFormattingBehavior = .pad
    return formatter.string(from: seconds) ?? ""
}

private enum SleepHelpFilter: String, CaseIterable {
    case all
    case favorites

    var title: String {
        switch self {
        case .all:
            return "Tot"
        case .favorites:
            return "Favorits"
        }
    }
}

private struct SleepHelpHeader: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Descansa millor")
                .font(.title2.weight(.bold))

            Text("Sons, música i històries per ajudar-te a relaxar-te i dormir.")
                .font(.body)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal)
    }
}

private struct SleepHelpFilterPicker: View {
    @Binding var selection: SleepHelpFilter

    var body: some View {
        Picker("Contingut", selection: $selection) {
            ForEach(SleepHelpFilter.allCases, id: \.self) { filter in
                Text(filter.title).tag(filter)
            }
        }
        .pickerStyle(.segmented)
        .padding(.horizontal)
    }
}

private struct SleepSoundSection: View {
    let title: String
    let sounds: [SleepSound]
    let isFavorite: (SleepSound) -> Bool
    let isPlaying: (SleepSound) -> Bool
    let onFavorite: (SleepSound) -> Void
    let onPlay: (SleepSound) -> Void
    let onSelect: (SleepSound) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text(title)
                    .font(.title3.weight(.bold))

                Spacer()

                Text("\(sounds.count)")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal)

            ScrollView(.horizontal, showsIndicators: false) {
                LazyHStack(spacing: 16) {
                    ForEach(sounds) { sound in
                        SleepSoundCard(
                            sound: sound,
                            isFavorite: isFavorite(sound),
                            isPlaying: isPlaying(sound),
                            onFavorite: { onFavorite(sound) },
                            onPlay: { onPlay(sound) },
                            onSelect: { onSelect(sound) }
                        )
                    }
                }
                .padding(.horizontal)
            }
        }
    }
}

private struct SleepSoundCard: View {
    let sound: SleepSound
    let isFavorite: Bool
    let isPlaying: Bool
    let onFavorite: () -> Void
    let onPlay: () -> Void
    let onSelect: () -> Void

    var body: some View {
        Button(action: onSelect) {
            ZStack(alignment: .bottomLeading) {
                AsyncImage(url: sound.resolvedImageURL) { phase in
                    switch phase {
                    case .success(let image):
                        image
                            .resizable()
                            .scaledToFill()
                    case .failure(let error):
                        Rectangle()
                            .fill(
                                LinearGradient(
                                    colors: [.indigo, .purple],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                            .overlay {
                                Image(systemName: "music.note")
                                    .font(.largeTitle)
                                    .foregroundStyle(.white.opacity(0.8))
                            }
                            .onAppear {
                                print("❌ Error carregant imatge \(sound.id): \(error.localizedDescription)")
                            }
                    default:
                        Rectangle()
                            .fill(
                                LinearGradient(
                                    colors: [.indigo, .purple],
                                    startPoint: .topLeading,
                                    endPoint: .bottomTrailing
                                )
                            )
                    }
                }
                .frame(width: 250, height: 190)
                .clipped()

                LinearGradient(
                    colors: [.clear, .black.opacity(0.85)],
                    startPoint: .center,
                    endPoint: .bottom
                )

                VStack(alignment: .leading, spacing: 5) {
                    Text(sound.localizedCategory.uppercased())
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.white.opacity(0.85))

                    Text(sound.localizedTitle)
                        .font(.headline.weight(.bold))
                        .foregroundStyle(.white)
                        .lineLimit(2)

                    if let duration = sound.duration {
                        Text(formattedDuration(duration))
                            .font(.subheadline)
                            .foregroundStyle(.white.opacity(0.85))
                    }
                }
                .padding(14)

                HStack(spacing: 10) {
                    if sound.isNew {
                        Text("NOU")
                            .font(.caption.weight(.bold))
                            .padding(.horizontal, 10)
                            .padding(.vertical, 6)
                            .background(.purple, in: Capsule())
                            .foregroundStyle(.white)
                    }

                    Spacer()

                    Button(action: onFavorite) {
                        Image(systemName: isFavorite ? "star.fill" : "star")
                            .font(.title3)
                            .foregroundStyle(.white)
                            .padding(8)
                    }
                    .buttonStyle(.plain)
                }
                .padding(10)
                .frame(maxHeight: .infinity, alignment: .top)
            }
            .clipShape(RoundedRectangle(cornerRadius: 24))
            .overlay {
                if isPlaying {
                    RoundedRectangle(cornerRadius: 24)
                        .stroke(.white, lineWidth: 3)
                }
            }
        }
        .buttonStyle(.plain)
        .frame(width: 250, height: 190)
        .onAppear {
            print("🖼️ URL d'imatge \(sound.id): \(sound.resolvedImageURL?.absoluteString ?? "nil")")
        }
        .contextMenu {
            Button(action: onPlay) {
                Label(isPlaying ? "Pausa" : "Reproduir", systemImage: isPlaying ? "pause" : "play")
            }
        }
    }
}

private struct SleepSoundDetailView: View {
    @Environment(\.dismiss) private var dismiss
    @EnvironmentObject private var playback: SoundPlaybackManager
    let sound: SleepSound

    var body: some View {
        NavigationView {
            VStack(spacing: 24) {
                AsyncImage(url: sound.resolvedImageURL) { phase in
                    switch phase {
                    case .success(let image):
                        image
                            .resizable()
                            .scaledToFill()
                    case .failure(let error):
                        Color.indigo
                            .onAppear {
                                print("❌ Error carregant imatge detall \(sound.id): \(error.localizedDescription)")
                            }
                    default:
                        Color.indigo
                    }
                }
                .frame(maxWidth: .infinity)
                .frame(height: 320)
                .clipped()
                .clipShape(RoundedRectangle(cornerRadius: 24))

                VStack(alignment: .leading, spacing: 8) {
                    Text(sound.localizedTitle)
                        .font(.title.weight(.bold))

                    Text(sound.localizedCategory)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)

                    if let description = sound.localizedDescription {
                        Text(description)
                            .font(.body)
                            .foregroundStyle(.secondary)
                    }

                    if let artist = sound.artist {
                        Text(artist)
                            .font(.body)
                            .foregroundStyle(.secondary)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)

                Button {
                    playback.togglePlayback(for: sound)
                } label: {
                    Label(
                        playback.isPlaying(sound) ? "Pausa" : "Reproduir",
                        systemImage: playback.isPlaying(sound) ? "pause.fill" : "play.fill"
                    )
                    .frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)

                Spacer()
            }
            .padding()
            .navigationTitle("Reproductor")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Tancar") {
                        dismiss()
                    }
                }
            }
        }
    }
}

private struct SleepHelpEmptyView: View {
    let isFavorites: Bool

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: isFavorites ? "star" : "music.note")
                .font(.largeTitle)
                .foregroundStyle(.secondary)

            Text(isFavorites ? "Encara no tens favorits" : "No hi ha contingut disponible")
                .font(.headline)

            Text(
                isFavorites
                    ? "Prem la estrella d’un so per guardar-lo aquí."
                    : "Afegeix sons al servidor per veure’ls aquí."
            )
            .font(.subheadline)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, minHeight: 220)
        .padding()
    }
}

private struct SleepHelpErrorView: View {
    let message: String
    let retry: () -> Void

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: "wifi.exclamationmark")
                .font(.largeTitle)
                .foregroundStyle(.secondary)

            Text("No s’ha pogut carregar el contingut")
                .font(.headline)

            Text(message)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)

            Button("Tornar a provar", action: retry)
                .buttonStyle(.borderedProminent)
        }
        .frame(maxWidth: .infinity, minHeight: 220)
        .padding()
    }
}
