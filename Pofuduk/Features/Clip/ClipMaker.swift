import Foundation
import PofudukCore
import SwiftUI

/// Makes the video of a clip, all of it on this phone. One at a time.
@MainActor
final class ClipMaker {
    private static let voiceShare = 0.25, anHour: TimeInterval = 3600

    private let voice: RealisticVoicing
    private let folder: URL
    private let patience: Duration

    /// - Parameters:
    ///   - folder: for the videos; a folder of its own.
    ///   - patience: a busy phone may take no picture for a while, and the writer does not say whether it still works.
    init(voice: RealisticVoicing, folder: URL, patience: Duration = .seconds(60)) {
        self.voice = voice
        self.folder = folder
        self.patience = patience
    }

    /// Stops soon after its task is cancelled, and then leaves nothing behind.
    /// - Parameter onProgress: 0...1
    func make(_ clip: WeatherClip, onProgress: @MainActor (Double) -> Void) async throws -> URL {
        var spoken: [(text: SpokenWordsText, voice: VoiceSentence)] = []
        for text in clip.sentences.map(SpokenWords.spoken) {
            spoken.append((text, try await voice.render(text, rate: 1)))
            onProgress(Self.voiceShare * Double(spoken.count) / Double(clip.sentences.count))
        }
        let timeline = await Self.timeline(clip, spoken)
        try Task.checkCancellation()

        clear(before: Date().addingTimeInterval(-Self.anHour))   // not a video that another app may still be sending
        // A folder of its own until it is finished: the writer keeps files of its own beside the video, and may leave them there.
        let room = folder.appendingPathComponent("unfinished-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: room, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: room) }
        let name = "pofuduk-\(Int(Date().timeIntervalSince1970)).mp4"
        let unfinished = room.appendingPathComponent(name)
        let file = try ClipFile(unfinished, samples: timeline.samples, patience: patience)
        do {
            try await draw(timeline, into: file) { onProgress(Self.voiceShare + (1 - Self.voiceShare) * $0) }
            try await file.finish()
            try Task.checkCancellation()
        } catch {
            await file.cancel()
            throw error
        }
        let finished = folder.appendingPathComponent(name)
        try? FileManager.default.removeItem(at: finished)
        try FileManager.default.moveItem(at: unfinished, to: finished)
        return finished
    }

    /// Removes the videos made before `date`.
    func clear(before date: Date = .distantFuture) {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? []
        for file in files {
            let changed = try? file.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate
            if (changed ?? .distantPast) < date { try? FileManager.default.removeItem(at: file) }
        }
    }

    /// SwiftUI draws on the main thread only; between two pictures the screen gets its turn.
    private func draw(_ timeline: ClipTimeline, into file: ClipFile, onProgress: @MainActor (Double) -> Void) async throws {
        let pictures = ClipPictures(timeline)
        let frames = Int(timeline.duration * Double(ClipFile.framesPerSecond))
        let renderer = ImageRenderer(content: pictures.scene(at: 0))
        renderer.scale = CGFloat(ClipFile.width) / ClipScene.size.width
        renderer.isOpaque = true
        for n in 0..<frames {
            try Task.checkCancellation()
            let picture = autoreleasepool { () -> CGImage? in
                renderer.content = pictures.scene(at: Double(n) / Double(ClipFile.framesPerSecond))
                return renderer.cgImage
            }
            guard let picture else { throw ClipError.noPicture }
            try await file.append(picture, at: n)
            onProgress(Double(n + 1) / Double(frames))
        }
    }

    /// Not on the main thread: the sounds are brought to the clip's rate.
    private nonisolated static func timeline(_ clip: WeatherClip, _ spoken: [(text: SpokenWordsText, voice: VoiceSentence)]) async -> ClipTimeline {
        ClipTimeline(clip: clip, spoken: spoken)
    }
}
