//
//  SleepTrackingViewModel.swift
//  SnoreDetection
//
//  Created by Miquel Toha Perera on 21/3/25.
//

import Foundation
import os
import ActivityKit
import AVFoundation
import Accelerate
import Combine
import UIKit

class SleepTrackingViewModel: ObservableObject {
  @Published var isTracking = false
  @Published var startTrackingError: String?
  @Published var currentRMS: Float = 0.0
  @Published var averageRMS: Float = 0.0
  @Published var soundAnalysisLabel: String = "Sin clasificar"
  @Published var soundAnalysisCategory: String = "Altres"
  @Published var soundAnalysisConfidence: Double = 0.0
  @Published var snoreCount = 0
  @Published var possibleApneaSequence = 0
  @Published var possibleApneaCount = 0
  @Published var lastPossibleApneaDuration: TimeInterval = 0
  @Published var lastPossibleApneaLabel = "Cap episodi"
  @Published var snoreBannerSequence = 0
  @Published var snoreBannerConfidence: Double = 0.0

  private var audioEngine: AVAudioEngine?
  private var inputNode: AVAudioInputNode?
  private var hasInstalledTap = false
  private var cancellables = Set<AnyCancellable>()
  private var audioNotificationTokens: [NSObjectProtocol] = []
  private var isAudioClipPlaybackActive = false
  private var isRestartingAudio = false
  private var isAudioInterrupted = false
  private var audioRetryAttempt = 0
  private var scheduledAudioRetry: DispatchWorkItem?
  private var sampleRate: Double = 44100.0
  private let rmsThreshold: Float = 0.003

  private var rollingSamples: [Float] = []
  private var samplesSinceAnalysis = 0
  private var rmsSum: Double = 0
  private var rmsMeasurementCount = 0
  private var latestRMS: Float = 0
  private var lastBannerTime = Date.distantPast
  private var lastSnoringClassificationTime = Date.distantPast
  private var snoreBannerEpisodeActive = false
  private let bannerCooldown: TimeInterval = 1
  private let snoreEpisodeGap: TimeInterval = 3
  private let analysisQueue = DispatchQueue(label: "SnoreDetection.ModelAnalysis", qos: .userInitiated)
  private let inferenceStateLock = NSLock()
  private var inferenceInFlight = false
  private var droppedInferenceBufferCount = 0
  private var lastUIUpdateTime = Date.distantPast
  private let minimumUIUpdateInterval: TimeInterval = 0.5
  private let snoreEventTracker = SnoreEventTracker()
  private let possibleApneaTracker = PossibleApneaTracker()
  private var completedSnoreEvents: [SnoreEventSummary] = []
  private var pendingCompletedSnoreEvent: SnoreEventSummary?
  private var finalizedSnoreEventCount = 0
  private let eventMergeWindow: TimeInterval = 3.0
  private let modelSampleRate: Double = 48_000
  private let yamNetClassifier = YAMNetClassifier()
  private let sleepDataManager: SleepDataManager
  private let toastManager: ToastManager
  private let audioClipCapture = AudioClipCaptureManager(bufferDuration: 15)
  private let audioClipQueue = DispatchQueue(
    label: "SnoreDetection.AudioClipCapture",
    qos: .utility
  )
  private struct PendingApneaClip {
    let event: PossibleApneaEvent
    let sessionID: UUID
    let workItem: DispatchWorkItem
  }
  private var pendingApneaClips: [UUID: PendingApneaClip] = [:]
  private let locationWeatherManager = LocationWeatherManager.shared
  private let healthKitManager = HealthKitManager()
  private var currentSessionID: UUID?
  private struct AmbientSoundAggregate {
    var startTime: Date
    var endTime: Date
    var count: Int
    var maximumConfidence: Double
  }
  private var ambientSoundAggregates: [String: AmbientSoundAggregate] = [:]
  private let ambientSoundMinimumConfidence = 0.4
  private let checkpointInterval: TimeInterval = 5 * 60
  private var nextCheckpointDate = Date.distantFuture
  private var noiseIntervalStart = Date()
  private var noiseIntervalRMSSum: Double = 0
  private var noiseIntervalRMSCount = 0
  private var noiseIntervalRMSMinimum = Float.greatestFiniteMagnitude
  private var noiseIntervalRMSMaximum: Float = 0
  private var sessionPeakRMS: Float = 0

  init(sleepDataManager: SleepDataManager, toastManager: ToastManager) {
    self.sleepDataManager = sleepDataManager
    self.toastManager = toastManager

    yamNetClassifier.onClassification = { [weak self] label, confidence in
      guard let self else { return }
      let timestamp = Date()

      DispatchQueue.main.async {
        self.soundAnalysisLabel = label
        self.soundAnalysisCategory = SoundCategory.category(for: label).rawValue
        self.soundAnalysisConfidence = confidence
        if #available(iOS 16.2, *) {
          self.updateLiveActivityIfNeeded()
        }
      }

      self.consumeAudioClassification(label: label, confidence: confidence, timestamp: timestamp)
    }

