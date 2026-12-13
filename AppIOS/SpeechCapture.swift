import AVFoundation
import Observation
import Speech

/// Dictation for the capture bar: speaks a task into the field, on the device where it can. Stops by itself after a
/// short pause; the user still adds the task, so a misheard word can be fixed first.
@Observable @MainActor
final class SpeechCapture {
    enum State: Equatable {
        case idle, listening
        case denied
    }

    private(set) var state: State = .idle
    /// What was heard so far.
    private(set) var transcript = ""

    @ObservationIgnored private let engine = AVAudioEngine()
    @ObservationIgnored private var request: SFSpeechAudioBufferRecognitionRequest?
    @ObservationIgnored private var recognition: SFSpeechRecognitionTask?
    @ObservationIgnored private var silence: Task<Void, Never>?

    func toggle() async {
        if state == .listening { return stop() }
        guard await authorize(), let recognizer = SFSpeechRecognizer(locale: Self.spokenLocale), recognizer.isAvailable
        else {
            state = .denied
            return
        }
        do {
            try start(with: recognizer)
        } catch {
            stop()
        }
    }

    /// The language the user speaks: the device's first language, not the app's (which falls back to English for a
    /// language the app is not translated into).
    private static var spokenLocale: Locale {
        Locale(identifier: Locale.preferredLanguages.first ?? Locale.current.identifier)
    }

    func reset() {
        if state == .denied { state = .idle }
    }

    func stop() {
        silence?.cancel()
        engine.stop()
        engine.inputNode.removeTap(onBus: 0)
        request?.endAudio()
        recognition?.cancel()
        request = nil
        recognition = nil
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        if state == .listening { state = .idle }
    }

    private func authorize() async -> Bool {
        let speech = await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0 == .authorized) }
        }
        guard speech else { return false }
        return await AVAudioApplication.requestRecordPermission()
    }

    private func start(with recognizer: SFSpeechRecognizer) throws {
        transcript = ""
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.record, mode: .measurement, options: .duckOthers)
        try session.setActive(true, options: .notifyOthersOnDeactivation)
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.shouldReportPartialResults = true
        request.requiresOnDeviceRecognition = recognizer.supportsOnDeviceRecognition
        request.addsPunctuation = false
        self.request = request
        try Self.feed(engine.inputNode, into: request)
        engine.prepare()
        try engine.start()
        state = .listening
        recognition = Self.recognize(request, with: recognizer) { [weak self] text, final in
            Task { @MainActor in self?.heard(text, final: final) }
        }
        waitForSilence(seconds: 4)
    }

    /// The tap and the recognizer call back on their own threads, so their closures must not be main-actor ones.
    private nonisolated static func feed(_ input: AVAudioInputNode, into request: SFSpeechAudioBufferRecognitionRequest)
        throws
    {
        // The throwing form is refined for Swift without an overlay yet; the plain one is deprecated.
        let tap: AVAudioNodeTapBlock = { buffer, _ in request.append(buffer) }
        try input.__installTap(
            onBus: 0, bufferSize: 1024, format: input.outputFormat(forBus: 0), error: (), block: tap)
    }

    private nonisolated static func recognize(
        _ request: SFSpeechAudioBufferRecognitionRequest, with recognizer: SFSpeechRecognizer,
        heard: @escaping @Sendable (String?, Bool) -> Void
    ) -> SFSpeechRecognitionTask {
        recognizer.recognitionTask(with: request) { result, error in
            heard(result?.bestTranscription.formattedString, result?.isFinal == true || error != nil)
        }
    }

    private func heard(_ text: String?, final: Bool) {
        guard state == .listening else { return }
        if let text { transcript = text }
        if final { stop() } else { waitForSilence(seconds: 1.5) }
    }

    /// Stops after a pause in speech (longer before the first word).
    private func waitForSilence(seconds: Double) {
        silence?.cancel()
        silence = Task { [weak self] in
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            self?.stop()
        }
    }
}
