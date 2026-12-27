import AVFoundation
import CoreMedia

/// Puts the Danish text inside the film as a real MP4 text track (tx3g).
/// Over AirPlay the TV fetches the file itself, so it can only show text that is
/// part of that file. What the phone draws on top of the picture stays on the phone.
enum TVFilm {

    struct TextSample: Equatable {
        let startMs: Int
        let durationMs: Int
        let text: String
    }

    typealias Progress = @MainActor @Sendable (Double) -> Void

    /// Makes H.264 in 1080p with AAC sound out of a film Apple TV 3 cannot play.
    static func convert(_ film: AVAsset, to file: URL, progress: @escaping Progress) async throws {
        try await export(combine(film), preset: AVAssetExportPreset1920x1080, to: file, progress: progress)
    }

    /// Copies picture and sound untouched and adds the Danish text as a track of its own.
    static func addText(
        _ cues: [SubtitleCue],
        to film: AVAsset,
        as file: URL,
        progress: @escaping Progress
    ) async throws {
        let textFile = file.deletingPathExtension().appendingPathExtension("tekst.mp4")
        defer { try? FileManager.default.removeItem(at: textFile) }
        try await writeText(cues, for: film, to: textFile)
        try await export(
            combine(film, text: AVURLAsset(url: textFile)),
            preset: AVAssetExportPresetPassthrough,
            to: file,
            progress: progress
        )
    }

    // MARK: - What Apple TV 3 can play

    /// H.264 up to 1080p and level 4.1, with AAC sound.
    /// shortcut: newer Apple TVs take HEVC and 4K as they are; add a choice when one is in use.
    static func playsOnAppleTV3(_ film: AVAsset) async throws -> Bool {
        let picture = try await film.loadTracks(withMediaType: .video).first
        for track in [picture, try await film.mainSound()].compactMap({ $0 }) {
            for format in try await track.load(.formatDescriptions) where !fits(format) {
                return false
            }
        }
        return true
    }

    private static func fits(_ format: CMFormatDescription) -> Bool {
        let codec = CMFormatDescriptionGetMediaSubType(format)
        guard CMFormatDescriptionGetMediaType(format) == kCMMediaType_Video else {
            return [kAudioFormatMPEG4AAC, kAudioFormatMPEG4AAC_HE, kAudioFormatMPEG4AAC_HE_V2].contains(codec)
        }
        let size = CMVideoFormatDescriptionGetDimensions(format)
        let atoms = CMFormatDescriptionGetExtension(
            format, extensionKey: kCMFormatDescriptionExtension_SampleDescriptionExtensionAtoms
        ) as? [String: Any]
        let level = (atoms?["avcC"] as? Data)?.dropFirst(3).first ?? 0
        return codec == kCMVideoCodecType_H264
            && max(size.width, size.height) <= 1_920
            && min(size.width, size.height) <= 1_088
            && level <= 41
    }

    // MARK: - Putting tracks together

    private static func combine(_ film: AVAsset, text: AVAsset? = nil) async throws -> AVMutableComposition {
        guard let picture = try await film.loadTracks(withMediaType: .video).first else {
            throw AppPlaybackError.unsupportedFormat
        }
        let sound = try await film.mainSound()
        let words = try await text?.loadTracks(withMediaType: .subtitle).first
        let mix = AVMutableComposition()
        for track in [picture, sound, words].compactMap({ $0 }) {
            let range = try await track.load(.timeRange)
            guard let copy = mix.addMutableTrack(
                withMediaType: track.mediaType, preferredTrackID: kCMPersistentTrackID_Invalid
            ) else { throw AppPlaybackError.unsupportedFormat }
            try copy.insertTimeRange(range, of: track, at: range.start)
            copy.preferredTransform = try await track.load(.preferredTransform)
            copy.languageCode = try await track.load(.languageCode)
            copy.extendedLanguageTag = try await track.load(.extendedLanguageTag)
        }
        return mix
    }

    private static func export(
        _ film: AVAsset,
        preset: String,
        to file: URL,
        progress: @escaping Progress
    ) async throws {
        guard let job = AVAssetExportSession(asset: film, presetName: preset) else {
            throw AppPlaybackError.unsupportedFormat
        }
        // The index goes first in the file, so the TV can start at once.
        job.shouldOptimizeForNetworkUse = true
        let watch = Task {
            for await state in job.states(updateInterval: 0.5) {
                if case .exporting(let part) = state { await progress(part.fractionCompleted) }
            }
        }
        defer { watch.cancel() }
        try await job.export(to: file, as: .mp4)
    }

    // MARK: - The text track

    /// A text track has no gaps: silence is an empty sample. A new line replaces the one before it.
    static func samples(from cues: [SubtitleCue], filmMs: Int) -> [TextSample] {
        var samples: [TextSample] = []
        var at = 0
        for (index, cue) in cues.enumerated() {
            let start = max(at, cue.startMs)
            let next = index + 1 < cues.count ? cues[index + 1].startMs : .max
            let end = min(cue.endMs, next, filmMs)
            guard end > start else { continue }
            if start > at { samples.append(TextSample(startMs: at, durationMs: start - at, text: "")) }
            samples.append(TextSample(startMs: start, durationMs: end - start, text: cue.text))
            at = end
        }
        if filmMs > at { samples.append(TextSample(startMs: at, durationMs: filmMs - at, text: "")) }
        return samples
    }

