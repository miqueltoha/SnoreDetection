import ActivityKit
import Foundation

struct SnoreLiveActivityAttributes: ActivityAttributes {
    public struct ContentState: Codable, Hashable {
        var snoreCount: Int
        var backgroundNoise: Double
        var latestSound: String
        var possibleApneaCount: Int
        var updatedAt: Date
        var availableMemory: String
    }

    var sessionStart: Date
}
