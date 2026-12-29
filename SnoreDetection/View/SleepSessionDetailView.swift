import AVFoundation
import CoreData
import SwiftUI

struct SleepSessionDetailView: View {
    var session: SleepSessionEntity

    @Environment(\.managedObjectContext) private var managedObjectContext
    @FetchRequest private var sleepPhases: FetchedResults<SleepPhaseEntity>
    @FetchRequest private var audioClips: FetchedResults<AudioClipEntity>
    @State private var isAudioClipsExpanded = false

    init(session: SleepSessionEntity) {
        self.session = session
        _sleepPhases = FetchRequest(
            entity: SleepPhaseEntity.entity(),
            sortDescriptors: [
                NSSortDescriptor(
                    keyPath: \SleepPhaseEntity.startTime,
                    ascending: true
                )
            ],
            predicate: NSPredicate(format: "session == %@", session)
        )
        _audioClips = FetchRequest(
            entity: AudioClipEntity.entity(),
            sortDescriptors: [
                NSSortDescriptor(
                    keyPath: \AudioClipEntity.startTime,
                    ascending: true
                )
            ],
            predicate: NSPredicate(format: "session == %@", session)
        )
    }

    var body: some View {
        List {
            Section("Resum") {
                HStack {
                    Text("Roncs detectats")
                    Spacer()
                    Text("\(session.snoreCount)")
                        .foregroundStyle(.secondary)
                }

                HStack {
                    Text("Possibles apnees")
                    Spacer()
                    Text("\(session.possibleApneaCount)")
                        .foregroundStyle(.secondary)
                }
            }

            Section {
                Text("Data: \(session.startTime ?? Date(), formatter: dateFormatter)")
                    .font(.headline)

                Text(
                    "Qualitat del son: \(session.sleepQuality, specifier: "%.2f")"
                )
                .font(.subheadline)
            }

            Section {
                DisclosureGroup(isExpanded: $isAudioClipsExpanded) {
                    if audioClips.isEmpty {
                        Label("Encara no hi ha enregistraments", systemImage: "waveform")
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(audioClips) { clip in
                            AudioClipRow(clip: clip) {
                                deleteClip(clip)
                            }
                        }
                    }
                } label: {
                    HStack {
                        Text("Sons etiquetats")
                        Spacer()
                        Text("\(audioClips.count)")
                            .foregroundStyle(.secondary)
                    }
                }
            }

            Section("Fases") {
                ForEach(sleepPhases) { phase in
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Fase: \(phase.phaseType ?? "Desconegut")")
                            .font(.headline)

                        Text(
                            "Inici: \(phase.startTime ?? Date(), formatter: dateFormatter)"
                        )
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    }
                }
            }
        }
        .navigationTitle("Detalls de la Sessió")
        .navigationBarTitleDisplayMode(.inline)
    }

    private func deleteClip(_ clip: AudioClipEntity) {
        if let filePath = clip.filePath {
            AudioClipFileStore.removeFile(at: filePath)
        }

        managedObjectContext.delete(clip)

        do {
            try managedObjectContext.save()
        } catch {
            managedObjectContext.rollback()
            print("Error eliminant el clip: \(error.localizedDescription)")
        }
    }
}

private struct AudioClipRow: View {
    let clip: AudioClipEntity
    let onDelete: () -> Void

    @State private var player: AVAudioPlayer?
    @State private var isPlaying = false
    @State private var playbackID = UUID()
    @State private var showingDeleteConfirmation = false

    private var clipType: AudioClipType? {
        guard let value = clip.clipType else { return nil }
        return AudioClipType(rawValue: value)
    }

    private var typeTitle: String {
        switch clipType {
        case .snore:
            return "Ronc"
        case .apnea:
            return "Possible apnea"
        case nil:
            return clip.clipType ?? "So"
        }
    }

    private var typeColor: Color {
        clipType == .apnea ? .orange : .blue
    }

    var body: some View {
        HStack(spacing: 12) {
            Button(action: togglePlayback) {
                Image(systemName: isPlaying ? "pause.circle.fill" : "play.circle.fill")
                    .font(.title2)
                    .foregroundStyle(typeColor)
            }
            .buttonStyle(.plain)
            .accessibilityLabel(isPlaying ? "Pausar enregistrament" : "Escoltar enregistrament")

            VStack(alignment: .leading, spacing: 4) {
                Label(typeTitle, systemImage: clipType == .apnea ? "exclamationmark.triangle.fill" : "waveform")
                    .foregroundStyle(typeColor)

                if let startTime = clip.startTime {
                    Text(startTime, formatter: dateFormatter)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }

                Text(durationText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Button(role: .destructive) {
                showingDeleteConfirmation = true
            } label: {
                Image(systemName: "trash")
            }
            .buttonStyle(.borderless)
            .accessibilityLabel("Eliminar enregistrament")
        }
        .confirmationDialog(
            "Eliminar enregistrament?",
            isPresented: $showingDeleteConfirmation,
            titleVisibility: .visible
        ) {
            Button("Eliminar", role: .destructive, action: onDelete)
            Button("Cancel·lar", role: .cancel) {}
        } message: {
            Text("Aquest fitxer d'àudio s'eliminarà definitivament.")
        }
        .onDisappear {
            stopPlayback()
        }
    }

    private var durationText: String {
        let duration = max(0, clip.duration)
        return String(format: "Durada: %.1f s", duration)
    }

    private func togglePlayback() {
        if isPlaying {
            stopPlayback()
            return
        }

        guard let filePath = clip.filePath else {
            print("El clip no té cap ruta de fitxer")
            return
        }

        do {
            let newPlayer = try AVAudioPlayer(
                contentsOf: AudioClipFileStore.url(for: filePath)
            )
            newPlayer.prepareToPlay()
            newPlayer.play()
            player = newPlayer
            isPlaying = true
            let currentPlaybackID = UUID()
            playbackID = currentPlaybackID
            NotificationCenter.default.post(
                name: .audioClipPlaybackStarted,
                object: nil
            )
            DispatchQueue.main.asyncAfter(
                deadline: .now() + newPlayer.duration + 0.1
            ) {
                guard playbackID == currentPlaybackID, isPlaying else { return }
                stopPlayback()
            }
        } catch {
            print("Error reproduint el clip: \(error.localizedDescription)")
        }
    }

    private func stopPlayback() {
        guard player != nil else {
            isPlaying = false
            return
        }

        player?.stop()
        player = nil
        isPlaying = false
        NotificationCenter.default.post(
            name: .audioClipPlaybackEnded,
            object: nil
        )
    }
}

private let dateFormatter: DateFormatter = {
    let formatter = DateFormatter()
    formatter.dateStyle = .medium
    formatter.timeStyle = .short
    return formatter
}()
