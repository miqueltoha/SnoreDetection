//
//  SleepDataManager.swift
//  SnoreDetection
//
//  Created by Miquel Toha Perera on 17/3/25.
//

import CoreData
import SwiftUI

struct AmbientSoundSummary {
    let label: String
    let startTime: Date
    let endTime: Date
    let count: Int
    let maximumConfidence: Double
}

@MainActor
final class SleepDataManager: ObservableObject {
    @Published private(set) var currentSession: SleepSessionEntity?
    @Published private(set) var currentPhase: SleepPhaseEntity?
    @Published private(set) var currentNoiseSegment: SleepPhaseEntity?

    private let context: NSManagedObjectContext
    private let audioClipManager: AudioClipManager

    init(context: NSManagedObjectContext = PersistenceController.shared.container.viewContext) {
        self.context = context
        self.audioClipManager = AudioClipManager(context: context)
    }

    func startNewSession(tags: Set<SleepContextTag> = []) {
        guard currentSession == nil else { return }

        let startTime = Date()
        let session = SleepSessionEntity(context: context)
        session.id = UUID()
        session.startTime = startTime
        session.sleepQuality = 0
        session.contextTags = tags.map(\.rawValue).sorted().joined(separator: ",")

        let phase = SleepPhaseEntity(context: context)
        phase.id = UUID()
        phase.phaseType = "Monitoring"
        phase.startTime = startTime
        phase.session = session

        currentSession = session
        currentPhase = phase
        currentNoiseSegment = nil

        if !saveContext() {
            context.rollback()
            currentSession = nil
            currentPhase = nil
            currentNoiseSegment = nil
        }
    }

    func rotateNoiseSegment(
        at endTime: Date,
        averageNoise: Double,
        peakNoise: Double,
        ambientSounds: [AmbientSoundSummary],
        createNextSegment: Bool = true
    ) {
        guard let session = currentSession,
              let segment = currentNoiseSegment,
              let segmentStartTime = segment.startTime else { return }

        segment.endTime = endTime
        let summaryEvent = SoundEventEntity(context: context)
        summaryEvent.id = UUID()
        summaryEvent.eventType = "Noise summary"
        summaryEvent.startTime = segmentStartTime
        summaryEvent.endTime = endTime
        summaryEvent.duration = endTime.timeIntervalSince(segmentStartTime)
        summaryEvent.intensity = peakNoise
        summaryEvent.averageRMS = averageNoise
        summaryEvent.maximumRMS = peakNoise
        summaryEvent.phase = segment

        for sound in ambientSounds {
            let event = SoundEventEntity(context: context)
            event.id = UUID()
            event.eventType = sound.label
            event.startTime = sound.startTime
            event.endTime = sound.endTime
            event.duration = sound.endTime.timeIntervalSince(sound.startTime)
            event.intensity = sound.maximumConfidence
            event.averageConfidence = sound.maximumConfidence
            event.maximumConfidence = sound.maximumConfidence
            event.predictionCount = Int32(sound.count)
            event.phase = segment
        }

        if createNextSegment {
            let nextSegment = SleepPhaseEntity(context: context)
            nextSegment.id = UUID()
            nextSegment.phaseType = "NoiseSegment"
            nextSegment.startTime = endTime
            nextSegment.session = session
            currentNoiseSegment = nextSegment
        } else {
            currentNoiseSegment = nil
        }
        saveContext()
    }

    func addPossibleApneaEvent(_ event: PossibleApneaEvent) {
        guard let segment = currentNoiseSegment ?? currentPhase else { return }

        let soundEvent = SoundEventEntity(context: context)
        soundEvent.id = UUID()
        soundEvent.eventType = "Possible apnea"
        soundEvent.startTime = event.startTime
        soundEvent.endTime = event.endTime
        soundEvent.duration = event.duration
        soundEvent.intensity = event.recoveryConfidence
        soundEvent.averageConfidence = event.recoveryConfidence
        soundEvent.maximumConfidence = event.recoveryConfidence
        soundEvent.possibleApnea = true
        soundEvent.phase = segment
        saveContext()
    }

