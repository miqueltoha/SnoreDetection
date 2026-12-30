import Foundation

@MainActor
final class SoundCatalogService: ObservableObject {
    static let shared = SoundCatalogService()

    static let catalogURL = URL(string: "https://api.healthysleep.toha.cat/content/sounds.json")!

    @Published private(set) var sounds: [SleepSound] = []
    @Published private(set) var isLoading = false
    @Published private(set) var errorMessage: String?
    @Published private(set) var favoriteIDs: Set<String>

    private let session: URLSession
    private var lastLoadedVersion: Int?
    private let favoritesKey = "favoriteSleepSoundIDs"

    init(session: URLSession = .shared) {
        self.session = session
        self.favoriteIDs = Set(UserDefaults.standard.stringArray(forKey: favoritesKey) ?? [])
    }

    func toggleFavorite(_ sound: SleepSound) {
        if favoriteIDs.contains(sound.id) {
            favoriteIDs.remove(sound.id)
        } else {
            favoriteIDs.insert(sound.id)
        }

        UserDefaults.standard.set(Array(favoriteIDs), forKey: favoritesKey)
    }

    func loadCatalog() async {
        guard !isLoading else { return }

        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        do {
            let request = URLRequest(
                url: Self.catalogURL,
                cachePolicy: .reloadIgnoringLocalCacheData,
                timeoutInterval: 20
            )
            let (data, response) = try await session.data(for: request)

            guard let httpResponse = response as? HTTPURLResponse else {
                throw SoundCatalogError.invalidResponse("La resposta no és HTTP.")
            }

            guard (200..<300).contains(httpResponse.statusCode) else {
                throw SoundCatalogError.invalidResponse(
                    "HTTP \(httpResponse.statusCode)."
                )
            }

            let jsonData = removingUTF8BOM(from: data)
            let decoder = JSONDecoder()

            do {
                let catalog = try decoder.decode(SoundCatalogResponse.self, from: jsonData)
                sounds = catalog.sounds
                lastLoadedVersion = catalog.version
                print("✅ Catàleg carregat: \(sounds.count) sons, versió \(catalog.version)")
            } catch let catalogError {
                do {
                    let directSounds = try decoder.decode([SleepSound].self, from: jsonData)
                    sounds = directSounds
                    lastLoadedVersion = nil
                    print("✅ Catàleg carregat com a llista: \(sounds.count) sons")
                } catch let directListError {
                    throw SoundCatalogError.invalidJSON(
                        data: data,
                        detail: decodingDetail(
                            data: data,
                            catalogError: catalogError,
                            directListError: directListError
                        )
                    )
                }
            }
        } catch {
            errorMessage = error.localizedDescription
            print("❌ Error carregant catàleg de sons: \(error.localizedDescription)")
        }
    }

    func refreshCatalog() async {
        sounds = []
        lastLoadedVersion = nil
        await loadCatalog()
    }

    var catalogVersion: Int? {
        lastLoadedVersion
    }

    nonisolated static func contentURL(for path: String) -> URL? {
        if let absoluteURL = URL(string: path), absoluteURL.scheme != nil {
            return absoluteURL
        }

        let baseURL = URL(string: "https://api.healthysleep.toha.cat/content/")!
        return URL(string: path, relativeTo: baseURL)?.absoluteURL
    }

    private func removingUTF8BOM(from data: Data) -> Data {
        let bytes = [UInt8](data)

        guard bytes.count >= 3,
              bytes[0] == 0xEF,
              bytes[1] == 0xBB,
              bytes[2] == 0xBF else {
            return data
        }

        return Data(bytes.dropFirst(3))
    }

    private func decodingDetail(
        data: Data,
        catalogError: Error,
        directListError: Error
    ) -> String {
        let preview = String(data: data.prefix(180), encoding: .utf8)
            ?? "resposta binària"

        return "Objecte: \(catalogError.localizedDescription). " +
            "Llista: \(directListError.localizedDescription). " +
            "Inici: \(preview)"
    }
}

private struct SoundCatalogResponse: Decodable {
    let version: Int
    let sounds: [SleepSound]
}

private enum SoundCatalogError: LocalizedError {
    case invalidResponse(String)
    case invalidJSON(data: Data, detail: String)

    var errorDescription: String? {
        switch self {
        case .invalidResponse(let detail):
            return "Resposta no vàlida del servidor: \(detail)"
        case .invalidJSON(let data, let detail):
            let preview = String(data: data.prefix(180), encoding: .utf8)
                ?? "resposta binària"

            print("❌ Resposta rebuda: \(preview)")
            return "JSON invàlid. \(detail)"
        }
    }
}