    registerAudioNotifications()
  }

  deinit {
    audioNotificationTokens.forEach(NotificationCenter.default.removeObserver)
  }

  private func registerAudioNotifications() {
    let center = NotificationCenter.default
    let audioSession = AVAudioSession.sharedInstance()

    audioNotificationTokens.append(
      center.addObserver(
        forName: .audioClipPlaybackStarted,
        object: nil,
        queue: nil
      ) { [weak self] _ in
        DispatchQueue.main.async { [weak self] in
          self?.pauseAudioForClipPlayback()
        }
      }
    )

    audioNotificationTokens.append(
      center.addObserver(
        forName: .audioClipPlaybackEnded,
        object: nil,
        queue: nil
      ) { [weak self] _ in
        DispatchQueue.main.async { [weak self] in
          self?.resumeAudioAfterClipPlayback()
        }
      }
    )

    audioNotificationTokens.append(
      center.addObserver(
        forName: AVAudioSession.interruptionNotification,
        object: audioSession,
        queue: nil
      ) { [weak self] notification in
        DispatchQueue.main.async { [weak self] in
          self?.handleAudioInterruption(notification)
        }
      }
    )

    audioNotificationTokens.append(
      center.addObserver(
        forName: AVAudioSession.routeChangeNotification,
        object: audioSession,
        queue: nil
      ) { [weak self] notification in
        DispatchQueue.main.async { [weak self] in
          self?.handleAudioRouteChange(notification)
        }
      }
    )

    audioNotificationTokens.append(
      center.addObserver(
        forName: AVAudioSession.mediaServicesWereResetNotification,
        object: audioSession,
        queue: nil
      ) { [weak self] _ in
        DispatchQueue.main.async { [weak self] in
          self?.restartAudioIfNeeded(
            reason: "reinici dels serveis multimèdia",
            reactivateAudioSession: true
          )
        }
      }
    )

    audioNotificationTokens.append(
      center.addObserver(
        forName: .AVAudioEngineConfigurationChange,
        object: nil,
        queue: nil
      ) { [weak self] notification in
        // Apple indica que no s'ha de desassignar l'engine dins del callback intern.
        DispatchQueue.main.async { [weak self] in
          guard
            let self,
            let notificationEngine = notification.object as? AVAudioEngine,
            notificationEngine === self.audioEngine
          else {
            return
          }

          self.restartAudioIfNeeded(
            reason: "canvi de configuració de AVAudioEngine",
            reactivateAudioSession: false
          )
        }
      }
    )
  }

  private func handleAudioRouteChange(_ notification: Notification) {
    guard isTracking, !isAudioClipPlaybackActive else { return }

    let reasonValue = notification.userInfo?[AVAudioSessionRouteChangeReasonKey] as? UInt
    let reason = reasonValue.flatMap(AVAudioSession.RouteChangeReason.init(rawValue:))
    print("Canvi de ruta d'àudio: \(String(describing: reason))")
    logCurrentAudioRoute(prefix: "Ruta després del canvi")

    // La ruta pot emetre més d'una notificació mentre es negocia el dispositiu.
    // Esperem que la nova ruta quedi estable i només reiniciem si l'engine s'ha aturat.
    DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
      print("Intentant recuperar l'àudio després del canvi de ruta")
      self?.restartAudioIfNeeded(
        reason: "canvi de ruta d'àudio",
        reactivateAudioSession: true,
        ignoreInterruption: true
      )
    }
  }

  private func logCurrentAudioRoute(prefix: String) {
    let session = AVAudioSession.sharedInstance()
    print("\(prefix) - category: \(session.category.rawValue), mode: \(session.mode.rawValue)")
    print("\(prefix) - availableInputs: \(String(describing: session.availableInputs))")
    print("\(prefix) - inputs: \(session.currentRoute.inputs)")
    print("\(prefix) - outputs: \(session.currentRoute.outputs)")
  }

  private func handleAudioInterruption(_ notification: Notification) {
    guard
      let interruptionTypeValue = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
      let interruptionType = AVAudioSession.InterruptionType(rawValue: interruptionTypeValue)
    else {
      return
    }

    switch interruptionType {
    case .began:
      isAudioInterrupted = true
      print("Interrupció d'àudio iniciada")
    case .ended:
      isAudioInterrupted = false
      print("Interrupció d'àudio finalitzada")
      DispatchQueue.main.asyncAfter(deadline: .now() + 0.25) { [weak self] in
        self?.restartAudioIfNeeded(reason: "final de la interrupció")
      }
    @unknown default:
      break
    }
  }

  func handleScenePhaseChange() {
    guard isTracking else { return }

    restartAudioIfNeeded(reason: "retorn al primer pla")
  }

  private func restartAudioIfNeeded(
    reason: String,
    reactivateAudioSession: Bool = true,
    ignoreInterruption: Bool = false
  ) {
    guard isTracking else {
      print("Recuperació ignorada: la sessió no està activa")
      return
    }

    guard !isAudioClipPlaybackActive else {
      print("Recuperació ajornada: reproducció d'un clip activa")
      return
    }

    guard !isRestartingAudio else {
      print("Recuperació ignorada: ja s'està reiniciant l'àudio")
      return
    }

    guard !isAudioInterrupted || ignoreInterruption else {
      print("Recuperació ajornada: interrupció d'àudio activa")
      return
    }

    guard audioEngine?.isRunning != true else {
      print("L'AVAudioEngine ja està actiu: \(reason)")
      return
    }

    isRestartingAudio = true
    defer { isRestartingAudio = false }

    print("Reiniciant l'àudio: \(reason)")
    startAudioEngine(
      preserveTrackingOnFailure: true,
      reactivateAudioSession: reactivateAudioSession,
      ignoreInterruption: ignoreInterruption
    )
  }

  private func scheduleAudioRetry(
    reactivateAudioSession: Bool = true,
    ignoreInterruption: Bool = false
  ) {
    guard isTracking, (!isAudioInterrupted || ignoreInterruption) else { return }

    scheduledAudioRetry?.cancel()
    audioRetryAttempt += 1
    let delay = min(pow(2.0, Double(audioRetryAttempt - 1)), 30.0)
    let workItem = DispatchWorkItem { [weak self] in
      self?.restartAudioIfNeeded(
        reason: "reintent d'activació #\(self?.audioRetryAttempt ?? 0)",
        reactivateAudioSession: reactivateAudioSession
      )
    }
    scheduledAudioRetry = workItem
    print("Reintent d'activació d'àudio en \(delay) s")
    DispatchQueue.main.asyncAfter(deadline: .now() + delay, execute: workItem)
  }

  @MainActor
  func startTracking(tags: Set<SleepContextTag> = []) {
    guard canStartTracking() else { return }

    print("Dins de startAudioEngine()...")
    currentRMS = 0
    averageRMS = 0
    soundAnalysisLabel = "Sin clasificar"
    soundAnalysisCategory = "Altres"
    soundAnalysisConfidence = 0
    snoreCount = 0
    finalizedSnoreEventCount = 0
    possibleApneaCount = 0
    lastPossibleApneaDuration = 0
    lastPossibleApneaLabel = "Cap episodi"
    possibleApneaTracker.reset()
    snoreBannerConfidence = 0
    rmsSum = 0
    rmsMeasurementCount = 0
    sessionPeakRMS = 0
    isAudioInterrupted = false
    audioRetryAttempt = 0
    scheduledAudioRetry?.cancel()
    scheduledAudioRetry = nil
    let trackingStart = Date()
    nextCheckpointDate = trackingStart.addingTimeInterval(checkpointInterval)
    noiseIntervalStart = trackingStart
    noiseIntervalRMSSum = 0
    noiseIntervalRMSCount = 0
    noiseIntervalRMSMinimum = .greatestFiniteMagnitude
    noiseIntervalRMSMaximum = 0
    lastUIUpdateTime = .distantPast
    inferenceStateLock.lock()
    inferenceInFlight = false
    droppedInferenceBufferCount = 0
    inferenceStateLock.unlock()
    pendingApneaClips.values.forEach { $0.workItem.cancel() }
    pendingApneaClips.removeAll(keepingCapacity: false)
    audioClipCapture.reset()
    rollingSamples.removeAll(keepingCapacity: true)
    samplesSinceAnalysis = 0
    lastBannerTime = .distantPast
    lastSnoringClassificationTime = .distantPast
    snoreBannerEpisodeActive = false
    ambientSoundAggregates.removeAll(keepingCapacity: false)
    analysisQueue.sync {
      snoreEventTracker.reset()
      completedSnoreEvents.removeAll(keepingCapacity: false)
      pendingCompletedSnoreEvent = nil
    }
    startAudioEngine()

    if isTracking {
      sleepDataManager.startNewSession(tags: tags)
      if let sessionID = sleepDataManager.currentSession?.id {
        currentSessionID = sessionID
        Task { @MainActor [weak self] in
          guard let self else { return }
          if let snapshot = await self.locationWeatherManager.captureSnapshot(phase: .start) {
            self.sleepDataManager.saveWeatherSnapshot(snapshot, for: sessionID)
            SessionEnvironmentStore.save(snapshot, for: sessionID)
          }
        }
      }
      if #available(iOS 16.2, *) {
        startLiveActivity()
      }
    }
  }

  @MainActor
  private func canStartTracking() -> Bool {
    let device = UIDevice.current
    device.isBatteryMonitoringEnabled = true

    let batteryLevel = device.batteryLevel
    let batteryState = device.batteryState
    let isCharging = batteryState == .charging || batteryState == .full
    let hasEnoughBattery = batteryLevel >= 0.60

    guard hasEnoughBattery || isCharging else {
      let percentage = batteryLevel >= 0
        ? "(Int(batteryLevel * 100))%"
        : "desconegut"

      startTrackingError = "La sessió necessita més d’un 60% de bateria o l’iPhone connectat al carregador. Bateria actual: (percentage)."
      print("⛔️ Sessió no iniciada: bateria insuficient ((percentage)), estat: (batteryState.rawValue)")
      return false
    }

    startTrackingError = nil
    print("🔋 Bateria validada: (Int(max(batteryLevel, 0) * 100))%, carregant: (isCharging)")
    return true
  }

  @MainActor
  func stopTracking() {
    let wasTracking = isTracking
    let sessionID = currentSessionID ?? sleepDataManager.currentSession?.id
    isAudioInterrupted = false
    scheduledAudioRetry?.cancel()
    scheduledAudioRetry = nil
    flushPendingApneaClips(at: Date())
    isTracking = false
    stopAudioEngine()

    if wasTracking {
      let (events, possibleApneaEvent) = analysisQueue.sync {
        let finalPossibleApneaEvent = possibleApneaTracker.finish(at: Date())
        if let finalEvent = snoreEventTracker.finish(at: Date()) {
          queueCompletedSnoreEvent(finalEvent)
        }
        if let pendingEvent = pendingCompletedSnoreEvent {
          appendFinalizedSnoreEvent(pendingEvent)
          pendingCompletedSnoreEvent = nil
        }
        let events = completedSnoreEvents
        completedSnoreEvents.removeAll(keepingCapacity: false)
        return (events, finalPossibleApneaEvent)
      }
      if let possibleApneaEvent {
        recordPossibleApneaEvent(possibleApneaEvent)
      }
      events.forEach { event in
        sleepDataManager.addSnoreEvent(event)
      }
      _ = takeAmbientSoundSummaries()
      sleepDataManager.updateCurrentSessionSummary(
        snoreCount: snoreCount,
        possibleApneaCount: possibleApneaCount,
        averageNoiseLevel: Double(averageRMS),
        peakNoiseLevel: Double(sessionPeakRMS)
      )
      sleepDataManager.endCurrentSession()
      if let sessionID {
        Task { @MainActor [weak self] in
          guard let self else { return }
          if let snapshot = await self.locationWeatherManager.captureSnapshot(phase: .end) {
            self.sleepDataManager.saveWeatherSnapshot(snapshot, for: sessionID)
            SessionEnvironmentStore.save(snapshot, for: sessionID)
          }
          await self.healthKitManager.logMostRecentSleepDay()
        }
      }
      currentSessionID = nil
      rollingSamples.removeAll(keepingCapacity: false)
      completedSnoreEvents.removeAll(keepingCapacity: false)
      pendingCompletedSnoreEvent = nil
      if #available(iOS 16.2, *) {
        endLiveActivity()
      }
    }
  }

  private func startAudioEngine(
    preserveTrackingOnFailure: Bool = false,
    reactivateAudioSession: Bool = true,
    ignoreInterruption: Bool = false
  ) {
    stopAudioEngine()

    let audioSession = AVAudioSession.sharedInstance()
    do {
      if reactivateAudioSession {
        try audioSession.setCategory(
          .playAndRecord,
          mode: .default,
          options: [.allowBluetoothHFP, .mixWithOthers]
        )
        try audioSession.setPreferredSampleRate(modelSampleRate)
        try audioSession.setActive(true)
        logCurrentAudioRoute(prefix: "Ruta després d'activar la sessió")
      }
    } catch {
      audioEngine = nil
      inputNode = nil
      print("Error configurant la sessio d'audio: \(error.localizedDescription)")
      if preserveTrackingOnFailure {
        scheduleAudioRetry(
          reactivateAudioSession: reactivateAudioSession,
          ignoreInterruption: ignoreInterruption
        )
      } else {
        isTracking = false
      }
      return
    }

    audioEngine = AVAudioEngine()
    guard let engine = audioEngine else { return }
    inputNode = engine.inputNode
    guard let input = inputNode else { return }

    let format = input.outputFormat(forBus: 0)
    guard format.sampleRate > 0, format.channelCount > 0 else {
      audioEngine = nil
      inputNode = nil
      print("Format d'entrada d'audio invalid: \(format)")
      if preserveTrackingOnFailure {
        scheduleAudioRetry(
          reactivateAudioSession: reactivateAudioSession,
          ignoreInterruption: ignoreInterruption
        )
      } else {
        isTracking = false
      }
      return
    }

    sampleRate = format.sampleRate

    do {
      try yamNetClassifier.start()
    } catch {
      print("YAMNet no disponible: \\(error.localizedDescription)")
    }

    input.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak self] buffer, _ in
      guard let self else { return }
      self.processAudioBuffer(buffer)

      self.inferenceStateLock.lock()
      let canEnqueueInference = !self.inferenceInFlight
      if canEnqueueInference {
        self.inferenceInFlight = true
      } else {
        self.droppedInferenceBufferCount += 1
      }
      let droppedCount = self.droppedInferenceBufferCount
      self.inferenceStateLock.unlock()

      guard canEnqueueInference else {
        if droppedCount.isMultiple(of: 100) {
          print("YAMNet: buffers descartats per saturació de la inferència: \(droppedCount)")
        }
        return
      }

      self.analysisQueue.async { [weak self] in
        guard let self else { return }
        autoreleasepool {
          self.yamNetClassifier.analyze(buffer)
        }
        self.inferenceStateLock.lock()
        self.inferenceInFlight = false
        self.inferenceStateLock.unlock()
      }
    }
    hasInstalledTap = true

    do {
      try engine.start()
      isTracking = true
      audioRetryAttempt = 0
      scheduledAudioRetry = nil
      print("Monitoritzacio iniciada")
    } catch {
      if hasInstalledTap {
        input.removeTap(onBus: 0)
        hasInstalledTap = false
      }
      audioEngine = nil
      inputNode = nil
      print("Error engegant l'audio: \(error.localizedDescription)")

      if preserveTrackingOnFailure {
        scheduleAudioRetry(
          reactivateAudioSession: reactivateAudioSession,
          ignoreInterruption: ignoreInterruption
        )
      } else {
        isTracking = false
      }
    }
  }

  private func pauseAudioForClipPlayback() {
    guard isTracking, !isAudioClipPlaybackActive else { return }

    isAudioClipPlaybackActive = true
    audioEngine?.pause()
    print("⏸️ Monitorització pausada per escoltar un clip")
  }

  private func resumeAudioAfterClipPlayback() {
    guard isTracking, isAudioClipPlaybackActive else { return }

    isAudioClipPlaybackActive = false

    guard let engine = audioEngine else {
      restartAudioIfNeeded(reason: "reprendre després d'escoltar un clip")
      return
    }

    do {
      engine.prepare()
      try engine.start()
      print("▶️ Monitorització represa després del clip")
    } catch {
      print("❌ No s'ha pogut reprendre la monitorització després del clip: \(error.localizedDescription)")
      restartAudioIfNeeded(reason: "error reprenent després d'escoltar un clip")
    }
  }

  private func stopAudioEngine() {
    if hasInstalledTap, let inputNode {
      inputNode.removeTap(onBus: 0)
      hasInstalledTap = false
    }

    audioEngine?.stop()
    yamNetClassifier.stop()
    audioEngine = nil
    inputNode = nil
    print("Monitoritzacio aturada")
  }

  private func processAudioBuffer(_ buffer: AVAudioPCMBuffer) {
    guard let channelData = buffer.floatChannelData?[0] else { return }
    let frameLength = Int(buffer.frameLength)
    let samples = Array(UnsafeBufferPointer(start: channelData, count: frameLength))

    let rms = calculateRMS(samples: samples)
    let now = Date()
    audioClipCapture.append(buffer, timestamp: now)
    latestRMS = rms
    sessionPeakRMS = max(sessionPeakRMS, rms)
    rmsSum += Double(rms)
    rmsMeasurementCount += 1
    let sessionAverage = Float(rmsSum / Double(rmsMeasurementCount))
    let shouldCheckpoint = now >= nextCheckpointDate
    let shouldRefreshUI = now.timeIntervalSince(lastUIUpdateTime) >= minimumUIUpdateInterval
        || shouldCheckpoint
    if shouldRefreshUI {
      lastUIUpdateTime = now
    }
    let checkpointPeakRMS = sessionPeakRMS
    if shouldCheckpoint {
      nextCheckpointDate = now.addingTimeInterval(checkpointInterval)
    }

    DispatchQueue.main.async {
      if shouldRefreshUI {
        self.currentRMS = rms
        self.averageRMS = sessionAverage
      }
      self.noiseIntervalRMSSum += Double(rms)
      self.noiseIntervalRMSCount += 1
      self.noiseIntervalRMSMinimum = min(self.noiseIntervalRMSMinimum, rms)
      self.noiseIntervalRMSMaximum = max(self.noiseIntervalRMSMaximum, rms)

      if shouldCheckpoint {
        let intervalCount = max(self.noiseIntervalRMSCount, 1)
        let intervalAverage = self.noiseIntervalRMSSum / Double(intervalCount)
        let intervalMinimum = self.noiseIntervalRMSMinimum == .greatestFiniteMagnitude
          ? Double(rms)
          : Double(self.noiseIntervalRMSMinimum)
        let intervalMaximum = Double(self.noiseIntervalRMSMaximum)
        let intervalStart = self.noiseIntervalStart

        self.noiseIntervalStart = now
        self.noiseIntervalRMSSum = 0
        self.noiseIntervalRMSCount = 0
        self.noiseIntervalRMSMinimum = .greatestFiniteMagnitude
        self.noiseIntervalRMSMaximum = 0

        self.persistSessionCheckpoint(
          averageNoise: intervalAverage,
          minimumNoise: intervalMinimum,
          peakNoise: intervalMaximum,
          intervalStart: intervalStart,
          processedAt: now
        )
      }
      if shouldRefreshUI, #available(iOS 16.2, *) {
        self.updateLiveActivityIfNeeded()
      }
    }

    // El buffer també es passa al classificador YAMNet en una cua serial separada.
  }

  @MainActor
  private func persistSessionCheckpoint(
    averageNoise: Double,
    minimumNoise: Double,
    peakNoise: Double,
    intervalStart: Date,
    processedAt: Date
  ) {
    guard isTracking, currentSessionID != nil else { return }

    let ambientSounds = takeAmbientSoundSummaries()
    var categoryCounts: [SoundCategory: Int] = [:]
    for sound in ambientSounds {
      let category = SoundCategory.category(for: sound.label)
      categoryCounts[category, default: 0] += sound.count
    }

    sleepDataManager.addNoiseIntervalSummary(
      startTime: intervalStart,
      endTime: processedAt,
      averageRMS: averageNoise,
      minimumRMS: minimumNoise,
      maximumRMS: peakNoise,
      categoryCounts: categoryCounts
    )
    sleepDataManager.updateCurrentSessionSummary(
      snoreCount: snoreCount,
      possibleApneaCount: possibleApneaCount,
      averageNoiseLevel: Double(averageRMS),
      peakNoiseLevel: Double(sessionPeakRMS)
    )
    print("Checkpoint de soroll guardat: \(processedAt.formatted(date: .omitted, time: .standard))")
  }

  @MainActor
  private func takeAmbientSoundSummaries() -> [AmbientSoundSummary] {
    analysisQueue.sync {
      let summaries = ambientSoundAggregates.map { label, aggregate in
        AmbientSoundSummary(
          label: label,
          startTime: aggregate.startTime,
          endTime: aggregate.endTime,
          count: aggregate.count,
          maximumConfidence: aggregate.maximumConfidence
        )
      }
      ambientSoundAggregates.removeAll(keepingCapacity: false)
      return summaries
    }
  }

  private func recordAmbientSound(label: String, confidence: Double, timestamp: Date) {
    guard confidence >= ambientSoundMinimumConfidence else { return }

    let normalized = label.lowercased()
        .replacingOccurrences(of: "_", with: " ")
        .replacingOccurrences(of: "-", with: " ")
    guard normalized != "silence", normalized != "inside, small room" else { return }
    guard normalized != "snoring", normalized != "snort" else { return }

    if var aggregate = ambientSoundAggregates[label] {
      aggregate.endTime = timestamp
      aggregate.count += 1
      aggregate.maximumConfidence = max(aggregate.maximumConfidence, confidence)
      ambientSoundAggregates[label] = aggregate
    } else {
      ambientSoundAggregates[label] = AmbientSoundAggregate(
        startTime: timestamp,
        endTime: timestamp,
        count: 1,
        maximumConfidence: confidence
      )
    }
  }

  private func isSnoringLabel(_ label: String) -> Bool {
    let normalized = label
      .trimmingCharacters(in: .whitespacesAndNewlines)
      .lowercased()
    return normalized == "snoring" || normalized == "snore" || normalized == "snores"
  }

  private func consumeAudioClassification(
    label: String,
    confidence: Double,
    timestamp: Date
  ) {
    guard !isAudioClipPlaybackActive else { return }

    if let possibleApneaEvent = possibleApneaTracker.consume(
      label: label,
      confidence: confidence,
      timestamp: timestamp
    ) {
      DispatchQueue.main.async { [weak self] in
        self?.recordPossibleApneaEvent(possibleApneaEvent)
      }
    }

    let isSnoring = isSnoringLabel(label)
    if !isSnoring {
      recordAmbientSound(label: label, confidence: confidence, timestamp: timestamp)
    }
    let snoringProbability = isSnoring ? confidence : 0.0

    if isSnoring, confidence >= 0.6 {
      let gapSincePreviousSnore = timestamp.timeIntervalSince(lastSnoringClassificationTime)
      let startsNewEpisode = !snoreBannerEpisodeActive || gapSincePreviousSnore >= snoreEpisodeGap

      lastSnoringClassificationTime = timestamp
      snoreBannerEpisodeActive = true

      if startsNewEpisode, timestamp.timeIntervalSince(lastBannerTime) >= bannerCooldown {
        lastBannerTime = timestamp
        print("Ronc acceptat per comptador: \(label) (\(Int(confidence * 100))%)")
        DispatchQueue.main.async { [weak self] in
          guard let self else { return }
          self.snoreBannerConfidence = confidence
          self.snoreBannerSequence += 1
          self.snoreCount += 1
          self.saveAcceptedSnoreClip(
            timestamp: timestamp,
            confidence: confidence
          )
          self.sleepDataManager.updateCurrentSessionSummary(
            snoreCount: self.snoreCount,
            possibleApneaCount: self.possibleApneaCount,
            averageNoiseLevel: Double(self.averageRMS),
            peakNoiseLevel: Double(self.sessionPeakRMS)
          )
          if #available(iOS 16.2, *) {
            self.updateLiveActivityIfNeeded(force: true)
          }
        }
      }
    } else if snoreBannerEpisodeActive,
              timestamp.timeIntervalSince(lastSnoringClassificationTime) >= snoreEpisodeGap {
      snoreBannerEpisodeActive = false
    }

    let sample = SnorePredictionSample(
      timestamp: timestamp,
      snoringProbability: snoringProbability,
      rms: Double(latestRMS)
    )

    guard let event = snoreEventTracker.consume(sample) else {
      DispatchQueue.main.async { [weak self] in
        if #available(iOS 16.2, *) {
          self?.updateLiveActivityIfNeeded()
        }
      }
      return
    }
    queueCompletedSnoreEvent(event)

    DispatchQueue.main.async { [weak self] in
      if #available(iOS 16.2, *) {
        self?.updateLiveActivityIfNeeded(force: true)
      }
    }

    DispatchQueue.main.async { [weak self] in
      self?.persistCompletedSnoreEvents()
    }
  }

  private func captureAndSaveAudioClip(
    type: AudioClipType,
    eventStart: Date,
    eventEnd: Date,
    requestedStart: Date,
    requestedEnd: Date,
    confidence: Double,
    sessionID: UUID?
  ) {
    let fileName = "\(type.rawValue)-\(UUID().uuidString).caf"

    audioClipQueue.async { [weak self] in
      guard let self else { return }

      self.audioClipCapture.writeClip(
        from: requestedStart,
        to: requestedEnd,
        fileName: fileName
      ) { result in
        switch result {
        case .success(let captured):
          DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            let actualPreRoll = max(
              0,
              eventStart.timeIntervalSince(captured.startTime)
            )
            let actualPostRoll = max(
              0,
              captured.endTime.timeIntervalSince(eventEnd)
            )
            self.sleepDataManager.addAudioClip(
              fileName: fileName,
              type: type,
              startTime: captured.startTime,
              endTime: captured.endTime,
              preRoll: actualPreRoll,
              postRoll: actualPostRoll,
              confidence: confidence,
              sessionID: sessionID
            )
            print(
              "Clip d'àudio guardat: \(type.rawValue), " +
              "\(captured.startTime.formatted(date: .omitted, time: .standard)) - " +
              "\(captured.endTime.formatted(date: .omitted, time: .standard))"
            )
          }
        case .failure(let error):
          print("No s'ha pogut guardar el clip \(type.rawValue): \(error.localizedDescription)")
        }
      }
    }
  }

  @MainActor
  private func saveAcceptedSnoreClip(timestamp: Date, confidence: Double) {
    guard let sessionID = currentSessionID else { return }

    captureAndSaveAudioClip(
      type: .snore,
      eventStart: timestamp,
      eventEnd: timestamp,
      requestedStart: timestamp.addingTimeInterval(-2),
      requestedEnd: timestamp,
      confidence: confidence,
      sessionID: sessionID
    )
  }

  @MainActor
  private func saveSnoreAudioClip(_ event: SnoreEventSummary) {
    guard let sessionID = currentSessionID else { return }
    captureAndSaveAudioClip(
      type: .snore,
      eventStart: event.startTime,
      eventEnd: event.endTime,
      requestedStart: event.startTime.addingTimeInterval(-2),
      requestedEnd: event.endTime,
      confidence: event.averageConfidence,
      sessionID: sessionID
    )
  }

  @MainActor
  private func scheduleApneaAudioClip(_ event: PossibleApneaEvent) {
    guard let sessionID = currentSessionID else { return }

    let clipID = UUID()
    let workItem = DispatchWorkItem { [weak self] in
      guard let self else { return }
      self.captureAndSaveAudioClip(
        type: .apnea,
        eventStart: event.startTime,
        eventEnd: event.endTime,
        requestedStart: event.startTime.addingTimeInterval(-15),
        requestedEnd: event.endTime.addingTimeInterval(20),
        confidence: event.recoveryConfidence,
        sessionID: sessionID
      )
      DispatchQueue.main.async { [weak self] in
        self?.pendingApneaClips.removeValue(forKey: clipID)
      }
    }

    pendingApneaClips[clipID] = PendingApneaClip(
      event: event,
      sessionID: sessionID,
      workItem: workItem
    )
    audioClipQueue.asyncAfter(
      deadline: .now() + 20,
      execute: workItem
    )
  }

  @MainActor
  private func flushPendingApneaClips(at endTime: Date) {
    let pending = Array(pendingApneaClips.values)
    pendingApneaClips.removeAll(keepingCapacity: false)

    for pendingClip in pending {
      pendingClip.workItem.cancel()
      captureAndSaveAudioClip(
        type: .apnea,
        eventStart: pendingClip.event.startTime,
        eventEnd: pendingClip.event.endTime,
        requestedStart: pendingClip.event.startTime.addingTimeInterval(-15),
        requestedEnd: max(endTime, pendingClip.event.endTime),
        confidence: pendingClip.event.recoveryConfidence,
        sessionID: pendingClip.sessionID
      )
    }
  }

  @MainActor
  private func recordPossibleApneaEvent(_ event: PossibleApneaEvent) {
    possibleApneaCount += 1
    sleepDataManager.addPossibleApneaEvent(event)
    scheduleApneaAudioClip(event)
    lastPossibleApneaDuration = event.duration
    lastPossibleApneaLabel = event.recoveryLabel
    possibleApneaSequence += 1
    if #available(iOS 16.2, *) {
      updateLiveActivityIfNeeded(force: true)
    }
  }

  private func appendFinalizedSnoreEvent(_ event: SnoreEventSummary) {
    completedSnoreEvents.append(event)
    finalizedSnoreEventCount += 1
  }

  private func queueCompletedSnoreEvent(_ event: SnoreEventSummary) {
    if let pendingEvent = pendingCompletedSnoreEvent {
      let gap = event.startTime.timeIntervalSince(pendingEvent.endTime)
      if gap >= 0, gap <= eventMergeWindow {
        pendingCompletedSnoreEvent = mergeSnoreEvents(pendingEvent, event)
      } else {
        appendFinalizedSnoreEvent(pendingEvent)
        pendingCompletedSnoreEvent = event
      }
    } else {
      pendingCompletedSnoreEvent = event
    }
  }

  private func mergeSnoreEvents(
    _ first: SnoreEventSummary,
    _ second: SnoreEventSummary
  ) -> SnoreEventSummary {
    let totalCount = first.predictionCount + second.predictionCount
    let firstWeight = Double(first.predictionCount) / Double(totalCount)
    let secondWeight = Double(second.predictionCount) / Double(totalCount)

    return SnoreEventSummary(
      startTime: min(first.startTime, second.startTime),
      endTime: max(first.endTime, second.endTime),
      averageConfidence: first.averageConfidence * firstWeight
        + second.averageConfidence * secondWeight,
      maximumConfidence: max(first.maximumConfidence, second.maximumConfidence),
      averageRMS: first.averageRMS * firstWeight + second.averageRMS * secondWeight,
      maximumRMS: max(first.maximumRMS, second.maximumRMS),
      predictionCount: totalCount
    )
  }

  @MainActor
  private func persistCompletedSnoreEvents() {
    let events = analysisQueue.sync {
      let events = completedSnoreEvents
      completedSnoreEvents.removeAll(keepingCapacity: false)
      return events
    }
    events.forEach { event in
      sleepDataManager.addSnoreEvent(event)
    }
  }

  @available(iOS 16.2, *)
  @MainActor
  private func startLiveActivity() {
    LiveActivityManager.shared.start(
      sessionStart: Date(),
      state: makeLiveActivityState()
    )
  }

  @available(iOS 16.2, *)
  @MainActor
  private func updateLiveActivityIfNeeded(force: Bool = false) {
    LiveActivityManager.shared.update(
      state: makeLiveActivityState(),
      force: force
    )
  }

  @available(iOS 16.2, *)
  @MainActor
  private func endLiveActivity() {
    LiveActivityManager.shared.end(state: makeLiveActivityState())
  }

  @available(iOS 16.2, *)
  @MainActor
  private func makeLiveActivityState() -> SnoreLiveActivityAttributes.ContentState {
    return SnoreLiveActivityAttributes.ContentState(
      snoreCount: snoreCount,
      backgroundNoise: Double(averageRMS),
      latestSound: soundAnalysisLabel,
      possibleApneaCount: possibleApneaCount,
      updatedAt: Date(),
      availableMemory: availableMemoryText()
    )
  }

  private func availableMemoryText() -> String {
    let bytes = os_proc_available_memory()
    let formatter = ByteCountFormatter()
    formatter.countStyle = .memory
    formatter.allowedUnits = [.useGB, .useMB]
    formatter.includesUnit = true
    return formatter.string(fromByteCount: Int64(bytes))
  }

  private func resampleForModel(_ samples: [Float]) -> [Float] {
    let targetCount = Int(modelSampleRate)
    guard !samples.isEmpty else { return [] }
    guard samples.count != targetCount else { return samples }
    guard samples.count > 1, targetCount > 1 else {
      return Array(repeating: samples[0], count: targetCount)
    }

    let scale = Double(samples.count - 1) / Double(targetCount - 1)
    return (0..<targetCount).map { targetIndex in
      let sourcePosition = Double(targetIndex) * scale
      let lowerIndex = Int(sourcePosition)
      let upperIndex = min(lowerIndex + 1, samples.count - 1)
      let fraction = Float(sourcePosition - Double(lowerIndex))
      return samples[lowerIndex] +
        (samples[upperIndex] - samples[lowerIndex]) * fraction
    }
  }

  private func calculateRMS(samples: [Float]) -> Float {
    guard !samples.isEmpty else { return 0.0 }
    var sum: Float = 0.0
    vDSP_svesq(samples, 1, &sum, vDSP_Length(samples.count))
    return sqrt(sum / Float(samples.count))
  }
}