    @discardableResult
    func addAudioClip(
        fileName: String,
        type: AudioClipType,
        startTime: Date,
        endTime: Date,
        preRoll: TimeInterval,
        postRoll: TimeInterval,
        confidence: Double,
        sessionID: UUID? = nil
    ) -> AudioClipEntity? {
        let session = currentSession ?? sessionID.flatMap { id in
            let request: NSFetchRequest<SleepSessionEntity> = SleepSessionEntity.fetchRequest()
            request.fetchLimit = 1
            request.predicate = NSPredicate(format: "id == %@", id as CVarArg)
            return try? context.fetch(request).first
        }

        guard let session else {
            print("No s'ha guardat el clip perquè no hi ha sessió activa")
            return nil
        }

        return audioClipManager.addClip(
            fileName: fileName,
            type: type,
            startTime: startTime,
            endTime: endTime,
            preRoll: preRoll,
            postRoll: postRoll,
            confidence: confidence,
            session: session
        )
    }

    func addNoiseIntervalSummary(
        startTime: Date,
        endTime: Date,
        averageRMS: Double,
        minimumRMS: Double,
        maximumRMS: Double,
        categoryCounts: [SoundCategory: Int]
    ) {
        guard let phase = currentPhase else { return }

        let event = SoundEventEntity(context: context)
        event.id = UUID()
        event.eventType = "Noise summary"
        event.startTime = startTime
        event.endTime = endTime
        event.duration = endTime.timeIntervalSince(startTime)
        event.averageRMS = averageRMS
        event.minimumRMS = minimumRMS
        event.maximumRMS = maximumRMS
        event.intensity = maximumRMS
        event.humanCount = Int32(categoryCounts[.humans] ?? 0)
        event.animalCount = Int32(categoryCounts[.animals] ?? 0)
        event.domesticCount = Int32(categoryCounts[.domestic] ?? 0)
        event.musicCount = Int32(categoryCounts[.music] ?? 0)
        event.transportCount = Int32(categoryCounts[.transport] ?? 0)
        event.natureCount = Int32(categoryCounts[.nature] ?? 0)
        event.urbanCount = Int32(categoryCounts[.urban] ?? 0)
        event.otherCount = Int32(categoryCounts[.other] ?? 0)
        event.phase = phase
        saveContext()
    }

    func updateCurrentSessionSummary(
        snoreCount: Int,
        possibleApneaCount: Int,
        averageNoiseLevel: Double,
        peakNoiseLevel: Double,
        otherSoundCount: Int = 0
    ) {
        guard let session = currentSession else { return }

        session.snoreCount = Int32(snoreCount)
        session.possibleApneaCount = Int32(possibleApneaCount)
        session.otherSoundCount = Int32(otherSoundCount)
        session.averageNoiseLevel = averageNoiseLevel
        session.peakNoiseLevel = peakNoiseLevel
        saveContext()
    }

    func saveWeatherSnapshot(_ snapshot: SessionEnvironmentSnapshot, for sessionID: UUID) {
        let request: NSFetchRequest<SleepSessionEntity> = SleepSessionEntity.fetchRequest()
        request.fetchLimit = 1
        request.predicate = NSPredicate(format: "id == %@", sessionID as CVarArg)

        guard let session = try? context.fetch(request).first else {
            print("No s'ha trobat la sessió per guardar el snapshot ambiental")
            return
        }

        switch snapshot.phase {
        case .start:
            let weather = WeatherStartSessionEntity(context: context)
            weather.apply(snapshot: snapshot)
            weather.session = session
            session.weatherStart = weather
        case .end:
            let weather = WeatherEndSessionEntity(context: context)
            weather.apply(snapshot: snapshot)
            weather.session = session
            session.weatherEnd = weather
        }

        saveContext()
    }

