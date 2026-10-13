import AppKit
@preconcurrency import AVFoundation
import CoreMedia
import Speech
import UniformTypeIdentifiers
import WispCore

/// Reads a recording made elsewhere and transcribes it on this Mac, faster than real time. Video files give up their sound only.
enum RecordingImport {
    struct Source: Sendable {
        var duration: Double
        /// When it was recorded (Voice Memos and most recorders store it), else when the file was made.
        var recordedAt: Date
        var size: Int64
    }

    /// The file picker for the menu bar and the Home page.
    @MainActor static func choose() -> URL? {
        let panel = NSOpenPanel()
        panel.title = "Import a Recording"
        panel.message = "Choose a voice memo or a meeting recording. Wisp transcribes it on this Mac and writes notes for you to review."
        panel.prompt = "Import"
        panel.allowedContentTypes = MeetingImport.extensions.compactMap { UTType(filenameExtension: $0) }
        panel.allowsMultipleSelection = false
        panel.canChooseDirectories = false
        NSApp.activate(ignoringOtherApps: true)
        return panel.runModal() == .OK ? panel.url : nil
    }

    static func inspect(_ url: URL) async throws -> Source {
        do { return try await load(url) }
        catch let error as NSError where error.domain == "Wisp" { throw error }
        catch {
            Log.speech.error("Couldn’t open \(url.lastPathComponent, privacy: .public): \(error.localizedDescription, privacy: .public)")
            throw unreadable(url, "can’t be opened")
        }
    }

    private static func load(_ url: URL) async throws -> Source {
        let asset = AVURLAsset(url: url)
        guard try await !asset.loadTracks(withMediaType: .audio).isEmpty else { throw unreadable(url, "has no sound") }
        let duration = try await asset.load(.duration).seconds
        guard duration.isFinite, duration > 0 else { throw unreadable(url, "is empty") }
        let values = try? url.resourceValues(forKeys: [.fileSizeKey, .creationDateKey])
        var recordedAt = values?.creationDate ?? Date()
        if let item = try? await asset.load(.creationDate), let date = try? await item.load(.dateValue) { recordedAt = date }
        return Source(duration: duration, recordedAt: recordedAt, size: Int64(values?.fileSize ?? 0))
    }

    /// Decodes every audio track, mixed to `format` (the analyzer's), into a temporary PCM file. `progress` gets seconds read.
    static func decode(_ url: URL, to output: URL, format: AVAudioFormat, progress: @escaping @Sendable (Double) -> Void) async throws {
        let task = Task.detached(priority: .userInitiated) {
            let asset = AVURLAsset(url: url)
            let tracks = try await asset.loadTracks(withMediaType: .audio)
            let reader = try AVAssetReader(asset: asset)
            let float = format.commonFormat == .pcmFormatFloat32
            let settings: [String: Any] = [AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: format.sampleRate, AVNumberOfChannelsKey: format.channelCount,
                                           AVLinearPCMBitDepthKey: float ? 32 : 16, AVLinearPCMIsFloatKey: float, AVLinearPCMIsBigEndianKey: false,
                                           AVLinearPCMIsNonInterleaved: !format.isInterleaved]
            let mix = AVAssetReaderAudioMixOutput(audioTracks: tracks, audioSettings: settings)
            guard reader.canAdd(mix) else { throw unreadable(url, "can’t be decoded") }
            reader.add(mix)
            guard reader.startReading() else { throw reader.error ?? unreadable(url, "can’t be decoded") }
            let file = try AVAudioFile(forWriting: output, settings: format.settings, commonFormat: format.commonFormat, interleaved: format.isInterleaved)
            while let sample = mix.copyNextSampleBuffer() {
                try Task.checkCancellation()
                let frames = CMSampleBufferGetNumSamples(sample)
                guard frames > 0, let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(frames)) else { continue }
                // The buffer list's byte size follows frameLength, so set it before copying in.
                buffer.frameLength = AVAudioFrameCount(frames)
                let status = CMSampleBufferCopyPCMDataIntoAudioBufferList(sample, at: 0, frameCount: Int32(frames), into: buffer.mutableAudioBufferList)
                guard status == noErr else { throw NSError(domain: NSOSStatusErrorDomain, code: Int(status)) }
                try file.write(from: buffer)
                progress(Double(file.length) / format.sampleRate)
            }
            if reader.status == .failed { throw reader.error ?? unreadable(url, "stopped partway") }
            guard file.length > 0 else { throw unreadable(url, "has no sound") }
        }
        try await withTaskCancellationHandler { try await task.value } onCancel: { task.cancel() }
    }

    /// Transcribes the decoded file. `onResult` gets each result (final or not) with where it ends, for progress.
    @MainActor static func transcribe(_ file: URL, locale: Locale, onResult: @escaping @MainActor (_ text: String, _ start: Double, _ end: Double, _ isFinal: Bool) -> Void) async throws {
        let transcriber = MeetingLane.transcriber(locale)
        let audio = try AVAudioFile(forReading: file)
        let analyzer = SpeechAnalyzer(modules: [transcriber])
        let results = Task {
            for try await result in transcriber.results {
                let text = String(result.text.characters).trimmingCharacters(in: .whitespacesAndNewlines)
                onResult(text, result.range.start.seconds, CMTimeRangeGetEnd(result.range).seconds, result.isFinal)
            }
        }
        try await withTaskCancellationHandler {
            do {
                if let end = try await analyzer.analyzeSequence(from: audio) { try await analyzer.finalizeAndFinish(through: end) }
                else { await analyzer.cancelAndFinishNow() }
                try await results.value
            } catch { results.cancel(); throw error }
        } onCancel: {
            results.cancel()
            Task { await analyzer.cancelAndFinishNow() }
        }
    }

    /// A 16 kHz mono AAC copy of the decoded file (about 14 MB an hour), for recordings too large to attach as they are.
    static func compactCopy(of pcm: URL, to output: URL) async throws {
        let task = Task.detached(priority: .utility) {
            let input = try AVAudioFile(forReading: pcm)
            let format = input.processingFormat
            let file = try AVAudioFile(forWriting: output, settings: [AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: format.sampleRate,
                                                                      AVNumberOfChannelsKey: format.channelCount, AVEncoderBitRateKey: 32_000],
                                       commonFormat: format.commonFormat, interleaved: format.isInterleaved)
            guard let buffer = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: AVAudioFrameCount(format.sampleRate * 4)) else { return }
            while input.framePosition < input.length {
                try Task.checkCancellation()
                try input.read(into: buffer)
                guard buffer.frameLength > 0 else { break }
                try file.write(from: buffer)
            }
        }
        try await withTaskCancellationHandler { try await task.value } onCancel: { task.cancel() }
    }

    private static func unreadable(_ url: URL, _ reason: String) -> NSError {
        Notetaker.failure("“\(url.lastPathComponent)” \(reason). Try an audio or video file such as .m4a, .mp3, .wav or .mp4.")
    }
}
