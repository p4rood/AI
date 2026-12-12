import Combine
import AVFoundation
import Foundation
import Speech

/// جلسة تناوب واضحة: استماع Apple Speech، ثم بحث محلي، ثم نطق Apple.
/// ليست مكالمة فورية، ولا تسمع أثناء النطق.
@MainActor
final class VoiceController: NSObject, ObservableObject, AVSpeechSynthesizerDelegate {
    @Published private(set) var isListening = false
    @Published private(set) var isSpeaking = false
    @Published private(set) var transcript = ""
    @Published var errorMessage: String?
    var onTranscript: ((String) -> Void)?

    private let synthesizer = AVSpeechSynthesizer()
    private let audioEngine = AVAudioEngine()
    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "ar-SA"))
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var delivered = false

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    func startListening() async {
        guard !isListening else { return }
        stopSpeaking()
        errorMessage = nil
        transcript = ""
        delivered = false

        let speechStatus = await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0) }
        }
        guard speechStatus == .authorized else {
            errorMessage = "لم يُسمح بالتعرف على الكلام. فعّل قدرة Speech Recognition في Swift Playgrounds واسمح بها في الإعدادات."
            return
        }
        let microphone = await AVAudioApplication.requestRecordPermission()
        guard microphone else {
            errorMessage = "لم يُسمح بالميكروفون. فعّل قدرة Microphone في Swift Playgrounds واسمح بها في الإعدادات."
            return
        }
        guard let recognizer, recognizer.isAvailable else {
            errorMessage = "التعرف العربي على الكلام غير متاح على هذا الجهاز الآن."
            return
        }
        guard recognizer.supportsOnDeviceRecognition else {
            errorMessage = "النموذج العربي داخل الجهاز غير متاح، فلن أرسل صوتك إلى شبكة. فعّل الإملاء العربي من إعدادات لوحة المفاتيح ثم جرّب."
            return
        }

        do {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.record, mode: .measurement, options: .duckOthers)
            try session.setActive(true, options: .notifyOthersOnDeactivation)

            let request = SFSpeechAudioBufferRecognitionRequest()
            request.shouldReportPartialResults = true
            request.requiresOnDeviceRecognition = true
            self.request = request

            let input = audioEngine.inputNode
            let format = input.outputFormat(forBus: 0)
            guard format.sampleRate > 0, format.channelCount > 0 else {
                errorMessage = "لا ميكروفون متاح الآن."
                return
            }
            input.removeTap(onBus: 0)
            input.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak request] buffer, _ in
                request?.append(buffer)
            }
            audioEngine.prepare()
            try audioEngine.start()
            isListening = true

            task = recognizer.recognitionTask(with: request) { [weak self] result, error in
                Task { @MainActor in
                    guard let self else { return }
                    if let result {
                        self.transcript = result.bestTranscription.formattedString
                        if result.isFinal { self.finishListening(deliver: true) }
                    } else if let error, self.isListening {
                        self.errorMessage = "تعذّر التعرف على الكلام: \(error.localizedDescription)"
                        self.finishListening(deliver: false)
                    }
                }
            }
        } catch {
            errorMessage = "تعذّر بدء الميكروفون: \(error.localizedDescription)"
            finishListening(deliver: false)
        }
    }

    func stopListening() {
        guard isListening else { return }
        request?.endAudio()
        // إن لم تصل نتيجة أخيرة سريعاً، نسلّم ما سُمع بدل تعليق الواجهة.
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(1))
            if isListening { finishListening(deliver: true) }
        }
    }

    private func finishListening(deliver: Bool) {
        if audioEngine.isRunning { audioEngine.stop() }
        audioEngine.inputNode.removeTap(onBus: 0)
        request = nil
        task?.cancel()
        task = nil
        isListening = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        let text = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        if deliver, !delivered, !text.isEmpty {
            delivered = true
            onTranscript?(text)
        }
    }

    func speak(_ text: String) {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        if isListening { finishListening(deliver: false) }
        synthesizer.stopSpeaking(at: .immediate)
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio)
        try? AVAudioSession.sharedInstance().setActive(true)
        let utterance = AVSpeechUtterance(string: clean)
        utterance.voice = AVSpeechSynthesisVoice.speechVoices()
            .filter { $0.language.hasPrefix("ar") }
            .max { $0.quality.rawValue < $1.quality.rawValue }
            ?? AVSpeechSynthesisVoice(language: "ar-SA")
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate
        isSpeaking = true
        synthesizer.speak(utterance)
    }

    func stopSpeaking() {
        synthesizer.stopSpeaking(at: .immediate)
        isSpeaking = false
    }

    nonisolated func speechSynthesizer(
        _ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance
    ) {
        Task { @MainActor in self.isSpeaking = false }
    }

    nonisolated func speechSynthesizer(
        _ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance
    ) {
        Task { @MainActor in self.isSpeaking = false }
    }
}
