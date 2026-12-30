import AVFoundation
import SwiftUI
import XCTest
import PofudukCore
@testable import Pofuduk

/// "Pofuduk'tan Video Gönder". Pictures and a video go to POFUDUK_SAMPLE_DIR when it is set (CI). `AUDIT:` lines show up in the CI log.
@MainActor
final class ClipTests: XCTestCase {
    /// Hums each sentence, a syllable per word.
    private final class Voice: RealisticVoicing {
        var isUsable = true
        var onUsableChange: (() -> Void)?
        var isLoaded = true
        private(set) var isRemoved = false
        func prepare() {}
        func release() {}
        func keepLoaded(_ isKept: Bool, for screen: AnyObject) {}
        func retry() {}
        func remove() { isRemoved = true }
        func late(isTooSlow: Bool) {}
        func startedLate() {}
        func onTime() {}
        func proven() {}
        func appIsActive(_ isActive: Bool) {}
        func render(_ text: SpokenWordsText, rate: Double) async throws -> VoiceSentence { ClipTests.hummed(text) }
    }

    private struct Forecast: WeatherProvider {
        let source = WeatherDataSource.openMeteo
        let maxForecastDays = 10
        let network: Network
        func fetchSnapshot(for place: Place) async throws -> WeatherSnapshot {
            guard network.isUp else { throw URLError(.notConnectedToInternet) }
            return MockWeatherData.snapshot(.rainyAfternoon, now: network.now, place: place)
        }
    }