class AudioFeatureExtractor {
  private static let fftSize = 2048
  private static let hopSize = 512
  private static let melBandCount = 128
  private static let coefficientCount = 13

  static func calculateZCR(from samples: [Float]) -> Float {
    guard samples.count > 1 else { return 0 }

    let padding = fftSize / 2
    let padded = Array(repeating: samples[0], count: padding) +
      samples +
      Array(repeating: samples[samples.count - 1], count: padding)

    var frameRates: [Float] = []
    var frameStart = 0
    while frameStart + fftSize <= padded.count {
      var crossings = 0
      let frameEnd = frameStart + fftSize
      for index in (frameStart + 1)..<frameEnd {
        if (padded[index - 1] >= 0) != (padded[index] >= 0) {
          crossings += 1
        }
      }
      frameRates.append(Float(crossings) / Float(fftSize))
      frameStart += hopSize
    }

    guard !frameRates.isEmpty else { return 0 }
    return frameRates.reduce(0, +) / Float(frameRates.count)
  }

  static func extractMFCCs(from signal: [Float], sampleRate: Double = 44_100) -> [Float] {
    guard signal.count >= fftSize, sampleRate > 0 else { return [] }

    let paddedSignal = reflectedPadding(signal, amount: fftSize / 2)
    let filters = melFilterBank(sampleRate: sampleRate)
    var window = [Float](repeating: 0, count: fftSize)
    vDSP_hann_window(&window, vDSP_Length(fftSize), 0)

    guard let fftSetup = vDSP_create_fftsetup(
      vDSP_Length(log2(Float(fftSize))),
      FFTRadix(FFT_RADIX2)
    ) else {
      return []
    }
    defer { vDSP_destroy_fftsetup(fftSetup) }

    var melSpectrogram: [[Float]] = []
    var frameStart = 0

    while frameStart + fftSize <= paddedSignal.count {
      let frame = Array(paddedSignal[frameStart..<(frameStart + fftSize)])
      var windowed = [Float](repeating: 0, count: fftSize)
      vDSP_vmul(frame, 1, window, 1, &windowed, 1, vDSP_Length(fftSize))

      let powerSpectrum = powerSpectrum(
        for: windowed,
        fftSetup: fftSetup
      )
      let melPowers = filters.map { filter in
        zip(filter, powerSpectrum).reduce(Float.zero) {
          $0 + $1.0 * $1.1
        }
      }
      melSpectrogram.append(melPowers)
      frameStart += hopSize
    }

    guard !melSpectrogram.isEmpty else { return [] }

    var decibels = melSpectrogram.map { frame in
      frame.map { 10 * log10(max($0, 1e-10)) }
    }
    let maximumDB = decibels.flatMap { $0 }.max() ?? 0
    let floorDB = maximumDB - 80

    for frameIndex in decibels.indices {
      for bandIndex in decibels[frameIndex].indices {
        decibels[frameIndex][bandIndex] = max(
          decibels[frameIndex][bandIndex],
          floorDB
        )
      }
    }

    var coefficientSums = [Float](repeating: 0, count: coefficientCount)
    for frame in decibels {
      let coefficients = dct(frame)
      for index in 0..<coefficientCount {
        coefficientSums[index] += coefficients[index]
      }
    }

    let frameCount = Float(decibels.count)
    return coefficientSums.map { $0 / frameCount }
  }

