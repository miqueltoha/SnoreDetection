import CoreData
import Foundation

enum AudioClipType: String {
    case snore
    case apnea
}

extension Notification.Name {
    static let audioClipPlaybackStarted = Notification.Name(
        "AudioClipPlaybackStarted"
    )
    static let audioClipPlaybackEnded = Notification.Name(
        "AudioClipPlaybackEnded"
    )
}

struct AudioClipFileStore {
    private static let directoryName = "AudioClips"

    static var directoryURL: URL {
        let applicationSupport = FileManager.default.urls(
            for: .applicationSupportDirectory,
            in: .userDomainMask
        )[0]
        let directory = applicationSupport.appendingPathComponent(directoryName, isDirectory: true)

        do {
            try FileManager.default.createDirectory(
                at: directory,
                withIntermediateDirectories: true
            )
        } catch {
            print("Error creant el directori dels clips d'àudio: \(error.localizedDescription)")
        }

        return directory
    }

    static func url(for fileName: String) -> URL {
        directoryURL.appendingPathComponent(fileName)
    }

    static func removeFile(at filePath: String) {
        let fileURL = url(for: filePath)
        do {
            try FileManager.default.removeItem(at: fileURL)
        } catch CocoaError.fileNoSuchFile {
            // El registre es pot conservar encara que el fitxer ja no existeixi.
        } catch {
            print("Error eliminant el clip d'àudio: \(error.localizedDescription)")
        }
    }
}

@MainActor
final class AudioClipManager {
    private let context: NSManagedObjectContext

    init(context: NSManagedObjectContext) {
        self.context = context
    }

    @discardableResult
    func addClip(
        fileName: String,
        type: AudioClipType,
        startTime: Date,
        endTime: Date,
        preRoll: TimeInterval,
        postRoll: TimeInterval,
        confidence: Double,
        session: SleepSessionEntity
    ) -> AudioClipEntity? {
        let fileURL = AudioClipFileStore.url(for: fileName)

        guard FileManager.default.fileExists(atPath: fileURL.path) else {
            print("No s'ha guardat el clip perquè no existeix: \(fileURL.lastPathComponent)")
            return nil
        }

        let clip = AudioClipEntity(context: context)
        clip.id = UUID()
        clip.filePath = fileName
        clip.clipType = type.rawValue
        clip.startTime = startTime
        clip.endTime = endTime
        clip.duration = endTime.timeIntervalSince(startTime)
        clip.preRoll = preRoll
        clip.postRoll = postRoll
        clip.confidence = confidence
        clip.session = session

        do {
            try context.save()
            return clip
        } catch {
            context.rollback()
            print("Error guardant les metadades del clip: \(error.localizedDescription)")
            return nil
        }
    }

    func deleteClip(_ clip: AudioClipEntity) {
        if let filePath = clip.filePath {
            AudioClipFileStore.removeFile(at: filePath)
        }

        context.delete(clip)
        saveContext()
    }

    func deleteClips(olderThan date: Date) {
        let request: NSFetchRequest<AudioClipEntity> = AudioClipEntity.fetchRequest()
        request.predicate = NSPredicate(format: "startTime < %@", date as NSDate)

        do {
            let clips = try context.fetch(request)
            clips.forEach { clip in
                if let filePath = clip.filePath {
                    AudioClipFileStore.removeFile(at: filePath)
                }
                context.delete(clip)
            }
            saveContext()
        } catch {
            print("Error eliminant clips antics: \(error.localizedDescription)")
        }
    }

    func deleteAllClips(for session: SleepSessionEntity) {
        let request: NSFetchRequest<AudioClipEntity> = AudioClipEntity.fetchRequest()
        request.predicate = NSPredicate(format: "session == %@", session)

        do {
            let clips = try context.fetch(request)
            clips.forEach { clip in
                if let filePath = clip.filePath {
                    AudioClipFileStore.removeFile(at: filePath)
                }
                context.delete(clip)
            }
            saveContext()
        } catch {
            print("Error eliminant clips de la sessió: \(error.localizedDescription)")
        }
    }

    func fileURL(for clip: AudioClipEntity) -> URL? {
        guard let filePath = clip.filePath else { return nil }
        let url = AudioClipFileStore.url(for: filePath)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    private func saveContext() {
        guard context.hasChanges else { return }

        do {
            try context.save()
        } catch {
            print("Error actualitzant clips d'àudio: \(error.localizedDescription)")
        }
    }
}