    private static func writeText(_ cues: [SubtitleCue], for film: AVAsset, to file: URL) async throws {
        guard let picture = try await film.loadTracks(withMediaType: .video).first else {
            throw AppPlaybackError.unsupportedFormat
        }
        let turned = try await picture.load(.naturalSize).applying(picture.load(.preferredTransform))
        let screen = CGSize(width: abs(turned.width), height: abs(turned.height))
        // The text sits in the bottom fifth of the picture.
        let box = CGSize(width: screen.width, height: (screen.height / 5).rounded())
        let format = try textFormat(for: box)

        let writer = try AVAssetWriter(outputURL: file, fileType: .mp4)
        let input = AVAssetWriterInput(mediaType: .subtitle, outputSettings: nil, sourceFormatHint: format)
        input.languageCode = "dan"
        input.extendedLanguageTag = "da"
        input.mediaTimeScale = 1_000
        input.naturalSize = box
        input.transform = CGAffineTransform(translationX: 0, y: screen.height - box.height)
        guard writer.canAdd(input) else { throw AppPlaybackError.subtitleMakingFailed }
        writer.add(input)
        guard writer.startWriting() else { throw writer.error ?? AppPlaybackError.subtitleMakingFailed }
        writer.startSession(atSourceTime: .zero)

        let filmMs = try await film.load(.duration).wholeMs
        for sample in samples(from: cues.sorted { $0.startMs < $1.startMs }, filmMs: filmMs) {
            while !input.isReadyForMoreMediaData, writer.status == .writing { try await Task.sleep(for: .milliseconds(5)) }
            guard input.append(try buffer(for: sample, format: format)) else {
                throw writer.error ?? AppPlaybackError.subtitleMakingFailed
            }
        }
        input.markAsFinished()
        await writer.finishWriting()
        guard writer.status == .completed else { throw writer.error ?? AppPlaybackError.subtitleMakingFailed }
    }

    /// Two bytes with the length, then the text as UTF-8.
    private static func buffer(for sample: TextSample, format: CMFormatDescription) throws -> CMSampleBuffer {
        let text = Array(sample.text.utf8)
        let bytes = bigEndian(text.count) + text
        var block: CMBlockBuffer?
        CMBlockBufferCreateWithMemoryBlock(
            allocator: nil,
            memoryBlock: nil,
            blockLength: bytes.count,
            blockAllocator: nil,
            customBlockSource: nil,
            offsetToData: 0,
            dataLength: bytes.count,
            flags: kCMBlockBufferAssureMemoryNowFlag,
            blockBufferOut: &block
        )
        guard let block else { throw AppPlaybackError.subtitleMakingFailed }
        try bytes.withUnsafeBytes { try block.replaceDataBytes(with: $0) }
        let timing = CMSampleTimingInfo(
            duration: CMTime(value: CMTimeValue(sample.durationMs), timescale: 1_000),
            presentationTimeStamp: CMTime(value: CMTimeValue(sample.startMs), timescale: 1_000),
            decodeTimeStamp: .invalid
        )
        return try CMSampleBuffer(
            dataBuffer: block,
            formatDescription: format,
            numSamples: 1,
            sampleTimings: [timing],
            sampleSizes: [bytes.count]
        )
    }

    /// The same tx3g layout as the MovieBench website, which the AirPlay test receiver already shows.
    private static func textFormat(for size: CGSize) throws -> CMFormatDescription {
        var body: [UInt8] = [0, 0, 0, 0, 0, 0]                          // reserved
        body += bigEndian(1)                                            // data reference
        body += [0, 0, 0, 0]                                            // display flags
        body += [1, 255]                                                // centred, at the bottom
        body += [0, 0, 0, 0]                                            // clear background
        body += bigEndian(0) + bigEndian(0)                             // box: top, left
        body += bigEndian(Int(size.height)) + bigEndian(Int(size.width)) // box: bottom, right
        body += bigEndian(0) + bigEndian(0) + bigEndian(1)              // style: all text, font 1
        body += [0, UInt8(clamping: max(12, Int(size.height / 4)))]     // plain, font size
        body += [255, 255, 255, 255]                                    // white
        body += atom("ftab", bigEndian(1) + bigEndian(1) + [10] + Array("Sans-Serif".utf8))
        let entry = atom("tx3g", body)

        var format: CMTextFormatDescription?
        let status = CMTextFormatDescriptionCreateFromBigEndianTextDescriptionData(
            allocator: nil,
            bigEndianTextDescriptionData: entry,
            size: entry.count,
            flavor: nil,
            mediaType: kCMMediaType_Subtitle,
            formatDescriptionOut: &format
        )
        guard status == noErr, let format else { throw AppPlaybackError.subtitleMakingFailed }
        return format
    }

    private static func atom(_ name: String, _ body: [UInt8]) -> [UInt8] {
        [0, 0] + bigEndian(body.count + 8) + Array(name.utf8) + body
    }

    private static func bigEndian(_ value: Int) -> [UInt8] {
        let short = UInt16(clamping: value)
        return [UInt8(short >> 8), UInt8(short & 255)]
    }
}
