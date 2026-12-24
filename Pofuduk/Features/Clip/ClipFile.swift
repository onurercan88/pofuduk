import AVFoundation
import PofudukCore

enum ClipError: Error {
    /// The phone took no more pictures or sound, or could not draw.
    case refused, stuck, noPicture, noSound
}

/// Writes the MP4 of a clip, picture by picture: H.264 and AAC, which every messaging app takes.
actor ClipFile {
    static let width = 1080, height = 1920, framesPerSecond = 30
    private static let samplesPerFrame = ClipTimeline.rate / framesPerSecond

    private let writer: AVAssetWriter
    private let video: AVAssetWriterInput
    private let audio: AVAssetWriterInput
    private let pictures: AVAssetWriterInputPixelBufferAdaptor
    private let sound: CMAudioFormatDescription
    private let samples: [Int16]
    /// How many of `samples` are in the file.
    private var written = 0

    /// - Parameter samples: mono at `ClipTimeline.rate`.
    init(_ url: URL, samples: [Int16]) throws {
        self.samples = samples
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
        try await appendSound(until: (n + 1) * Self.samplesPerFrame)   // the writer waits for whichever of the two is behind
        try await waitUntilReady(video)
        guard let buffer = pixels(of: picture) else { throw ClipError.noPicture }
        guard pictures.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(n), timescale: CMTimeScale(Self.framesPerSecond)))
        else { throw writer.error ?? ClipError.refused }
    }

    func finish() async throws {
        try await appendSound(until: samples.count)
        video.markAsFinished()
        audio.markAsFinished()
        await writer.finishWriting()
        guard writer.status == .completed else { throw writer.error ?? ClipError.refused }
    }

    /// Nobody wants the file any more.
    func cancel() {
        if writer.status == .writing { writer.cancelWriting() }
    }

    /// Ten seconds without progress mean that nothing will come any more.
    private func waitUntilReady(_ input: AVAssetWriterInput) async throws {
        let started = ContinuousClock.now
        while !input.isReadyForMoreMediaData {
            guard writer.status == .writing else { throw writer.error ?? ClipError.refused }
            guard ContinuousClock.now - started < .seconds(10) else { throw ClipError.stuck }
            try await Task.sleep(for: .milliseconds(4))
        }
    }

    private func pixels(of picture: CGImage) -> CVPixelBuffer? {
        guard let pool = pictures.pixelBufferPool else { return nil }
        var made: CVPixelBuffer?
        CVPixelBufferPoolCreatePixelBuffer(nil, pool, &made)
        guard let buffer = made else { return nil }
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: CVPixelBufferGetBaseAddress(buffer), width: Self.width, height: Self.height,
                                      bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(buffer), space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue)
        else { return nil }
        context.draw(picture, in: CGRect(x: 0, y: 0, width: Self.width, height: Self.height))
        return buffer
    }

    private func appendSound(until end: Int) async throws {
        let range = written..<max(written, min(end, samples.count))
        guard !range.isEmpty else { return }
        try await waitUntilReady(audio)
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
    }
}
