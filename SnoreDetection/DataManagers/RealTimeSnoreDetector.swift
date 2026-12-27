//
//  RealTimeSnoreDetector.swift
//  SnoreDetection
//
//  SoundAnalysis experiment using Apple's built-in sound classifier.
//

import AVFoundation
import SoundAnalysis

final class RealTimeSnoreDetector: NSObject, SNResultsObserving {
    private var streamAnalyzer: SNAudioStreamAnalyzer?
    private var classifyRequest: SNClassifySoundRequest?

    var onClassification: ((String, Double) -> Void)?

    func start(format: AVAudioFormat) throws {
        stop()

        let analyzer = SNAudioStreamAnalyzer(format: format)
        let request = try SNClassifySoundRequest(
            classifierIdentifier: .version1
        )

        try analyzer.add(request, withObserver: self)

        streamAnalyzer = analyzer
        classifyRequest = request

        print("SoundAnalysis iniciado.")
        let groupedLabels = SoundCategory.groups(for: request.knownClassifications)
        for category in SoundCategory.allCases {
            let labels = groupedLabels[category, default: []].sorted()
            print("SoundAnalysis [\(category.rawValue)]: \(labels.joined(separator: ", "))")
        }
    }

    func analyze(_ buffer: AVAudioPCMBuffer, atAudioFramePosition position: AVAudioFramePosition) {
        streamAnalyzer?.analyze(buffer, atAudioFramePosition: position)
    }

    func stop() {
        streamAnalyzer?.removeAllRequests()
        streamAnalyzer = nil
        classifyRequest = nil
    }

    func request(_ request: any SNRequest, didProduce result: any SNResult) {
        guard
            let classificationResult = result as? SNClassificationResult,
            let classification = classificationResult.classifications.first
        else {
            return
        }

        let label = classification.identifier
        let confidence = classification.confidence

        print(
            "SoundAnalysis: \(label) " +
            "(\(String(format: "%.1f", confidence * 100))%)"
        )

        onClassification?(label, confidence)
    }

    func request(_ request: any SNRequest, didFailWithError error: Error) {
        print("SoundAnalysis error: \(error.localizedDescription)")
    }

    func requestDidComplete(_ request: any SNRequest) {
        print("SoundAnalysis ha completado el análisis.")
    }
}
