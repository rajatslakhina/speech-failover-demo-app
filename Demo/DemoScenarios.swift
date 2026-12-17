import SpeechFailover
import SpeechFailoverUI

/// The app owns the scenarios: the scripted sentence, the engine line-up, the device conditions
/// and the failover policy. The engines are `ScriptedEngine`s, so every run is reproducible; a
/// real app would list adapters for its actual recognisers in the same priority order.
enum DemoScenarios {
    static let framesPerSecond: Int64 = 16_000

    static let sentence = "Dictation keeps going while one speech engine hands the sentence over to the next one in line"
        .split(separator: " ").map(String.init)

    /// Each word is 0.35 s of speech followed by 0.1 s of silence, starting 0.3 s in.
    static let words: [RecognizedWord] = sentence.enumerated().map { index, text in
        let start = seconds(0.3) + Int64(index) * seconds(0.45)
        return RecognizedWord(range: start..<(start + seconds(0.35)), text: text)
    }

    static let audioFrames = seconds(0.3) + Int64(sentence.count) * seconds(0.45) + seconds(0.5)

    static func seconds(_ value: Double) -> Int64 { Int64((value * Double(framesPerSecond)).rounded()) }

    // Three engines in priority order: a large open model that needs a downloaded asset and runs
    // hot, the system recogniser, and a compact open model.
    static func largeModel(_ faults: [ScriptedEngine.Fault] = []) -> ScriptedEngine {
        ScriptedEngine(
            id: "large-model",
            capabilities: EngineCapabilities(locales: ["en-US"], residentMemoryMB: 1800, requiresInstalledAsset: true, isThermallyHeavy: true),
            words: words, finalizationLag: seconds(1.2), faults: faults)
    }

    static func system(_ faults: [ScriptedEngine.Fault] = [], hearing heard: [RecognizedWord] = words) -> ScriptedEngine {
        ScriptedEngine(
            id: "system",
            capabilities: EngineCapabilities(locales: ["en-US", "de-DE"], residentMemoryMB: 150, requiresInstalledAsset: false, isThermallyHeavy: false),
            words: heard, finalizationLag: seconds(0.6), faults: faults)
    }

    /// The system recogniser places every word boundary 120 ms earlier than the large model.
    static let wordsHeardEarlier: [RecognizedWord] = words.map {
        RecognizedWord(range: ($0.range.lowerBound - seconds(0.12))..<($0.range.upperBound - seconds(0.12)), text: $0.text)
    }

    /// The system recogniser hears "going while" as one word.
    static let wordsWithAMerge: [RecognizedWord] = {
        guard words.count > 3 else { return words }
        var merged = words
        let joined = RecognizedWord(range: words[2].range.lowerBound..<words[3].range.upperBound, text: "\(words[2].text) \(words[3].text)")
        merged.replaceSubrange(2...3, with: [joined])
        return merged
    }()

    static func compactModel(_ faults: [ScriptedEngine.Fault] = []) -> ScriptedEngine {
        ScriptedEngine(
            id: "compact-model",
            capabilities: EngineCapabilities(locales: ["en-US"], residentMemoryMB: 400, requiresInstalledAsset: true, isThermallyHeavy: false),
            words: words, finalizationLag: seconds(0.8), faults: faults)
    }

    static let coolDevice = DeviceConditions(availableMemoryMB: 3000, thermal: .nominal, installedAssets: ["large-model", "compact-model"])
    static let hotDevice = DeviceConditions(availableMemoryMB: 3000, thermal: .serious, installedAssets: ["large-model", "compact-model"])

    static func policy(maxFailovers: Int = 3, timeout: Duration = .seconds(2), replaySeconds: Double = 10) -> FailoverPolicy {
        FailoverPolicy(maxFailovers: maxFailovers, failuresPerEngine: 1, callTimeout: timeout, replayBufferFrames: seconds(replaySeconds))
    }

    static func scenario(_ id: String, _ title: String, _ summary: String, conditions: DeviceConditions = coolDevice, policy: FailoverPolicy = policy(), engines: @escaping @Sendable () -> [any TranscriptionEngine]) -> PlaygroundScenario {
        PlaygroundScenario(
            id: id, title: title, summary: summary, engines: engines, conditions: conditions, policy: policy,
            locale: "en-US", audioFrames: audioFrames, chunkFrames: seconds(0.1), framesPerSecond: framesPerSecond,
            pacing: .milliseconds(60))
    }

    static let all: [PlaygroundScenario] = [
        scenario("crash", "Crash",
                 "The large model crashes 3 s in. The system recogniser takes over and re-hears the audio the large model had not finalized, plus 0.5 s of pre-roll for context. The word it hears twice is dropped, so nothing is written twice and nothing is lost.") {
            [largeModel([.throwsOnFeed(atFrame: seconds(3))]), system(), compactModel()]
        },
        scenario("disagree", "Boundaries differ",
                 "The large model crashes 3 s in. The system recogniser places every word 120 ms earlier, so the first word it finalizes, \"while\", starts 20 ms inside \"going\", which the large model already transcribed. That overlap is within the 50 ms seam tolerance, so \"while\" is a new word: kept, its start clamped to the end of \"going\".") {
            [largeModel([.throwsOnFeed(atFrame: seconds(3))]), system(hearing: wordsHeardEarlier), compactModel()]
        },
        scenario("merged", "Merged words",
                 "The large model crashes 3 s in. The system recogniser hears \"going while\" as one word. It overlaps \"going\", already transcribed, so it is a repeat and is dropped; the part that ran past the watermark (\"while\", 0.35 s) is declared lost instead of silently disappearing.") {
            [largeModel([.throwsOnFeed(atFrame: seconds(3))]), system(hearing: wordsWithAMerge), compactModel()]
        },
        scenario("hang", "Hang, small buffer",
                 "The large model hangs 3 s in and is timed out after 0.5 s. The replay buffer holds only 0.6 s, less than the model's 1.2 s finalization lag, so part of the unfinalized audio is gone. That part is declared lost, not skipped silently.",
                 policy: policy(timeout: .milliseconds(500), replaySeconds: 0.6)) {
            [largeModel([.hangsOnFeed(atFrame: seconds(3))]), system(), compactModel()]
        },
        scenario("thermal", "Hot device",
                 "The device is under thermal pressure, so the router skips the heavy large model and starts the system recogniser. That crashes 4 s in and the compact model takes over.",
                 conditions: hotDevice) {
            [largeModel(), system([.throwsOnFeed(atFrame: seconds(4))]), compactModel()]
        },
        scenario("budget", "Budget used up",
                 "Only one failover is allowed. The large model crashes at 2 s, the system recogniser at 4.5 s, and the session stops instead of cycling through broken engines. Everything the system recogniser had not finalized is declared lost.",
                 policy: policy(maxFailovers: 1)) {
            [largeModel([.throwsOnFeed(atFrame: seconds(2))]), system([.throwsOnFeed(atFrame: seconds(4.5))]), compactModel()]
        },
        scenario("steady", "Healthy",
                 "No faults: the large model hears and finalizes the whole sentence.") {
            [largeModel(), system(), compactModel()]
        },
    ]
}