    func endCurrentSession() {
        guard let session = currentSession else { return }

        let endTime = Date()
        session.endTime = endTime
        currentPhase?.endTime = endTime
        currentNoiseSegment?.endTime = endTime

        if saveContext() {
            currentSession = nil
            currentPhase = nil
            currentNoiseSegment = nil
        }
    }

    func addSleepSession(startTime: Date, endTime: Date, sleepQuality: Double) {
        let session = SleepSessionEntity(context: context)
        session.id = UUID()
        session.startTime = startTime
        session.endTime = endTime
        session.sleepQuality = sleepQuality
        saveContext()
    }

    func addSleepPhase(
        to session: SleepSessionEntity,
        phaseType: String,
        startTime: Date,
        endTime: Date,
        snoringIntensity: Double?,
        oxygenLevel: Double?,
        bodyMovement: Double?,
        heartRate: Double?
    ) {
        let phase = SleepPhaseEntity(context: context)
        phase.id = UUID()
        phase.phaseType = phaseType
        phase.startTime = startTime
        phase.endTime = endTime
        phase.snoringIntensity = snoringIntensity ?? 0
        phase.oxygenLevel = oxygenLevel ?? 0
        phase.bodyMovement = bodyMovement ?? 0
        phase.heartRate = heartRate ?? 0
        phase.session = session
        saveContext()
    }

    func addSoundEvent(
        to phase: SleepPhaseEntity,
        eventType: String,
        startTime: Date,
        endTime: Date,
        intensity: Double,
        frequency: Double?,
        possibleApnea: Bool?
    ) {
        let event = SoundEventEntity(context: context)
        event.id = UUID()
        event.eventType = eventType
        event.startTime = startTime
        event.endTime = endTime
        event.intensity = intensity
        event.duration = endTime.timeIntervalSince(startTime)
        event.frequency = frequency ?? 0
        event.possibleApnea = possibleApnea ?? false
        event.phase = phase
        saveContext()
    }

    func addSnoreEvent(_ summary: SnoreEventSummary) {
        guard let phase = currentNoiseSegment ?? currentPhase else { return }

        let event = SoundEventEntity(context: context)
        event.id = UUID()
        event.eventType = "Snore"
        event.startTime = summary.startTime
        event.endTime = summary.endTime
        event.duration = summary.duration
        event.intensity = summary.maximumRMS
        event.frequency = 0
        event.possibleApnea = false
        event.averageConfidence = summary.averageConfidence
        event.maximumConfidence = summary.maximumConfidence
        event.averageRMS = summary.averageRMS
        event.maximumRMS = summary.maximumRMS
        event.predictionCount = Int32(summary.predictionCount)
        event.phase = phase
        saveContext()
    }

    func fetchSleepSessions() -> [SleepSessionEntity] {
        let request: NSFetchRequest<SleepSessionEntity> = SleepSessionEntity.fetchRequest()
        request.sortDescriptors = [NSSortDescriptor(keyPath: \SleepSessionEntity.startTime, ascending: false)]

        do {
            return try context.fetch(request)
        } catch {
            print("Error recuperant sessions de son: \(error.localizedDescription)")
            return []
        }
    }

    func deleteSleepSession(_ session: SleepSessionEntity) {
        audioClipManager.deleteAllClips(for: session)
        context.delete(session)
        saveContext()
    }

    func deleteAudioClip(_ clip: AudioClipEntity) {
        audioClipManager.deleteClip(clip)
    }

    func deleteAudioClips(olderThan date: Date) {
        audioClipManager.deleteClips(olderThan: date)
    }

    @discardableResult
    private func saveContext() -> Bool {
        guard context.hasChanges else { return true }

        do {
            try context.save()
            return true
        } catch {
            print("Error guardant dades de son: \(error.localizedDescription)")
            return false
        }
    }
}
