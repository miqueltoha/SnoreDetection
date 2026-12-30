import Foundation

struct SleepSound: Decodable, Identifiable, Hashable {
    let id: String
    let title: [String: String]
    let category: [String: String]
    let description: [String: String]?
    let artist: String?
    let duration: TimeInterval?
    let audioURL: String
    let imageURL: String
    let isPremium: Bool
    let isNew: Bool

    init(
        id: String,
        title: [String: String],
        category: [String: String],
        description: [String: String]? = nil,
        artist: String? = nil,
        duration: TimeInterval? = nil,
        audioURL: String,
        imageURL: String,
        isPremium: Bool = false,
        isNew: Bool = false
    ) {
        self.id = id
        self.title = title
        self.category = category
        self.description = description
        self.artist = artist
        self.duration = duration
        self.audioURL = audioURL
        self.imageURL = imageURL
        self.isPremium = isPremium
        self.isNew = isNew
    }

    private enum CodingKeys: String, CodingKey {
        case id
        case title
        case category
        case descriptionText = "description"
        case artist
        case duration
        case audioURL
        case imageURL
        case isPremium
        case isNew
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)

        id = try container.decode(String.self, forKey: .id)
        title = try container.decode([String: String].self, forKey: .title)
        category = try container.decode([String: String].self, forKey: .category)
        self.description = try container.decodeIfPresent([String: String].self, forKey: .descriptionText)
        artist = try container.decodeIfPresent(String.self, forKey: .artist)
        duration = try container.decodeIfPresent(TimeInterval.self, forKey: .duration)
        audioURL = try container.decode(String.self, forKey: .audioURL)
        imageURL = try container.decode(String.self, forKey: .imageURL)
        isPremium = try container.decodeIfPresent(Bool.self, forKey: .isPremium) ?? false
        isNew = try container.decodeIfPresent(Bool.self, forKey: .isNew) ?? false
    }

    var localizedTitle: String {
        title.localizedValue() ?? id
    }

    var localizedCategory: String {
        category.localizedValue() ?? "Altres"
    }

    var localizedDescription: String? {
        description?.localizedValue()
    }

    var resolvedAudioURL: URL? {
        SoundCatalogService.contentURL(for: audioURL)
    }

    var resolvedImageURL: URL? {
        SoundCatalogService.contentURL(for: imageURL)
    }
}

private extension Dictionary where Key == String, Value == String {
    func localizedValue(for requestedLocale: Locale? = nil) -> String? {
        let locale = requestedLocale ?? Locale(
            identifier: Locale.preferredLanguages.first ?? Locale.current.identifier
        )
        let identifier = locale.identifier.replacingOccurrences(of: "_", with: "-")
        let components = identifier.split(separator: "-").map(String.init)

        guard let language = locale.languageCode?.lowercased() else {
            return self["en"] ?? values.first
        }

        let script = locale.scriptCode
        let region = locale.regionCode

        var candidates: [String] = [identifier]

        if let script {
            candidates.append("\(language)-\(script)")
        }

        if let region {
            candidates.append("\(language)-\(region)")

            if language == "zh" {
                if ["CN", "SG", "MY"].contains(region.uppercased()) {
                    candidates.append("zh-Hans")
                } else if ["TW", "HK", "MO"].contains(region.uppercased()) {
                    candidates.append("zh-Hant")
                }
            }
        }

        if language == "pt" {
            candidates.append("pt-BR")
        }

        candidates.append(language)
        candidates.append("en")

        let normalizedValues = Dictionary(
            uniqueKeysWithValues: compactMap { key, value in
                (key.lowercased(), value)
            }
        )

        for candidate in candidates {
            if let value = normalizedValues[candidate.lowercased()], !value.isEmpty {
                return value
            }
        }

        if components.count > 1 {
            let languageOnly = components[0].lowercased()
            if let value = normalizedValues[languageOnly], !value.isEmpty {
                return value
            }
        }

        return values.first
    }
}