  private static func reflectedPadding(_ signal: [Float], amount: Int) -> [Float] {
    guard signal.count > amount else { return signal }

    let prefix = signal[1...amount].reversed()
    let suffixStart = signal.count - amount - 1
    let suffix = signal[suffixStart..<(signal.count - 1)].reversed()
    return Array(prefix) + signal + Array(suffix)
  }

  private static func powerSpectrum(
    for frame: [Float],
    fftSetup: FFTSetup
  ) -> [Float] {
    let halfSize = fftSize / 2
    var real = [Float](repeating: 0, count: halfSize)
    var imaginary = [Float](repeating: 0, count: halfSize)

    real.withUnsafeMutableBufferPointer { realPointer in
      imaginary.withUnsafeMutableBufferPointer { imaginaryPointer in
        guard let realBase = realPointer.baseAddress,
              let imaginaryBase = imaginaryPointer.baseAddress else {
          return
        }

        var split = DSPSplitComplex(realp: realBase, imagp: imaginaryBase)
        frame.withUnsafeBufferPointer { framePointer in
          guard let baseAddress = framePointer.baseAddress else { return }
          baseAddress.withMemoryRebound(
            to: DSPComplex.self,
            capacity: halfSize
          ) { complexPointer in
            vDSP_ctoz(
              complexPointer,
              2,
              &split,
              1,
              vDSP_Length(halfSize)
            )
            vDSP_fft_zrip(
              fftSetup,
              &split,
              1,
              vDSP_Length(log2(Float(fftSize))),
              FFTDirection(FFT_FORWARD)
            )
          }
        }
      }
    }

    var power = [Float](repeating: 0, count: halfSize + 1)
    // vDSP's packed real FFT is scaled by two relative to NumPy's
    // rFFT, so power must be divided by four to match librosa.
    let powerScale: Float = 0.25
    power[0] = real[0] * real[0] * powerScale
    power[halfSize] = imaginary[0] * imaginary[0] * powerScale

    if halfSize > 1 {
      for index in 1..<halfSize {
        power[index] = (
          real[index] * real[index] +
          imaginary[index] * imaginary[index]
        ) * powerScale
      }
    }

    return power
  }

