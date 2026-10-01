// Replays a Diagnostics recording through Apple's recognizer with a chosen setup, for evals and experiments.
// Usage: scripts/replay.sh <session-dir-or-audio.caf> [--locales en-US,hi-IN] [--no-detector] [--vocab Kubernetes,Priya]
import AVFoundation
import Foundation
import Speech

@main struct Replay {
    static func main() async {
        var args = Array(CommandLine.arguments.dropFirst())
        guard let input = args.first else { print("usage: replay <session-dir|audio.caf> [--locales en-US,hi-IN] [--no-detector]"); exit(2) }
        args.removeFirst()
        var locales = ["en-US"]
        var detect = true
        var vocabulary: [String] = []
        var dictation = false
        while let flag = args.first {
            args.removeFirst()
            switch flag {
            case "--locales": locales = (args.isEmpty ? "" : args.removeFirst()).split(separator: ",").map(String.init)
            case "--no-detector": detect = false
            case "--dictation": dictation = true
            case "--vocab": vocabulary = (args.isEmpty ? "" : args.removeFirst()).split(separator: ",").map(String.init)
            default: print("unknown option \(flag)"); exit(2)
            }
        }
        var url = URL(fileURLWithPath: input)
        if url.hasDirectoryPath || url.pathExtension.isEmpty { url.appendPathComponent("audio.caf") }
        do {
            var transcribers: [(String, SpeechTranscriber)] = []
            for id in locales {
                guard let locale = await SpeechTranscriber.supportedLocale(equivalentTo: Locale(identifier: id)) else { print("unsupported locale \(id)"); exit(1) }
                transcribers.append((locale.identifier(.bcp47), SpeechTranscriber(locale: locale, transcriptionOptions: [], reportingOptions: [], attributeOptions: [.transcriptionConfidence])))
            }
            var modules: [any SpeechModule] = dictation ? [] : transcribers.map(\.1)
            // DictationTranscriber: the system-dictation model, which documents support for vocabulary hints.
            var dictators: [(String, DictationTranscriber)] = []
            if dictation {
                for id in locales {
                    guard let locale = await DictationTranscriber.supportedLocale(equivalentTo: Locale(identifier: id)) else { print("dictation unsupported for \(id)"); exit(1) }
                    let preset = DictationTranscriber.Preset.progressiveLongDictation
                    dictators.append((locale.identifier(.bcp47), DictationTranscriber(locale: locale, contentHints: preset.contentHints, transcriptionOptions: preset.transcriptionOptions,
                                                                                      reportingOptions: preset.reportingOptions, attributeOptions: preset.attributeOptions.union([.transcriptionConfidence]))))
                }
                modules = dictators.map(\.1)
            }
            if detect { modules.insert(SpeechDetector(detectionOptions: .init(sensitivityLevel: .medium), reportResults: false), at: 0) }
            if let request = try await AssetInventory.assetInstallationRequest(supporting: modules) {
                print("Downloading speech assets for \(locales.joined(separator: ", "))…")
                try await request.downloadAndInstall()
            }
            let file = try AVAudioFile(forReading: url)
            let analyzer = SpeechAnalyzer(modules: modules)
            if !vocabulary.isEmpty {
                let context = AnalysisContext()
                context.contextualStrings[.general] = vocabulary
                try await analyzer.setContext(context)
            }
            let dictationReaders = dictators.map { _, transcriber in
                Task { () -> [(String, Double)] in
                    var sentences: [(String, Double)] = []
                    for try await result in transcriber.results where result.isFinal {
                        sentences.append((String(result.text.characters), confidence(result.text)))
                    }
                    return sentences
                }
            }
            let readers = dictation ? dictationReaders : transcribers.map { id, transcriber in
                Task { () -> [(String, Double)] in
                    var sentences: [(String, Double)] = []
                    for try await result in transcriber.results where result.isFinal {
                        sentences.append((String(result.text.characters), confidence(result.text)))
                    }
                    return sentences
                }
            }
            try await analyzer.start(inputAudioFile: file, finishAfterFile: true)
            print("\(url.path) · \(String(format: "%.1f", Double(file.length) / file.fileFormat.sampleRate))s · detector \(detect ? "on" : "off") · \(dictation ? "DictationTranscriber" : "SpeechTranscriber")" + (vocabulary.isEmpty ? "" : " · vocabulary \(vocabulary.joined(separator: ", "))"))
            for ((id, _), reader) in zip(dictation ? dictators.map { ($0.0, 0) } : transcribers.map { ($0.0, 0) }, readers) {
                let sentences = try await reader.value
                let mean = sentences.isEmpty ? 0 : sentences.map(\.1).reduce(0, +) / Double(sentences.count)
                print("\n[\(id)] mean confidence \(String(format: "%.2f", mean))")
                for (text, score) in sentences { print(String(format: "  %.2f  ", score) + text) }
            }
        } catch {
            print("error: \(error.localizedDescription)"); exit(1)
        }
    }
    /// Character-weighted mean of the per-run recognizer confidence.
    static func confidence(_ text: AttributedString) -> Double {
        var total = 0.0, weight = 0.0
        for run in text.runs {
            guard let value = run.transcriptionConfidence else { continue }
            let length = Double(text[run.range].characters.count)
            total += value * length; weight += length
        }
        return weight > 0 ? total / weight : 0
    }
}
