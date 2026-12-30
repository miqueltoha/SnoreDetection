import AVFoundation
import Foundation

final class AudioClipCaptureManager {
    struct CapturedClip {
        let samples: [Float]
        let sampleRate: Double
        let startTime: Date
        let endTime: Date
    }

    private struct AudioChunk {
        let samples: [Float]
        let sampleRate: Double
        let startTime: Date
        let endTime: Date
    }

    private let lock = NSLock()
    private let bufferDuration: TimeInterval
    private var chunks: [AudioChunk] = []
    private var currentSampleRate: Double?

    init(bufferDuration: TimeInterval = 15) {
        self.bufferDuration = bufferDuration
    }

    func reset() {
        lock.lock()
        chunks.removeAll(keepingCapacity: true)
        currentSampleRate = nil
        lock.unlock()
    }

    func append(_ buffer: AVAudioPCMBuffer, timestamp: Date = Date()) {
        guard
            let channelData = buffer.floatChannelData?[0],
            buffer.frameLength > 0,
            buffer.format.sampleRate > 0
        else {
            return
        }

        let frameCount = Int(buffer.frameLength)
        let sampleRate = buffer.format.sampleRate
        let duration = Double(frameCount) / sampleRate
        let endTime = timestamp
        let startTime = endTime.addingTimeInterval(-duration)
        let samples = Array(UnsafeBufferPointer(start: channelData, count: frameCount))
        let chunk = AudioChunk(
            samples: samples,
            sampleRate: sampleRate,
            startTime: startTime,
            endTime: endTime
        )

        lock.lock()
        if currentSampleRate != sampleRate {
            chunks.removeAll(keepingCapacity: true)
            currentSampleRate = sampleRate
        }
        chunks.append(chunk)

        let cutoff = endTime.addingTimeInterval(-bufferDuration)
        chunks.removeAll { $0.endTime < cutoff }
        lock.unlock()
    }

    func writeClip(
        from startTime: Date,
        to endTime: Date,
        fileName: String,
        completion: @escaping (Result<CapturedClip, Error>) -> Void
    ) {
        let captured = snapshot(from: startTime, to: endTime)

        guard let captured else {
            completion(.failure(AudioClipCaptureError.insufficientBuffer))
            return
        }

        do {
            let fileURL = AudioClipFileStore.url(for: fileName)
            try write(captured, to: fileURL)
            completion(.success(captured))
        } catch {
            completion(.failure(error))
        }
    }

    private func snapshot(from requestedStart: Date, to requestedEnd: Date) -> CapturedClip? {
        guard requestedEnd > requestedStart else { return nil }

        lock.lock()
        let availableChunks = chunks
        lock.unlock()

        guard let firstChunk = availableChunks.first, let lastChunk = availableChunks.last else {
            return nil
        }

        let actualStart = max(requestedStart, firstChunk.startTime)
        let actualEnd = min(requestedEnd, lastChunk.endTime)
        guard actualEnd > actualStart else { return nil }

        let sampleRate = firstChunk.sampleRate
        var samples: [Float] = []
        samples.reserveCapacity(Int(actualEnd.timeIntervalSince(actualStart) * sampleRate))

        for chunk in availableChunks where chunk.sampleRate == sampleRate {
            let overlapStart = max(actualStart, chunk.startTime)
            let overlapEnd = min(actualEnd, chunk.endTime)
            guard overlapEnd > overlapStart else { continue }

            let startIndex = max(
                0,
                min(
                    chunk.samples.count,
                    Int((overlapStart.timeIntervalSince(chunk.startTime) * sampleRate).rounded(.down))
                )
            )
            let endIndex = max(
                startIndex,
                min(
                    chunk.samples.count,
                    Int((overlapEnd.timeIntervalSince(chunk.startTime) * sampleRate).rounded(.up))
                )
            )
            samples.append(contentsOf: chunk.samples[startIndex..<endIndex])
        }

        guard !samples.isEmpty else { return nil }

        let actualDuration = Double(samples.count) / sampleRate
        return CapturedClip(
            samples: samples,
            sampleRate: sampleRate,
            startTime: actualStart,
            endTime: actualStart.addingTimeInterval(actualDuration)
        )
    }

    private func write(_ clip: CapturedClip, to url: URL) throws {
        let formatSettings: [String: Any] = [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: clip.sampleRate,
            AVNumberOfChannelsKey: 1,
            AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false
        ]
        let file = try AVAudioFile(
            forWriting: url,
            settings: formatSettings,
            commonFormat: .pcmFormatFloat32,
            interleaved: false
        )
        guard let buffer = AVAudioPCMBuffer(
            pcmFormat: file.processingFormat,
            frameCapacity: AVAudioFrameCount(clip.samples.count)
        ) else {
            throw AudioClipCaptureError.bufferCreationFailed
        }

        buffer.frameLength = AVAudioFrameCount(clip.samples.count)

        let peak = clip.samples.reduce(Float.zero) { currentPeak, sample in
            max(currentPeak, abs(sample))
        }
        let normalizationGain: Float = peak > 0.000001 ? 0.85 / peak : 1.0
        print("🔊 Clip normalitzat: peak=\(peak), gain=\(normalizationGain)")

        clip.samples.withUnsafeBufferPointer { source in
            guard
                let sourceAddress = source.baseAddress,
                let destinationAddress = buffer.floatChannelData?[0]
            else {
                return
            }

            for index in 0..<clip.samples.count {
                destinationAddress[index] = max(
                    -1.0,
                    min(1.0, sourceAddress[index] * normalizationGain)
                )
            }
        }

        try file.write(from: buffer)
    }
}

enum AudioClipCaptureError: LocalizedError {
    case insufficientBuffer
    case bufferCreationFailed

    var errorDescription: String? {
        switch self {
        case .insufficientBuffer:
            return "No hi ha prou àudio al buffer per crear el clip."
        case .bufferCreationFailed:
            return "No s'ha pogut crear el buffer d'escriptura d'àudio."
        }
    }
}
