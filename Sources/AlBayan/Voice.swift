import Combine
import AVFoundation
import Foundation
import Speech

enum VoiceState: Equatable {
    case idle
    case listening
    case thinking
    case speaking
}

/// مكالمة حية بأدوار متعاقبة بلا لمس: استماع Apple Speech داخل الجهاز،
/// كشف انتهاء الكلام بثبات النص، معالجة في عقل الكتب، نطق Apple،
/// ثم عودة تلقائية للاستماع. الميكروفون مغلق أثناء النطق عمداً حتى لا
/// يسمع الجهاز صوته ويقاطع نفسه؛ المقاطعة أثناء كلامه بزر.
@MainActor
final class VoiceController: NSObject, ObservableObject, AVSpeechSynthesizerDelegate {
    @Published private(set) var state = VoiceState.idle
    @Published private(set) var isLiveCall = false
    @Published private(set) var transcript = ""
    /// نص ما ينطقه شيخ الآن، ليظهر في مكان المكالمة فلا صمت غامض.
    @Published private(set) var spokenText = ""
    @Published var errorMessage: String?

    /// يجب أن تنتهي المعالجة بعد انتهاء أي نطق تطلبه، حتى تكون عودة
    /// المكالمة للاستماع إشارة موثوقة لا تخميناً بزمن.
    var onTranscript: (@MainActor (String) async -> Void)?

    var isListening: Bool { state == .listening }
    var isSpeaking: Bool { state == .speaking }
    var statusText: String {
        switch state {
        case .idle: return isLiveCall ? "أجهّز المكالمة…" : "الصوت متوقف"
        case .listening: return "أستمع إليك يا شيخ…"
        case .thinking: return "أفكر وأعمل على طلبك…"
        case .speaking: return "أتكلم…"
        }
    }

    private let synthesizer = AVSpeechSynthesizer()
    private let audioEngine = AVAudioEngine()
    private let recognizer = SFSpeechRecognizer(locale: Locale(identifier: "ar-SA"))

    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var recognitionTask: SFSpeechRecognitionTask?
    private var listeningContinuation: CheckedContinuation<String?, Never>?
    private var speechContinuation: CheckedContinuation<Void, Never>?
    private var activeUtterance: AVSpeechUtterance?
    private var silenceTask: Task<Void, Never>?
    private var callTask: Task<Void, Never>?
    private var turnID = 0
    private var recognitionFailure: String?
    private var liveTurnInProgress = false

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    // MARK: المكالمة الحية

    func startLiveCall() {
        guard !isLiveCall, callTask == nil else { return }
        stopSpeaking()
        errorMessage = nil
        isLiveCall = true
        callTask = Task { await self.runLiveCall() }
    }

    func endLiveCall() {
        guard isLiveCall else { return }
        isLiveCall = false
        silenceTask?.cancel()
        silenceTask = nil
        if isListening { finishListeningTurn(nil) }
        stopSpeaking()
        if !liveTurnInProgress { state = .idle }
        // إن كان البحث جارياً فلا يمكن إلغاء مسحه من هنا، لكن نتيجته
        // لن تُنطق ولن يعود الاستماع؛ الحلقة تنظف الجلسة عند خروجها.
    }

    private func runLiveCall() async {
        defer {
            isLiveCall = false
            liveTurnInProgress = false
            state = .idle
            callTask = nil
            try? AVAudioSession.sharedInstance()
                .setActive(false, options: .notifyOthersOnDeactivation)
        }
        guard await prepareRecognition() else { return }
        do {
            try configureCallSession()
        } catch {
            errorMessage = "تعذّر بدء جلسة المكالمة: \(error.localizedDescription)"
            return
        }

        guard isLiveCall else { return }
        // تحية منطوقة بعد نجاح الأذونات والجلسة، ثم الاستماع.
        // الميكروفون لم يبدأ بعد، فلا يسمع الجهاز تحيته.
        await speakAndWait("السلام عليكم يا شيخ، أنا أسمعك، تفضل")

        var emptyFailures = 0
        while isLiveCall {
            guard let text = await listenForUtterance() else {
                guard isLiveCall else { break }
                emptyFailures += 1
                if emptyFailures >= 3 {
                    errorMessage = recognitionFailure
                        ?? "تعذّر التعرف على الكلام ثلاث مرات، فأنهيت المكالمة."
                    break
                }
                // صمت طويل أو خطأ تعرف عابر لا ينهي المكالمة فوراً.
                try? await Task.sleep(for: .milliseconds(600))
                continue
            }
            emptyFailures = 0
            guard isLiveCall else { break }
            state = .thinking
            liveTurnInProgress = true
            await onTranscript?(text)
            liveTurnInProgress = false
            // الأوامر التي لا تنطق تصل إلى هنا أيضاً، فلا تعلق المكالمة.
        }
    }

