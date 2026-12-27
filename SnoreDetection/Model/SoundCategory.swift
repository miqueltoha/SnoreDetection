import Foundation

enum SoundCategory: String, CaseIterable {
    case humans = "Humans"
    case animals = "Animals"
    case domestic = "Domèstics"
    case music = "Música"
    case transport = "Transport"
    case nature = "Natura"
    case urban = "Entorn urbà"
    case other = "Altres"

    static func category(for label: String) -> SoundCategory {
        let value = label
            .lowercased()
            .replacingOccurrences(of: "_", with: " ")
            .replacingOccurrences(of: "-", with: " ")

        if containsAny(value, [
            "snor", "speech", "speaking", "conversation", "talking", "human",
            "laugh", "laughter", "cry", "crying", "baby", "cough", "sneeze",
            "breath", "singing", "applause", "clap", "footstep", "walk"
        ]) {
            return .humans
        }

        if containsAny(value, [
            "animal", "dog", "bark", "cat", "meow", "bird", "chirp", "tweet",
            "crow", "duck", "chicken", "rooster", "horse", "cow", "moo",
            "sheep", "goat", "pig", "frog", "insect", "bee", "cricket",
            "wolf", "lion", "elephant", "whale"
        ]) {
            return .animals
        }

        if containsAny(value, [
            "door", "drawer", "knock", "keys", "keyboard", "typing", "click",
            "switch", "light", "vacuum", "blender", "dish", "cutlery", "plate",
            "glass", "faucet", "water tap", "toilet", "shower", "bathtub",
            "washing", "dryer", "microwave", "alarm", "clock", "phone",
            "telephone", "camera", "printer"
        ]) {
            return .domestic
        }

        if containsAny(value, [
            "music", "musical", "guitar", "piano", "drum", "violin", "trumpet",
            "saxophone", "flute", "organ", "bass", "instrument", "chord"
        ]) {
            return .music
        }

        if containsAny(value, [
            "car", "vehicle", "engine", "motor", "motorcycle", "motorbike",
            "bus", "truck", "train", "railway", "airplane", "aircraft",
            "helicopter", "boat", "ship", "horn", "siren"
        ]) {
            return .transport
        }

        if containsAny(value, [
            "rain", "thunder", "lightning", "wind", "storm", "water", "wave",
            "ocean", "sea", "river", "fire", "rustle", "leaves", "crackling"
        ]) {
            return .nature
        }

        if containsAny(value, [
            "traffic", "crowd", "construction", "drilling", "hammer", "jackhammer",
            "explosion", "gunshot", "scream", "urban", "street", "squeak"
        ]) {
            return .urban
        }

        return .other
    }

    static func groups(for labels: [String]) -> [SoundCategory: [String]] {
        Dictionary(grouping: labels) { category(for: $0) }
    }

    private static func containsAny(_ value: String, _ terms: [String]) -> Bool {
        terms.contains { value.contains($0) }
    }
}
