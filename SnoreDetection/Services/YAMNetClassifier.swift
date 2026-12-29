import AVFoundation
import Accelerate
import CoreML
import Foundation

final class YAMNetClassifier {
    private let targetSampleRate = 16_000.0
    private let windowDuration = 0.96
    private let hopDuration = 0.48
    private let frameLength = 400
    private let frameHop = 160
    private let fftSize = 512
    private let melBandCount = 64
    private let featureFrameCount = 96
    private let lowerMelFrequency = 125.0
    private let upperMelFrequency = 7_500.0
    private let logOffset: Float = 0.001

    private var model: MLModel?
    private var sourceSamples: [Float] = []
    private var sourceSampleRate: Double?
    private var fftSetup: FFTSetup?
    private var lastLoggedLabel: String?
    private var lastLoggedAt = Date.distantPast
    private let repeatedLogSuppressionInterval: TimeInterval = 5

    var onClassification: ((String, Double) -> Void)?

    deinit {
        if let fftSetup {
            vDSP_destroy_fftsetup(fftSetup)
        }
    }

    func start() throws {
        guard model == nil else {
            reset()
            return
        }

        let modelURL = ["YAMNet", "YAMNet 2"].compactMap {
            Bundle.main.url(forResource: $0, withExtension: "mlmodelc")
        }.first

        guard let modelURL else {
            throw YAMNetError.modelNotIncluded
        }

        let configuration = MLModelConfiguration()
        configuration.computeUnits = .cpuOnly
        model = try MLModel(contentsOf: modelURL, configuration: configuration)
        fftSetup = vDSP_create_fftsetup(vDSP_Length(log2(Double(fftSize))), FFTRadix(kFFTRadix2))
        reset()
        print("YAMNet carregat amb computeUnits=.cpuOnly")
    }

    func stop() {
        reset()
    }

    func reset() {
        sourceSamples.removeAll(keepingCapacity: true)
        sourceSampleRate = nil
    }

    func analyze(_ buffer: AVAudioPCMBuffer) {
        guard let channelData = buffer.floatChannelData?[0] else { return }
        let frameLength = Int(buffer.frameLength)
        guard frameLength > 0 else { return }

        let samples = Array(UnsafeBufferPointer(start: channelData, count: frameLength))
        append(samples, sampleRate: buffer.format.sampleRate)
    }

    private func append(_ samples: [Float], sampleRate: Double) {
        guard sampleRate > 0 else { return }

        if sourceSampleRate != sampleRate {
            sourceSamples.removeAll(keepingCapacity: true)
            sourceSampleRate = sampleRate
        }

        sourceSamples.append(contentsOf: samples)

        let sourceWindowCount = max(1, Int((windowDuration * sampleRate).rounded()))
        let sourceHopCount = max(1, Int((hopDuration * sampleRate).rounded()))

        while sourceSamples.count >= sourceWindowCount {
            let window = Array(sourceSamples.prefix(sourceWindowCount))
            let resampled = linearResample(window, outputCount: Int(targetSampleRate * windowDuration))
            classify(resampled)

            sourceSamples.removeFirst(min(sourceHopCount, sourceSamples.count))
        }
    }

    private func linearResample(_ samples: [Float], outputCount: Int) -> [Float] {
        guard samples.count > 1, outputCount > 1 else {
            return Array(repeating: samples.first ?? 0, count: outputCount)
        }

        var output = [Float](repeating: 0, count: outputCount)
        let scale = Double(samples.count - 1) / Double(outputCount - 1)

        for index in output.indices {
            let sourcePosition = Double(index) * scale
            let lowerIndex = Int(sourcePosition)
            let upperIndex = min(lowerIndex + 1, samples.count - 1)
            let fraction = Float(sourcePosition - Double(lowerIndex))
            output[index] = samples[lowerIndex] + (samples[upperIndex] - samples[lowerIndex]) * fraction
        }

        return output
    }

    private func classify(_ samples: [Float]) {
        guard let model, let input = makeInput(from: samples) else { return }

        do {
            let output = try model.prediction(from: input)
            guard let scores = output.featureValue(for: "Identity")?.multiArrayValue else {
                print("YAMNet: no s'ha trobat la sortida Identity")
                return
            }

            let result = topClassification(from: scores)
            let category = SoundCategory.category(for: result.label).rawValue
            let now = Date()
            let shouldLog = result.label != lastLoggedLabel
                || now.timeIntervalSince(lastLoggedAt) >= repeatedLogSuppressionInterval
            if shouldLog {
                print("YAMNet [\(category)]: \(result.label) (\(String(format: "%.1f", result.confidence * 100))%)")
                lastLoggedLabel = result.label
                lastLoggedAt = now
            }
            onClassification?(result.label, result.confidence)
        } catch {
            print("YAMNet error durant la inferència: \(error.localizedDescription)")
        }
    }