    private nonisolated static let now = Date(timeIntervalSince1970: 1_797_800_000)
    private var folder = URL(fileURLWithPath: "")

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("clips-\(UUID().uuidString)")
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: folder)
    }

    private nonisolated static func hummed(_ text: SpokenWordsText) -> VoiceSentence {
        let syllable = VoicePlayback.playbackRate / 6
        let tone = 2 * Double.pi * 330 / Double(VoicePlayback.playbackRate)
        let samples = (0..<(syllable * text.words.count)).map { (i: Int) -> Int16 in
            let loudness = sin(Double(i % syllable) * Double.pi / Double(syllable))
            return Int16(6_000 * loudness * sin(Double(i) * tone))
        }
        return VoiceSentence(samples: samples, words: text.words.enumerated().map { VoiceWordTime(sample: $0 * syllable, subtitle: $1.subtitle) })
    }

    private func clip(_ scenario: MockWeatherData.Scenario, at place: Place = MockWeatherData.istanbul, for recipient: ClipRecipient = .everyone,
                      receiver: String = "", sender: String = "") throws -> WeatherClip {
        try XCTUnwrap(WeatherClipEngine().clip(of: MockWeatherData.snapshot(scenario, now: Self.now, place: place), for: recipient, now: Self.now,
                                               receiver: ClipName.check(receiver).name, sender: ClipName.check(sender).name))
    }

    /// Rain that is only possible, in the afternoon and in the evening: a card of two lines above his umbrella.
    private func showers() throws -> WeatherClip {
        var snapshot = MockWeatherData.snapshot(.rainyAfternoon, now: Self.now)
        for i in snapshot.hourly.indices {
            snapshot.hourly[i].time += 3 * 3_600
            if snapshot.hourly[i].condition == .rain { snapshot.hourly[i].precipitationProbability = 45 }
        }
        return try XCTUnwrap(WeatherClipEngine().clip(of: snapshot, for: .everyone, now: Self.now))
    }

    private func timeline(_ clip: WeatherClip) -> ClipTimeline {
        ClipTimeline(clip: clip, spoken: clip.sentences.map { let text = SpokenWords.spoken($0); return (text, Self.hummed(text)) })
    }

    private func keep(_ data: Data?, as name: String) throws {
        guard let folder = ProcessInfo.processInfo.environment["POFUDUK_SAMPLE_DIR"], !folder.isEmpty else { return }
        try XCTUnwrap(data).write(to: URL(fileURLWithPath: folder).appendingPathComponent(name))
    }

    /// A Mac that has just started took no picture for more than 20 seconds.
    private func maker() -> ClipMaker { ClipMaker(voice: Voice(), folder: folder, patience: .seconds(240)) }

    private func files() -> [String] { (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [] }

    // MARK: The video

    func testVideoHasPicturesAndSound() async throws {
        let clip = try clip(.rainyAfternoon)
        var steps: [Double] = []
        let started = ContinuousClock.now
        let memory = Self.memory()
        var most = memory, drawn = started, longest = Duration.zero
        let file = try await maker().make(clip) {
            steps.append($0)
            most = max(most, Self.memory())
            longest = max(longest, ContinuousClock.now - drawn)
            drawn = ContinuousClock.now
        }
        let seconds: Double = (ContinuousClock.now - started) / .seconds(1)
        let finishing: Double = (ContinuousClock.now - drawn) / .seconds(1)
        let slowest: Double = longest / .seconds(1)

        print(String(format: "AUDIT: a clip takes %d MB (%d MB before), %.1f s after the last picture, at most %.1f s for one",
                     most - memory, memory, finishing, slowest))
        XCTAssertLessThan(most - memory, 500, "the pictures pile up")
        XCTAssertLessThan(finishing, 15, "the pictures pile up in the encoder")
        XCTAssertEqual(steps, steps.sorted())
        XCTAssertEqual(steps.last, 1)
        XCTAssertEqual(files(), [file.lastPathComponent], "nothing unfinished stays")
        let asset = AVURLAsset(url: file)
        let expected = timeline(clip).duration
        let duration = try await asset.load(.duration).seconds
        XCTAssertEqual(duration, expected, accuracy: 0.1)
        let picture = try await asset.loadTracks(withMediaType: .video)
        let sound = try await asset.loadTracks(withMediaType: .audio)
        XCTAssertEqual(picture.count, 1)
        XCTAssertEqual(sound.count, 1)
        let (size, rate) = try await picture[0].load(.naturalSize, .nominalFrameRate)
        XCTAssertEqual(size, CGSize(width: 1080, height: 1920))
        XCTAssertEqual(rate, 30, accuracy: 0.1)
        // The right way up: the sky is at the top, and the words' panel is white.
        let still = AVAssetImageGenerator(asset: asset)
        still.requestedTimeToleranceBefore = .zero
        still.requestedTimeToleranceAfter = .zero
        let image = try await still.image(at: CMTime(seconds: 1.2, preferredTimescale: 600)).image
        try keep(UIImage(cgImage: image).pngData(), as: "check-clip-still.png")
        XCTAssertGreaterThan(brightness(of: image, x: 0.12, y: 0.735), 0.93)
        XCTAssertLessThan(brightness(of: image, x: 0.04, y: 0.02), 0.9)
        try keep(try Data(contentsOf: file), as: "check-clip-hummed.mp4")
        print(String(format: "AUDIT: clip of %.1f s made in %.1f s, %d ms a picture, %.1f MB", duration, seconds,
                     Int(seconds * 1000 / (duration * 30)), Double(try Data(contentsOf: file).count) / 1_048_576))
    }

    /// What the system counts for this app, in MB.
    private static func memory() -> Int {
        var info = task_vm_info_data_t()
        var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
        let result = withUnsafeMutablePointer(to: &info) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
            }
        }
        return result == KERN_SUCCESS ? Int(info.phys_footprint / 1_048_576) : 0
    }

    private func brightness(of image: CGImage, x: Double, y: Double) -> Double {
        guard let context = CGContext(data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpaceCreateDeviceRGB(),
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue), let pixel = context.data else { return -1 }
        let width = Double(image.width), height = Double(image.height)
        context.draw(image, in: CGRect(x: -x * width, y: -(1 - y) * height, width: width, height: height))
        let colours = (0..<3).map { Double(pixel.load(fromByteOffset: $0, as: UInt8.self)) / 255 }
        return colours.reduce(0, +) / 3
    }

    func testStoppedVideoLeavesNothingBehind() async throws {
        let clip = try clip(.cloudy)
        let maker = maker()
        let job = Task { try await maker.make(clip) { _ in } }
        await wait { (try? FileManager.default.subpathsOfDirectory(atPath: folder.path))?.contains { $0.contains("/") } ?? false }   // it is being written
        job.cancel()
        let result = await job.result
        XCTAssertThrowsError(try result.get())
        XCTAssertEqual(files(), [])
    }

    func testOldVideosAreRemovedAndNewOnesStay() throws {
        let maker = maker()
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        for (name, age) in [("old.mp4", 7200.0), ("new.mp4", 60)] {
            let file = folder.appendingPathComponent(name)
            try Data([1]).write(to: file)
            try FileManager.default.setAttributes([.modificationDate: Date().addingTimeInterval(-age)], ofItemAtPath: file.path)
        }
        maker.clear(before: Date().addingTimeInterval(-3600))
        XCTAssertEqual(files(), ["new.mp4"])
        maker.clear()
        XCTAssertEqual(files(), [])
    }

    // MARK: The pictures

    func testPicturesOfEveryWeather() throws {
        func sheet(_ clip: WeatherClip, _ name: String) throws {
            let timeline = timeline(clip), pictures = ClipPictures(timeline)
            let moments = [timeline.sentences[1].from + 1, timeline.sentences[2].from + 0.6, timeline.nameAt + 0.7, timeline.duration - 0.1]
            let renderer = ImageRenderer(content: HStack(spacing: 8) { ForEach(moments, id: \.self) { pictures.scene(at: $0) } })
            renderer.scale = 1.5
            let image = try XCTUnwrap(renderer.uiImage, name)
            XCTAssertEqual(image.size, CGSize(width: 4 * 360 + 3 * 8, height: 640))
            try keep(image.pngData(), as: "check-clip-\(name).png")
        }
        for scenario in MockWeatherData.Scenario.allCases { try sheet(clip(scenario, for: .friend), scenario.rawValue) }
        let far = Place(name: "Şarkikaraağaç Merkez", province: "Isparta", coordinate: Coordinate(latitude: 38.08, longitude: 31.37),
                        timeZoneIdentifier: "Europe/Istanbul", source: .demo)
        try sheet(clip(.stormy, at: far, for: .mother), "longname")
        try sheet(showers(), "showers")
    }

    /// The longest greetings that the names allow.
    func testPicturesWithNames() throws {
        let short = try clip(.sunny, for: .lovedOne, receiver: "Ayşe", sender: "Onur")
        let long = try clip(.snowy, for: .friend, receiver: "Abdurrahman Muhammed Can", sender: "Abdurrahman Muhammed Can")
        let word = try clip(.cloudy, receiver: "Abdurrahmanoğullarından", sender: "Şerife Nur Hacıosmanoğlu")
        var scenes: [ClipScene] = []
        for clip in [short, long, word] {
            let timeline = timeline(clip), pictures = ClipPictures(timeline)
            XCTAssertTrue(clip.sentences[1].hasSuffix("selam gönderdi!"))
            scenes += [pictures.scene(at: timeline.sentences[0].from + 0.4), pictures.scene(at: timeline.sentences[1].from + 0.4)]
        }
        let renderer = ImageRenderer(content: HStack(spacing: 8) { ForEach(scenes.indices, id: \.self) { scenes[$0] } })
        renderer.scale = 1
        try keep(try XCTUnwrap(renderer.uiImage).pngData(), as: "check-clip-names.png")
        XCTAssertEqual(ClipScene.fontSizes(for: "Merhaba Ayşe, ben Pofuduk!"), [22, 20, 18, 16, 14])
        XCTAssertEqual(ClipScene.fontSizes(for: "Merhaba Mmmmmmmmmmmmmmmmmmmmmmmm, ben Pofuduk!"), [14], "no word is broken in two")
    }

    func testTheCardIsNeverCut() throws {
        func lines(_ clip: WeatherClip) -> [String] { ClipPictures(timeline(clip)).scene(at: 1).cardLines }
        XCTAssertEqual(lines(try clip(.rainyAfternoon)), ["21 Aralık Pazartesi · Öğlen yağmurlu"])
        XCTAssertEqual(lines(try clip(.stormy)), ["21 Aralık Pazartesi", "Öğlen ve akşam gök gürültülü"])
        XCTAssertEqual(lines(try showers()), ["21 Aralık Pazartesi", "Öğlen ve akşam yağış ihtimali"])
    }

    func testHeGlidesFromOneMoodToTheNext() throws {
        for scenario in MockWeatherData.Scenario.allCases {
            let timeline = timeline(try clip(scenario)), pictures = ClipPictures(timeline)
            func height(_ seconds: Double) -> CGFloat {
                let scene = pictures.scene(at: seconds)
                return CharacterFigure(appearance: scene.moment.appearance, time: scene.moment.clock).height + scene.settling
            }
            XCTAssertEqual(timeline.changes.count, 2)
            for change in timeline.changes {
                XCTAssertEqual(height(change - 0.0005), height(change + 0.0005), accuracy: 0.2, "\(scenario) \(change)")
            }
        }
    }

    // MARK: The screen's states

    /// What the maker does is decided by the test.
    @MainActor
    private final class Making {
        var report: (@MainActor (Double) -> Void)?
        var result: Result<URL, Error>?
        var isCancelled = false
        func make(_ clip: WeatherClip, _ onProgress: @escaping @MainActor (Double) -> Void) async throws -> URL {
            report = onProgress
            while true {
                if let result { return try result.get() }
                do { try await Task.sleep(for: .milliseconds(1)) } catch {
                    isCancelled = true
                    onProgress(0.9)   // one more picture was under way
                    throw error
                }
            }
        }
    }

    private final class Network: @unchecked Sendable {
        var isUp = true
        var now = ClipTests.now
    }

    private let home = MockWeatherData.snapshot(.sunny, now: ClipTests.now)

    private func studio(_ making: Making? = nil, network: Network = Network(), voice: Voice? = nil) -> ClipStudio {
        let making = making ?? Making()
        return ClipStudio(voice: voice ?? Voice(), forecast: ClipForecast(openMeteo: Forecast(network: network)), now: { network.now },
                          make: { try await making.make($0, $1) }, clear: {})
    }

    private func wait(until isTrue: () -> Bool, line: UInt = #line) async {
        for _ in 0..<2_000 where !isTrue() { try? await Task.sleep(for: .milliseconds(2)) }
        XCTAssertTrue(isTrue(), line: line)
    }

    func testFromTheForecastToTheVideo() async throws {
        let making = Making(), voice = Voice()
        let studio = studio(making, voice: voice)
        studio.keepsVoice = { false }
        studio.open(home: home)
        XCTAssertTrue(studio.isFetching)
        await wait { studio.clip != nil }
        XCTAssertFalse(studio.isFetching)
        XCTAssertEqual(studio.clip?.theme, .rainy, "Open-Meteo's forecast, not the one on the home screen")
        studio.choose(.mother)
        XCTAssertEqual(studio.clip?.sentences.first, "Anneciğim, merhaba!")

        studio.makeVideo()
        XCTAssertEqual(studio.progress, 0)
        await wait { making.report != nil }
        making.report?(0.5)
        making.result = .success(URL(fileURLWithPath: "/clip.mp4"))
        await wait { studio.file != nil }
        XCTAssertNil(studio.progress)
        await wait { voice.isRemoved }   // "Gerçekçi ses" is off: its files go again

        studio.again()
        XCTAssertNil(studio.file)
        XCTAssertEqual(studio.recipient, .mother)
        studio.close()
        XCTAssertNil(studio.clip)
        XCTAssertEqual(studio.recipient, .everyone)
    }

    func testNamesAreInHisWords() async {
        let making = Making()
        let studio = studio(making)
        studio.open(home: home)
        await wait { studio.clip != nil }
        studio.receiver = "ayşe"
        studio.sender = "onur"
        XCTAssertEqual(studio.clip?.sentences.prefix(2), ["Merhaba Ayşe, ben Pofuduk!", "Onur selam gönderdi!"])
        // For his mother there is no field for her name: what was typed there does not count.
        studio.receiver = "Ayşe 1"
        XCTAssertEqual(studio.receiverCheck.refusal, .letters)
        XCTAssertEqual(studio.clip?.sentences.first, "Merhaba, ben Pofuduk!")
        studio.choose(.mother)
        XCTAssertNil(studio.receiverCheck.refusal)
        XCTAssertEqual(studio.clip?.sentences.prefix(2), ["Anneciğim, merhaba!", "Onur sana selam gönderdi!"])
        studio.choose(.friend)
        studio.makeVideo()
        XCTAssertNil(studio.progress, "not with a name that he refuses")
        studio.receiver = "Ayşe"
        studio.sender = "salak"
        studio.makeVideo()
        XCTAssertNil(studio.progress)
        studio.sender = ""
        studio.makeVideo()
        XCTAssertEqual(studio.progress, 0)
        making.result = .success(URL(fileURLWithPath: "/clip.mp4"))
        await wait { studio.file != nil }
        studio.again()
        XCTAssertEqual(studio.clip?.sentences.first, "Canım arkadaşım Ayşe, merhaba!", "still there for another try")
        studio.close()
        XCTAssertEqual(studio.receiver, "", "nothing is kept")
        XCTAssertNil(studio.clip)
    }

    func testWithoutANetworkItCanBeTriedAgain() async {
        let network = Network()
        network.isUp = false
        let studio = studio(network: network)
        studio.open(home: home)
        await wait { studio.problem != nil }
        XCTAssertEqual(studio.problem, WeatherClipTexts.noForecast)
        XCTAssertFalse(studio.isFetching)
        network.isUp = true
        studio.fetch()
        await wait { studio.clip != nil }
        XCTAssertNil(studio.problem)
    }

    func testAScreenLeftOpenDoesNotTellYesterdaysTomorrow() async {
        let making = Making(), network = Network()
        let studio = studio(making, network: network)
        studio.open(home: home)
        await wait { studio.clip != nil }
        XCTAssertEqual(studio.clip?.date, "21 Aralık Pazartesi")
        XCTAssertFalse(studio.renewIfOld(), "nothing has changed")
        network.now += 10 * 60   // it was 23.53: the forecast is still fresh, but "yarın" is another day
        XCTAssertTrue(studio.renewIfOld())
        await wait { studio.clip != nil }
        XCTAssertEqual(studio.clip?.date, "22 Aralık Salı")
        // The next day the new text comes first, and nothing old is told when there is no network.
        network.now += 24 * 3_600
        network.isUp = false
        studio.makeVideo()
        XCTAssertNil(studio.progress)
        await wait { studio.problem != nil }
        XCTAssertEqual(studio.problem, WeatherClipTexts.noForecast)
        XCTAssertNil(studio.clip)
        network.isUp = true
        studio.fetch()
        await wait { studio.clip != nil }
        XCTAssertEqual(studio.clip?.date, "23 Aralık Çarşamba")
        studio.makeVideo()
        XCTAssertEqual(studio.progress, 0)
        studio.close()
    }

    func testAFailedVideoSaysSo() async {
        let making = Making()
        let studio = studio(making)
        studio.open(home: home)
        await wait { studio.clip != nil }
        making.result = .failure(ClipError.stuck("no room"))
        studio.makeVideo()
        await wait { studio.problem != nil }
        XCTAssertEqual(studio.problem, WeatherClipTexts.failed)
        XCTAssertNil(studio.progress)
        XCTAssertNotNil(studio.clip)
    }

    func testLeavingTheAppStopsTheVideo() async {
        let making = Making()
        let studio = studio(making)
        studio.open(home: home)
        await wait { studio.clip != nil }
        studio.appLeftScreen()
        XCTAssertNil(studio.problem, "nothing was being made")
        studio.makeVideo()
        await wait { making.report != nil }
        studio.appLeftScreen()
        XCTAssertEqual(studio.problem, WeatherClipTexts.interrupted)
        await wait { making.isCancelled }
        XCTAssertNil(studio.progress, "the last step of the stopped work changes nothing")
        XCTAssertNil(studio.file)
        // And it works the next time.
        making.result = .success(URL(fileURLWithPath: "/clip.mp4"))
        studio.makeVideo()
        await wait { studio.file != nil }
        XCTAssertNil(studio.problem)
    }
}
