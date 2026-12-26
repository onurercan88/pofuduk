import AVFoundation
import PofudukCore

enum ClipError: Error {
    /// The phone took no more pictures or sound, or could not draw. `stuck` says where, for the log of a test.
    case refused, stuck(String), noPicture, noSound
}

/// Writes the MP4 of a clip, picture by picture: H.264 and AAC, which every messaging app takes.
actor ClipFile {
    static let width = 1080, height = 1920, framesPerSecond = 30
    private static let samplesPerFrame = ClipTimeline.rate / framesPerSecond
    /// Drawing can be faster than encoding, and a picture is 8 MB: only this many may wait for the encoder.
    private static let mostPictures = 16

    private let writer: AVAssetWriter
    private let video: AVAssetWriterInput
    private let audio: AVAssetWriterInput
    private let pictures: AVAssetWriterInputPixelBufferAdaptor
    private let sound: CMAudioFormatDescription
    private let samples: [Int16]
    private let patience: Duration
    /// How many of `samples` are in the file.
    private var written = 0
    private var drawn = 0

    /// - Parameters:
    ///   - samples: mono at `ClipTimeline.rate`.
    ///   - patience: this long without room for a picture or a sound means that nothing will come any more.
    init(_ url: URL, samples: [Int16], patience: Duration) throws {
        self.samples = samples
        self.patience = patience
        writer = try AVAssetWriter(outputURL: url, fileType: .mp4)
        writer.shouldOptimizeForNetworkUse = true
        video = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: Self.width,
            AVVideoHeightKey: Self.height,
            AVVideoColorPropertiesKey: [
                AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
                AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2,
            ],
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: 4_000_000,
                AVVideoExpectedSourceFrameRateKey: Self.framesPerSecond,
                AVVideoMaxKeyFrameIntervalDurationKey: 2,
                AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel,
            ] as [String: Any],
        ])
        audio = AVAssetWriterInput(mediaType: .audio, outputSettings: [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: ClipTimeline.rate,
            AVNumberOfChannelsKey: 1,
            AVEncoderBitRateKey: 128_000,
        ])
        pictures = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: video, sourcePixelBufferAttributes: [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferWidthKey as String: Self.width,
            kCVPixelBufferHeightKey as String: Self.height,
            kCVPixelBufferCGBitmapContextCompatibilityKey as String: true,
        ])
        var layout = AudioStreamBasicDescription(
            mSampleRate: Double(ClipTimeline.rate), mFormatID: kAudioFormatLinearPCM,
            mFormatFlags: kAudioFormatFlagIsSignedInteger | kAudioFormatFlagIsPacked,
            mBytesPerPacket: 2, mFramesPerPacket: 1, mBytesPerFrame: 2, mChannelsPerFrame: 1, mBitsPerChannel: 16, mReserved: 0)
        var format: CMAudioFormatDescription?
        CMAudioFormatDescriptionCreate(allocator: nil, asbd: &layout, layoutSize: 0, layout: nil, magicCookieSize: 0,
                                       magicCookie: nil, extensions: nil, formatDescriptionOut: &format)
        guard let format else { throw ClipError.noSound }
        sound = format
        guard writer.canAdd(video), writer.canAdd(audio) else { throw ClipError.refused }
        writer.add(video)
        writer.add(audio)
        guard writer.startWriting() else { throw writer.error ?? ClipError.refused }
        writer.startSession(atSourceTime: .zero)
    }

    /// - Parameter n: 0, 1, 2 …
    func append(_ picture: CGImage, at n: Int) async throws {
        while written < (n + 1) * Self.samplesPerFrame, try appendSound() {}
        var room: CVPixelBuffer?
        try await waitUntil {
            if video.isReadyForMoreMediaData { room = try emptyPicture() }
            return room != nil
        }
        guard let room, draw(picture, into: room) else { throw ClipError.noPicture }
        guard pictures.append(room, withPresentationTime: CMTime(value: CMTimeValue(n), timescale: CMTimeScale(Self.framesPerSecond)))
        else { throw writer.error ?? ClipError.refused }
        drawn = n + 1
    }

    func finish() async throws {
        guard writer.status == .writing else { throw writer.error ?? ClipError.refused }   // a failed one takes no `markAsFinished`
        video.markAsFinished()
        try await waitUntil { written == samples.count }
        await writer.finishWriting()
        guard writer.status == .completed else { throw writer.error ?? ClipError.refused }
    }

    /// Nobody wants the file any more.
    func cancel() {
        if writer.status == .writing { writer.cancelWriting() }
    }

    /// Meanwhile the writer gets all the sound it takes: it may want that first, and then neither waits for the other.
    private func waitUntil(_ isTrue: () throws -> Bool) async throws {
        var lastStep = ContinuousClock.now
        while true {
            guard writer.status == .writing else { throw writer.error ?? ClipError.refused }
            if try isTrue() { return }
            if try appendSound() {
                lastStep = ContinuousClock.now
                continue
            }
            guard ContinuousClock.now - lastStep < patience else { throw ClipError.stuck(state) }
            try await Task.sleep(for: .milliseconds(4))
        }
    }

    /// If the writer takes pictures here and there was still no room for one, the encoder keeps all it was given.
    private var state: String {
        "\(drawn) pictures, \(written) of \(samples.count) samples in; the writer takes pictures: \(video.isReadyForMoreMediaData), sound: \(audio.isReadyForMoreMediaData)"
    }

    /// nil as long as `mostPictures` wait for the encoder.
    private func emptyPicture() throws -> CVPixelBuffer? {
        guard let pool = pictures.pixelBufferPool else { throw ClipError.noPicture }
        let limit = [kCVPixelBufferPoolAllocationThresholdKey as String: Self.mostPictures] as CFDictionary
        var made: CVPixelBuffer?
        let result = CVPixelBufferPoolCreatePixelBufferWithAuxAttributes(nil, pool, limit, &made)
        guard result == kCVReturnSuccess || result == kCVReturnWouldExceedAllocationThreshold else { throw ClipError.noPicture }
        return made
    }

    private func draw(_ picture: CGImage, into buffer: CVPixelBuffer) -> Bool {
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: CVPixelBufferGetBaseAddress(buffer), width: Self.width, height: Self.height,
                                      bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(buffer), space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        else { return false }
        context.draw(picture, in: CGRect(x: 0, y: 0, width: Self.width, height: Self.height))
        return true
    }

    /// The next tenth of a second. False when the writer takes none now, or has it all.
    private func appendSound() throws -> Bool {
        guard written < samples.count, audio.isReadyForMoreMediaData else { return false }
        let range = written..<min(written + ClipTimeline.rate / 10, samples.count)
        let size = range.count * 2
        var block: CMBlockBuffer?
        CMBlockBufferCreateWithMemoryBlock(allocator: nil, memoryBlock: nil, blockLength: size, blockAllocator: nil, customBlockSource: nil,
                                           offsetToData: 0, dataLength: size, flags: kCMBlockBufferAssureMemoryNowFlag, blockBufferOut: &block)
        guard let block else { throw ClipError.noSound }
        let copied = samples[range].withUnsafeBytes {
            CMBlockBufferReplaceDataBytes(with: $0.baseAddress!, blockBuffer: block, offsetIntoDestination: 0, dataLength: size)
        }
        var piece: CMSampleBuffer?
        CMAudioSampleBufferCreateReadyWithPacketDescriptions(
            allocator: nil, dataBuffer: block, formatDescription: sound, sampleCount: range.count,
            presentationTimeStamp: CMTime(value: CMTimeValue(range.lowerBound), timescale: CMTimeScale(ClipTimeline.rate)),
            packetDescriptions: nil, sampleBufferOut: &piece)
        guard copied == noErr, let piece else { throw ClipError.noSound }
        guard audio.append(piece) else { throw writer.error ?? ClipError.refused }
        written = range.upperBound
        if written == samples.count { audio.markAsFinished() }
        return true
    }
}