    private func makeInput(from samples: [Float]) -> MLFeatureProvider? {
        guard samples.count == Int(targetSampleRate * windowDuration) else { return nil }

        do {
            let dataType: MLMultiArrayDataType
            if #available(iOS 16.0, *) {
                dataType = .float16
            } else {
                dataType = .float32
            }

            let features = try MLMultiArray(
                shape: [1, NSNumber(value: featureFrameCount), NSNumber(value: melBandCount)],
                dataType: dataType
            )
            let values = makeLogMelFeatures(from: samples)

            for frame in 0..<featureFrameCount {
                for melBand in 0..<melBandCount {
                    let index: [NSNumber] = [0, NSNumber(value: frame), NSNumber(value: melBand)]
                    features[index] = NSNumber(value: values[frame * melBandCount + melBand])
                }
            }

            return try MLDictionaryFeatureProvider(dictionary: ["features": MLFeatureValue(multiArray: features)])
        } catch {
            print("YAMNet: no s'han pogut preparar les features: \(error.localizedDescription)")
            return nil
        }
    }

    private func makeLogMelFeatures(from samples: [Float]) -> [Float] {
        var result = [Float](repeating: 0, count: featureFrameCount * melBandCount)
        let window = vDSP.window(ofType: Float.self, usingSequence: .hanningDenormalized, count: frameLength, isHalfWindow: false)

        for frame in 0..<featureFrameCount {
            let start = frame * frameHop
            var fftInput = [Float](repeating: 0, count: fftSize)

            for sampleIndex in 0..<frameLength {
                let index = start + sampleIndex
                if index < samples.count {
                    fftInput[sampleIndex] = samples[index] * window[sampleIndex]
                }
            }

            let magnitudeSpectrum = makeMagnitudeSpectrum(fftInput)
            let melEnergies = makeMelEnergies(from: magnitudeSpectrum)

            for melBand in 0..<melBandCount {
                result[frame * melBandCount + melBand] = log(melEnergies[melBand] + logOffset)
            }
        }

        return result
    }

    private func makeMagnitudeSpectrum(_ samples: [Float]) -> [Float] {
        guard let fftSetup else { return [Float](repeating: 0, count: fftSize / 2 + 1) }

        let halfSize = fftSize / 2
        var complexInput = [DSPComplex](repeating: DSPComplex(real: 0, imag: 0), count: halfSize)
        for index in 0..<halfSize {
            complexInput[index] = DSPComplex(real: samples[index * 2], imag: samples[index * 2 + 1])
        }

        var realParts = [Float](repeating: 0, count: halfSize)
        var imaginaryParts = [Float](repeating: 0, count: halfSize)
        var splitComplex = DSPSplitComplex(realp: &realParts, imagp: &imaginaryParts)

        complexInput.withUnsafeBufferPointer { pointer in
            vDSP_ctoz(pointer.baseAddress!, 2, &splitComplex, 1, vDSP_Length(halfSize))
        }
        vDSP_fft_zrip(fftSetup, &splitComplex, 1, vDSP_Length(log2(Double(fftSize))), FFTDirection(FFT_FORWARD))

        var magnitude = [Float](repeating: 0, count: halfSize + 1)
        magnitude[0] = abs(splitComplex.realp[0])
        magnitude[halfSize] = abs(splitComplex.imagp[0])

        for index in 1..<halfSize {
            let real = splitComplex.realp[index]
            let imaginary = splitComplex.imagp[index]
            magnitude[index] = sqrt(real * real + imaginary * imaginary)
        }

        return magnitude
    }

    private func makeMelEnergies(from powerSpectrum: [Float]) -> [Float] {
        let minimumMel = hzToMel(lowerMelFrequency)
        let maximumMel = hzToMel(upperMelFrequency)
        let melStep = (maximumMel - minimumMel) / Double(melBandCount + 1)
        let frequencies = (0..<(melBandCount + 2)).map {
            melToHz(minimumMel + Double($0) * melStep)
        }

        let frequencyResolution = targetSampleRate / Double(fftSize)
        var energies = [Float](repeating: 0, count: melBandCount)

        for band in 0..<melBandCount {
            let left = frequencies[band]
            let center = frequencies[band + 1]
            let right = frequencies[band + 2]
            let startBin = max(0, Int(floor(left / frequencyResolution)))
            let endBin = min(powerSpectrum.count - 1, Int(ceil(right / frequencyResolution)))

            guard endBin >= startBin else { continue }

            for bin in startBin...endBin {
                let frequency = Double(bin) * frequencyResolution
                let weight: Double
                if frequency < center {
                    weight = center > left ? (frequency - left) / (center - left) : 0
                } else {
                    weight = right > center ? (right - frequency) / (right - center) : 0
                }
                energies[band] += powerSpectrum[bin] * Float(max(0, weight))
            }
        }

        return energies
    }

    private func hzToMel(_ frequency: Double) -> Double {
        2595 * log10(1 + frequency / 700)
    }

    private func melToHz(_ mel: Double) -> Double {
        700 * (pow(10, mel / 2595) - 1)
    }

    private func topClassification(from scores: MLMultiArray) -> (label: String, confidence: Double) {
        let count = scores.count
        var bestIndex = 0
        var bestScore = -Double.infinity

        for index in 0..<count {
            let score = scores[index].doubleValue
            if score > bestScore {
                bestScore = score
                bestIndex = index
            }
        }

        return (YAMNetClassCatalog.label(for: bestIndex), min(max(bestScore, 0), 1))
    }
}

enum YAMNetError: LocalizedError {
    case modelNotIncluded

    var errorDescription: String? {
        switch self {
        case .modelNotIncluded:
            return "No s'ha trobat YAMNet.mlmodelc al bundle de l'aplicació."
        }
    }
}
