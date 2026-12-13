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
        // حارس إخراج قبل النطق: لا سب ولا لعن ولا طعن ولا سخرية
        // من الصحابة رضي الله عنهم وأمهات المؤمنين والأنبياء
        // عليهم السلام ورموز الدين بصوت شيخ أبداً، ولا تكرار
        // لألفاظ سب معادية. الاقتباس الموثوق المعروض حرفي؛
        // الحارس على ما يُنطق وحده.
        let clean = SheikhDoctrineGuard.sanitizeSpeech(text)
            .trimmingCharacters(in: .whitespacesAndNewlines)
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
        // طبقة نطق منفصلة: المعروض يبقى حرفياً في spokenText،
        // والمشكول والموسع يذهب إلى الصوت وحده.
        let utterance = AVSpeechUtterance(string: SheikhPronunciation.prepare(clean))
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

/// قاموس نطق وحروف لصوت آبل: يحوّل نسخة للنطق فقط، ولا يمس النص
/// المعروض حرفياً ولا اقتباسات الكتب. صوت الجهاز ليس قارئاً؛ التشكيل
/// هنا يقلل أخطاء الأسماء والرموز والأرقام ولا يجعل النطق تلاوة معتمدة.
enum SheikhPronunciation {
    static func prepare(_ raw: String) -> String {
        var text = raw
        // رموز مركبة لا ينطقها الصوت كما ينبغي.
        let symbols: [(String, String)] = [
            ("﷽", "بِسْمِ اللهِ الرَّحْمٰنِ الرَّحِيمِ"),
            ("ﷺ", "صَلَّى اللهُ عَلَيْهِ وَسَلَّمَ"),
            ("ﷻ", "جَلَّ جَلَالُهُ"),
            ("ﷲ", "الله"),
            ("﴿", "، "), ("﴾", "، "),
            ("۞", "، "), ("۩", "، "), ("۝", "، "),
            ("ـ", ""), // تطويل
            ("چ", "ج"), ("گ", "ك"), ("پ", "ب"), ("ڤ", "ف"),
            ("ۀ", "ه"), ("ؤ", "ؤ"),
        ]
        for (from, to) in symbols {
            text = text.replacingOccurrences(of: from, with: to)
        }
        // رسم عثماني: علامات وقف وسجدة وألف فوقية ووصل لا يقرأها
        // الصوت كما ينبغي، تُحوَّل في نسخة النطق وحدها.
        text = uthmaniForSpeech(text)
        // روابط وعلامات تنسيق لا تُنطق.
        text = replace(text, pattern: #"https?://\S+"#, with: "رابط المصدر")
        text = replace(text, pattern: #"\[([^\]]+)\]\([^)]*\)"#, with: "$1")
        text = replace(text, pattern: #"[#*`_>]"#, with: " ")
        // مرجع رقمي بين قوسين (سورة:آية) سبقه اسمه وآيته منطوقين،
        // فلا يُقرأ مرتين؛ المعروض يبقى كما هو.
        text = replace(text, pattern: #"\(\s*\d+\s*[:：]\s*\d+\s*\)"#, with: " ")
        // أسماء لاتينية يقولها التطبيق نفسه، بصوت عربي لا تهجئة حروف.
        let latin: [(String, String)] = [
            (#"(?i)(?<![A-Za-z])swift\s+playgrounds(?![A-Za-z])"#, "سويفت بلاي غراوندز"),
            (#"(?i)(?<![A-Za-z])youtube(?![A-Za-z])"#, "يوتيوب"),
            (#"(?i)(?<![A-Za-z])tavily(?![A-Za-z])"#, "تافيلي"),
            (#"(?i)(?<![A-Za-z])openiti(?![A-Za-z])"#, "أوبن آي تي آي"),
            (#"(?i)(?<![A-Za-z])tanzil(?![A-Za-z])"#, "تنزيل"),
            (#"(?i)(?<![A-Za-z])github(?![A-Za-z])"#, "غيت هب"),
            (#"(?i)(?<![A-Za-z])ipad(?![A-Za-z])"#, "آيباد"),
            (#"(?i)(?<![A-Za-z])iphone(?![A-Za-z])"#, "آيفون"),
            (#"(?i)(?<![A-Za-z])swift(?![A-Za-z])"#, "سويفت"),
            (#"(?i)(?<![A-Za-z])pdf(?![A-Za-z])"#, "بي دي إف"),
        ]
        for (pattern, to) in latin {
            text = replace(text, pattern: pattern, with: to)
        }
        // سور بأسماء حروف قبل اختصار الصفحة: «سورة ص 38» و«[ص: 38]»
        // آية لا صفحة، ويس/طه تُنطقان ياسين/طاها لا تهجئة حروف.
        let letterSurahs: [(String, String)] = [
            ("ص", "صاد"), ("ق", "قاف"), ("يس", "ياسين"), ("طه", "طاها"),
        ]
        for (name, spoken) in letterSurahs {
            text = replace(text,
                           pattern: "سورة\\s+\(name)(?![\\p{L}])\\s*[:.]?\\s*(\\d)",
                           with: "سورة \(spoken)، الآية $1")
            text = replace(text,
                           pattern: "سورة\\s+\(name)(?![\\p{L}])",
                           with: "سورة \(spoken)")
        }
        text = replace(text, pattern: #"\[\s*ص\s*[:：]\s*(\d)"#,
                       with: "سورة صاد، الآية $1")
        text = replace(text, pattern: #"\[\s*ق\s*[:：]\s*(\d)"#,
                       with: "سورة قاف، الآية $1")
        // اختصار الحديث «ح 6018» قائماً وحده كما يعرفه فهرس المعرفة.
        text = replace(text, pattern: #"(?<![\p{L}])ح\s*[:.]?\s*(\d)"#,
                       with: "حديث رقم $1")
        // وقت بعد «الساعة» وحده، فلا يُقرأ مرجع آية وقتاً ولا العكس.
        text = replace(text, pattern: #"الساعة\s+(\d{1,2}):00(?!\d)"#,
                       with: "الساعة $1 تماماً")
        text = replace(text, pattern: #"الساعة\s+(\d{1,2}):(\d{2})(?!\d)"#,
                       with: "الساعة $1 و$2 دقيقة")
        // مرجع سورة:آية بلا قوسين وآيته فوق 59 فلا يلتبس بوقت:
        // اسم قبلها يغني عن رقم السورة، وبلا اسم يُقال الرقمان بمعناهما.
        text = replace(text,
                       pattern: #"([\p{Arabic}]{3,})\s+\d{1,3}:([6-9]\d|\d{3})(?!\d)"#,
                       with: "$1، الآية $2")
        text = replace(text,
                       pattern: #"(?<![\d:])(\d{1,3}):([6-9]\d|\d{3})(?!\d)"#,
                       with: "السورة $1، الآية $2")
        // مدى آيات أو صفحات قصير، لا تاريخ ISO بثلاثة أجزاء ولا سنة.
        text = replace(text,
                       pattern: #"(?<![\d-])(\d{1,3})\s*[-–]\s*(\d{1,3})(?!\d)(?!\s*[-–]\s*\d)"#,
                       with: "$1 إلى $2")
        // كسر فرائض ونحوه بمقام منطوق مجرور، لا تاريخ بثلاثة أجزاء.
        let fractionDenominators: [(String, String)] = [
            ("2|٢", "اثنين"), ("3|٣", "ثلاثة"), ("4|٤", "أربعة"),
            ("5|٥", "خمسة"), ("6|٦", "ستة"), ("8|٨", "ثمانية"),
            ("10|١٠", "عشرة"),
        ]
        for (denominator, spoken) in fractionDenominators {
            text = replace(text,
                           pattern: "(?<![\\d/])(\\d)\\s*/\\s*(?:\(denominator))(?![\\d/])",
                           with: "$1 على \(spoken)")
        }
        // اختصارات مواضع الكتب والتواريخ قبل توسيع الأرقام.
        // التطويل حُذف أعلاه، فالهاء وحدها بعد الرقم هي علامة الهجرية.
        text = replace(text, pattern: #"(?<![\p{L}])ص\s*[:.]?\s*(\d)"#, with: "صفحة $1")
        text = replace(text, pattern: #"(?<![\p{L}])ج\s*[:.]?\s*(\d)"#, with: "جزء $1")
        text = replace(text, pattern: #"(\d)\s*ه(?![\p{L}])"#, with: "$1 هجرية")
        text = replace(text, pattern: #"(\d)\s*م(?![\p{L}])"#, with: "$1 ميلادية")
        text = text.replacingOccurrences(of: "%", with: " بالمئة ")
        text = text.replacingOccurrences(of: "٪", with: " بالمئة ")
        // كسر عشري أو رقم إصدار: فاصلة منطوقة لا نقطة صامتة.
        text = replace(text, pattern: #"(\d)[.٫](?=\d)"#, with: "$1 فاصلة ")
        // أرقام عربية مشرقية ومغربية إلى كلمات، فلا يقرأها الصوت حرفاً حرفاً.
        text = expandNumbers(text)
        // عبارات وأسماء مشكولة بحدود كلمة، الأطول أولاً حتى لا
        // تسبقها أجزاؤها ولا تُشكَّل داخل كلمة أخرى (الشركة ليست الشرك).
        for (from, to) in vocalized.sorted(by: { $0.0.count > $1.0.count }) {
            text = vocalize(text, from: from, to: to)
        }
        // وقفات: الفاصلة المنقوطة والنقطتان وقفة قصيرة عند الصوت.
        text = text.replacingOccurrences(of: "؛", with: "،")
        text = text.replacingOccurrences(of: ":", with: "،")
        text = replace(text, pattern: #"\s+"#, with: " ")
        text = replace(text, pattern: #" ،"#, with: "،")
        return text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static let vocalized: [(String, String)] = [
        ("صلى الله عليه وآله وسلم", "صَلَّى اللهُ عَلَيْهِ وَآلِهِ وَسَلَّمَ"),
        ("صلى الله عليه وسلم", "صَلَّى اللهُ عَلَيْهِ وَسَلَّمَ"),
        ("عليه الصلاة والسلام", "عَلَيْهِ الصَّلَاةُ وَالسَّلَامُ"),
        ("رضي الله عنهما", "رَضِيَ اللهُ عَنْهُمَا"),
        ("رضي الله عنهم", "رَضِيَ اللهُ عَنْهُمْ"),
        ("رضي الله عنهن", "رَضِيَ اللهُ عَنْهُنَّ"),
        ("رضي الله عنها", "رَضِيَ اللهُ عَنْهَا"),
        ("رضي الله عنه", "رَضِيَ اللهُ عَنْهُ"),
        ("عليهما السلام", "عَلَيْهِمَا السَّلَامُ"),
        ("عليهم السلام", "عَلَيْهِمُ السَّلَامُ"),
        ("عليها السلام", "عَلَيْهَا السَّلَامُ"),
        ("عليه السلام", "عَلَيْهِ السَّلَامُ"),
        ("سبحانه وتعالى", "سُبْحَانَهُ وَتَعَالَى"),
        ("عز وجل", "عَزَّ وَجَلَّ"),
        ("إن شاء الله", "إِنْ شَاءَ اللهُ"),
        ("ما شاء الله", "مَا شَاءَ اللهُ"),
        ("جزاك الله خيراً", "جَزَاكَ اللهُ خَيْرًا"),
        ("جزاك الله خيرا", "جَزَاكَ اللهُ خَيْرًا"),
        ("بارك الله فيك", "بَارَكَ اللهُ فِيكَ"),
        ("أهل السنة والجماعة", "أَهْلُ السُّنَّةِ وَالْجَمَاعَةِ"),
        ("أمهات المؤمنين", "أُمَّهَاتُ الْمُؤْمِنِينَ"),
        ("السلف الصالح", "السَّلَفُ الصَّالِحُ"),
        ("رحمه الله", "رَحِمَهُ اللهُ"),
        ("حفظه الله", "حَفِظَهُ اللهُ"),
        ("السلام عليكم", "السَّلَامُ عَلَيْكُمْ"),
        ("وعليكم السلام", "وَعَلَيْكُمُ السَّلَامُ"),
        ("ورحمة الله وبركاته", "وَرَحْمَةُ اللهِ وَبَرَكَاتُهُ"),
        ("جامع البيان عن تأويل آي القرآن", "جَامِعُ الْبَيَانِ عَنْ تَأْوِيلِ آيِ الْقُرْآنِ"),
        ("أعلام السنة المنشورة", "أَعْلَامُ السُّنَّةِ الْمَنْشُورَةِ"),
        ("العقيدة الواسطية", "الْعَقِيدَةُ الْوَاسِطِيَّةُ"),
        ("كتاب التوحيد", "كِتَابُ التَّوْحِيدِ"),
        ("فتح الباري", "فَتْحُ الْبَارِي"),
        ("صحيح البخاري", "صَحِيحُ الْبُخَارِيِّ"),
        ("صحيح مسلم", "صَحِيحُ مُسْلِمٍ"),
        ("محمد بن عبد الوهاب", "مُحَمَّدُ بْنُ عَبْدِ الْوَهَّابِ"),
        ("ابن تيمية", "ابْنُ تَيْمِيَّةَ"),
        ("ابن كثير", "ابْنُ كَثِيرٍ"),
        ("ابن حجر", "ابْنُ حَجَرٍ"),
        ("أبو هريرة", "أَبُو هُرَيْرَةَ"),
        ("أبي هريرة", "أَبِي هُرَيْرَةَ"),
        ("أبو بكر", "أَبُو بَكْرٍ"),
        ("عمر بن الخطاب", "عُمَرُ بْنُ الْخَطَّابِ"),
        ("عثمان بن عفان", "عُثْمَانُ بْنُ عَفَّانَ"),
        ("علي بن أبي طالب", "عَلِيُّ بْنُ أَبِي طَالِبٍ"),
        ("أحمد بن حنبل", "أَحْمَدُ بْنُ حَنْبَلٍ"),
        ("البخاري", "الْبُخَارِيُّ"),
        ("الطبري", "الطَّبَرِيُّ"),
        ("الحكمي", "الْحَكَمِيُّ"),
        ("الشافعي", "الشَّافِعِيُّ"),
        ("الألباني", "الْأَلْبَانِيُّ"),
        ("ابن باز", "ابْنُ بَازٍ"),
        ("ابن عثيمين", "ابْنُ عُثَيْمِينَ"),
        ("عائشة", "عَائِشَةَ"),
        ("القرآن", "الْقُرْآنُ"),
        ("التوحيد", "التَّوْحِيدُ"),
        ("الشرك", "الشِّرْكُ"),
        ("البدعة", "الْبِدْعَةُ"),
        ("السنة", "السُّنَّةُ"),
        ("الحديث", "الْحَدِيثُ"),
        ("الصلاة", "الصَّلَاةُ"),
        ("الزكاة", "الزَّكَاةُ"),
        ("الحجاب", "الْحِجَابُ"),
        ("اللحية", "اللِّحْيَةُ"),
        ("الربا", "الرِّبَا"),
        ("الغيبة", "الْغِيبَةُ"),
        ("النميمة", "النَّمِيمَةُ"),
        ("تفسير الطبري", "تَفْسِيرُ الطَّبَرِيِّ"),
        ("تفسير ابن كثير", "تَفْسِيرُ ابْنِ كَثِيرٍ"),
        ("مجموع الفتاوى", "مَجْمُوعُ الْفَتَاوَى"),
        ("رياض الصالحين", "رِيَاضُ الصَّالِحِينَ"),
        ("زاد المعاد", "زَادُ الْمَعَادِ"),
        ("ابن القيم", "ابْنُ الْقَيِّمِ"),
        ("النووي", "النَّوَوِيُّ"),
        ("الذهبي", "الذَّهَبِيُّ"),
        ("السيوطي", "السُّيُوطِيُّ"),
        ("الشوكاني", "الشَّوْكَانِيُّ"),
        // ألفاظ مجردة بلا «ال»؛ «سنة» مستثناة لأنها قد تعني العام،
        // و«كفر» لأنها قد تكون فعلاً ماضياً لا اسماً.
        ("توحيد", "تَوْحِيدُ"),
        ("شرك", "شِرْكُ"),
        ("صلاة", "صَلَاةُ"),
        ("زكاة", "زَكَاةُ"),
        ("صوم", "صَوْمُ"),
        ("حج", "حَجُّ"),
        ("بدعة", "بِدْعَةُ"),
        ("حديث", "حَدِيثُ"),
        ("قرآن", "قُرْآنُ"),
        ("إيمان", "إِيمَانُ"),
        ("إسلام", "إِسْلَامُ"),
        ("نفاق", "نِفَاقُ"),
        ("ربا", "رِبَا"),
        ("خمر", "خَمْرُ"),
        ("زنا", "زِنَا"),
        ("سرقة", "سَرِقَةُ"),
        ("لحية", "لِحْيَةُ"),
        ("حجاب", "حِجَابُ"),
        ("غيبة", "غِيبَةُ"),
        ("نميمة", "نَمِيمَةُ"),
        ("صحابة", "صَحَابَةُ"),
        ("أنبياء", "أَنْبِيَاءُ"),
        ("تفسير", "تَفْسِيرُ"),
        ("فتوى", "فَتْوَى"),
        ("عقيدة", "عَقِيدَةُ"),
        ("منهج", "مَنْهَجُ"),
    ]

    /// رسم عثماني إلى رسم يقرأه الصوت: ألف الوصل ألف، والألف
    /// الفوقية ألف مد (إلا بعد ياء مقصورة فهي زائدة رسماً)، والواو
    /// المرسومة مكان ألف في الصلوٰة والزكوٰة والحيوٰة والربوٰا
    /// تُرد ألفاً، والصغيرة واواً/ياءً، وعلامات الوقف والسجدة
    /// والربع تُحذف. نسخة نطق فقط؛ المعروض حرفي كما هو.
    private static func uthmaniForSpeech(_ text: String) -> String {
        let scalars = Array(text.unicodeScalars)
        var out: [UnicodeScalar] = []
        out.reserveCapacity(scalars.count)
        var i = 0
        while i < scalars.count {
            let s = scalars[i]
            switch s.value {
            case 0x0671: // ٱ ألف وصل
                out.append("ا")
            case 0x0670: // ٰ ألف فوقية
                if let prev = out.last, prev == "ى" || prev == "ا" {
                    break
                }
                // وٰ قبل ة أو ا: الواو رسم للألف لا حرف منطوق
                // (الصلوٰة، الربوٰا)، فتُستبدل الواو والألف معاً بألف.
                if let prev = out.last, prev == "و",
                   i + 1 < scalars.count,
                   scalars[i + 1] == "ة" || scalars[i + 1] == "ا" {
                    out[out.count - 1] = "ا"
                    if scalars[i + 1] == "ا" { i += 1 }
                } else {
                    out.append("ا")
                }
            case 0x06E5: // ۥ واو صغيرة
                out.append("و")
            case 0x06E6: // ۦ ياء صغيرة
                out.append("ي")
            case 0x06D6...0x06ED, 0x08E2: // وقف وسجدة وربع ونحوها
                break
            default:
                out.append(s)
            }
            i += 1
        }
        return String(String.UnicodeScalarView(out))
    }

    /// تشكيل بحدود كلمة: لا يُشكَّل لفظ داخل كلمة أخرى، ويقبل
    /// حرف عطف/جر ملتصقاً (والصلاة، بالصلاة، للصلاة) وضميراً
    /// ملتصقاً (توحيده)، ويجرّ أول اللفظ بعد حرف جر ملتصق أو
    /// منفصل (في صحيحِ مسلم) بدل رفعه في كل موضع.
    private static func vocalize(_ text: String, from: String, to: String) -> String {
        let escaped = NSRegularExpression.escapedPattern(for: from)
        // لل + لفظ معرف: للصلاة أصلها ل + الصلاة وحُذفت الألف رسماً.
        let liStem = from.hasPrefix("ال") ? String(from.dropFirst(2)) : nil
        var alternatives = "(?<prefix>[وفبلك])?\(escaped)"
        if let liStem {
            alternatives += "|(?<li>لل)\(NSRegularExpression.escapedPattern(for: liStem))"
        }
        let pattern = "(?<![\\p{L}\\p{M}])(?:\(alternatives))"
            + "(?<suffix>هما|هم|هن|ها|نا|كم|كن|ه|ي|ك)?(?![\\p{L}\\p{M}])"
        guard let regex = cachedRegex(pattern) else { return text }
        let ns = text as NSString
        let matches = regex.matches(in: text, range: NSRange(text.startIndex..., in: text))
        guard !matches.isEmpty else { return text }
        let prepositions: Set<String> = [
            "في", "من", "إلى", "عن", "على", "لدى", "بين", "عند",
            "قبل", "بعد", "حول", "دون", "غير", "سوى", "لدى",
        ]
        var result = ""
        var lastEnd = 0
        for match in matches {
            result += ns.substring(with: NSRange(location: lastEnd,
                                                 length: match.range.location - lastEnd))
            func group(_ name: String) -> String {
                let r = match.range(withName: name)
                return r.location == NSNotFound ? "" : ns.substring(with: r)
            }
            let prefix = group("prefix")
            let isLi = !group("li").isEmpty
            let suffix = group("suffix")
            var body = to
            var head = ""
            var genitive = false
            if isLi {
                head = "لِ"
                body = String(to.dropFirst()) // حذف ألف «ال» كما في الرسم
                genitive = true
            } else if !prefix.isEmpty {
                switch prefix {
                case "و": head = "وَ"
                case "ف": head = "فَ"
                case "ب": head = "بِ"; genitive = true
                case "ل": head = "لِ"; genitive = true
                case "ك": head = "كَ"; genitive = true
                default: head = prefix
                }
            } else {
                // حرف جر منفصل قبل اللفظ مباشرة يجرّه.
                let before = ns.substring(to: match.range.location)
                let lastWord = before.split(whereSeparator: { $0.isWhitespace })
                    .last.map(String.init) ?? ""
                let bare = lastWord.unicodeScalars.filter {
                    !(0x064B...0x065F).contains($0.value)
                }
                if prepositions.contains(String(String.UnicodeScalarView(bare))) {
                    genitive = true
                }
            }
            if genitive { body = genitiveFirstWord(body) }
            if !suffix.isEmpty, let last = body.unicodeScalars.last,
               (0x064B...0x0652).contains(last.value) {
                // حذف الحركة وحدها لا الحرف معها: dropLast يحذف العنقود كله.
                body = String(String.UnicodeScalarView(body.unicodeScalars.dropLast()))
            }
            result += head + body + suffix
            lastEnd = match.range.location + match.range.length
        }
        result += ns.substring(from: lastEnd)
        return result
    }

    /// جرّ أول كلمة من اللفظ المشكول: ضمة آخرها كسرة، و«أبو» تصير
    /// «أبي». ما آخره فتحة (عائشةَ ممنوعة من الصرف) أو ألف يبقى.
    private static func genitiveFirstWord(_ body: String) -> String {
        if body.hasPrefix("أَبُو") {
            return "أَبِي" + body.dropFirst(3)
        }
        let firstEnd = body.firstIndex(of: " ") ?? body.endIndex
        var first = String(body[..<firstEnd])
        guard first.unicodeScalars.last?.value == 0x064F else { return body } // ُ
        first = String(String.UnicodeScalarView(first.unicodeScalars.dropLast()))
            + "\u{0650}" // ِ
        return first + body[firstEnd...]
    }

    /// تعابير مترجمة مرة واحدة: prepare تُستدعى قبل كل نطق، وإعادة
    /// ترجمة مئة تعبير كل مرة تؤخر بدء الكلام بلا فائدة.
    private static var regexCache: [String: NSRegularExpression] = [:]
    private static let regexLock = NSLock()

    private static func cachedRegex(_ pattern: String) -> NSRegularExpression? {
        regexLock.lock()
        defer { regexLock.unlock() }
        if let hit = regexCache[pattern] { return hit }
        guard let made = try? NSRegularExpression(pattern: pattern) else { return nil }
        regexCache[pattern] = made
        return made
    }

    private static func replace(_ text: String, pattern: String, with template: String) -> String {
        guard let regex = cachedRegex(pattern) else { return text }
        return regex.stringByReplacingMatches(
            in: text, range: NSRange(text.startIndex..., in: text), withTemplate: template)
    }

    /// يوسع كل سلسلة أرقام (مشرقية ٠-٩ أو مغربية) إلى كلمات عربية
    /// حتى مئات الألوف؛ ما فوقها يُقرأ رقماً رقماً بلا اختراع.
    private static func expandNumbers(_ text: String) -> String {
        let eastern: [Character: Character] = [
            "٠": "0", "١": "1", "٢": "2", "٣": "3", "٤": "4",
            "٥": "5", "٦": "6", "٧": "7", "٨": "8", "٩": "9",
            "۰": "0", "۱": "1", "۲": "2", "۳": "3", "۴": "4",
            "۵": "5", "۶": "6", "۷": "7", "۸": "8", "۹": "9",
        ]
        var normalized = ""
        for ch in text { normalized.append(eastern[ch] ?? ch) }
        guard let regex = try? NSRegularExpression(pattern: #"\d+"#) else { return normalized }
        var result = ""
        var lastEnd = normalized.startIndex
        for match in regex.matches(in: normalized,
                                   range: NSRange(normalized.startIndex..., in: normalized)) {
            guard let range = Range(match.range, in: normalized) else { continue }
            result += normalized[lastEnd..<range.lowerBound]
            let digits = String(normalized[range])
            if let value = Int(digits), value <= 999_999 {
                result += " " + words(value) + " "
            } else {
                result += " " + digits.map { words(Int(String($0)) ?? 0) }
                    .joined(separator: " ") + " "
            }
            lastEnd = range.upperBound
        }
        result += normalized[lastEnd...]
        return result
    }

    private static func words(_ value: Int) -> String {
        let ones = ["صفر", "واحد", "اثنان", "ثلاثة", "أربعة",
                    "خمسة", "ستة", "سبعة", "ثمانية", "تسعة"]
        let teens = ["عشرة", "أحد عشر", "اثنا عشر", "ثلاثة عشر", "أربعة عشر",
                     "خمسة عشر", "ستة عشر", "سبعة عشر", "ثمانية عشر", "تسعة عشر"]
        let tens = ["", "", "عشرون", "ثلاثون", "أربعون",
                    "خمسون", "ستون", "سبعون", "ثمانون", "تسعون"]
        let hundreds = ["", "مئة", "مئتان", "ثلاثمئة", "أربعمئة", "خمسمئة",
                        "ستمئة", "سبعمئة", "ثمانمئة", "تسعمئة"]
        func underThousand(_ n: Int) -> String {
            var parts: [String] = []
            if n >= 100 { parts.append(hundreds[n / 100]) }
            let rest = n % 100
            if rest >= 20 {
                if rest % 10 > 0 { parts.append(ones[rest % 10]) }
                parts.append(tens[rest / 10])
            } else if rest >= 10 {
                parts.append(teens[rest - 10])
            } else if rest > 0 {
                parts.append(ones[rest])
            }
            return parts.joined(separator: " و")
        }
        if value == 0 { return ones[0] }
        if value < 1000 { return underThousand(value) }
        let thousands = value / 1000
        let rest = value % 1000
        let head: String
        switch thousands {
        case 1: head = "ألف"
        case 2: head = "ألفان"
        case 3...9: head = ones[thousands] + " آلاف"
        case 10: head = "عشرة آلاف"
        default: head = underThousand(thousands) + " ألف"
        }
        return rest == 0 ? head : head + " و" + underThousand(rest)
    }
}
