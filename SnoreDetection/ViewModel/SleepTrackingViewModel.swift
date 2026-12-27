//
//  SleepTrackingViewModel.swift
//  SnoreDetection
//
//  Created by Miquel Toha Perera on 21/3/25.
//

import Foundation
import ActivityKit
import AVFoundation
import Accelerate
import Combine

class SleepTrackingViewModel: ObservableObject {
  @Published var isTracking = false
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
  private var isRestartingAudio = false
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
  private let locationWeatherManager = LocationWeatherManager.shared
  private var currentSessionID: UUID?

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

    audioNotificationTokens.append(
      center.addObserver(
        forName: AVAudioSession.interruptionNotification,
        object: AVAudioSession.sharedInstance(),
        queue: .main
      ) { [weak self] notification in
        self?.handleAudioInterruption(notification)
      }
    )

    audioNotificationTokens.append(
      center.addObserver(
        forName: AVAudioSession.routeChangeNotification,
        object: AVAudioSession.sharedInstance(),
        queue: .main
      ) { [weak self] _ in
        self?.restartAudioIfNeeded(reason: "canvi de ruta d'àudio")
      }
    )

    audioNotificationTokens.append(
      center.addObserver(
        forName: AVAudioSession.mediaServicesWereResetNotification,
        object: AVAudioSession.sharedInstance(),
        queue: .main
      ) { [weak self] _ in
        self?.restartAudioIfNeeded(reason: "reinici dels serveis multimèdia")
      }
    )

    audioNotificationTokens.append(
      center.addObserver(
        forName: .AVAudioEngineConfigurationChange,
        object: nil,
        queue: .main
      ) { [weak self] _ in
        self?.restartAudioIfNeeded(reason: "canvi de configuració de AVAudioEngine")
      }
    )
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
      print("Interrupció d'àudio iniciada")
    case .ended:
      print("Interrupció d'àudio finalitzada")
      restartAudioIfNeeded(reason: "final de la interrupció")
    @unknown default:
      break
    }
  }

  func handleScenePhaseChange() {
    guard isTracking else { return }

    restartAudioIfNeeded(reason: "retorn al primer pla")
  }

  private func restartAudioIfNeeded(reason: String) {
    guard isTracking, !isRestartingAudio else { return }
    guard audioEngine?.isRunning != true else {
      print("L'AVAudioEngine ja està actiu: \\(reason)")
      return
    }

    isRestartingAudio = true
    defer { isRestartingAudio = false }

    print("Reiniciant l'àudio: \\(reason)")
    startAudioEngine()
  }

  @MainActor
  func startTracking(tags: Set<SleepContextTag> = []) {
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
    rollingSamples.removeAll(keepingCapacity: true)
    samplesSinceAnalysis = 0
    lastBannerTime = .distantPast
    lastSnoringClassificationTime = .distantPast
    snoreBannerEpisodeActive = false
    analysisQueue.sync {
      snoreEventTracker.reset()
      completedSnoreEvents.removeAll(keepingCapacity: true)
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
  func stopTracking() {
    let wasTracking = isTracking
    let sessionID = currentSessionID ?? sleepDataManager.currentSession?.id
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
        completedSnoreEvents.removeAll(keepingCapacity: true)
        return (events, finalPossibleApneaEvent)
      }
      if let possibleApneaEvent {
        recordPossibleApneaEvent(possibleApneaEvent)
      }
      events.forEach(sleepDataManager.addSnoreEvent)
      sleepDataManager.updateCurrentSessionSummary(
        snoreCount: events.count,
        possibleApneaCount: possibleApneaCount,
        averageNoiseLevel: Double(averageRMS),
        peakNoiseLevel: Double(currentRMS)
      )
      sleepDataManager.endCurrentSession()
      if let sessionID {
        Task { @MainActor [weak self] in
          guard let self else { return }
          if let snapshot = await self.locationWeatherManager.captureSnapshot(phase: .end) {
            self.sleepDataManager.saveWeatherSnapshot(snapshot, for: sessionID)
            SessionEnvironmentStore.save(snapshot, for: sessionID)
          }
        }
      }
      currentSessionID = nil
      if #available(iOS 16.2, *) {
        endLiveActivity()
      }
    }
  }

  private func startAudioEngine() {
    stopAudioEngine()

    let audioSession = AVAudioSession.sharedInstance()
    do {
      try audioSession.setCategory(.playAndRecord, mode: .default, options: [.defaultToSpeaker, .allowBluetoothHFP])
      try audioSession.setPreferredSampleRate(modelSampleRate)
      try audioSession.setActive(true)
    } catch {
      isTracking = false
      print("Error configurant la sessio d'audio: \(error.localizedDescription)")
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
      isTracking = false
      print("Format d'entrada d'audio invalid: \(format)")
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
      self.analysisQueue.async {
        self.yamNetClassifier.analyze(buffer)
      }
    }
    hasInstalledTap = true

    do {
      try engine.start()
      isTracking = true
      print("Monitoritzacio iniciada")
    } catch {
      if hasInstalledTap {
        input.removeTap(onBus: 0)
        hasInstalledTap = false
      }
      audioEngine = nil
      inputNode = nil
      isTracking = false
      print("Error engegant l'audio: \(error.localizedDescription)")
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
    latestRMS = rms
    rmsSum += Double(rms)
    rmsMeasurementCount += 1
    let sessionAverage = Float(rmsSum / Double(rmsMeasurementCount))

    DispatchQueue.main.async {
      self.currentRMS = rms
      self.averageRMS = sessionAverage
      if #available(iOS 16.2, *) {
        self.updateLiveActivityIfNeeded()
      }
    }

    // El buffer també es passa al classificador YAMNet en una cua serial separada.
  }

  private func consumeAudioClassification(
    label: String,
    confidence: Double,
    timestamp: Date
  ) {
    if let possibleApneaEvent = possibleApneaTracker.consume(
      label: label,
      confidence: confidence,
      timestamp: timestamp
    ) {
      DispatchQueue.main.async { [weak self] in
        self?.recordPossibleApneaEvent(possibleApneaEvent)
      }
    }

    let isSnoring = label.trimmingCharacters(in: .whitespacesAndNewlines).caseInsensitiveCompare("snoring") == .orderedSame
    let snoringProbability = isSnoring ? confidence : 0.0

    if isSnoring, confidence >= 0.6 {
      let gapSincePreviousSnore = timestamp.timeIntervalSince(lastSnoringClassificationTime)
      let startsNewEpisode = !snoreBannerEpisodeActive || gapSincePreviousSnore >= snoreEpisodeGap

      lastSnoringClassificationTime = timestamp
      snoreBannerEpisodeActive = true

      if startsNewEpisode, timestamp.timeIntervalSince(lastBannerTime) >= bannerCooldown {
        lastBannerTime = timestamp
        DispatchQueue.main.async { [weak self] in
          guard let self else { return }
          self.snoreBannerConfidence = confidence
          self.snoreBannerSequence += 1
          self.snoreCount += 1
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

  @MainActor
  private func recordPossibleApneaEvent(_ event: PossibleApneaEvent) {
    possibleApneaCount += 1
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
      completedSnoreEvents.removeAll(keepingCapacity: true)
      return events
    }
    events.forEach(sleepDataManager.addSnoreEvent)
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
      updatedAt: Date()
    )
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