  private static func melFilterBank(sampleRate: Double) -> [[Float]] {
    let binCount = fftSize / 2 + 1
    let minimumMel = hzToMel(0)
    let maximumMel = hzToMel(sampleRate / 2)
    let melPoints = (0..<(melBandCount + 2)).map { index in
      minimumMel +
        (maximumMel - minimumMel) *
        Double(index) /
        Double(melBandCount + 1)
    }
    let frequencies = melPoints.map(melToHz)

    return (0..<melBandCount).map { band in
      let lower = frequencies[band]
      let center = frequencies[band + 1]
      let upper = frequencies[band + 2]
      let normalization = 2 / max(upper - lower, .leastNonzeroMagnitude)

      return (0..<binCount).map { bin in
        let frequency = Double(bin) * sampleRate / Double(fftSize)
        let lowerSlope = (frequency - lower) / max(center - lower, .leastNonzeroMagnitude)
        let upperSlope = (upper - frequency) / max(upper - center, .leastNonzeroMagnitude)
        return Float(max(0, min(lowerSlope, upperSlope)) * normalization)
      }
    }
  }

  private static func hzToMel(_ frequency: Double) -> Double {
    if frequency < 1_000 {
      return 3 * frequency / 200
    }
    return 15 + 27 * log(frequency / 1_000) / log(6.4)
  }

  private static func melToHz(_ mel: Double) -> Double {
    if mel < 15 {
      return 200 * mel / 3
    }
    return 1_000 * exp(log(6.4) * (mel - 15) / 27)
  }

  private static func dct(_ values: [Float]) -> [Float] {
    let count = values.count
    return (0..<coefficientCount).map { coefficient in
      let scale = coefficient == 0
        ? sqrt(1 / Float(count))
        : sqrt(2 / Float(count))

      let sum = values.enumerated().reduce(Float.zero) { result, pair in
        let angle =
          Float.pi *
          (Float(pair.offset) + 0.5) *
          Float(coefficient) /
          Float(count)
        return result + pair.element * cos(angle)
      }
      return scale * sum
    }
  }
}