    // MARK: دور استماع واحد

    func startListening() {
        guard !isLiveCall, callTask == nil, state != .listening, state != .thinking else { return }
        stopSpeaking()
        errorMessage = nil
        callTask = Task {
            defer {
                self.state = .idle
                self.callTask = nil
                try? AVAudioSession.sharedInstance()
                    .setActive(false, options: .notifyOthersOnDeactivation)
            }
            guard await self.prepareRecognition() else { return }
            do { try self.configureCallSession() } catch {
                self.errorMessage = "تعذّر بدء الميكروفون: \(error.localizedDescription)"
                return
            }
            if let text = await self.listenForUtterance() {
                self.state = .thinking
                await self.onTranscript?(text)
            } else if let failure = self.recognitionFailure {
                self.errorMessage = failure
            }
        }
    }

    func stopListening() {
        guard isListening else { return }
        let text = transcript.trimmingCharacters(in: .whitespacesAndNewlines)
        finishListeningTurn(text.isEmpty ? nil : text)
    }

    private func prepareRecognition() async -> Bool {
        let speechStatus = await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { continuation.resume(returning: $0) }
        }
        guard speechStatus == .authorized else {
            errorMessage = "لم يُسمح بالتعرف على الكلام. فعّل قدرة Speech Recognition في Swift Playgrounds واسمح بها في الإعدادات."
            return false
        }
        guard await AVAudioApplication.requestRecordPermission() else {
            errorMessage = "لم يُسمح بالميكروفون. فعّل قدرة Microphone في Swift Playgrounds واسمح بها في الإعدادات."
            return false
        }
        guard let recognizer, recognizer.isAvailable else {
            errorMessage = "التعرف العربي على الكلام غير متاح على هذا الجهاز الآن."
            return false
        }
        guard recognizer.supportsOnDeviceRecognition else {
            errorMessage = "النموذج العربي داخل الجهاز غير متاح، فلن أرسل صوتك إلى شبكة. فعّل الإملاء العربي من إعدادات لوحة المفاتيح ثم جرّب."
            return false
        }
        return true
    }

    private func configureCallSession() throws {
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playAndRecord, mode: .voiceChat,
                                options: [.defaultToSpeaker])
        try session.setActive(true, options: .notifyOthersOnDeactivation)
    }

    private func listenForUtterance() async -> String? {
        transcript = ""
        spokenText = ""
        recognitionFailure = nil
        turnID += 1
        let turn = turnID
        guard let recognizer else {
            recognitionFailure = "التعرف العربي على الكلام غير متاح."
            return nil
        }
        return await withCheckedContinuation { continuation in
            listeningContinuation = continuation
            do {
                let request = SFSpeechAudioBufferRecognitionRequest()
                request.shouldReportPartialResults = true
                request.requiresOnDeviceRecognition = true
                self.request = request

                let input = audioEngine.inputNode
                let format = input.outputFormat(forBus: 0)
                guard format.sampleRate > 0, format.channelCount > 0 else {
                    recognitionFailure = "لا ميكروفون متاح الآن."
                    finishListeningTurn(nil, turn: turn)
                    return
                }
                input.removeTap(onBus: 0)
                input.installTap(onBus: 0, bufferSize: 1024, format: format) { [weak request] buffer, _ in
                    request?.append(buffer)
                }
                audioEngine.prepare()
                try audioEngine.start()
                state = .listening

                recognitionTask = recognizer.recognitionTask(with: request) { [weak self] result, error in
                    let text = result?.bestTranscription.formattedString
                    let isFinal = result?.isFinal ?? false
                    let failure = error?.localizedDescription
                    Task { @MainActor in
                        guard let self, self.turnID == turn,
                              self.listeningContinuation != nil else { return }
                        if let text {
                            if text != self.transcript {
                                self.transcript = text
                                self.scheduleSilenceFinish(turn: turn)
                            }
                            if isFinal {
                                let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
                                self.finishListeningTurn(clean.isEmpty ? nil : clean, turn: turn)
                            }
                        } else if let failure {
                            let clean = self.transcript
                                .trimmingCharacters(in: .whitespacesAndNewlines)
                            if clean.isEmpty {
                                self.recognitionFailure = "تعذّر التعرف على الكلام: \(failure)"
                            }
                            self.finishListeningTurn(clean.isEmpty ? nil : clean, turn: turn)
                        }
                    }
                }
            } catch {
                recognitionFailure = "تعذّر بدء الميكروفون: \(error.localizedDescription)"
                finishListeningTurn(nil, turn: turn)
            }
        }
    }

    private func scheduleSilenceFinish(turn: Int) {
        silenceTask?.cancel()
        guard !transcript.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return }
        silenceTask = Task {
            try? await Task.sleep(for: .seconds(1.2))
            guard !Task.isCancelled, self.turnID == turn,
                  self.listeningContinuation != nil else { return }
            let text = self.transcript.trimmingCharacters(in: .whitespacesAndNewlines)
            self.finishListeningTurn(text.isEmpty ? nil : text, turn: turn)
        }
    }

    private func finishListeningTurn(_ text: String?, turn: Int? = nil) {
        if let turn, turn != turnID { return }
        guard let continuation = listeningContinuation else { return }
        listeningContinuation = nil
        silenceTask?.cancel()
        silenceTask = nil
        if audioEngine.isRunning { audioEngine.stop() }
        audioEngine.inputNode.removeTap(onBus: 0)
        request?.endAudio()
        request = nil
        recognitionTask?.cancel()
        recognitionTask = nil
        state = text == nil ? .idle : .thinking
        continuation.resume(returning: text)
    }

    // MARK: النطق

    func speak(_ text: String) {
        // لا يزاحم زر قراءة مقطع مكالمةً تستمع الآن.
        guard !isLiveCall || liveTurnInProgress else { return }
        Task { await self.speakAndWait(text) }
    }

    func speakAndWait(_ text: String) async {
        let clean = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty else { return }
        if liveTurnInProgress, !isLiveCall { return }
        if isListening { finishListeningTurn(nil) }
        stopSpeaking()
        if isLiveCall {
            try? configureCallSession()
        } else {
            try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .spokenAudio)
            try? AVAudioSession.sharedInstance().setActive(true)
        }
        let utterance = AVSpeechUtterance(string: clean)
        utterance.voice = AVSpeechSynthesisVoice.speechVoices()
            .filter { $0.language.hasPrefix("ar") }
            .max { $0.quality.rawValue < $1.quality.rawValue }
            ?? AVSpeechSynthesisVoice(language: "ar-SA")
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate
        spokenText = clean
        state = .speaking
        await withCheckedContinuation { continuation in
            speechContinuation = continuation
            activeUtterance = utterance
            // speak في iOS لا ترجع قيمة؛ الانتهاء والإلغاء يصلان عبر
            // delegate، وزر المقاطعة ينهي الاستمرارية أيضاً.
            synthesizer.speak(utterance)
        }
    }

    /// زر المقاطعة: يقطع النطق، فتنتهي المعالجة وتعيد الحلقة الاستماع
    /// فوراً إن كانت المكالمة حية.
    func stopSpeaking() {
        synthesizer.stopSpeaking(at: .immediate)
        finishSpeech()
    }

    private func finishSpeech() {
        activeUtterance = nil
        if state == .speaking { state = liveTurnInProgress ? .thinking : .idle }
        let continuation = speechContinuation
        speechContinuation = nil
        continuation?.resume()
    }

    nonisolated func speechSynthesizer(
        _ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance
    ) {
        let finished = ObjectIdentifier(utterance)
        Task { @MainActor in
            if let active = self.activeUtterance, ObjectIdentifier(active) == finished {
                self.finishSpeech()
            }
        }
    }

    nonisolated func speechSynthesizer(
        _ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance
    ) {
        let cancelled = ObjectIdentifier(utterance)
        Task { @MainActor in
            if let active = self.activeUtterance, ObjectIdentifier(active) == cancelled {
                self.finishSpeech()
            }
        }
    }
}
