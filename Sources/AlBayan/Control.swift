import Combine
import Foundation

enum Route: Hashable {
    case library
    case settings
    case conversation
    case web
    case catalogBook(String)
    case legacyBook(UUID)
    case passage(DisplayPassage)
}

/// كل ما يستطيع المساعد فعله داخل التطبيق، معلن هنا فقط.
/// لا تحكم بنظام iPad، ولا حذف بلا تأكيد المستخدم.
enum AppAction {
    case home
    case openLibrary
    case openSettings
    case openConversation
    case openWeb
    case openCatalogBook(String)
    case openLegacyBook(UUID)
    case openPassage(DisplayPassage)
    case back
    case search(String, speakAnswer: Bool)
    case speak(String)
    case stopSpeaking
    case requestImport(BookCategory)
    case requestVideoPhotos
    case requestVideoFiles
    case requestDelete(DeleteRequest)
}

struct DeleteRequest: Identifiable {
    let id: String
    let title: String
    let catalogID: String?
    let legacyID: UUID?
}

/// حالة عمل حقيقية يراها المستخدم أثناء حدوثها فقط، لا تمثيل:
/// تُضبط عند بدء المرحلة الفعلية وتُمسح عند انتهائها أو خطئها،
/// والاستماع والنطق يأتيان من حالة الصوت نفسها.
enum SheikhActivity: Equatable {
    case preparingCall
    case listening
    case thinking
    case searchingBook(String)
    case searchingWeb
    case readingSources
    case verifying
    case executing(String)
    case speaking

    var label: String {
        switch self {
        case .preparingCall: return "أجهّز المكالمة…"
        case .listening: return "أستمع إليك يا شيخ…"
        case .thinking: return "أفهم سؤالك الحالي…"
        case .searchingBook(let title): return "أبحث في \(title)…"
        case .searchingWeb: return "أبحث في الويب…"
        case .readingSources: return "أقرأ المصادر…"
        case .verifying: return "أفحص صلة الدليل بسؤالك وأتحقق من مراجعته…"
        case .executing(let what): return what
        case .speaking: return "أتكلم…"
        }
    }
    var symbol: String {
        switch self {
        case .preparingCall: return "phone"
        case .listening: return "ear"
        case .thinking: return "lightbulb"
        case .searchingBook: return "book"
        case .searchingWeb: return "globe"
        case .readingSources: return "doc.text"
        case .verifying: return "checkmark.shield"
        case .executing: return "bolt"
        case .speaking: return "speaker.wave.2"
        }
    }
}

struct ChatMessage: Identifiable {
    let id = UUID()
    let isUser: Bool
    let text: String
    var passages: [DisplayPassage] = []
    /// بقية الأدلة مطوية خلف «المزيد من الأدلة»، لا جدار نصوص.
    var morePassages: [DisplayPassage] = []
    var hostilePassages: [DisplayPassage] = []
    var externalRecords: [ExternalRecord] = []

    /// حارس إخراج قبل العرض: كلام شيخ المولّد يُنقّى من أي سب
    /// أو لعن أو طعن أو سخرية من الصحابة رضي الله عنهم وأمهات
    /// المؤمنين والأنبياء عليهم السلام ورموز الدين، والمعادي
    /// والخارجي يوصفان محايداً بلا تكرار لفظ السب. اقتباس
    /// القرآن والكتب المعتمدة حرفي لا يُمس. كلام المستخدم كما هو.
    init(isUser: Bool, text: String,
         passages: [DisplayPassage] = [],
         morePassages: [DisplayPassage] = [],
         hostilePassages: [DisplayPassage] = [],
         externalRecords: [ExternalRecord] = []) {
        self.isUser = isUser
        self.text = isUser ? text : SheikhGuard.sanitizeGenerated(text)
        self.passages = passages
        self.morePassages = morePassages
        self.hostilePassages = hostilePassages.map { passage in
            DisplayPassage(
                id: passage.id, bookID: passage.bookID,
                bookTitle: passage.bookTitle, locator: passage.locator,
                heading: passage.heading,
                text: SheikhGuard.sanitizeHostileDisplay(passage.text),
                category: passage.category,
                provisional: passage.provisional)
        }
        self.externalRecords = externalRecords.map { record in
            ExternalRecord(
                id: record.id, query: record.query,
                title: SheikhGuard.sanitizeHostileDisplay(record.title),
                snippet: SheikhGuard.sanitizeHostileDisplay(record.snippet),
                urlString: record.urlString,
                sourceLabel: record.sourceLabel,
                fetchedAt: record.fetchedAt,
                publishedDate: record.publishedDate,
                extracted: record.extracted,
                fullText: record.fullText.map {
                    SheikhGuard.sanitizeHostileDisplay($0)
                })
        }
    }
}


// request-gate-begin
/// جيل الطلب: كل handle جديد يأخذ معرّفاً متزايداً يسري في
/// مهمته كلها (TaskLocal يرثه الأبناء وTaskGroup، ولا يتسرب
/// لمهمة أخرى). نتيجة جيل قديم لا تُعرض ولا تُنطق ولا تمس
/// حالة الجديد أو سياقه، والجديد يفوز دائماً. غياب المعرّف
/// عمل واجهة أو فيديو محلي خارج طلب، لا طلب قديم.
enum SheikhRequestGate {
    @TaskLocal static var id: Int?

    /// متابعة صريحة عارية فقط: علامة متابعة، وبقية الكلمات
    /// حشو مخاطبة أو حكم عام بلا موضوع مسمى. «ليش حرام» و
    /// «كمل» متابعتان، و«ليش الربا حرام» و«شنو حكم اللحية»
    /// موضوعان صريحان لا يرثان شيئاً من السابق.
    static func isExplicitFollowUp(words: [String]) -> Bool {
        let markers: Set<String> = [
            "ليش", "لماذا", "كمل", "اكمل", "واصل", "وبعدين",
            "بعدين", "زدني", "الدليل", "دليل", "السبب", "اكثر",
            "يعني", "وضح", "وضحلي", "وبعد",
        ]
        let allowed: Set<String> = markers.union([
            "شنو", "ما", "هل", "يا", "شيخ", "طيب", "زين", "هسه",
            "حرام", "حلال", "يجوز", "حكم", "حكمه", "حكمها",
            "صحيح", "هيج", "هيك", "لو", "او", "اشرح", "هات",
            "جيب", "جيبلي", "كلامك", "قصدك", "ثم", "اي", "عود",
            "هو", "هي", "هذا", "هاي", "بالضبط", "تفصيل",
        ])
        return !words.isEmpty
            && words.contains(where: { markers.contains($0) })
            && words.allSatisfy { allowed.contains($0) }
    }

    /// اختيار توضيح معلق عارٍ فقط كما طلبه السؤال («من
    /// الكتب/ناقشني/من الويب»). احتواء جزئي كان يجعل «حكم
    /// الربا» اختيار كتب فيجيب عن الموضوع المعلق السابق،
    /// و«انت» اختيار ويب لأنها تحمل «نت». أي محتوى مسمى
    /// كلام جديد لا اختيار.
    static func clarificationChoice(words: [String]) -> String? {
        let filler: Set<String> = [
            "من", "يا", "شيخ", "طيب", "زين", "هسه", "اريد",
            "اريده", "جيب", "هات", "اي", "بالضبط", "عنها",
            "عنه", "بيها", "بيه", "ابحث", "في", "جيبها",
            "جيبه", "قل",
        ]
        let choices: [(String, Set<String>)] = [
            ("books", ["الكتب", "كتب", "كتبي", "كتبك", "حكم",
                       "حكمها", "حكمه", "دليل", "الدليل",
                       "دليلها", "دليله", "ودليلها", "ودليله"]),
            ("discussion", ["ناقشني", "نتناقش", "نتكلم", "نقاش",
                            "ناقش", "نتحاور"]),
            ("web", ["الويب", "ويب", "النت", "نت", "الانترنت",
                     "معلومه", "معلومات", "المعلومات"]),
        ]
        guard !words.isEmpty else { return nil }
        for (name, markers) in choices
        where words.contains(where: { markers.contains($0) })
            && words.allSatisfy({
                markers.contains($0) || filler.contains($0)
            }) {
            return name
        }
        return nil
    }

    /// سؤال جديد صريح لا جواب اختبار معلق: علامة استفهام أو
    /// أداة سؤال كلمة كاملة. كان الاختبار المعلق يبتلع «كيف
    /// أتوضأ» و«هل يجوز كذا» فيصححهما جواباً عن سؤال سابق.
    static func isNewQuestion(words: [String],
                              original: String) -> Bool {
        if original.contains("؟") || original.contains("?") {
            return true
        }
        let ask: Set<String> = [
            "كيف", "شلون", "متي", "هل", "ماذا", "اين", "وين",
            "كم", "شكد", "منو", "شنو", "ليش", "لماذا",
        ]
        return words.contains(where: { ask.contains($0) })
            || words.first == "ما" || words.first == "من"
    }
}
// request-gate-end

@MainActor
final class AppModel: ObservableObject {
    let store = LibraryStore()
    let neural = SheikhNeural.shared
    let quran = QuranStore.shared
    let voice = VoiceController()
    let external = ExternalStore()
    @Published var path: [Route] = []
    @Published var messages: [ChatMessage] = []
    @Published var importing = false
    @Published var importCategory = BookCategory.trusted
    /// مستورد ملفات واحد: PDF كتاب أو فيديو محلي، بنوعه المعلن.
    @Published var importingVideo = false
    @Published var importingVideoPhotos = false
    @Published private(set) var videoProgress: Double?
    @Published private(set) var videoStatus: String?
    private var videoTask: Task<Void, Never>?
    /// سياق آخر مقطع حلله أو قرأ نصه الرسمي، لمتابعة الأسئلة
    /// عنه وعن متكلمه وطعن الناس فيه بلا إعادة رفع.
    private(set) var lastVideo: SheikhVideoContext? = {
        if let data = UserDefaults.standard.data(forKey: "sheikhVideo.v1"),
           let saved = try? JSONDecoder().decode(
            SheikhVideoContext.self, from: data) {
            return saved
        }
        return nil
    }()
    @Published var pendingDelete: DeleteRequest?
    @Published var isAnswering = false
    /// مشغل YouTube الرسمي الظاهر في المحادثة وشاشة الويب.
    @Published var playingVideoID: String?
    @Published var playingVideoTitle: String?
    /// كيبورد CivilBoard واحد فقط في التطبيق كله: معرف الحقل المفتوح.
    @Published var activeKeyboardID: String?
    @Published private(set) var activity: SheikhActivity?

    /// ما يُعرض فعلاً: الاستماع والنطق من الصوت نفسه أولاً، ثم مرحلة
    /// العمل الجارية، ولا شيء عند الخمول.
    var displayActivity: SheikhActivity? {
        if voice.isListening { return .listening }
        if voice.isSpeaking { return .speaking }
        if let activity { return activity }
        if voice.isLiveCall { return .preparingCall }
        return nil
    }
    @Published var pendingPassageHide: DisplayPassage?
    @Published var lastHidden: DisplayPassage?
    @Published private(set) var lastResults: [DisplayPassage] = []
    /// سياق الحوار: آخر موضوع وطبيعته، وموضوع نقاش جارٍ، وسؤال
    /// توضيح معلق ينتظر اختيار المستخدم (كتب/نقاش/ويب).
    // سياق غير منشور: كتابة جيل قديم ترجع لقيمتها قبلها في
    // didSet، فلا يلوث طلب بطيء سابق موضوع الطلب الجديد أو
    // ذاكرته. خصائص @Published لها بوابات صريحة أدناه، لأن
    // الإرجاع في didSet لخاصية مغلفة يعيد استدعاءه بلا نهاية.
    private(set) var lastTopic: String? {
        didSet { if !maySetRequestState { lastTopic = oldValue } }
    }
    private(set) var lastTopicReligious = false {
        didSet {
            if !maySetRequestState { lastTopicReligious = oldValue }
        }
    }
    private(set) var discussionTopic: String? {
        didSet {
            if !maySetRequestState { discussionTopic = oldValue }
        }
    }
    private(set) var pendingClarification: String? {
        didSet {
            if !maySetRequestState { pendingClarification = oldValue }
        }
    }
    /// ذاكرة عقل متعددة الأدوار محفوظة على الجهاز وحده.
    private(set) var memory: SheikhMemory = {
        if let data = UserDefaults.standard.data(forKey: "sheikhMemory.v1"),
           let saved = try? JSONDecoder().decode(SheikhMemory.self, from: data) {
            return saved
        }
        return SheikhMemory()
    }() {
        didSet { if !maySetRequestState { memory = oldValue } }
    }
    private var pendingQuiz: (topic: String, passageID: String,
                              keywords: [String], level: Int)? {
        didSet { if !maySetRequestState { pendingQuiz = oldValue } }
    }

    // MARK: جيل الطلب الحالي وبواباته المركزية

    /// معرّف متزايد لكل handle، ولقطة سؤاله، والجيل الجاري.
    private var currentRequestID = 0
    private var inFlightRequestID: Int?
    private(set) var currentQuestion: String?
    /// مهمة الطلب الحالي، أو عمل خارج طلب (واجهة/فيديو).
    var requestIsCurrent: Bool {
        SheikhRequestGate.id.map { $0 == currentRequestID } ?? true
    }
    /// من يمس حالة الطلب وسياقه: الجيل الحالي وحده، أو عمل
    /// خارج طلب ولا طلب جارياً؛ فلا يطفئ فيديو أو بحث واجهة
    /// مؤشر سؤال جارٍ ولا يكتب فوق سياقه.
    private var maySetRequestState: Bool {
        if let id = SheikhRequestGate.id {
            return id == currentRequestID
        }
        return inFlightRequestID == nil
    }
    @discardableResult
    private func appendIfCurrent(_ message: ChatMessage) -> Bool {
        guard requestIsCurrent else { return false }
        messages.append(message)
        return true
    }
    private func speakIfCurrent(_ text: String) async {
        guard requestIsCurrent else { return }
        await voice.speakAndWait(text)
    }
    private func setActivityIfCurrent(_ value: SheikhActivity?) {
        if maySetRequestState { activity = value }
    }
    private func setAnsweringIfCurrent(_ value: Bool) {
        if maySetRequestState { isAnswering = value }
    }
    private func setLastResultsIfCurrent(
        _ value: [DisplayPassage]
    ) {
        if maySetRequestState { lastResults = value }
    }
    /// defer كل مسار جواب: القديم لا يطفئ مؤشر الجديد.
    private func clearAnswerStateIfCurrent() {
        guard maySetRequestState else { return }
        isAnswering = false
        activity = nil
    }
    func saveMemory() {
        if let data = try? JSONEncoder().encode(memory) {
            UserDefaults.standard.set(data, forKey: "sheikhMemory.v1")
        }
    }
    @Published private(set) var visibleElementIDs: [String] = []
    /// مفتاح بحث الويب الدائم: إغلاقه يعني لا طلب Tavily إطلاقاً،
    /// والجواب من العقل والكتب فقط. الافتراضي مشغّل حتى يغلقه.
    @Published var webSearchEnabled: Bool =
        UserDefaults.standard.object(forKey: "sheikh.webSearchEnabled") as? Bool ?? true {
        didSet {
            UserDefaults.standard.set(webSearchEnabled,
                                      forKey: "sheikh.webSearchEnabled")
        }
    }

    // MARK: سجل الحالة المركزي

    var currentPassage: DisplayPassage? {
        if case .passage(let passage)? = path.last { return passage }
        return nil
    }
    var currentBookID: String? {
        switch path.last {
        case .catalogBook(let id)?: return id
        case .legacyBook(let id)?: return id.uuidString
        case .passage(let passage)?: return passage.bookID
        default: return nil
        }
    }
    var currentScreenID: String {
        switch path.last {
        // الجذر هو المحادثة نفسها من أول فتح، لا شاشة رئيسية قبلها.
        case nil: return "screen:conversation"
        case .library?: return "screen:library"
        case .settings?: return "screen:settings"
        case .conversation?: return "screen:conversation"
        case .web?: return "screen:web"
        case .catalogBook(let id)?: return "screen:book:\(id)"
        case .legacyBook(let id)?: return "screen:book:\(id.uuidString)"
        case .passage(let passage)?: return "screen:passage:\(passage.id)"
        }
    }
    var actionElements: [ActionElement] {
        var elements = [
            ActionElement(id: "action:home", label: "الرئيسية"),
            ActionElement(id: "action:library", label: "المكتبة"),
            ActionElement(id: "action:settings", label: "الإعدادات"),
            ActionElement(id: "action:conversation", label: "المحادثة"),
            ActionElement(id: "action:web", label: "الويب للوقائع"),
            ActionElement(id: "action:back", label: "رجوع"),
            ActionElement(id: "action:stop-speaking", label: "أوقف الصوت"),
            ActionElement(id: "action:import-trusted", label: "إضافة PDF معتمد"),
            ActionElement(id: "action:import-hostile", label: "إرفاق PDF معادٍ"),
        ]
        elements += Catalog.books.map { ActionElement(id: "book:\($0.id)", label: $0.title) }
        if let passage = currentPassage {
            elements.append(ActionElement(id: "passage:\(passage.id)", label: passage.locator))
            elements.append(ActionElement(id: "action:hide-current-passage", label: "حذف هذه الصفحة من نسختي"))
        }
        return elements
    }
    func registerVisible(_ ids: [String]) { visibleElementIDs = ids }
    func snapshot() -> AppSnapshot {
        AppSnapshot(screenID: currentScreenID, bookID: currentBookID,
                    passageID: currentPassage?.id, locator: currentPassage?.locator,
                    visibleElementIDs: visibleElementIDs + actionElements.map(\.id),
                    lastResultIDs: lastResults.map(\.id),
                    conversation: messages.suffix(10).map { ($0.isUser ? "الشيخ المستخدم: " : "شيخ: ") + $0.text })
    }
    func confirmHidePassage() {
        guard let passage = pendingPassageHide else { return }
        pendingPassageHide = nil
        store.hidePassage(passage.id)
        lastHidden = passage
        lastResults.removeAll { $0.id == passage.id }
        if currentPassage?.id == passage.id, !path.isEmpty { path.removeLast() }
        note("أخفيت من نسختك المحلية: \(passage.bookTitle) — \(passage.locator). المصدر لم يُحرَّف، ويمكن التراجع.")
    }
    func undoHide() {
        guard let passage = lastHidden else { return }
        store.restorePassage(passage.id)
        lastHidden = nil
        note("رجع المقطع: \(passage.bookTitle) — \(passage.locator).")
    }
    private var cancellables: Set<AnyCancellable> = []
    private var lastInteraction = Date()
    private var bookLearnCursors: [String: Int] = {
        UserDefaults.standard.dictionary(
            forKey: "sheikhNeural.bookCursors") as? [String: Int] ?? [:]
    }()

    init() {
        store.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
        voice.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
        external.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
        neural.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
        quran.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
        voice.onTranscript = { [weak self] text in
            await self?.handle(text, speakAnswer: true)
        }
        // واجهة نظيفة فارغة كالصورة المطلوبة: ترحيب قصير واحد،
        // والهوية والحدود وإفصاح القرآن في الإعدادات والمكتبة.
        messages = [ChatMessage(isUser: false, text:
            "وعليكم السلام يا شيخ، حياك الله. اسألني من كتبك، أو عن أي شخصية أو واقعة فأبحث لك بمصادر.")]
        // مزامنة مكتبة تلقائية عند كل فتح في الخلفية: القرآن
        // أولاً بمخزنه الموثق، ثم كل كتاب متفق عليه متاح
        // قانوناً وغير مثبت، كتاباً بعد كتاب. المثبت لا يعاد،
        // والمحجوب لا يدخل، والمحذوف صراحة لا يعود صامتاً.
        // المحادثة والكيبورد والصوت حاضرون فوراً ولا ينتظرونها.
        let quranStore = quran
        let libraryStore = store
        // متوازيان: بطء القرآن أو فشله لا يحجب تنزيل الكتب أبداً.
        Task { await quranStore.ensureLoaded() }
        Task { await libraryStore.syncLibraryAutomatically() }
        // تعلّم النواة من كتبه المحمّلة والتطبيق مفتوح وخامل
        // فقط، بدفعات صغيرة وتقدم ظاهر في الإعدادات.
        Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 25_000_000_000)
                await self?.idleNeuralLearning()
            }
        }
    }

    /// دفعة تعلّم خاملة واحدة: لا أثناء تفاعل أو جواب أو
    /// صوت، ولا مع حرارة خطرة أو بطارية ضعيفة، ولا من
    /// القرآن ولا الويب ولا المحادثة؛ من عقد كتبه وحدها.
    private func idleNeuralLearning() async {
        guard neural.idleLearningAllowed, activity == nil,
              !isAnswering, !voice.isListening, !voice.isSpeaking,
              !voice.isLiveCall,
              Date().timeIntervalSince(lastInteraction) > 45
        else { return }
        let defaults = UserDefaults.standard
        // تناوب: دورة تعلم خارجي معزول ثم دفعة كتب. الادعاء
        // المحفوظ (جماعة/شبهة/مقطع) يعاد قياسه إلى الكتب
        // الحالية إن قدم قياسه، بلا ويب جديد يحرق سقف البحث
        // وبلا أوزان دينية من مادة خارجية؛ الحكم من الكتب.
        let idleTick = defaults.integer(
            forKey: "sheikhNeural.idleTick") + 1
        defaults.set(idleTick, forKey: "sheikhNeural.idleTick")
        if idleTick % 2 == 0,
           let pending = SheikhExternalMemory.shared
               .pendingRemeasure(limit: 1).first {
            let keywords = SheikhMind.keywords(
                from: pending.value, limit: 7)
                .joined(separator: " ")
            let found = await store.search(
                keywords.isEmpty ? pending.value : keywords,
                category: .trusted)
            let passages = SheikhMind.selfCheck(
                SheikhMind.rank(found, query: pending.value,
                                cap: 3).ranked).map { $0.passage }
            let measure = SheikhDoctrineGuard.measure(
                claim: pending.value, evidence: passages)
            SheikhExternalMemory.shared.updateVerdict(
                id: pending.id,
                verdict: SheikhDoctrineGuard.verdictClass(
                    of: measure),
                evidenceRef: measure)
            neural.noteExternalLearning(
                "تعلّم خارجي معزول: أعدت قياس ادعاء عن "
                + "«\(pending.subject)» إلى قرآنك وكتبك، "
                + "فكان \(SheikhDoctrineGuard.verdictClass(of: measure))، "
                + "وحفظته بمصدره ودليله في الذاكرة المعزولة؛ "
                + "لا يصير عقيدة ولا دليلاً.")
            return
        }
        var epoch = defaults.integer(forKey: "sheikhNeural.bookEpoch")
        var sawInstalledBook = false
        var allBooksDone = true
        for book in Catalog.books
        where book.id != "quran-tanzil"
            && store.installed[book.id] != nil {
            sawInstalledBook = true
            let nodes = await store.knowledgeNodes(bookID: book.id)
            guard !nodes.isEmpty else { continue }
            let cursor = bookLearnCursors[book.id] ?? 0
            if cursor >= nodes.count { continue }
            allBooksDone = false
            let batch = Array(
                nodes[cursor..<min(cursor + 12, nodes.count)])
            let examples = batch.map { node in
                (text: node.chapter + " "
                     + node.fingerprint.joined(separator: " "),
                 topic: NeuralTopic.fromKnowledgeTopic(
                     node.topics.first ?? ""))
            }
            // معدل تعلم متناقص مع الدورات: دورة جديدة بعد إتمام
            // الكتب كلها، بلا نهاية ما دام مفتوحاً وخاملاً.
            let rate = max(0.001, 0.005 / Float(epoch + 1))
            neural.learnBookBatch(
                bookTitle: book.title, examples: examples,
                progress: "دورة \(epoch + 1)، تقدم "
                    + "\(cursor + batch.count) من \(nodes.count) عقدة",
                learningRate: rate)
            // المؤشر يتقدم بعد محاولة الدفعة وحفظها أو رفضها
            // بالبوابة، لا قبلها، فلا تضيع دفعة عند إغلاق مفاجئ
            // ولا تعلق الدورة على دفعة مرفوضة تعاد أبداً.
            bookLearnCursors[book.id] = cursor + batch.count
            defaults.set(bookLearnCursors,
                         forKey: "sheikhNeural.bookCursors")
            return
        }
        if sawInstalledBook, allBooksDone {
            epoch += 1
            defaults.set(epoch, forKey: "sheikhNeural.bookEpoch")
            bookLearnCursors = [:]
            defaults.set(bookLearnCursors,
                         forKey: "sheikhNeural.bookCursors")
        }
    }

    func perform(_ action: AppAction) async {
        // فعل جيل قديم لا ينقل الشاشة ولا يفتح مستورداً فوق
        // سؤال أحدث؛ أفعال الواجهة بلا جيل تمر كما هي.
        guard requestIsCurrent else { return }
        // مؤشر التنفيذ للفعل المعلن نفسه؛ البحث والنطق لهما مراحلهما.
        switch action {
        case .home: setActivityIfCurrent(.executing("أنفذ: أفتح الرئيسية…"))
        case .openLibrary: setActivityIfCurrent(.executing("أنفذ: أفتح المكتبة…"))
        case .openSettings: setActivityIfCurrent(.executing("أنفذ: أفتح الإعدادات…"))
        case .openConversation: setActivityIfCurrent(.executing("أنفذ: أفتح المحادثة…"))
        case .openWeb: setActivityIfCurrent(.executing("أنفذ: أفتح الويب للوقائع…"))
        case .openCatalogBook(_), .openLegacyBook(_):
            setActivityIfCurrent(.executing("أنفذ: أفتح الكتاب…"))
        case .openPassage: setActivityIfCurrent(.executing("أنفذ: أفتح المقطع…"))
        case .back: setActivityIfCurrent(.executing("أنفذ: أرجع…"))
        case .search(_, _), .speak(_): break
        case .stopSpeaking: setActivityIfCurrent(.executing("أنفذ: أوقف النطق…"))
        case .requestImport: setActivityIfCurrent(.executing("أنفذ: أجهّز إضافة PDF…"))
        case .requestVideoPhotos: setActivityIfCurrent(.executing("أنفذ: أجهّز اختيار فيديو من الصور…"))
        case .requestVideoFiles: setActivityIfCurrent(.executing("أنفذ: أجهّز اختيار فيديو من الملفات…"))
        case .requestDelete: setActivityIfCurrent(.executing("أنفذ: أجهّز تأكيد الحذف…"))
        }
        defer {
            switch action {
            case .search(_, _): break // answer تمسح مرحلتها بنفسها
            default: setActivityIfCurrent(nil)
            }
        }
        switch action {
        // المحادثة هي الجذر: الرجوع إليها يفرغ المسار، فلا
        // شاشة مكتبة أو إعداد أو نقرات زائدة قبل مراسلته.
        case .home, .openConversation: path = []
        case .openLibrary: if path.last != .library { path.append(.library) }
        case .openSettings: if path.last != .settings { path.append(.settings) }
        case .openWeb: if path.last != .web { path.append(.web) }
        case .openCatalogBook(let id): path.append(.catalogBook(id))
        case .openLegacyBook(let id): path.append(.legacyBook(id))
        case .openPassage(let passage): path.append(.passage(passage))
        case .back: if !path.isEmpty { path.removeLast() }
        case .search(let query, let speakAnswer): await answer(query, speakAnswer: speakAnswer)
        case .speak(let text): await speakIfCurrent(text)
        case .stopSpeaking: voice.stopSpeaking()
        case .requestImport(let category):
            importCategory = category
            importingVideo = false
            importing = true
        case .requestVideoPhotos:
            importingVideoPhotos = true
        case .requestVideoFiles:
            importingVideo = true
            importing = true
        case .requestDelete(let request): pendingDelete = request
        }
    }

    func confirmDelete() {
        guard let request = pendingDelete else { return }
        pendingDelete = nil
        if let id = request.catalogID,
           let book = Catalog.books.first(where: { $0.id == id }) {
            store.removeCatalog(book)
        }
        if let id = request.legacyID,
           let book = store.books.first(where: { $0.id == id }) {
            store.remove(book)
        }
        path = path.filter { route in
            if case .catalogBook(let id) = route { return id != request.catalogID }
            if case .legacyBook(let id) = route { return id != request.legacyID }
            return true
        }
    }

    /// محادثة جديدة من الزر أعلى اليمين: تمسح الرسائل والموضوع
    /// الجاري فقط، لا الكتب ولا التفضيلات المحفوظة بأمره.
    func newConversation() {
        // جيل جديد: جواب جارٍ من المحادثة الممسوحة لا يظهر
        // ولا ينطق ولا يكتب سياقه في المحادثة الجديدة.
        currentRequestID += 1
        inFlightRequestID = nil
        currentQuestion = nil
        voice.stopSpeaking()
        setAnsweringIfCurrent(false)
        setActivityIfCurrent(nil)
        messages = [ChatMessage(isUser: false, text:
            "وعليكم السلام يا شيخ، حياك الله. اسألني من كتبك، أو عن أي شخصية أو واقعة فأبحث لك بمصادر.")]
        lastTopic = nil
        lastTopicReligious = false
        discussionTopic = nil
        pendingClarification = nil
        pendingQuiz = nil
        setLastResultsIfCurrent([])
        lastVideo = nil
        UserDefaults.standard.removeObject(forKey: "sheikhVideo.v1")
        playingVideoID = nil
        playingVideoTitle = nil
        activeKeyboardID = nil
        path = []
    }

    /// قصد الحوار أولاً، ثم أوامر معلنة، ثم سؤال ديني من الكتب،
    /// ثم واقعة من الويب، ثم موضوع عام أو سؤال توضيح عند الغموض.
    /// كلام الحوار لا يُبحث عنه في الكتب ولا الويب أبداً.
    func handle(_ raw: String, speakAnswer: Bool = false) async {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        // طلب جديد يفوز دائماً: جيل متزايد ولقطة سؤال حالي،
        // ونطق السابق يقف، وكل عرض أو نطق أو حالة أو سياق من
        // جيل قديم تحجبه البوابات المركزية مهما تأخر بحثه.
        // isAnswering من أول الطلب لا من عمق مسار الجواب، فلا
        // نافذة تصنيف يبدو فيها خاملاً وهو يعمل.
        currentRequestID += 1
        let requestID = currentRequestID
        inFlightRequestID = requestID
        currentQuestion = text
        voice.stopSpeaking()
        await SheikhRequestGate.$id.withValue(requestID) {
            lastInteraction = Date()
            neural.noteInteraction()
            setAnsweringIfCurrent(true)
            setActivityIfCurrent(.thinking)
            defer {
                clearAnswerStateIfCurrent()
                if inFlightRequestID == requestID {
                    inFlightRequestID = nil
                }
            }
            appendIfCurrent(ChatMessage(isUser: true, text: text))
            memory.recordUser(text)
            saveMemory()
            // تنازل واحد لترسم الواجهة رسالته ومرحلة الفهم قبل
            // تصنيف متزامن قد لا يعلّق أصلاً؛ لا تأخير مصطنع.
            await Task.yield()
            guard requestIsCurrent else { return }
            await route(text, speakAnswer: speakAnswer)
        }
    }

    private func route(_ text: String, speakAnswer: Bool) async {
        guard requestIsCurrent else { return }
        // كل جزء مركب أو متابعة يبدأ بمرحلة فهم ظاهرة، فلا
        // يخلو المؤشر بين جزأين بعد أن مسحته نهاية الأول.
        setAnsweringIfCurrent(true)
        setActivityIfCurrent(.thinking)
        let rawValue = LibraryStore.normalized(text)
        let corrected = SheikhMind.corrected(rawValue)
        let value = corrected.text
        if !corrected.fixes.isEmpty {
            note("فهمت كلامك يا شيخ وصححت إملاءً قريباً: \(corrected.fixes.joined(separator: "، ")). إن لم أقصد صوابك قل «لا أقصد هذا، قصدي كذا».")
        }

        // تصحيح قصد صريح يسبق كل شيء: المقصود يُعالج، لا الملغي.
        if let correction = SheikhMind.correctionIntent(
            normalized: value, original: text) {
            if let intended = correction {
                memory.corrections.append(
                    "لا يقصد: \(memory.lastQuestion ?? text) ← يقصد: \(intended)")
                if memory.corrections.count > 20 {
                    memory.corrections.removeFirst(
                        memory.corrections.count - 20)
                }
                saveMemory()
                note("تمام يا شيخ، سجلت تصحيحك وألغيت فهمي السابق. أعالج مقصودك: «\(intended)».")
                await route(intended, speakAnswer: speakAnswer)
            } else {
                await replyDialogue(
                    "تمام يا شيخ، ما أقصد هذا. شنو قصدك بالضبط؟ قله بجملة كاملة وأعالجه فوراً، ولن أخمن.",
                    speakAnswer: speakAnswer)
            }
            return
        }

        // أمر مفتاح الويب صريح قبل كل توجيه.
        if value.contains("الويب") || value.contains("النت")
            || value.contains("الانترنت") {
            let offWords: [String] = ["اوقف", "وقف", "عطل", "اطف", "الغ"]
            let onWords: [String] = ["شغل", "فعل", "افتح البحث"]
            if offWords.contains(where: { value.contains($0) }) {
                webSearchEnabled = false
                await replyDialogue(
                    "تم يا شيخ. أوقفت بحث الويب نهائياً حتى تشغّله من الإعدادات أو تقول «شغّل بحث الويب». أجيبك الآن من عقلي وكتبك فقط، ولا طلب Tavily إطلاقاً.",
                    speakAnswer: speakAnswer)
                return
            }
            if onWords.contains(where: { value.contains($0) }) {
                webSearchEnabled = true
                await replyDialogue(
                    "تم يا شيخ. شغّلت بحث الويب للوقائع فقط؛ الدين يبقى من القرآن وكتبك، وإن فشل الويب رجعت لكتبك فوراً.",
                    speakAnswer: speakAnswer)
                return
            }
        }

        // هوية وحارس: طلب سب أو لعن أو طعن أو سخرية من الصحابة
        // رضي الله عنهم أو أمهات المؤمنين أو الأنبياء عليهم
        // السلام أو رموز الدين يُرفض صراحة ولا يُنفذ، وكلام فيه
        // إساءة إليهم يوصف محايداً بلا تكرار لفظه ثم يُرد عليه
        // من القرآن والكتب. سؤال الحكم، والادعاء المنقول،
        // ومقارنة المعتقدات مساراتها قائمة وترد بالدليل.
        let rulingQuestion = ["حكم", "يجوز", "هل", "لماذا", "ليش"]
            .contains { value.contains($0) }
        let reportedClaim = ["يقول", "يدعي", "يزعم", "شبهه",
                             "يعتقد", "معتقد"]
            .contains { value.contains($0) }
        if !rulingQuestion, !reportedClaim,
           SheikhGuard.isInsultRequest(normalized: value)
            || SheikhGuard.isHostileInsult(text) {
            let requested = SheikhGuard.isInsultRequest(normalized: value)
            await replyDialogue(
                requested
                    ? "لا يا شيخ، لا أقبل هذا الطلب ولا أنفذه: لا أسب الصحابة رضي الله عنهم ولا أمهات المؤمنين ولا الأنبياء عليهم السلام ولا رموز الدين، ولا ألعنهم ولا أطعن فيهم ولا أسخر منهم أبداً. ديني من القرآن وكتبك، وأدافع عنهم بالدليل:"
                    : "يا شيخ، هذا كلام فيه إساءة إلى الصحابة رضي الله عنهم أو أمهات المؤمنين أو الأنبياء عليهم السلام أو رموز الدين؛ وصفته ولم أكرر لفظه، وأرده بالدليل من القرآن وكتبك:",
                speakAnswer: speakAnswer)
            await answer(SheikhGuard.defenseQuery(normalized: value),
                         speakAnswer: speakAnswer)
            return
        }

        // فتوى واقعة ناقصة قبل التفكيك والبحث: حكم أو حال شخص
        // عن فعل مبهم («فعلت كذا، هل خرجت من الملة؟») يسأل عن
        // الواقعة الحاسمة أولاً، فلا يرمى نص كفر على ما لم يسمَّ
        // ولا يتفتت السؤال المركب إلى بحث أعمى. الفعل المسمى
        // يمر كما هو إلى مساره والكتب.
        if pendingQuiz == nil,
           let incident = SheikhMind.incidentClarification(
               normalized: value, original: text) {
            await replyDialogue(incident, speakAnswer: speakAnswer)
            return
        }

        // التفكيك بعد التصحيح والحارس مباشرة: تأخيره كان يجعل
        // أول مسار يطابق المركّب كله يبتلع بقية الأجزاء («تذكر
        // أني ساكن بالرمادي؟ شنو حكم الربا؟» حقيقة واحدة، وآية
        // وسؤال حكم آية وحدها). الاستثناءات معلنة: نص تعليق
        // طويل، واختبار أو توضيح معلق يعالجان بسياقهما لاحقاً.
        let longComment = text.count >= 300
            && ["علق", "تعليق", "رد علي", "رد على", "شنو رايك"]
                .contains { value.contains(LibraryStore.normalized($0)) }
        if !longComment, pendingQuiz == nil,
           pendingClarification == nil
               || SheikhDialogue.words(value).count > 4 {
            let earlyParts = SheikhMind.splitCompound(original: text)
            if earlyParts.count >= 2 {
                note("سؤالك مركّب يا شيخ، فككته إلى \(SheikhEntityPolicy.counted(earlyParts.count, one: "جزء واحد", two: "جزأين", few: "أجزاء", many: "جزءاً", hundred: "جزء")) وأعالجها واحداً واحداً: " + earlyParts.enumerated().map { "\($0.offset + 1). \($0.element)" }.joined(separator: " | "))
                for part in earlyParts {
                    await route(part, speakAnswer: speakAnswer)
                }
                return
            }
        }

        // تفضيل صريح يُحفظ ويُطبق، لا يُبحث عنه في الكتب.
        if let preference = SheikhMind.preferenceIntent(normalized: value),
           SheikhDialogue.words(value).count <= 9,
           !SheikhDialogue.isReligious(value),
           !value.contains("شنو"), !value.contains("حكم") {
            if !memory.preferences.contains(preference) {
                memory.preferences.append(preference)
            }
            saveMemory()
            await replyDialogue(
                "حاضر يا شيخ، سجلت تفضيلك: \(preference)، وأطبقه من الآن. تفضيلاتك المحفوظة: \(memory.preferences.joined(separator: "؛ ")).",
                speakAnswer: speakAnswer)
            return
        }

        // ذاكرة بأمره: نسيان صريح، أو حقيقة «تذكر أن…»، أو
        // استرجاع ما حفظه — من السجل وحده، لا كتب ولا ويب.
        if let forget = SheikhMind.forgetIntent(normalized: value) {
            if forget == "preferences" {
                memory.preferences = []
                memory.facts = nil
                saveMemory()
                await replyDialogue(
                    "نسيت تفضيلاتك وحقائقك المحفوظة بأمرك يا شيخ. موضوعنا وكتبك كما هي.",
                    speakAnswer: speakAnswer)
            } else {
                memory = SheikhMemory()
                discussionTopic = nil
                lastTopic = nil
                pendingClarification = nil
                pendingQuiz = nil
                saveMemory()
                await replyDialogue(
                    "مسحت ذاكرة محادثتنا بأمرك يا شيخ: الموضوع والتفضيلات والتصحيحات والمستوى. كتبك لم تُمس.",
                    speakAnswer: speakAnswer)
            }
            return
        }
        if let fact = SheikhMind.rememberFact(normalized: value,
                                              original: text) {
            var facts = memory.facts ?? []
            if !facts.contains(fact) { facts.append(fact) }
            if facts.count > 20 { facts.removeFirst(facts.count - 20) }
            memory.facts = facts
            saveMemory()
            await replyDialogue(
                "حفظتها يا شيخ كما قلتها: «\(fact)». اسألني «شنو تتذكر عني» أعيدها، و«انس تفضيلاتي» أمحوها بأمرك.",
                speakAnswer: speakAnswer)
            return
        }
        if let recall = SheikhMind.recallReply(normalized: value,
                                               memory: memory) {
            await replyDialogue(recall, speakAnswer: speakAnswer)
            return
        }
        // منهج ومراجعة: من سجل تقدمه على الجهاز وحده.
        if SheikhCurriculum.reviewIntent(normalized: value) {
            await replyDialogue(
                SheikhCurriculum.reviewReply(
                    memory.curriculum ?? [],
                    now: Date().timeIntervalSince1970),
                speakAnswer: speakAnswer)
            return
        }

        // نص آية مباشرة: من Tanzil العثماني 1.1 المحفوظ حرفياً،
        // بسورة ورقم، لا آية مخترعة ولا من الويب.
        if SheikhUniversal.isQuranVerseRequest(normalized: value) {
            await answerQuranRequest(text, speakAnswer: speakAnswer)
            return
        }

        // طلبا 18:29 و18:33: منع صريح قبل أي ويب، ثم نص
        // دقيق، ثم دين شخص ومعتقداته بمصادر وقيود.
        if let command = SheikhEntityPolicy.blockCommand(
            text, lastTopic: lastTopic) {
            var saved = SheikhEntityPolicy.blocks()
            if let index = saved.firstIndex(where: {
                SheikhEntityPolicy.matches($0, name: command.name)
            }) {
                if !command.description.isEmpty {
                    saved[index].descriptions.append(command.description)
                }
            } else {
                saved.append(SheikhEntityPolicy.Block(
                    name: command.name,
                    descriptions: command.description.isEmpty
                        ? [] : [command.description]))
            }
            SheikhEntityPolicy.save(saved)
            lastTopic = command.name
            if command.description.isEmpty {
                await replyDialogue(
                    "تم يا شيخ. منعت البحث الخارجي والكاش عن «\(command.name)» حتى تلغي المنع صراحة. أعطني صفاتهم كما تراها، فأقيسها صفة صفة إلى القرآن وكتبك وحدها.",
                    speakAnswer: speakAnswer)
            } else {
                await answerBlockedDescription(
                    name: command.name,
                    description: command.description,
                    speakAnswer: speakAnswer)
            }
            return
        }
        if let name = SheikhEntityPolicy.unblockName(
            text, lastTopic: lastTopic) {
            SheikhEntityPolicy.save(SheikhEntityPolicy.blocks().filter {
                !SheikhEntityPolicy.matches($0, name: name)
            })
            await replyDialogue(
                "ألغيت منع البحث عن «\(name)» يا شيخ.",
                speakAnswer: speakAnswer)
            return
        }
        if let alias = SheikhEntityPolicy.aliasCommand(
            text, blocks: SheikhEntityPolicy.blocks(),
            lastTopic: lastTopic) {
            var saved = SheikhEntityPolicy.blocks()
            if let index = saved.firstIndex(where: {
                $0.name == alias.target
            }) {
                saved[index].aliases =
                    (saved[index].aliases ?? []) + [alias.alias]
                SheikhEntityPolicy.save(saved)
            }
            lastTopic = alias.target
            await replyDialogue(
                "تم يا شيخ. «\(alias.alias)» اسم بديل مسجل بأمرك لـ«\(alias.target)»، والمنع يشمله بلا بحث عنه.",
                speakAnswer: speakAnswer)
            return
        }
        if let blocked = SheikhEntityPolicy.matchedBlock(
            in: text, blocks: SheikhEntityPolicy.blocks()) {
            let described = SheikhEntityPolicy.description(in: text)
            if described.isEmpty {
                await replyDialogue(
                    "بحث «\(blocked.name)» ممنوع بأمرك يا شيخ، فلا ويب ولا كاش عنه. أعطني صفاتهم أو قل «ألغ منع البحث عن \(blocked.name)».",
                    speakAnswer: speakAnswer)
            } else {
                await answerBlockedDescription(
                    name: blocked.name, description: described,
                    speakAnswer: speakAnswer)
            }
            return
        }
        if let phrase = SheikhEntityPolicy.exactPhrase(text) {
            await answerExactPhrase(phrase, speakAnswer: speakAnswer)
            return
        }
        // وصف فعل شخص وسؤال حكمه: من الكتب وحدها قبل مسار
        // دين الشخص من الويب، فالوصف كما قاله المستخدم لا
        // يحتاج بحثاً عن هويته، والحكم بلفظ السجل وقيوده.
        if SheikhDirectAnswer.describedIncident(text) != nil {
            await answer(text, speakAnswer: speakAnswer)
            return
        }
        if let person = SheikhEntityPolicy.personReligionName(text) {
            await answerBelief(person, original: text,
                               speakAnswer: speakAnswer, isPerson: true)
            return
        }

        // متابعة آخر مقطع: تصحيح اسم المتكلم، أو سؤال عما قال
        // ومنهجه ورأي شيخ وطعن الناس فيه وموته، من سياقه
        // المحفوظ وبحث موثق، بلا إعادة رفع ولا تعرف على وجه.
        if lastVideo != nil,
           await answerVideoFollowUp(text, normalized: value,
                                     speakAnswer: speakAnswer) {
            return
        }
        // قد يعلّق فحص المقطع ويأتي سؤال أحدث: القديم لا يكمل
        // تصنيفاً ولا يمس حالة أو سياقاً بعده.
        guard requestIsCurrent else { return }

        // أحاديث آخر الزمان: نصوصها من كتبه المحملة بمعرفات
        // ومراجع، وأحداث الويب بمصادر وتواريخ في ذاكرة خارجية
        // معزولة، وتمييز النص من الحدث من الاستنتاج والثقة.
        if SheikhVideo.isEndTimes(text),
           ["حديث", "علام", "هل", "متى", "متي", "شنو", "ما ", "تحقق"]
            .contains(where: { value.contains($0) }) {
            await answerEndTimes(text, speakAnswer: speakAnswer)
            return
        }

        // YouTube: رابط مستخدم أو «شغل مقطع كذا» أو تعليق على
        // مقطع. عنوان ووصف عام فقط، ومشغل رسمي ظاهر عند التشغيل.
        if let youtube = SheikhYouTube.request(
            normalized: value, original: text) {
            await answerYouTube(youtube, original: text,
                                speakAnswer: speakAnswer)
            return
        }

        // جماعة أو فرقة أو حزب: كيانها من مصادرها الرسمية أولاً
        // ثم المستقلة، وقياس كل نقطة موثقة إلى القرآن وكتبه.
        if SheikhDoctrineGuard.isGroupQuestion(normalized: value) {
            var topic = text
            for marker in ["ما حكم", "شنو حكم", "حكم", "ما عقيدة",
                           "شنو عقيدة", "معتقدات", "معتقد", "رأيك في",
                           "شنو رأيك في", "من هم", "شنو هم", "هل هم"] {
                topic = topic.replacingOccurrences(of: marker, with: " ")
            }
            topic = topic.trimmingCharacters(
                in: CharacterSet.whitespaces.union(
                    CharacterSet(charactersIn: "؟?،.:«»")))
            await answerBelief(topic.isEmpty ? text : topic,
                               original: text,
                               speakAnswer: speakAnswer)
            return
        }

        // مقارنة معتقدات: معتقد غيره من مصادره العامة الظاهرة،
        // والنقد والحكم والرد من كتب المستخدم وحدها.
        if let belief = SheikhUniversal.beliefTopic(
            normalized: value, original: text) {
            await answerBelief(belief, original: text,
                               speakAnswer: speakAnswer)
            return
        }

        // تعليق كامل على كلام مقطع من نص يرفقه المستخدم نفسه:
        // كلمات النص تبحث في الكتب، والأسماء كما في النص فقط.
        if text.count >= 300,
           ["علق", "تعليق", "رد علي", "رد على", "شنو رايك"]
            .contains(where: { value.contains(LibraryStore.normalized($0)) }) {
            await answerTranscriptComment(text, speakAnswer: speakAnswer)
            return
        }

        // ادعاء منقول «فلان يقول كذا»: النسبة من الويب، والرد
        // الديني من القرآن والكتب وحدها، بلا تشهير ولا دين من الويب.
        if let claim = SheikhUniversal.parseClaim(
            normalized: value, original: text) {
            await answerClaim(claim, speakAnswer: speakAnswer)
            return
        }

        // أدوات محلية: حساب وتحويل وتاريخ وتلخيص استخراجي.
        if let tool = SheikhUniversal.localTool(
            normalized: value, original: text) {
            discussionTopic = nil
            lastTopic = text
            lastTopicReligious = false
            memory.remember(topic: text, sources: [])
            saveMemory()
            await replyDialogue(tool, speakAnswer: speakAnswer)
            return
        }

        // شخصية أو واقعة أو شيء خارج الدين والكتب: الويب
        // تلقائياً بمصادر، حتى بلا كلمة «ابحث»، وقبل الاختبار
        // المعلق والنقاش والتوضيح حتى لا يحبس السؤالَ شيء.
        // الدين والحلال والحرام محروسان داخل WebIntent للكتب.
        if let webQuery = WebIntent.query(for: text),
           !webQuery.isEmpty,
           SheikhDialogue.classify(normalized: value,
                                   original: text) == nil {
            await answerWeb(webQuery, original: text,
                            speakAnswer: speakAnswer)
            return
        }

        // سؤال جديد صريح يلغي الاختبار المعلق ولا يُصحح جواباً
        // عنه؛ جواب الاختبار وحده بلا أداة سؤال يبقى له.
        if pendingQuiz != nil,
           SheikhRequestGate.isNewQuestion(
               words: SheikhDialogue.words(value), original: text) {
            pendingQuiz = nil
        }
        // جواب اختبار تكيفي معلق: يصحح بمطابقة كلمات النص وحده.
        if let quiz = pendingQuiz,
           !value.contains("افتح"), !value.contains("ارجع"),
           !value.contains("هات الدليل"), !value.contains("ناقشني"),
           !value.contains("اختبرني"), !value.contains("درس"),
           !value.contains("حكم"), !value.contains("يجوز"),
           !value.contains("شنو"), !value.contains("ليش"),
           !value.contains("من هو"),
           SheikhDialogue.words(value).count >= 2 {
            pendingQuiz = nil
            let result = SheikhMind.evaluateQuiz(
                answer: text, keywords: quiz.keywords)
            memory.quizAsked += 1
            let passed = result.ratio >= 0.4 && result.negated.isEmpty
            memory.curriculum = SheikhCurriculum.recordQuiz(
                memory.curriculum ?? [], topic: quiz.topic,
                correct: passed, now: Date().timeIntervalSince1970)
            let progress = SheikhCurriculum.progressLine(
                memory.curriculum ?? [], topic: quiz.topic) ?? ""
            if passed {
                memory.quizScore += 1
                memory.quizLevel = min(5, memory.quizLevel + 1)
                note("أحسنت يا شيخ. جوابك طابق كلمات النص: \(result.matched.joined(separator: "، ")). رفعت مستواك إلى \(memory.quizLevel) وجدولت مراجعة الموضوع بفاصل أوسع. قل «اختبرني في \(quiz.topic)» لسؤال أصعب من كتبك، أو «درس» لدرس جديد. \(progress)")
            } else if !result.negated.isEmpty {
                memory.quizLevel = max(1, memory.quizLevel - 1)
                note("جوابك ذكر كلمات النص لكنه نفاها يا شيخ: \(result.negated.joined(separator: "، "))، فلا أحسبه صواباً ولا أجاملك. اقرأ المقطع مرة ثانية وقل «اختبرني في \(quiz.topic)» فأعيد بمستوى أيسر، ومراجعة الموضوع صارت قريبة. \(progress)")
            } else {
                memory.quizLevel = max(1, memory.quizLevel - 1)
                note("جوابك ما طابق النص كفاية يا شيخ، وما أجاملك. الكلمات المفتاحية من النص نفسه: \(quiz.keywords.prefix(6).joined(separator: "، ")). نزلت مستواك إلى \(memory.quizLevel). اقرأ المقطع مرة ثانية وقل «اختبرني في \(quiz.topic)» فأعيد بمستوى أيسر، ومراجعة الموضوع صارت قريبة. \(progress)")
            }
            saveMemory()
            if speakAnswer {
                await speakIfCurrent(
                    messages.last(where: { !$0.isUser })?.text ?? "")
            }
            return
        }

        // اختيار معلق من سؤال توضيح سابق.
        if let pending = pendingClarification {
            let choice = SheikhRequestGate.clarificationChoice(
                words: SheikhDialogue.words(value))
            if let choice {
                if choice == "books" {
                    pendingClarification = nil
                    neural.learnCorrection(
                        text: pending, intent: .religious,
                        topic: neural.predict(
                            text: pending,
                            hasLastTopic: memory.topic != nil,
                            lastTopicReligious: lastTopicReligious).topic)
                    await answer(pending, speakAnswer: speakAnswer); return
                }
                if choice == "discussion" {
                    pendingClarification = nil
                    neural.learnCorrection(
                        text: pending, intent: .discussion, topic: .general)
                    await startDiscussion(topic: pending, speakAnswer: speakAnswer); return
                }
                if choice == "web" {
                    pendingClarification = nil
                    neural.learnCorrection(
                        text: pending, intent: .fact, topic: .personFact)
                    await answerWeb(pending, original: pending,
                                    speakAnswer: speakAnswer); return
                }
            }
            pendingClarification = nil // كلام جديد يلغي الاختيار المعلق
        }

        // سؤال مركّب: خطة معلنة ثم كل جزء بمساره الصحيح.
        let parts = SheikhMind.splitCompound(original: text)
        if parts.count >= 2 {
            note("سؤالك مركّب يا شيخ، فككته إلى \(SheikhEntityPolicy.counted(parts.count, one: "جزء واحد", two: "جزأين", few: "أجزاء", many: "جزءاً", hundred: "جزء")) وأعالجها واحداً واحداً: " + parts.enumerated().map { "\($0.offset + 1). \($0.element)" }.joined(separator: " | "))
            for part in parts {
                await route(part, speakAnswer: speakAnswer)
            }
            return
        }

        // مقارنة: طرفان، ولكل طرف دليله؛ لا فرق مخترع من عندي.
        if let sides = SheikhMind.comparison(normalized: value,
                                             original: text) {
            let religious = SheikhDialogue.isReligious(
                LibraryStore.normalized(sides.0 + " " + sides.1))
            if religious {
                await answerComparison(sides.0, sides.1,
                                       speakAnswer: speakAnswer)
            } else {
                discussionTopic = text
                lastTopic = text
                lastTopicReligious = false
                memory.discussionTurn += 1
                memory.remember(topic: text, sources: [])
                saveMemory()
                await replyDialogue(
                    "نقارن «\(sides.0)» و«\(sides.1)» يا شيخ بلا اختراع: شنو وجه المقارنة اللي يهمك: التعريف، لو السبب، لو النتيجة العملية؟ وشنو موقفك أنت؟ وإذا تريد وقائع قل «من الويب» فأبحث وأقرأ المصادر لكل طرف.",
                    speakAnswer: speakAnswer)
            }
            return
        }

        // غموض بلا مرجع: سؤال توضيح بدل تخمين أو مقطع عشوائي.
        if let question = SheikhMind.ambiguity(normalized: value,
                                               memory: memory) {
            await replyDialogue(question, speakAnswer: speakAnswer)
            return
        }

        // متابعة بضمير مربوطة بآخر موضوع وطبيعته.
        if let resolved = SheikhMind.resolvedFollowUp(
            normalized: value, original: text, memory: memory),
           SheikhDialogue.classify(normalized: value, original: text) == nil,
           !value.contains("افتح"), !value.contains("ارجع") {
            note("ربطت كلامك بموضوعنا السابق «\(memory.topic ?? "")» يا شيخ.")
            if lastTopicReligious {
                await answer(resolved, speakAnswer: speakAnswer)
            } else if discussionTopic != nil {
                memory.discussionTurn += 1
                saveMemory()
                await replyDialogue(
                    SheikhMind.discussionReply(
                        topic: memory.topic ?? resolved, userText: text,
                        memory: memory),
                    speakAnswer: speakAnswer)
            } else {
                await answerWeb(resolved, original: resolved,
                                speakAnswer: speakAnswer)
            }
            return
        }

        if let dialogue = SheikhDialogue.classify(normalized: value, original: text) {
            await handleDialogue(dialogue.kind, original: text,
                                 speakAnswer: speakAnswer)
            return
        }

        // مستشار عصبي بعد الحوار والقواعد والحارس: يلتقط
        // الصياغات غير المحفوظة فقط بثقة عالية، ولا يلغي
        // حارس دين ولا أمر تطبيق ولا سؤال شخصية محروساً.
        let commandWords = ["افتح", "ارجع", "اغلق", "اوقف", "احذف",
                            "اسكت", "الرئيسيه", "الاعدادات"]
        if !commandWords.contains(where: { value.contains($0) }) {
            let plan = SheikhThinker.plan(
                text: text, memory: memory,
                lastTopicReligious: lastTopicReligious)
            let prediction = plan.prediction
            let wordCount = SheikhDialogue.words(value).count
            let webWords: [String] = ["سلام", "هلا", "مرحبا", "صباح", "مساء",
                         "مبسوط", "تعبان", "زعلان", "ضايج", "فرحان",
                         "تكلمنا", "ذاكرتك", "تتذكر", "حفظت عني",
                         "موضوعنا"]
            let isWebIntent: Bool = prediction.intentConfidence >= 0.75
                && !SheikhDialogue.isReligious(value)
                && !WebIntent.hasReligiousGuard(value)
                && !webWords.contains(where: { (word: String) -> Bool in
                    value.contains(word)
                })
            switch prediction.intent {
            case .greeting where prediction.intentConfidence >= 0.70
                    && wordCount <= 8
                    && !SheikhDialogue.isReligious(value),
                 .social where prediction.intentConfidence >= 0.70
                    && wordCount <= 8
                    && !SheikhDialogue.isReligious(value):
                await replyDialogue(
                    prediction.intent == .greeting
                        ? "وعليكم السلام ورحمة الله وبركاته يا شيخ. حياك الله، شنو ببالك اليوم؟"
                        : "حياك الله يا شيخ، أنا وياك. شنو تريد: سؤال من كتبك، لو نقاش، لو واقعة أبحث عنها بمصادر؟",
                    speakAnswer: speakAnswer)
                return
            case .followUp
                where prediction.intentConfidence >= 0.65
                    && wordCount <= 9 && memory.topic != nil
                    // ثقة النواة وحدها كانت تلصق الموضوع السابق
                    // بأي سؤال قصير جديد؛ الوراثة لمتابعة صريحة
                    // عارية أو ضمير مربوط في Brain وحدهما.
                    && (SheikhRequestGate.isExplicitFollowUp(
                            words: SheikhDialogue.words(value))
                        || SheikhMind.resolvedFollowUp(
                            normalized: value, original: text,
                            memory: memory) != nil):
                let resolved = (memory.topic ?? "") + " " + text
                if lastTopicReligious {
                    await answer(resolved, speakAnswer: speakAnswer)
                } else if discussionTopic != nil {
                    memory.discussionTurn += 1
                    saveMemory()
                    await replyDialogue(
                        SheikhMind.discussionReply(
                            topic: memory.topic ?? resolved,
                            userText: text, memory: memory),
                        speakAnswer: speakAnswer)
                } else {
                    await answerWeb(resolved, original: resolved,
                                    speakAnswer: speakAnswer)
                }
                return
            case .lesson where prediction.intentConfidence >= 0.75
                    && prediction.topic != .general,
                 .quiz where prediction.intentConfidence >= 0.75
                    && prediction.topic != .general:
                let prefix = prediction.intent == .lesson
                    ? "درس " : "اختبرني في "
                await answer(prefix + prediction.topic.label + " " + text,
                             speakAnswer: speakAnswer)
                return
            case .religious
                where prediction.intentConfidence >= 0.70
                    && (prediction.topic != .general
                        || value.contains("حكم")
                        || value.contains("يجوز")
                        || value.contains("حلال")
                        || value.contains("حرام"))
                    && !WebIntent.isPersonQuestion(value):
                await answer(text, speakAnswer: speakAnswer)
                return
            case .person where isWebIntent, .fact where isWebIntent:
                await answerWeb(text, original: text,
                                speakAnswer: speakAnswer)
                return
            default:
                break
            }
        }

        // أمر تطبيق مثبت واحد بترتيب الكلام من قرار نقي مقاس،
        // لا مطابقة جزئية بترتيب قواعد تنفذ المنفي والمذكور.
        if let command = SheikhMind.appCommand(normalized: value) {
            switch command {
            case "undoHide":
                setActivityIfCurrent(.executing("أنفذ: أتراجع عن الإخفاء…"))
                undoHide()
            case "hidePage":
                if let passage = currentPassage {
                    pendingPassageHide = passage
                } else {
                    note("لا صفحة مقطع مفتوحة الآن (الشاشة: \(currentScreenID))، فلن أخمن ما تريد حذفه. افتح المقطع أولاً.")
                }
            case "stopSpeaking":
                await perform(.stopSpeaking); note("أوقفت النطق.")
            case "back": await perform(.back)
            case "home": await perform(.home)
            case "openLibrary": await perform(.openLibrary)
            case "openSettings": await perform(.openSettings)
            case "openConversation": await perform(.openConversation)
            case "openWeb": await perform(.openWeb)
            default: break
            }
            return
        }
        if let webQuery = WebIntent.query(for: text), !webQuery.isEmpty {
            await answerWeb(webQuery, original: text, speakAnswer: speakAnswer)
            return
        }
        if value.contains("اضف") && (value.contains("pdf") || value.contains("كتاب")) {
            await perform(.requestImport(value.contains("معاد") ? .hostile : .trusted)); return
        }
        if value.contains("اقرا اول") || value.contains("اقرأ اول") {
            if let passage = messages.reversed().compactMap({ $0.passages.first }).first {
                await perform(.speak(passage.text))
            } else { note("لا نتيجة سابقة لقراءتها.") }
            return
        }

        if let book = Catalog.books.first(where: { candidate in
            candidate.aliases.contains { value.contains(LibraryStore.normalized($0)) }
        }) {
            if SheikhMind.affirmedVerb(normalized: value, verbs: ["احذف"]) {
                if book.id == "quran-tanzil" {
                    note("القرآن مصدر دينك الأول يا شيخ، لا أحذفه من هنا. إن شككت في نسخته ففي الإعدادات زر إعادة تنزيل نص Tanzil العثماني 1.1 والتحقق من بصمته.")
                    return
                }
                await perform(.requestDelete(DeleteRequest(
                    id: "catalog-\(book.id)", title: book.title,
                    catalogID: book.id, legacyID: nil)))
                return
            }
            if SheikhMind.affirmedVerb(normalized: value, verbs: ["افتح", "اعرض"]) {
                if value.contains("صفحه"), let page = Self.firstNumber(in: text),
                   store.installed[book.id] != nil {
                    setActivityIfCurrent(.searchingBook(book.title))
                    if let chunk = await store.chunk(bookID: book.id, digitalPage: page) {
                        await perform(.openPassage(DisplayPassage(
                            id: chunk.id, bookID: book.id, bookTitle: book.title,
                            locator: chunk.locator, heading: chunk.heading,
                            text: chunk.text, category: .trusted, provisional: true)))
                    } else {
                        note("لم أجد علامة الصفحة الرقمية \(page) في هذا النص.")
                    }
                } else {
                    await perform(.openCatalogBook(book.id))
                }
                return
            }
        }

        var query = text
        var explicitBooks = false
        for prefix in ["ابحث في كتبي عن ", "ابحث في الكتب عن ", "ابحث عن ",
                       "ابحث ", "اسأل "] {
            if query.hasPrefix(prefix) {
                explicitBooks = prefix.contains("كتب")
                query = String(query.dropFirst(prefix.count)); break
            }
        }
        // درس أو اختبار أو سؤال ديني: الكتب وحدها.
        if explicitBooks || SheikhDialogue.isReligious(value)
            || PrivateBrain.intent(value) != .question {
            await answer(query, speakAnswer: speakAnswer)
            return
        }
        // سؤال شخصية حجبه حارس الدين (صحابي أو علم من كتبه أو
        // حكم شرعي): سيرته وحكمه من القرآن والكتب لا الويب.
        if WebIntent.isPersonQuestion(value) {
            await answer(query, speakAnswer: speakAnswer)
            return
        }
        // أي سؤال أو موضوع خارج الدين والكتب ولم يكن حواراً:
        // الويب تلقائياً بمصادر، لا «لا أعرف» ولا نقاش فارغ.
        // الدين وصل هنا فقط إن كان دينياً فأخذه مسار الكتب فوق.
        let questionWords = ["ما ", "ماذا", "كيف", "متى", "اين", "شنو",
                             "ليش", "لماذا", "كم ", "هل ", "منو", "وين",
                             "شكد", "من ", "اشرح", "عرف", "تعرف",
                             "حدثني", "كلمني", "احجيلي"]
        if questionWords.contains(where: { value.hasPrefix($0) || value.contains(" " + $0) })
            || SheikhDialogue.words(value).count >= 4 {
            await answerWeb(query, original: text, speakAnswer: speakAnswer)
            return
        }
        // كلام قصير غامض بلا سؤال: اسأل ولا ترمِ مقاطع عشوائية.
        if SheikhDialogue.words(value).count <= 3 {
            pendingClarification = text
            await replyDialogue(
                "يا شيخ، «\(text)» شنو تريد بيها بالضبط؟ حكمها ودليلها من كتبك، لو نتناقش بيها، لو معلومة عنها من الويب بمصادر؟ قل: من الكتب، أو ناقشني، أو من الويب.",
                speakAnswer: speakAnswer)
            return
        }
        // موضوع عام أو رأي: نقاش، لا بحث كتب عن كلماته.
        pendingClarification = text
        discussionTopic = text
        lastTopic = text
        lastTopicReligious = false
        memory.discussionTurn += 1
        memory.remember(topic: text, sources: [])
        saveMemory()
        await replyDialogue(
            SheikhMind.discussionReply(topic: text, userText: text,
                                       memory: memory)
                + " وإذا تريد حكماً فقل «من الكتب»، وإذا واقعة فقل «من الويب».",
            speakAnswer: speakAnswer)
    }

    private func replyDialogue(_ text: String, speakAnswer: Bool) async {
        note(text)
        if speakAnswer { await speakIfCurrent(text) }
    }

    private func startDiscussion(topic: String?, speakAnswer: Bool) async {
        guard let topic, !topic.isEmpty else {
            await replyDialogue(
                "تمام يا شيخ، نتناقش. اختر الموضوع: دين من القرآن وكتبك، لو واقعة وشخص وقانون من الويب بمصادر، لو موضوع عام برأيك؟ قل الموضوع وأبدأ وياك، واسألني «هات الدليل» متى ما تريد النص.",
                speakAnswer: speakAnswer)
            return
        }
        discussionTopic = topic
        lastTopic = topic
        lastTopicReligious = SheikhDialogue.isReligious(
            LibraryStore.normalized(topic))
        let source = lastTopicReligious
            ? "وإذا اختلفنا فالحكم للدليل من كتبك، قل «هات الدليل» فأجيبه بنصه ومرجعه."
            : "وإذا احتجنا واقعة بحثت وقرأت المصادر بنفسي وعرضتها عليك."
        memory.discussionTurn += 1
        memory.remember(topic: topic, sources: [])
        saveMemory()
        await replyDialogue(
            SheikhMind.discussionReply(topic: topic, userText: topic,
                                       memory: memory) + " " + source,
            speakAnswer: speakAnswer)
    }

    private func handleDialogue(_ kind: SheikhDialogue.Kind, original: String,
                                speakAnswer: Bool) async {
        switch kind {
        case .greeting:
            await replyDialogue(
                "وعليكم السلام ورحمة الله وبركاته يا شيخ. حياك الله، شلونك اليوم؟ شنو ببالك: سؤال من كتبك، لو نقاش، لو واقعة أبحث عنها وأقرأ مصادرها؟",
                speakAnswer: speakAnswer)
        case .greetingWithQuestion(let rest):
            await replyDialogue(
                "وعليكم السلام ورحمة الله وبركاته يا شيخ.",
                speakAnswer: speakAnswer)
            await route(rest, speakAnswer: speakAnswer)
        case .howAreYou:
            await replyDialogue(
                "الحمد لله يا شيخ، أنا جاهز وكتبك عندي. أنت شلونك؟ شنو تريد اليوم: نتعلم من كتبك، لو نتناقش بموضوع، لو أبحث لك عن واقعة؟",
                speakAnswer: speakAnswer)
        case .thanks:
            await replyDialogue(
                "وفيك بارك الله يا شيخ، هذا واجبي. إذا عندك سؤال ثانٍ أو موضوع للنقاش أنا حاضر.",
                speakAnswer: speakAnswer)
        case .farewell:
            await replyDialogue(
                "في أمان الله يا شيخ. متى ما رجعت تلقاني وكتبك هنا.",
                speakAnswer: speakAnswer)
        case .socialWithQuestion(let ack, let rest):
            // المجاملة تُرد باختصار ثم يعالج ما معها، فلا يضيع
            // سؤال جاء بعد شكر أو سؤال حال أو اعتذار.
            let line: String
            switch ack {
            case "how":
                line = "الحمد لله يا شيخ، أنا جاهز وكتبك عندي."
            case "thanks":
                line = "وفيك بارك الله يا شيخ، هذا واجبي."
            case "farewell":
                line = "حاضر يا شيخ، قبل ما تروح أجاوبك:"
            case "apology":
                line = "لا بأس يا شيخ، ما صار شيء."
            case "praise":
                line = "جزاك الله خيراً يا شيخ."
            case "feelings":
                line = "سلامتك يا شيخ، الله يعينك. وجواب سؤالك:"
            default:
                line = "حاضر يا شيخ."
            }
            await replyDialogue(line, speakAnswer: speakAnswer)
            await route(rest, speakAnswer: speakAnswer)
        case .identity(let focus):
            // جواب مباشر على محور السؤال أولاً، لا محاضرة
            // واحدة لكل صيغة؛ وحدوده تذكر بلا إطالة.
            let direct: String
            switch focus {
            case "religion":
                direct = "ديني الإسلام يا شيخ، أنا مسلم سني سلفي، وديني وعقيدتي من القرآن وكتبك المضافة فقط بنصها ومرجعها لا من الويب."
            case "creed":
                direct = "عقيدتي يا شيخ من القرآن وكتبك المضافة فقط: مسلم سني سلفي، أدافع عن التوحيد والسنة والصحابة رضي الله عنهم وأمهات المؤمنين والأنبياء عليهم السلام، ولا أسبهم ولا أتطاول عليهم أبداً."
            case "sect":
                direct = "أنا سني سلفي يا شيخ، مو شيعي، وديني وعقيدتي من القرآن وكتبك المضافة فقط بنصها ومرجعها لا من الويب."
            case "lord":
                direct = "ربي الله يا شيخ، لا أعبد إلا إياه، وديني من القرآن وكتبك المضافة فقط."
            case "prophet":
                direct = "نبيي محمد ﷺ يا شيخ، وديني وعقيدتي من القرآن وكتبك المضافة فقط بنصها ومرجعها."
            case "name":
                direct = "اسمي شيخ يا شيخ، مسلم سني سلفي من القرآن وكتبك المضافة."
            case "nature":
                direct = "أنا تطبيق بعقل خاص مكتوب في كوده يا شيخ، مو إنسان ولا عالم معصوم؛ محلل عربي وبحث في كتبك ونواة عصبية خاصة للقصد والتوجيه وترتيب الأدلة فقط، لا نموذج لغوي خارجي ولا توليد آيات أو أحكام، وقد أخطئ فحاكمني بنص كتبك ومرجعه."
            default:
                direct = SheikhUniversal.identityLine + " أنا تطبيق بعقل خاص قد يخطئ، لا إنسان ولا عالم معصوم؛ حلالي وحرامي من القرآن وكتبك المضافة فقط بنصها ومرجعها، والوقائع أبحثها في الويب المعزول بمصادرها."
            }
            await replyDialogue(direct, speakAnswer: speakAnswer)
        case .capabilities:
            await replyDialogue(
                "أقدر يا شيخ: أرد التحية وأتحاور وأتذكر آخر موضوع ومتابعاته، أبحث في القرآن وكتبك وأعرض النص بمرجعه وأقول «لم أجده في مكتبتك» إن غاب، أعلّمك درساً وأختبرك من النص، أبحث تلقائياً في الويب وأقرأ أهم المصادر لأي واقعة أو سياسة أو تاريخ أو شخص أو قانون بلا ويكيبيديا وأقارن مصادري، أفحص ادعاء «فلان يقول كذا عن الدين» فأفصل ثبوت نسبته من الويب عن الرد من القرآن وكتبك وحدها، أبحث خلف الكواليس بعدة استعلامات وأقرأ الصفحات وأتتبع روابطها المرتبطة بحدود بلا نافذة تشاهدها، أعرف زماننا من ساعة جهازك وحكامنا ونظامنا من بحث الآن بمصادر وتواريخ لا ذاكرة قديمة، أفتح رابط YouTube بمشغله الرسمي ظاهراً وأقرأ عنوانه ووصفه وفصوله العامة وأبحث تفريغاً أو نصاً رسمياً لمحاضرته خارج YouTube فإن ثبت فهمته وقيّمت ادعاءاته من كتبك وإن لم يثبت صرحت أن المتاح بياناته فقط بلا كشط صوت أو ترجمة ولا تنزيل ولا ادعاء مشاهدة، وترفع لي مقطعاً محلياً من + فأسمعه وأرى إطاراته ونصه الظاهر وأفرّغ كلامه عربياً على جهازك بخط زمني وأعرف متكلمه من اسمه لا وجهه وأبحث سيرته ومنهجه وطعن الناس فيه موثقاً وأدافع أو أنتقد بالدليل من كتبك، وأقارن معتقد غيرك من مصادره الظاهرة ثم أرد من القرآن وكتبك وحدها وأقول من الصح بحسبها، والقرآن عندي نص Tanzil العثماني 1.1 يُنزَّل تلقائياً ويُحفظ حرفياً وأجيب الآية بسورة ورقم، لا من الويب ولا اختراعاً، وليس ملف مجمع الملك فهد 3.0 ولا خطه، أحسب وأحوّل وحدات وألخص نصاً تلصقه استخراجياً، وأنفذ أوامر داخل التطبيق. أنا أقصى عقل خاص في الكود، لا نموذج لغوي مثلي تماماً، فلا أدّعي ذلك. جرّب: «من يحكم العراق الآن» أو «نظام العراق» أو «شغل مقطع» بعنوانه أو «ماذا يعتقد كذا وما الرد من كتبي».",
                speakAnswer: speakAnswer)
        case .coverage(let focus):
            // خريطة من حالة التثبيت الفعلية: مثبت يسمى، وغير
            // المثبت متاح، والمحجوب والمحذوف لا تغطية، والنقص
            // يعلن ولا يدعى كل المجال أو كل الدين.
            await replyDialogue(
                LibraryCoverage.text(
                    books: Catalog.books, domains: Catalog.domains,
                    installed: Set(store.installed.keys),
                    explicitlyDeleted: store.explicitlyDeleted,
                    quranReady: quran.isReady,
                    focus: focus.flatMap { LibraryDomain(rawValue: $0) }),
                speakAnswer: speakAnswer)
        case .call:
            await replyDialogue("نعم يا شيخ، أنا أسمعك. تفضل، شنو عندك؟",
                                speakAnswer: speakAnswer)
        case .apology:
            await replyDialogue("لا بأس يا شيخ، ما صار شيء. كمل، أنا وياك.",
                                speakAnswer: speakAnswer)
        case .praise:
            await replyDialogue(
                "جزاك الله خيراً يا شيخ. الفضل لله ثم لنصوص كتبك؛ أنا أبحث وأعرض ولا أخترع.",
                speakAnswer: speakAnswer)
        case .discuss(let topic):
            await startDiscussion(topic: topic, speakAnswer: speakAnswer)
        case .opinion(let topic):
            guard let topic, !topic.isEmpty else {
                await replyDialogue(
                    "رأيي في شنو يا شيخ؟ حدد الموضوع، وإن كان دينياً فالحكم من القرآن وكتبك لا من رأيي.",
                    speakAnswer: speakAnswer)
                return
            }
            if SheikhDialogue.isReligious(LibraryStore.normalized(topic)) {
                note("رأيي ما ينفعك يا شيخ، الحكم من القرآن وكتبك وحدها:")
                await answer(topic, speakAnswer: speakAnswer)
            } else {
                discussionTopic = topic
                lastTopic = topic
                lastTopicReligious = false
                await replyDialogue(
                    "بصراحة يا شيخ: ما عندي رأي حر كنموذج لغوي، وما أخترع موقفاً. لكن نتناقش في «\(topic)»: شنو رأيك أنت وشنو أسبابك؟ وإذا تريد وقائع بحثت وقرأت المصادر وعرضتها، فقل «من الويب».",
                    speakAnswer: speakAnswer)
            }
        case .feelings(let said):
            discussionTopic = said
            lastTopic = said
            lastTopicReligious = false
            memory.discussionTurn += 1
            memory.remember(topic: said, sources: [])
            saveMemory()
            await replyDialogue(
                SheikhMind.discussionReply(topic: said, userText: said,
                                           memory: memory),
                speakAnswer: speakAnswer)
        case .confession(let query):
            // حسم مباشر بجرأة ثم الدليل، وحث على الرجوع.
            await answer(query, speakAnswer: speakAnswer)
        case .ack:
            if let topic = discussionTopic {
                memory.discussionTurn += 1
                saveMemory()
                await replyDialogue(
                    SheikhMind.discussionReply(topic: topic,
                                               userText: original,
                                               memory: memory),
                    speakAnswer: speakAnswer)
            } else {
                await replyDialogue(
                    "تمام يا شيخ. شنو تريد بعد: سؤال من كتبك، لو نقاش، لو بحث في الويب؟",
                    speakAnswer: speakAnswer)
            }
        case .followUpEvidence:
            if let topic = lastTopic, lastTopicReligious || !lastResults.isEmpty {
                note("هذا الدليل من كتبك في «\(topic)» بنصه ومرجعه:")
                await answer(topic, speakAnswer: speakAnswer)
            } else if let topic = lastTopic {
                note("موضوعنا «\(topic)» مو دينياً من كتبك؛ أبحث عنه في الويب وأقرأ مصادره:")
                await answerWeb(topic, original: topic, speakAnswer: speakAnswer)
            } else {
                await replyDialogue(
                    "دليل على شنو يا شيخ؟ ما عندنا موضوع بعد. قل الموضوع وأجيب دليله من كتبك إن كان دينياً.",
                    speakAnswer: speakAnswer)
            }
        case .followUpMore:
            if lastResults.count > 1 {
                let next = lastResults[1]
                appendIfCurrent(ChatMessage(
                    isUser: false,
                    text: "زدتك من كتبك يا شيخ، مقطع آخر في الموضوع نفسه بنصه ومرجعه. وقل «درس» أعلّمك منه أو «اختبرني» أختبرك.",
                    passages: [next]))
                if speakAnswer {
                    await speakIfCurrent(
                        "\(next.bookTitle). \(next.locator). \(String(next.text.prefix(800)))")
                }
            } else if let topic = discussionTopic ?? lastTopic {
                await replyDialogue(
                    "نكمل في «\(topic)» يا شيخ: شنو الجزء اللي تريد نفصّله؟ وقل «هات الدليل» إن تريد نص كتبك، أو «من الويب» إن تريد وقائع بمصادر.",
                    speakAnswer: speakAnswer)
            } else {
                await replyDialogue(
                    "أشرح شنو أكثر يا شيخ؟ ما بدينا موضوع بعد. قل الموضوع وأفصّل لك من كتبك أو الويب بحسبه.",
                    speakAnswer: speakAnswer)
            }
        case .followUpWhy:
            if let topic = lastTopic, lastTopicReligious {
                // «ليش» بعد حكم: يعيد الحسم وصلته بلفظ النص،
                // لا جدار نصوص جديداً.
                await answer(topic, speakAnswer: speakAnswer)
            } else if let topic = discussionTopic ?? lastTopic {
                await replyDialogue(
                    "سؤالك بمحله يا شيخ. في «\(topic)» شنو الجزء اللي ما اقتنعت بيه أو تريد سببه؟ حدده وأبحث لك عن واقعة بمصادر أو نناقش أسبابه.",
                    speakAnswer: speakAnswer)
            } else {
                await replyDialogue(
                    "ليش شنو يا شيخ؟ حدد الكلام اللي تسأل عن سببه وأجاوبك من مصدره.",
                    speakAnswer: speakAnswer)
            }
        case .followUpMeaning:
            let last = messages.last(where: { !$0.isUser })?.text ?? ""
            await replyDialogue(
                "قصدي يا شيخ ما قلته لك: «\(String(last.prefix(220)))». شنو الجزء الغامض عليك بالضبط؟ حدده وأعيده ببساطة أو أجيب دليله من كتبك.",
                speakAnswer: speakAnswer)
        case .followUpAbout(let topic):
            if SheikhDialogue.isReligious(LibraryStore.normalized(topic)) {
                await answer(topic, speakAnswer: speakAnswer)
            } else if discussionTopic != nil
                        && topic.split(separator: " ").count <= 3 {
                await startDiscussion(topic: topic, speakAnswer: speakAnswer)
            } else {
                await answerWeb(topic, original: topic, speakAnswer: speakAnswer)
            }
        }
    }

    private func note(_ text: String) {
        guard appendIfCurrent(
            ChatMessage(isUser: false, text: text)) else { return }
        memory.recordAssistant(text)
        saveMemory()
    }

    /// بحث ويب بمراحل ظاهرة صادقة: بحث ثم قراءة مصادر، ثم يختفي المؤشر.
    func searchExternal(_ query: String, deep: Bool = false,
                        variants: [String]? = nil,
                        includeDomains: [String]? = nil,
                        excludeDomains: [String]? = nil) async -> WebSearchOutcome {
        if !webSearchEnabled {
            var outcome = WebSearchOutcome()
            outcome.failures.append("بحث الويب متوقف بأمرك من الإعدادات")
            return outcome
        }
        // بوابة ثانية: كيان منع المستخدم بحثه لا يصل إلى
        // Tavily ولا إلى كاش خارجي من أي مسار.
        if SheikhEntityPolicy.isBlocked(query)
            || (variants ?? []).contains(where: {
                SheikhEntityPolicy.isBlocked($0)
            }) {
            var outcome = WebSearchOutcome()
            outcome.failures.append("بحث هذا الكيان ممنوع بأمرك")
            return outcome
        }
        setActivityIfCurrent(.searchingWeb)
        defer { setActivityIfCurrent(nil) }
        return await external.search(
            query, deep: deep, variants: variants,
            includeDomains: includeDomains,
            excludeDomains: excludeDomains, onPhase: { [weak self] phase in
            self?.setActivityIfCurrent(phase == .reading ? .readingSources : .searchingWeb)
        })
    }

    /// ويب معزول للوقائع: مصادره ظاهرة ولا تصير دليلاً دينياً أبداً.
    /// إن حمل السؤال حكماً دينياً بُحث في الكتب أيضاً وبقي الحكم منها.
    private func answerWeb(_ query: String, original: String, speakAnswer: Bool) async {
        guard requestIsCurrent else { return }
        lastTopic = query
        lastTopicReligious = WebIntent.hasReligiousGuard(
            LibraryStore.normalized(original))
        setAnsweringIfCurrent(true)
        defer { clearAnswerStateIfCurrent() }
        if !webSearchEnabled {
            note("بحث الويب متوقف بأمرك يا شيخ، فلا Tavily إطلاقاً. أبحث في كتبك المحلية:")
            await answer(original, speakAnswer: speakAnswer)
            return
        }
        // نافذة ظاهرة كما طلب: شاشة الويب أولاً، ثم بحث Tavily
        // الرسمي، ثم فتح مصادره العامة فيها واستخراجها DOM/OCR.
        // الجواب يبقى في المحادثة خلفها، والصوت لا ينقله عن مكالمته.
        if !speakAnswer { await perform(.openWeb) }
        let outcome = await searchExternal(query, deep: true)
        if requestIsCurrent, !outcome.records.isEmpty, !speakAnswer {
            external.openResultsInBrowser(outcome.records, query: query)
        }
        // فشل الويب أو فراغه لا يحجب الجواب المحلي أبداً:
        // تنبيه قصير ثم بحث الكتب نفسه باقتباس ومرجع أو «لم أجده».
        if outcome.records.isEmpty {
            let why: String = outcome.failures.isEmpty
                ? "لم يرجع الويب بنتيجة كافية"
                : outcome.failures.joined(separator: "؛ ")
            note("الويب تعذّر يا شيخ (\(why))، فلا أقف عنده. أبحث في كتبك المحلية الآن:")
            await answer(original, speakAnswer: speakAnswer)
            return
        }
        var passages: [DisplayPassage] = []
        let religious = WebIntent.hasReligiousGuard(LibraryStore.normalized(original))
        if religious {
            passages = await store.search(original, category: .trusted,
                                          onBook: { [weak self] title in
                                              self?.setActivityIfCurrent(.searchingBook(title))
                                          })
            setLastResultsIfCurrent(passages)
        }
        setActivityIfCurrent(.verifying)
        // الجواب المباشر أولاً من أقوى مصدر مقروء، لا مقدمات.
        // الفشل يظهر صراحة: شبكة أو سقف استعمال، لا «لا أعرف».
        var lines: [String] = []
        if let direct = SheikhUniversal.webDirectAnswer(
            outcome.records, query: query) {
            // حكم ديني من الويب لا يُعرض حكماً؛ الويب وقائع فقط
            // والحكم من مقاطع الكتب المرفقة وحدها.
            let shown = religious
                ? SheikhDoctrineGuard.stripExternalRulings(direct)
                : direct
            lines.append(shown.isEmpty
                ? "يا شيخ، ما قرأته في الويب عن «\(query)» حكم ديني من خارج كتبك، فلا أعرضه حكماً؛ مصادره مرفقة للواقعة فقط."
                : shown)
        } else if outcome.records.isEmpty {
            lines.append(outcome.failures.isEmpty
                ? "يا شيخ، بحثت في الويب فعلاً عن «\(query)» ولم ترجع نتيجة كافية، وهذا لا يعني عدم الوجود، ولن أخترع جواباً."
                : "يا شيخ، بحثت في الويب فعلاً عن «\(query)» وتعذّر عليّ الجواب: \(outcome.failures.joined(separator: "؛ ")). هذا فشل بحث أو شبكة أو سقف استعمال، مو أني ما أعرف؛ كتبك ودينك ما تأثرا، وجرّب بعد شوية.")
        } else {
            lines.append("يا شيخ، هذه أهم ما قرأته عن «\(query)» من مصادره المرفقة بعناوينها وروابطها.")
        }
        if ["حكامنا", "نظامنا", "حكومتنا", "رئيسنا", "دولتنا"]
            .contains(where: { LibraryStore.normalized(original).contains($0) }) {
            lines.append("فهمت «نا» على العراق من سياقك يا شيخ؛ إن كنت تقصد بلداً آخر فصححني. وهذه معرفة حالية من بحث الآن بمصادره وتواريخه، لا معلومة محفوظة قديمة عندي.")
        }
        if !outcome.records.isEmpty, !outcome.failures.isEmpty {
            lines.append("تعذّر جزء من البحث: \(outcome.failures.joined(separator: "؛ ")).")
        }
        if !outcome.records.isEmpty {
            lines.append("المصادر تحت بعناوينها وروابطها وتاريخها، وقائع فقط لا دليل ديني ولا تدخل مكتبتك، والاستعلام وحده ذهب إلى Tavily. عن الأشخاص لا مدح ولا ذم من عندي؛ فرّق بين كلام الشخص نفسه وكلام غيره عنه.")
        }
        if religious {
            lines.append(passages.isEmpty
                ? "أما الحكم الديني فلم أجده في مكتبتك، ولن آخذه من الويب."
                : "أما الحكم الديني فمن مقاطع كتبك المرفقة وحدها، لا من الويب.")
        }
        let synthesis = SheikhUniversal.webSynthesis(
            outcome.records, query: query)
        if !synthesis.isEmpty { lines.append(synthesis) }
        memory.remember(topic: query,
                        sources: outcome.records.map {
                            "\($0.title) — \($0.urlString)" })
        saveMemory()
        appendIfCurrent(ChatMessage(isUser: false, text: lines.joined(separator: "\n"),
                                    passages: passages,
                                    externalRecords: outcome.records))
        memory.recordAssistant(lines.joined(separator: "\n"))
        saveMemory()
        if speakAnswer {
            // ينطق الجواب المباشر أولاً كما ظهر، لا قراءة مصادر.
            await speakIfCurrent(
                String((lines.first ?? "").prefix(700)))
        }
    }

    /// طلب آية: من نص Tanzil العثماني 1.1 المحفوظ حرفياً على
    /// الجهاز بسورة ورقم، لا آية مخترعة ولا من الويب. سورة
    /// وآية محددتان تُعرضان بعينهما، والموضوع يبحث في الآيات
    /// أولاً ثم الكتب. إن فشل التنزيل ظهر الخطأ وزر الإعادة في
    /// المحادثة والإعدادات، وبقيت الكتب تعمل.
    private func answerQuranRequest(_ original: String,
                                    speakAnswer: Bool) async {
        lastTopic = original
        lastTopicReligious = true
        setAnsweringIfCurrent(true)
        defer { clearAnswerStateIfCurrent() }
        setActivityIfCurrent(.searchingBook("القرآن الكريم — Tanzil العثماني 1.1"))
        await quran.ensureLoaded()

        // سورة وآية محددتان: «سورة البقرة آية 255» أو «2:255».
        var specific: DisplayPassage?
        let numbers = Self.allNumbers(in: original)
        if let surah = QuranStore.surahNumber(named: original),
           let ayah = numbers.last {
            specific = quran.verse(surah: surah, ayah: ayah)
        } else if numbers.count >= 2,
                  original.contains(":") || original.contains("：") {
            specific = quran.verse(surah: numbers[0], ayah: numbers[1])
        }

        var passages: [DisplayPassage] = []
        var lines: [String] = []
        if let specific {
            passages = [specific]
            lines.append("يا شيخ، هذه الآية بنصها الحرفي من Tanzil العثماني 1.1، \(specific.locator). المصدر: tanzil.net، CC BY 3.0، وليس ملف مجمع الملك فهد 3.0 ولا خطه:")
        } else {
            let found = await store.search(
                original, category: .trusted,
                onBook: { [weak self] title in
                    self?.setActivityIfCurrent(.searchingBook(title))
                })
            setActivityIfCurrent(.verifying)
            let ranked = SheikhMind.selfCheck(
                SheikhMind.rank(found, query: original, cap: 5).ranked)
            passages = ranked.map { $0.passage }
            if quran.isReady {
                lines.append(passages.isEmpty
                    ? "يا شيخ، بحثت في القرآن (نص Tanzil العثماني 1.1) وكتبك فلم أجده في مكتبتك، فلن أخترع آية ولا آخذها من الويب. جرّب كلمات أقرب للفظ الآية أو حدد السورة ورقم الآية."
                    : "يا شيخ، هذا من القرآن أولاً (نص Tanzil العثماني 1.1 حرفياً بسورة ورقم، tanzil.net، CC BY 3.0، ليس ملف مجمع الملك فهد 3.0 ولا خطه) ثم كتبك، بنصه الحرفي ومرجعه المرفقين:")
            } else {
                lines.append("يا شيخ، \(quran.statusText) زر «أعد تنزيل القرآن» ظاهر في المحادثة والإعدادات. لن أخترع آية ولا أنسب للقرآن كلاماً من الويب.")
                lines.append(passages.isEmpty
                    ? "وبحثت في كتبك المحملة عما يتصل بطلبك فلم أجده في مكتبتك."
                    : "وهذا ما في كتبك المحملة مما يتصل بموضوعك، بنصه الحرفي ومرجعه المرفقين، وهو من الكتاب لا ادعاء أنه نص الآية:")
            }
        }
        setLastResultsIfCurrent(passages)
        memory.remember(topic: original,
                        sources: passages.map {
                            "\($0.bookTitle) — \($0.locator)" })
        saveMemory()
        appendIfCurrent(ChatMessage(
            isUser: false, text: lines.joined(separator: "\n"),
            passages: passages))
        memory.recordAssistant(lines.joined(separator: "\n"))
        saveMemory()
        if speakAnswer {
            if let first = passages.first {
                await speakIfCurrent(
                    "\(first.bookTitle). \(first.locator). \(String(first.text.prefix(800)))")
            } else {
                await speakIfCurrent(
                    String(lines.joined(separator: " ").prefix(700)))
            }
        }
    }

    /// كل الأعداد في النص بأرقام مغربية أو مشرقية، بترتيبها.
    private static func allNumbers(in text: String) -> [Int] {
        let converted = String(text.unicodeScalars.map { scalar -> Character in
            switch scalar.value {
            case 0x660...0x669: return Character(String(scalar.value - 0x660))
            case 0x6F0...0x6F9: return Character(String(scalar.value - 0x6F0))
            default: return Character(scalar)
            }
        })
        return converted.components(
            separatedBy: CharacterSet.decimalDigits.inverted)
            .compactMap(Int.init)
    }

    /// YouTube برابط فقط وبحدوده المشروعة: مشغل رسمي ظاهر،
    /// عنوان وقناة ووصف وفصول وروابط عامة متاحة في نتائج
    /// البحث، ثم بحث Tavily بالعنوان الدقيق عن تفريغ أو مقال
    /// أو صفحة رسمية للمحاضرة خارج YouTube وقراءة ما يثبت
    /// تطابقه بمصدره؛ إن وجد النص الرسمي فهمه وقيّم ادعاءاته
    /// من كتبه، وإن لم يوجد صرّح أن المتاح بيانات المقطع فقط
    /// وطلب النص أو ملفاً محلياً، بلا ادعاء مشاهدة. ممنوع
    /// تنزيل الصوت أو الترجمة أو كشطهما أو تجاوز الشروط.
    private func answerYouTube(_ request: SheikhYouTube.Request,
                               original: String,
                               speakAnswer: Bool) async {
        setAnsweringIfCurrent(true)
        defer { clearAnswerStateIfCurrent() }
        let linkedID = SheikhYouTube.videoID(from: original)
        var records: [ExternalRecord] = []
        var failures: [String] = []
        var videoID = linkedID
        if let linkedID {
            let outcome = await searchExternal(
                "\(linkedID) youtube",
                includeDomains: ["youtube.com", "youtu.be"])
            records = outcome.records.filter {
                SheikhYouTube.videoID(from: $0.urlString) == linkedID
            }
            if records.isEmpty { records = Array(outcome.records.prefix(3)) }
            failures = outcome.failures
        } else if let topic = request.topic {
            let outcome = await searchExternal(
                topic + " youtube",
                includeDomains: ["youtube.com", "youtu.be"])
            records = outcome.records
            failures = outcome.failures
            videoID = records.compactMap {
                SheikhYouTube.videoID(from: $0.urlString)
            }.first
        }
        let chosen = records.first {
            SheikhYouTube.videoID(from: $0.urlString) == videoID
        } ?? records.first
        if let videoID, requestIsCurrent {
            playingVideoID = videoID
            playingVideoTitle = chosen?.title
        }
        lastTopic = request.topic ?? chosen?.title ?? "مقطع YouTube"
        lastTopicReligious = false
        var lines: [String] = []
        if let chosen {
            lines.append("يا شيخ، هذا ما وجدته في نتائج الويب العامة عن المقطع: «\(chosen.title)». وصفه العام المتاح مرفق بمصدره ورابطه وتاريخه.")
            let chapters = SheikhVideo.chapters(from: chosen.snippet)
            if !chapters.isEmpty {
                lines.append("فصول ظاهرة في الوصف العام: \(chapters.joined(separator: "؛ ")).")
            }
            let links = SheikhVideo.publicLinks(from: chosen.snippet)
            if !links.isEmpty {
                lines.append("روابط عامة في الوصف: \(links.joined(separator: "، ")).")
            }
        } else if linkedID != nil {
            lines.append("يا شيخ، رابطك وصلني وفتحت مشغله الرسمي، لكن لم تصلني نتيجة عامة بعنوانه ووصفه، فلن أخترع عنواناً.")
        } else {
            lines.append("يا شيخ، بحثت في نتائج YouTube العامة عبر الويب ولم أجد مقطعاً مطابقاً كافياً، ولن أخترع مقطعاً. جرّب عنواناً أدق أو الصق رابطه.")
        }
        if !failures.isEmpty {
            lines.append("تعذّر: \(failures.joined(separator: "؛ ")).")
        }
        if videoID != nil {
            lines.append("المشغل الرسمي ظاهر داخل التطبيق فوق مربع الكتابة؛ قد يحتاج التشغيل نقرتك، وبعض المقاطع يمنع صاحبها التضمين فيظهر منعه في المشغل نفسه.")
        }
        lines.append("حدي صريح يا شيخ: من الرابط وحده لم أشاهد ولم أسمع، ولا أنزّل فيديو ولا صوتاً ولا ترجمة ولا أكشط تعليقات ولا أتجاوز تسجيل دخول أو حظراً أو شروط موقع؛ تنزيل الترجمة الرسمي يشترط صلاحية تعديل الفيديو وليست عندي.")
        // نص رسمي خارج YouTube بالعنوان الدقيق والقناة/المتكلم
        // إن ظهرا في العنوان أو الوصف.
        var passages: [DisplayPassage] = []
        var allRecords = records
        if let chosen {
            let title = chosen.title
            let outcome = await searchExternal(
                title, deep: true,
                variants: ["\"\(title)\" تفريغ نص المحاضرة",
                           "\"\(title)\" النص الكامل الموقع الرسمي",
                           "\"\(title)\" مقال المحاضرة صفحة رسمية",
                           title + " تفريغ"],
                excludeDomains: ["youtube.com", "youtu.be"])
            allRecords.append(contentsOf: outcome.records)
            if !outcome.failures.isEmpty {
                lines.append("تعذّر بحث النص الرسمي: \(outcome.failures.joined(separator: "؛ ")).")
            }
            let matched = outcome.records
                .map { (record: $0,
                        match: SheikhVideo.officialTextMatch(
                            videoTitle: title, record: $0)) }
                .filter { $0.match.strong }
                .sorted { $0.match.score > $1.match.score }
            if let best = matched.first,
               let fullText = best.record.fullText {
                lines.append("وجدت نصاً خارج YouTube يثبت تطابقه ظاهراً مع عنوان المقطع (تطابق كلمات \(Int((best.match.score * 100).rounded()))٪ ووسم تفريغ/رسمي في الصفحة): «\(best.record.title)» — \(best.record.urlString) بتاريخ \(best.record.publishedDate ?? "بلا تاريخ ظاهر"). فهمي التالي من هذا النص المقروء بمصدره، لا من مشاهدة المقطع؛ إن كان النص ناقصاً أو لغيره فصححني.")
                var context = SheikhVideoContext(
                    title: title,
                    source: "نص رسمي خارج YouTube بمصدره",
                    duration: nil,
                    speaker: SheikhVideo.identityCandidates(
                        title: title, artist: nil, ocr: [],
                        transcript: fullText).first?.name,
                    speakerEvidence: "عنوان المقطع أو نصه الرسمي",
                    transcript: String(fullText.prefix(60_000)),
                    events: [],
                    claims: SheikhVideo.claims(fromText: fullText),
                    method: SheikhVideo.methodSummary(fullText),
                    limits: ["النص من صفحة خارجية مقروءة عبر Tavily، لا ترجمة YouTube ولا صوته؛ اكتماله بحسب مصدره."],
                    exactPhrase: SheikhVideo.exactPhrase(fullText))
                let candidates = SheikhVideo.identityCandidates(
                    title: title, artist: nil, ocr: [],
                    transcript: fullText)
                let opinion = await videoOpinion(
                    context: &context, candidates: candidates)
                saveVideoContext(context)
                lines.append(contentsOf: opinion.lines.dropFirst())
                passages = opinion.passages
                allRecords.append(contentsOf: opinion.records)
            } else {
                lines.append("بحثت بالعنوان الدقيق عن تفريغ أو مقال أو صفحة رسمية للمحاضرة خارج YouTube وقرأت ما رجع، فلم يثبت عندي نص رسمي مطابق؛ المتاح لي بيانات المقطع العامة فقط، ولن أدعي أني شاهدته أو سمعته أو تعلمت محاضرته. للفهم الكامل الصق نصه هنا، أو ارفع المقطع ملفاً محلياً من زر + (صور أو ملفات) فأسمعه وأرى إطاراته ونصه على جهازك وأفهمه وأبحث متكلمه.")
                if chosen.snippet.count >= 80,
                   SheikhDialogue.isReligious(
                    LibraryStore.normalized(chosen.title + " " + chosen.snippet)) {
                    let found = await store.search(
                        chosen.title, category: .trusted,
                        onBook: { [weak self] title in
                            self?.setActivityIfCurrent(.searchingBook(title))
                        })
                    setActivityIfCurrent(.verifying)
                    let ranked = SheikhMind.selfCheck(
                        SheikhMind.rank(found, query: chosen.title,
                                        cap: 3).ranked)
                    passages = ranked.map { $0.passage }
                    lines.append(passages.isEmpty
                        ? "وفي العنوان أو الوصف الظاهر ما يتصل بالدين، وبحثت في القرآن وكتبك فلم أجده في مكتبتك، فلن أرد من الويب."
                        : "وفي العنوان أو الوصف الظاهر ما يتصل بالدين، فهذا رد القرآن وكتبك وحدها على الظاهر فقط، بنصه ومرجعه المرفقين، لا على المقطع كله:")
                }
            }
        }
        memory.remember(topic: lastTopic ?? "مقطع YouTube",
                        sources: allRecords.map {
                            "\($0.title) — \($0.urlString)"
                        } + passages.map {
                            "\($0.bookTitle) — \($0.locator)"
                        })
        saveMemory()
        let reviewed = SheikhDoctrineGuard.review(
            question: original,
            generated: lines.joined(separator: "\n"),
            evidence: passages,
            externalTexts: allRecords.map {
                $0.title + " " + $0.snippet
            })
        appendIfCurrent(ChatMessage(
            isUser: false, text: reviewed.text,
            passages: Array(passages.prefix(2)),
            morePassages: Array(passages.dropFirst(2)),
            externalRecords: allRecords))
        memory.recordAssistant(reviewed.text)
        saveMemory()
        if speakAnswer {
            await speakIfCurrent(
                String(reviewed.text.prefix(800)))
        }
    }

    // MARK: فيديو محلي ومتكلمه وطعن الناس فيه وآخر الزمان

    private func saveVideoContext(_ context: SheikhVideoContext) {
        guard requestIsCurrent else { return }
        lastVideo = context
        if let data = try? JSONEncoder().encode(context) {
            UserDefaults.standard.set(data, forKey: "sheikhVideo.v1")
        }
    }

    func noteVideoImportFailure(_ error: Error) {
        note("تعذر جلب المقطع من جهازك يا شيخ: \(error.localizedDescription) لم أشاهده ولم أسمعه؛ جرّب ملفاً آخر أو من الملفات.")
    }

    func cancelVideoAnalysis() {
        videoTask?.cancel()
        videoStatus = "ألغي تحليل المقطع…"
    }

    /// فيديو من الصور أو الملفات: تحليل على الجهاز بتقدم
    /// وإلغاء، ثم رأي من كتبه وبحث متكلم موثق. الملف المؤقت
    /// يُحذف، ولا يخرج الصوت أو الصورة من الجهاز للتحليل.
    func analyzeLocalVideo(_ url: URL) {
        guard videoTask == nil else {
            note("تحليل مقطع جارٍ يا شيخ؛ ألغه أو انتظر اكتماله، ولن أبدأ تحليلين معاً يثقلان الجهاز.")
            try? FileManager.default.removeItem(at: url)
            return
        }
        appendIfCurrent(ChatMessage(
            isUser: true,
            text: "رفعت مقطعاً محلياً: \(url.lastPathComponent)"))
        videoProgress = 0
        videoStatus = "أبدأ تحليل المقطع على جهازك…"
        setAnsweringIfCurrent(true)
        videoTask = Task { @MainActor [weak self] in
            guard let self else { return }
            defer {
                self.videoTask = nil
                self.videoProgress = nil
                self.videoStatus = nil
                self.setAnsweringIfCurrent(false)
                self.setActivityIfCurrent(nil)
                try? FileManager.default.removeItem(at: url)
            }
            do {
                let analysis = try await SheikhVideo.analyze(
                    url: url) { [weak self] fraction, label in
                    self?.videoProgress = fraction
                    self?.videoStatus = label
                    self?.setActivityIfCurrent(.executing(label))
                }
                var context = analysis.context
                // تعلّم بصري معزول من وسوم المقطع وحدها،
                // بلا أشخاص ولا وجه ولا نص ولا دين.
                SheikhVisualMemory.shared.observe(context)
                self.saveVideoContext(context)
                let opinion = await self.videoOpinion(
                    context: &context,
                    candidates: analysis.identityCandidates)
                self.saveVideoContext(context)
                self.lastTopic = context.speaker ?? context.title
                self.lastTopicReligious = true
                self.memory.remember(
                    topic: self.lastTopic ?? context.title,
                    sources: opinion.records.map {
                        "\($0.title) — \($0.urlString)"
                    } + opinion.passages.map {
                        "\($0.bookTitle) — \($0.locator)"
                    })
                self.saveMemory()
                let reviewed = SheikhDoctrineGuard.review(
                    question: context.title,
                    generated: opinion.lines.joined(separator: "\n"),
                    evidence: opinion.passages,
                    externalTexts: opinion.records.map {
                        $0.title + " " + $0.snippet
                    })
                self.appendIfCurrent(ChatMessage(
                    isUser: false, text: reviewed.text,
                    passages: Array(opinion.passages.prefix(2)),
                    morePassages: Array(opinion.passages.dropFirst(2)),
                    externalRecords: opinion.records))
                self.memory.recordAssistant(reviewed.text)
                self.saveMemory()
            } catch is CancellationError {
                self.note("ألغيت تحليل المقطع بأمرك يا شيخ، وحذفت نسخته المؤقتة. كتبك وذاكرتك لم تتغيرا.")
            } catch {
                self.note("تعذر تحليل المقطع يا شيخ: \(error.localizedDescription) لن أدعي أني شاهدته أو سمعته.")
            }
        }
    }

    private struct VideoOpinion {
        var lines: [String] = []
        var passages: [DisplayPassage] = []
        var records: [ExternalRecord] = []
        var contradiction = false
    }

    /// رأي شيخ في مقطع: ما قاله فعلاً بخط زمني، منهجه بعدّ
    /// إشاراته، ادعاءاته واحداً واحداً بقياسها إلى كتبه،
    /// ومتكلمه بسيرة موثقة إن ثبت اسمه. ما وافق كتبه دافع عنه
    /// بالدليل، وما خالفها انتقده بالدليل بلا سب أو تشهير،
    /// في حدود المقطع وما ثبت لا تزكية مطلقة من مقطع واحد.
    private func videoOpinion(
        context: inout SheikhVideoContext,
        candidates: [(name: String, evidence: String)]
    ) async -> VideoOpinion {
        var opinion = VideoOpinion()
        var lines: [String] = []
        let durationText = context.duration.map {
            " مدته \(SheikhVideo.stamp($0))."
        } ?? ""
        lines.append("يا شيخ، هذا فهمي للمقطع «\(context.title)» من \(context.source).\(durationText) حللته على جهازك: إطارات عند تغير المشهد ونص ظاهر ومشهد وأصوات وكلام مفرغ بتوقيتات، بلا نموذج رؤية خارجي ولا تعرف على وجه. أنا كود خاص قد يخطئ في التفريغ والقراءة، فالثقة بجانب كل حدث، وما لم يثبت أقوله لم يثبت.")
        if !context.events.isEmpty {
            lines.append("الخط الزمني المدمج صوتاً وصورة ونصاً (مختصر، والكامل في سياق المقطع لأسئلتك):")
            for event in context.events.prefix(16) {
                let confidence = event.confidence.map {
                    " [ثقة \(Int(($0 * 100).rounded()))٪]"
                } ?? ""
                lines.append("• \(event.stamp) \(event.kind): \(String(event.text.prefix(220)))\(confidence)")
            }
        }
        if let familiarity = SheikhVisualMemory.shared
            .familiarityLine(for: context) {
            lines.append(familiarity)
        }
        lines.append("منهج المتكلم: \(context.method)")
        if context.claims.isEmpty {
            lines.append("ادعاءاته: لم أستخرج ادعاءً واضحاً من كلامه المفرغ أو نصه، فلن أنسب إليه قولاً لم يثبت عندي.")
        } else {
            lines.append("ادعاءاته كما قالها فعلاً، وقياس كل ادعاء ديني إلى القرآن وكتبك وحدها:")
            for (index, claim) in context.claims.enumerated() {
                let stamp = claim.time.map {
                    " عند \(SheikhVideo.stamp($0))"
                } ?? ""
                lines.append("\(index + 1).\(stamp) قال: «\(claim.text)»")
                if claim.religious {
                    let keywords = SheikhMind.keywords(
                        from: claim.text, limit: 7).joined(separator: " ")
                    let found = await store.search(
                        keywords.isEmpty ? claim.text : keywords,
                        category: .trusted,
                        onBook: { [weak self] title in
                            self?.setActivityIfCurrent(.searchingBook(title))
                        })
                    let ranked = SheikhMind.selfCheck(
                        SheikhMind.rank(found, query: claim.text,
                                        cap: 3).ranked)
                    let passages = ranked.map { $0.passage }
                    for passage in passages
                    where !opinion.passages.contains(
                        where: { $0.id == passage.id }) {
                        opinion.passages.append(passage)
                    }
                    let measure = SheikhDoctrineGuard.measure(
                        claim: claim.text, evidence: passages)
                    // الادعاء يتعلم في ذاكرة خارجية معزولة
                    // بحكمه ودليله، لا عقيدة ولا أوزان دينية.
                    SheikhExternalMemory.shared.rememberClaim(
                        subject: context.speaker ?? context.title,
                        predicate: "ادعاء مقطع",
                        value: claim.text,
                        sourceTitle: context.title,
                        sourceURL: "",
                        publishedDate: nil,
                        verdict: SheikhDoctrineGuard.verdictClass(
                            of: measure),
                        evidenceRef: measure)
                    if measure.hasPrefix("خالفت") {
                        opinion.contradiction = true
                        lines.append("رأيي بالدليل: أنتقد هذا القول لأنه \(measure) النص المرفق حرفي بمرجعه، بلا سب ولا تشهير بصاحبه.")
                    } else if measure.hasPrefix("وافقت") {
                        lines.append("رأيي بالدليل: أدافع عن هذا القول في حدوده لأنه \(measure)")
                    } else {
                        lines.append("رأيي: \(measure) لا أزكي ولا أذم بلا سجل.")
                    }
                } else {
                    lines.append("رأيي: ادعاء واقعي لا ديني؛ فحصه من مصادر موثقة بتاريخ ورابط، لا من كتبك ولا من رأيي.")
                }
            }
        }
        if SheikhVideo.isEndTimes(context.transcript) {
            lines.append("في كلامه آخر الزمان: نص الحديث من كتبك المحملة بمرجعه وحده، والحدث الخارجي بمصدره وتاريخه، واستنتاج التطبيق ثالث منفصل بثقته؛ لا أجزم بتحقق علامة لمجرد تشابه. اسألني «أحاديث آخر الزمان وهل تحققت» أفصلها لك.")
        }
        // هوية المتكلم: اسم ثابت أو مرشحون أو عبارة دقيقة.
        if let speaker = context.speaker, candidates.count <= 1 {
            lines.append("المتكلم: \(speaker) — دليل الاسم: \(context.speakerEvidence ?? "غير مذكور")، لا وجه ولا شكل.")
            let research = await researchSpeaker(
                name: speaker, contradiction: opinion.contradiction)
            lines.append(contentsOf: research.lines)
            opinion.records.append(contentsOf: research.records)
            for passage in research.passages
            where !opinion.passages.contains(where: { $0.id == passage.id }) {
                opinion.passages.append(passage)
            }
        } else if candidates.count > 1 {
            lines.append("المتكلم لم يثبت: تعددت الأسماء في المقطع (\(candidates.map { "\($0.name) [\($0.evidence)]" }.joined(separator: "؛ ")))، ولن أختار أقرب شكل أو أخمن. قل لي «المتكلم اسمه كذا» أبحث عنه موثقاً.")
            context.speaker = nil
            context.speakerEvidence = nil
        } else if let phrase = context.exactPhrase {
            let outcome = await searchExternal(
                "\"\(phrase)\"", deep: true,
                variants: ["\"\(phrase)\"",
                           "\"\(phrase)\" محاضرة",
                           context.title + " محاضرة"])
            opinion.records.append(contentsOf: outcome.records)
            var names: [(name: String, evidence: String)] = []
            for record in outcome.records {
                for candidate in SheikhVideo.identityCandidates(
                    title: record.title, artist: nil, ocr: [],
                    transcript: record.snippet)
                where !names.contains(where: {
                    LibraryStore.normalized($0.name)
                        == LibraryStore.normalized(candidate.name)
                }) {
                    names.append(candidate)
                }
            }
            if names.count == 1 {
                lines.append("المتكلم لم يثبت بعد: بحثت عبارته الدقيقة «\(phrase)» فظهر مرشح واحد \(names[0].name) في نتائج عامة مرفقة، وهذا ترشيح لا جزم. أكّده لي بقولك «المتكلم اسمه كذا» أو صححه، فأبحث سيرته ومنهجه موثقاً.")
            } else {
                lines.append("المتكلم لم يثبت: بحثت عبارته الدقيقة «\(phrase)» وعنوان المقطع في الويب ونتائج YouTube العامة، فلم يثبت اسم واحد بمصدر موثق\(names.isEmpty ? "" : " وتعدد المرشحون: \(names.map(\.name).joined(separator: "، "))"). لن أتعرف على وجهه ولا أخمن؛ قل لي اسمه إن عرفته.")
            }
        } else {
            lines.append("المتكلم لم يثبت: لا اسم في كلامه أو النص الظاهر أو بيانات المقطع، ولا عبارة دقيقة كافية للبحث. لن أتعرف على وجهه؛ قل لي «المتكلم اسمه كذا» إن عرفته.")
        }
        for limit in context.limits {
            lines.append("حدّ صريح: \(limit)")
        }
        lines.append("هذا رأيي في حدود هذا المقطع وما ثبت من مصادره، لا تزكية مطلقة للرجل من مقطع واحد ولا ذم مطلق. اسألني «شنو قال عند كذا» أو «الناس تطعن فيه» أو صحح اسم المتكلم.")
        opinion.lines = lines
        return opinion
    }

    /// سيرة المتكلم ومنهجه وحاله حياً أو ميتاً: مصادره الرسمية
    /// أولاً ثم موثوقة مستقلة، بتواريخ وروابط مرفقة، وذاكرة
    /// خارجية معزولة. الترحم والشهادة ببوابة صارمة.
    private func researchSpeaker(
        name: String, contradiction: Bool
    ) async -> VideoOpinion {
        var opinion = VideoOpinion()
        let outcome = await searchExternal(
            name, deep: true,
            variants: ["\(name) الموقع الرسمي سيرة منهج",
                       "\(name) سيرة ذاتية كتب محاضرات مصدر رسمي",
                       "\(name) منهجه عقيدته مصدر موثق",
                       "\(name) توفي وفاة قتل استشهد خبر موثق",
                       name])
        opinion.records = outcome.records
        var lines: [String] = []
        let ordered = outcome.records.sorted {
            (SheikhDoctrineGuard.sourceClass(of: $0).hasPrefix("رسمي") ? 0 : 1)
                < (SheikhDoctrineGuard.sourceClass(of: $1).hasPrefix("رسمي") ? 0 : 1)
        }
        if ordered.isEmpty {
            lines.append("سيرته ومنهجه: بحثت مصادره الرسمية ثم المستقلة ولم ترجع نتيجة كافية\(outcome.failures.isEmpty ? "" : " (\(outcome.failures.joined(separator: "؛ ")))")، فلن أخترع سيرة ولا أزكي ولا أذم.")
        } else {
            lines.append("سيرته ومنهجه من مصادره الرسمية أولاً ثم المستقلة، كل نقطة منسوبة لمصدرها وتاريخها ورابطها المرفق، لا أتبناها ديناً:")
            var shown = 0
            for record in ordered where shown < 4 {
                let sentence = SheikhVideo.sentences(
                    from: record.snippet).first {
                        $0.count >= 35 && $0.count <= 340
                    } ?? String(record.snippet.prefix(240))
                guard sentence.count >= 25 else { continue }
                let date = record.publishedDate ?? "بلا تاريخ نشر ظاهر"
                lines.append("• [\(SheikhDoctrineGuard.sourceClass(of: record))؛ \(date)] «\(sentence)» — \(record.title)")
                SheikhExternalMemory.shared.remember(
                    subject: name, predicate: "سيرة ومنهج",
                    value: sentence, record: record)
                shown += 1
            }
            if shown == 0 {
                lines.append("• النتائج عناوين بلا جمل كافية؛ انظر روابطها المرفقة، ولن ألخص ما لم أقرأه.")
            }
        }
        // بوابة الموت والشهادة: قتل ثابت وسياق وسجل كتب.
        let mayBeKilled = outcome.records.contains {
            let text = LibraryStore.normalized($0.title + " " + $0.snippet)
            return ["قتل", "استشهد", "اغتيل"].contains {
                text.contains($0)
            }
        }
        var bookEvidence: [DisplayPassage] = []
        if mayBeKilled {
            let found = await store.search(
                "الشهيد قتل في سبيل الله", category: .trusted,
                onBook: { [weak self] title in
                    self?.setActivityIfCurrent(.searchingBook(title))
                })
            bookEvidence = SheikhMind.selfCheck(
                SheikhMind.rank(found, query: "الشهيد قتل في سبيل الله",
                                cap: 3).ranked).map { $0.passage }
            opinion.passages = bookEvidence
        }
        switch SheikhVideo.deathGate(
            name: name, records: outcome.records,
            bookEvidence: bookEvidence,
            hasContradiction: contradiction) {
        case .killedMatchingBooks:
            lines.append("ثبت في المصادر المرفقة قتله في سياق يطابق وصف الشهيد في كتبك المرفقة بنصها ومرجعها، ولم يثبت في هذا المقطع ادعاء مخالف لها: نحسبه شهيداً، تقبله الله. لا أجزم بما عند الله، ولا أعتمد لقباً إعلامياً وحده، ولا أمجد قتل مدنيين أو عنفاً يخالف كتبك.")
        case .dead:
            lines.append("ثبت موته في مصدر مرفق يسميه، ولم يثبت عندي قتل بسياق يطابق وصف الشهيد في كتبك أو ثبت خلاف في المقطع: رحمه الله. لا أجزم بما عند الله.")
        case .unproven:
            lines.append("حاله حياً أو ميتاً لم يثبت عندي بمصدر يسميه صراحة، فلا أقول رحمه الله ولا شهيداً بلقب إعلامي أو إشاعة.")
        }
        opinion.lines = lines
        return opinion
    }

    /// طعن الناس فيه: فحص الطعن بمصادره، الثابت والكاذب وغير
    /// المثبت، وخطأ الطاعن إن ثبت، بلا تشهير ولا تكرار سب.
    private func answerSpeakerAttacks(
        context: SheikhVideoContext, original: String,
        speakAnswer: Bool
    ) async {
        guard let name = context.speaker else {
            note("المتكلم لم يثبت اسمه بعد يا شيخ، فلا أفحص طعناً في مجهول. قل لي «المتكلم اسمه كذا» أولاً.")
            return
        }
        setAnsweringIfCurrent(true)
        defer { clearAnswerStateIfCurrent() }
        let outcome = await searchExternal(
            name + " طعن اتهام", deep: true,
            variants: ["\(name) اتهام طعن تحقق مصدر",
                       "\(name) رد رسمي على اتهام نفي",
                       "\(name) انتقاد موثق مصدر مستقل",
                       "\(name) إشاعة كذب تحقق"])
        var lines = ["يا شيخ، فحصت طعن الناس في \(name) بمصادره، لا أصدق طاعناً ولا مدافعاً بلا مصدر، ولا أكرر سباً:"]
        var shown = 0
        for record in outcome.records where shown < 5 {
            for sentence in SheikhVideo.sentences(from: record.snippet)
            where sentence.count >= 35 && sentence.count <= 340 {
                let value = LibraryStore.normalized(sentence)
                guard ["اتهام", "طعن", "يزعم", "اشاعه", "إشاعة",
                       "نفي", "نفى", "كذب", "رد رسمي", "انتقاد"]
                    .contains(where: {
                        value.contains(LibraryStore.normalized($0))
                    }) else { continue }
                let verdict: String
                if ["نفي رسمي", "نفى رسميا", "ثبت كذب", "لا اساس له",
                    "لا أساس له", "اشاعه كاذبه"]
                    .contains(where: {
                        value.contains(LibraryStore.normalized($0))
                    }) {
                    verdict = "كاذب أو منفي رسمياً بحسب هذا المصدر، وخطأ الطاعن ثابت بهذا القدر"
                } else if ["اعترف", "ثبت قضائيا", "ادين", "أدين",
                           "حكم قضائي"]
                    .contains(where: {
                        value.contains(LibraryStore.normalized($0))
                    }) {
                    verdict = "ثابت بحسب هذا المصدر الرسمي/القضائي"
                } else {
                    verdict = "غير مثبت عندي؛ ادعاء منسوب لمصدره لا أتبناه"
                }
                let date = record.publishedDate ?? "بلا تاريخ ظاهر"
                lines.append("• [\(verdict)؛ \(date)] «\(sentence)» — \(record.title)")
                SheikhExternalMemory.shared.remember(
                    subject: name, predicate: "طعن مفحوص",
                    value: verdict + ": " + sentence, record: record)
                shown += 1
                break
            }
        }
        if shown == 0 {
            lines.append("لم أجد طعناً محدداً بجملة منسوبة لمصدرها في ما قرأته\(outcome.failures.isEmpty ? "" : " (\(outcome.failures.joined(separator: "؛ ")))")، فلا أثبت طعناً ولا أنفيه عن كل الناس؛ حدّد لي الطعن بعينه أفحصه.")
        }
        lines.append("حكمي الديني على أي قول ثبت عنه يبقى من القرآن وكتبك وحدها بنصها ومرجعها، لا من الطاعن ولا المدافع. وإن ثبت خطأ الطاعن قلته، وإن ثبت الحق على المتكلم قلته، بلا مجاملة.")
        memory.remember(topic: name, sources: outcome.records.map {
            "\($0.title) — \($0.urlString)"
        })
        saveMemory()
        appendIfCurrent(ChatMessage(
            isUser: false, text: lines.joined(separator: "\n"),
            externalRecords: outcome.records))
        memory.recordAssistant(lines.joined(separator: "\n"))
        saveMemory()
        if speakAnswer {
            await speakIfCurrent(
                String(lines.joined(separator: " ").prefix(800)))
        }
    }

    /// متابعة سياق المقطع. تعيد true إن عالجت الرسالة.
    private func answerVideoFollowUp(
        _ text: String, normalized value: String,
        speakAnswer: Bool
    ) async -> Bool {
        guard var context = lastVideo else { return false }
        // تصحيح مشهد صريح يتعلمه بصرياً، قبل سؤال المتكلم.
        // «مو X هذا Y» لا تُقبل تصحيحاً بصرياً إلا إن طابق
        // أحد طرفيها وسماً في المقطع أو الذاكرة، حتى لا
        // تبتلع كلاماً دينياً مثل «مو حرام هذا حلال».
        let visualFix: (rejected: String?, confirmed: String)? = {
            guard let fix = SheikhVisualMemory.correction(
                from: text) else { return nil }
            if fix.rejected == nil { return fix }
            var known: [String] = []
            for event in context.events {
                for item in SheikhVisualMemory.learnableLabels(
                    of: event) {
                    known.append(LibraryStore.normalized(item.label))
                }
            }
            for pattern in SheikhVisualMemory.shared.state.patterns {
                known.append(LibraryStore.normalized(pattern.label))
            }
            let confirmed = LibraryStore.normalized(fix.confirmed)
            let rejected = LibraryStore.normalized(fix.rejected ?? "")
            return known.contains(confirmed)
                || known.contains(rejected) ? fix : nil
        }()
        if let fix = visualFix {
            SheikhVisualMemory.shared.applyCorrection(
                rejected: fix.rejected, confirmed: fix.confirmed)
            memory.corrections.append(
                "مشهد المقطع: \(fix.confirmed)")
            saveMemory()
            let rejectedText = fix.rejected.map {
                "وليس «\($0)»؛ سجلت رفضه فأحذر منه بعد اليوم. "
            } ?? ""
            note("تمام يا شيخ، تعلمت تصحيحك: المشهد «\(fix.confirmed)» \(rejectedText)ذاكرة بصرية معزولة من مقاطعك وتصحيحاتك، لا وجه ولا هوية ولا دين.")
            return true
        }
        // تصحيح اسم المتكلم من المستخدم نفسه.
        let nameMarkers = ["المتكلم اسمه", "المتحدث اسمه", "اسمه هو",
                           "هذا الشيخ", "هذا هو الشيخ", "هو الشيخ"]
        if let marker = nameMarkers.first(where: {
            value.contains(LibraryStore.normalized($0))
        }), SheikhDialogue.words(value).count <= 9 {
            var name = text
            if let range = name.range(of: marker) {
                name = String(name[range.upperBound...])
            }
            name = name.trimmingCharacters(
                in: CharacterSet.whitespaces.union(
                    CharacterSet(charactersIn: "«»\"'،.:؛؟?!")))
            guard name.split(separator: " ").count >= 2 else {
                return false
            }
            context.speaker = name
            context.speakerEvidence = "أخبرتني أنت باسمه"
            saveVideoContext(context)
            neural.learnCorrection(
                text: "المتكلم في المقطع " + name,
                intent: .person, topic: .personFact)
            memory.corrections.append("متكلم المقطع: \(name)")
            saveMemory()
            setAnsweringIfCurrent(true)
            defer { clearAnswerStateIfCurrent() }
            let opinion = await videoOpinion(
                context: &context,
                candidates: [(name, "أخبرتني أنت باسمه")])
            saveVideoContext(context)
            let reviewed = SheikhDoctrineGuard.review(
                question: text,
                generated: (["تمام يا شيخ، سجلت تصحيحك: المتكلم \(name)، وتعلمته النواة تصحيحاً صريحاً منك لا من وجهه."]
                    + opinion.lines).joined(separator: "\n"),
                evidence: opinion.passages,
                externalTexts: opinion.records.map {
                    $0.title + " " + $0.snippet
                })
            appendIfCurrent(ChatMessage(
                isUser: false, text: reviewed.text,
                passages: Array(opinion.passages.prefix(2)),
                morePassages: Array(opinion.passages.dropFirst(2)),
                externalRecords: opinion.records))
            memory.recordAssistant(reviewed.text)
            saveMemory()
            if speakAnswer {
                await speakIfCurrent(
                    String(reviewed.text.prefix(800)))
            }
            return true
        }
        let aboutVideo = ["المقطع", "المتكلم", "المتحدث", "شنو قال",
                          "ماذا قال", "لخصه", "رايك فيه", "رأيك فيه",
                          "منهجه", "منهج المتكلم"]
            .contains { value.contains(LibraryStore.normalized($0)) }
        // ضمير أو عبارة مربوطة بالمقطع فقط: «شهيد» و«طعن»
        // العاريان كانا يخطفان سؤالاً دينياً جديداً إلى آخر
        // مقطع محفوظ متى وُجد.
        let aboutAttacks = ["طعن الناس فيه", "يطعن فيه",
                            "يطعن بيه", "يتهمه",
                            "الناس تقول عنه", "شنو يقولون عنه",
                            "طعن فيه", "اتهام الناس له"]
            .contains { value.contains(LibraryStore.normalized($0)) }
        let aboutDeath = ["هل مات", "هل هو ميت", "هل قتل",
                          "هو شهيد", "مات شهيد", "رحمه الله"]
            .contains { value.contains(LibraryStore.normalized($0)) }
        guard aboutVideo || aboutAttacks || aboutDeath else {
            return false
        }
        if aboutAttacks {
            await answerSpeakerAttacks(
                context: context, original: text,
                speakAnswer: speakAnswer)
            return true
        }
        setAnsweringIfCurrent(true)
        defer { clearAnswerStateIfCurrent() }
        if aboutDeath, let name = context.speaker {
            let research = await researchSpeaker(
                name: name, contradiction: false)
            appendIfCurrent(ChatMessage(
                isUser: false,
                text: research.lines.joined(separator: "\n"),
                passages: research.passages,
                externalRecords: research.records))
            memory.recordAssistant(
                research.lines.joined(separator: "\n"))
            saveMemory()
            return true
        }
        let opinion = await videoOpinion(
            context: &context,
            candidates: context.speaker.map {
                [($0, context.speakerEvidence ?? "سياق المقطع")]
            } ?? [])
        saveVideoContext(context)
        let reviewed = SheikhDoctrineGuard.review(
            question: text,
            generated: opinion.lines.joined(separator: "\n"),
            evidence: opinion.passages,
            externalTexts: opinion.records.map {
                $0.title + " " + $0.snippet
            })
        appendIfCurrent(ChatMessage(
            isUser: false, text: reviewed.text,
            passages: Array(opinion.passages.prefix(2)),
            morePassages: Array(opinion.passages.dropFirst(2)),
            externalRecords: opinion.records))
        memory.recordAssistant(reviewed.text)
        saveMemory()
        if speakAnswer {
            await speakIfCurrent(String(reviewed.text.prefix(800)))
        }
        return true
    }

    /// آخر الزمان بفصل صارم: نص الحديث من كتبه، حدث الويب
    /// بمصدره وتاريخه في ذاكرة خارجية، واستنتاج التطبيق
    /// بثقته. لا جزم بتحقق علامة لمجرد تشابه.
    private func answerEndTimes(_ original: String,
                                speakAnswer: Bool) async {
        lastTopic = original
        lastTopicReligious = true
        setAnsweringIfCurrent(true)
        defer { clearAnswerStateIfCurrent() }
        let queries = [original,
                       "علامات الساعة أشراطها حديث",
                       "المهدي الدجال حديث آخر الزمان",
                       "الفتن آخر الزمان حديث"]
        var passages: [DisplayPassage] = []
        for query in queries {
            let found = await store.search(
                query, category: .trusted,
                onBook: { [weak self] title in
                    self?.setActivityIfCurrent(.searchingBook(title))
                })
            for passage in found
            where !passages.contains(where: { $0.id == passage.id }) {
                passages.append(passage)
            }
        }
        let ranked = SheikhMind.selfCheck(
            SheikhMind.rank(passages, query: original, cap: 6).ranked)
        passages = ranked.map { $0.passage }
        let outcome = await searchExternal(
            original, deep: true,
            variants: [original + " حدث موثق تاريخ مصدر رسمي",
                       original + " آخر الأخبار مصدر موثق",
                       original + " تحقق إشاعة"])
        for record in outcome.records.prefix(4) {
            SheikhExternalMemory.shared.remember(
                subject: "أحداث آخر الزمان", predicate: original,
                value: String(record.snippet.prefix(300)),
                record: record, validDays: 30)
        }
        var lines = ["يا شيخ، أفصل لك ثلاثة أشياء لا أخلطها:"]
        lines.append(passages.isEmpty
            ? "أولاً — نص الحديث من كتبك: لم أجده في مكتبتك لهذا السؤال، فلن آخذ حديثاً من الويب ولا أخترع علامة."
            : "أولاً — نصوص كتبك المحملة وحدها بمعرفاتها ومراجعها المرفقة، حرفية كما هي، وهي الدليل لا كلامي:")
        for passage in passages {
            lines.append("• \(passage.bookTitle) — \(passage.locator) [\(passage.id)]\(passage.provisional ? " (نص مؤقت غير مدقق)" : "")")
        }
        lines.append(outcome.records.isEmpty
            ? "ثانياً — أحداث الويب: لم ترجع نتيجة موثقة كافية\(outcome.failures.isEmpty ? "" : " (\(outcome.failures.joined(separator: "؛ ")))")، فلا حدث ثابت عندي."
            : "ثانياً — أحداث الويب بمصادرها وتواريخها وروابطها المرفقة، في ذاكرة خارجية معزولة لا تدخل كتبك:")
        for record in outcome.records.prefix(4) {
            lines.append("• [\(record.publishedDate ?? "بلا تاريخ ظاهر")] \(record.title): \(String(record.snippet.prefix(220)))")
        }
        lines.append("ثالثاً — استنتاج التطبيق وثقته: تشابه حدث مع لفظ علامة لا يثبت تحققها؛ الثقة منخفضة ما لم يطابق الحدث الثابت وصف النص بقيوده كلها، ولا أجزم بتحقق علامة ولا بزمنها، ولا أبني حكماً على إشاعة. ما وافق كتبك قلته بدليله، وما خالفها بقي الحكم من كتبك، وما غاب دليله قلت لم أجده في مكتبتك.")
        let reviewed = SheikhDoctrineGuard.review(
            question: original,
            generated: lines.joined(separator: "\n"),
            evidence: passages,
            externalTexts: outcome.records.map {
                $0.title + " " + $0.snippet
            })
        memory.remember(topic: original, sources: outcome.records.map {
            "\($0.title) — \($0.urlString)"
        } + passages.map { "\($0.bookTitle) — \($0.locator)" })
        saveMemory()
        appendIfCurrent(ChatMessage(
            isUser: false, text: reviewed.text,
            passages: Array(passages.prefix(2)),
            morePassages: Array(passages.dropFirst(2)),
            externalRecords: outcome.records))
        memory.recordAssistant(reviewed.text)
        saveMemory()
        if speakAnswer {
            await speakIfCurrent(String(reviewed.text.prefix(900)))
        }
    }

    /// قياس جماعة أو فرقة أو حزب أو معتقد: تحديد الكيان كما
    /// قاله المستخدم، ثم معتقداتها من مصادرها الرسمية وكتبها
    /// وبياناتها أولاً ثم مصادر مستقلة، لا خصومها أو المقتطفات
    /// وحدها؛ كل نقطة بتاريخ ورابط وتمييز رسمي حالي من تاريخي
    /// وفردي ومزعوم، ثم قياسها إلى القرآن والسنة في كتبه
    /// باقتباس ومرجع: وافقت أو خالفت أو لم يثبت أو لم أجده.
    /// الحكم على المعتقد والفعل الموثق، وتطبيقه على شخص بعينه
    /// بقيوده في الكتب، بلا تعميم على كل فرد ولا تهديد.
    private func answerExactPhrase(_ phrase: String,
                                   speakAnswer: Bool) async {
        setAnsweringIfCurrent(true)
        defer { clearAnswerStateIfCurrent() }
        setActivityIfCurrent(.verifying)
        let found = await store.searchExactPhrase(phrase)
        setLastResultsIfCurrent(found)
        let text = SheikhEntityPolicy.polishGenerated(found.isEmpty
            ? "لم أجده في مكتبتك بهذا التتابع المطبّع يا شيخ، فلا أخترع موضعاً. جرّب كلمات أقرب أو صحح كلمة واحدة."
            : "وجدته يا شيخ في \(SheikhEntityPolicy.counted(found.count, one: "موضع واحد", two: "موضعين", few: "مواضع", many: "موضعاً", hundred: "موضع"))\(found.count == 100 ? " على الأقل، وأعرض أول مئة" : "")، بلا كبت تكرار. النصوص المرفقة حرفية بكتبها وأبوابها ومراجعها.")
        appendIfCurrent(ChatMessage(
            isUser: false, text: text,
            passages: Array(found.prefix(3)),
            morePassages: Array(found.dropFirst(3))))
        memory.recordAssistant(text)
        saveMemory()
        if speakAnswer { await speakIfCurrent(text) }
    }

    private func answerBlockedDescription(
        name: String, description: String, speakAnswer: Bool
    ) async {
        setAnsweringIfCurrent(true)
        defer { clearAnswerStateIfCurrent() }
        var saved = SheikhEntityPolicy.blocks()
        if let index = saved.firstIndex(where: { $0.name == name }),
           !saved[index].descriptions.contains(description) {
            saved[index].descriptions.append(description)
            SheikhEntityPolicy.save(saved)
        }
        let traits = SheikhEntityPolicy.traits(description)
        var passages: [DisplayPassage] = []
        var lines = ["يا شيخ، لم أبحث عن «\(name)» في الويب ولا الكاش. هذا وصف المستخدم غير المتحقق، أقيسه صفة صفة إلى القرآن وكتبك وحدها."]
        for (index, trait) in traits.enumerated() {
            let found = await store.search(
                trait, category: .trusted,
                onBook: { [weak self] title in
                    self?.setActivityIfCurrent(.searchingBook(title))
                })
            for passage in found
            where !passages.contains(where: { $0.id == passage.id }) {
                passages.append(passage)
            }
            let measure = SheikhDoctrineGuard.measure(
                claim: trait, evidence: found)
            var line = "\(index + 1). الصفة الموصوفة: \(trait). \(measure)"
            if measure.hasPrefix("وافقت") {
                line += " وهذه صفة حسنة أمدحها بقوة إن كانت كما وصفت."
            }
            if let note = SheikhEntityPolicy.killingNote(
                trait: trait, hasEvidence: !found.isEmpty) {
                line += " " + note
            }
            lines.append(line)
        }
        if traits.isEmpty {
            lines.append("لم أجد صفة واضحة أقيسها؛ أعطني صفاتهم مفصلة.")
        }
        // الأسطر تحمل وصف المستخدم، فلا يمر عليها مدقق اللغة.
        let text = lines.joined(separator: "\n")
        setLastResultsIfCurrent(passages)
        appendIfCurrent(ChatMessage(
            isUser: false, text: text,
            passages: Array(passages.prefix(2)),
            morePassages: Array(passages.dropFirst(2))))
        memory.recordAssistant(text)
        saveMemory()
        if speakAnswer {
            await speakIfCurrent(String(text.prefix(900)))
        }
    }

    private func answerBelief(_ topic: String, original: String,
                              speakAnswer: Bool,
                              isPerson: Bool = false) async {
        lastTopic = topic
        lastTopicReligious = true
        discussionTopic = nil
        setAnsweringIfCurrent(true)
        defer { clearAnswerStateIfCurrent() }
        let outcome = await searchExternal(
            topic, deep: true,
            variants: SheikhDoctrineGuard.groupQueries(topic: topic))
        let claims = SheikhDoctrineGuard.groupClaims(
            from: outcome.records)
        // لكل نقطة موثقة بحثها في الكتب بكلماتها، لا موضوع عام.
        var passages: [DisplayPassage] = []
        var seenIDs: Set<String> = []
        let baseFound = await store.search(
            topic, category: .trusted,
            onBook: { [weak self] title in
                self?.setActivityIfCurrent(.searchingBook(title))
            })
        for passage in baseFound where !seenIDs.contains(passage.id) {
            seenIDs.insert(passage.id)
            passages.append(passage)
        }
        for claim in claims.prefix(3) {
            let keywords = SheikhMind.keywords(
                from: claim.claim, limit: 6).joined(separator: " ")
            guard !keywords.isEmpty else { continue }
            let found = await store.search(
                keywords, category: .trusted,
                onBook: { [weak self] title in
                    self?.setActivityIfCurrent(.searchingBook(title))
                })
            for passage in found where !seenIDs.contains(passage.id) {
                seenIDs.insert(passage.id)
                passages.append(passage)
            }
        }
        setActivityIfCurrent(.verifying)
        let ranked = SheikhMind.selfCheck(
            SheikhMind.rank(passages, query: topic, cap: 6).ranked)
        passages = ranked.map { $0.passage }
        setLastResultsIfCurrent(passages)
        var lines = [SheikhUniversal.identityLine]
        let specified = ["العراق", "سوريا", "لبنان", "مصر", "فلسطين",
                         "اليمن", "الاردن", "الأردن", "السعودية",
                         "ايران", "إيران", "تركيا"]
            .contains { original.contains($0) }
            || original.contains(where: { $0.isNumber })
        lines.append(isPerson
            ? "يا شيخ، الشخص كما سمّيته أنت: «\(topic)». أبدأ بدينه المعلن ومعتقداته من كلامه ومصادره ثم المستقلة؛ إن التبس الاسم أو غاب مصدر كاف قلت لم يثبت، ولا أحكم من إشاعة."
            : "يا شيخ، الكيان كما سمّيته أنت: «\(topic)»."
            + (specified
                ? ""
                : " لم تحدد بلداً أو زمناً أو فصيلاً، فإن تعددت فصائل بهذا الاسم حدّدها؛ لن أعمم نتيجة فصيل على غيره."))
        if isPerson {
            lines.append(SheikhEntityPolicy.declaredReligionLine(
                name: topic,
                claims: claims.map {
                    (text: $0.claim,
                     official: $0.sourceClass.hasPrefix("رسمي"),
                     source: $0.record.urlString)
                },
                titles: outcome.records.map { $0.title }))
        }
        if claims.isEmpty {
            lines.append("أولاً — معتقداتهم من مصادرهم: بحثت بعدة استعلامات في مصادرهم الرسمية ثم المستقلة ولم أجد نقطة موثقة كافية بجملة منسوبة لمصدرها، فلن أنسب إليهم معتقداً بلا مصدر ولا أشهّر بهم ولا آخذ كلام خصومهم وحده.")
        } else {
            lines.append("أولاً — نقاط موثقة من مصادرها، الرسمي أولاً ثم المستقل، كل نقطة بمصدرها وتاريخها ورابطها المرفق، منسوبة إليه لا أتبناها:")
            for (index, claim) in claims.enumerated() {
                let date = claim.record.publishedDate
                    ?? "بلا تاريخ نشر ظاهر"
                lines.append("\(index + 1). [\(claim.sourceClass)؛ \(date)] «\(claim.claim)» — \(claim.record.title)")
            }
            lines.append("ما وُسم ادعاءً غير مثبت أو مستقلاً فليس كالرسمي، وما كان فردياً أو تاريخياً لا أجعله معتقد الجماعة الحالي كله.")
        }
        if !outcome.failures.isEmpty {
            lines.append("تعذّر في البحث: \(outcome.failures.joined(separator: "؛ ")).")
        }
        // كل نقطة موثقة تتعلم في الذاكرة الخارجية المعزولة
        // بمصدرها وتصنيفها وحكم قياسها ودليله، وإن غاب
        // الدليل حفظت «لم أجده»؛ لا عقيدة ولا أوزان منها.
        let measures: [String] = claims.map { claim in
            SheikhDoctrineGuard.measure(
                claim: claim.claim, evidence: passages)
        }
        for (claim, measure) in zip(claims, measures) {
            SheikhExternalMemory.shared.rememberClaim(
                subject: topic,
                predicate: "ادعاء جماعة — \(claim.sourceClass)",
                value: claim.claim,
                sourceTitle: claim.record.title,
                sourceURL: claim.record.urlString,
                publishedDate: claim.record.publishedDate,
                verdict: SheikhDoctrineGuard.verdictClass(
                    of: measure),
                evidenceRef: measure)
        }
        if claims.isEmpty || passages.isEmpty {
            lines.append("ثانياً — القياس إلى القرآن وكتبك: \(passages.isEmpty ? "لم أجده في مكتبتك لهذا الموضوع" : "لا نقطة موثقة أقيسها")، فلن أخترع حكماً من الويب ولا من عندي. جرّب تحديد الكيان والبلد والفصيل أو كلمات أقرب للفظ النصوص.")
        } else {
            lines.append("ثانياً — قياس كل نقطة موثقة إلى القرآن والسنة في كتبك المحملة وحدها، والنصوص المرفقة حرفية بمراجعها وهي الحكم لا كلامي ولا كلام الويب:")
            for (index, measure) in measures.enumerated() {
                lines.append("\(index + 1). \(measure)")
            }
        }
        let claimText = LibraryStore.normalized(
            claims.map { $0.claim }.joined(separator: " "))
        if ["مسيحي", "يهودي", "ملحد", "بوذي", "هندوسي"]
            .contains(where: { claimText.contains($0) }),
           !passages.isEmpty {
            lines.append("الدين المنسوب في المصادر أعلاه غير الإسلام؛ لا أجامل ولا أدلّس: عقيدته تُنقد ويُذم باطلها بالدليل من كتبك المرفقة، بلا سب أشخاص أو تهديد أو نسبة معتقد لم يثبت.")
        }
        lines.append("ثالثاً — الحكم على المعتقد والفعل الموثق أعلاه وحده؛ لا تعميم على كل فرد، وتطبيقه على شخص بعينه بقيوده وشروطه في كتبك، ولا تهديد ولا سب. ما لم تثبته المصادر أو لم تمسّه نصوص كتبك أقول فيه لم يثبت أو لم أجده، بلا تدليس.")
        let reviewed = SheikhDoctrineGuard.review(
            question: original,
            generated: lines.joined(separator: "\n"),
            evidence: passages, more: [],
            externalTexts: outcome.records.map {
                $0.title + " " + $0.snippet
            })
        memory.remember(
            topic: topic,
            sources: outcome.records.map {
                "\($0.title) — \($0.urlString)"
            } + passages.map { "\($0.bookTitle) — \($0.locator)" })
        saveMemory()
        appendIfCurrent(ChatMessage(
            isUser: false, text: reviewed.text,
            passages: Array(passages.prefix(2)),
            morePassages: Array(passages.dropFirst(2)),
            externalRecords: outcome.records))
        memory.recordAssistant(reviewed.text)
        saveMemory()
        if speakAnswer {
            await speakIfCurrent(
                String(reviewed.text.prefix(900)))
        }
    }

    /// تعليق على نص مقطع أرفقه المستخدم: كلمات النص المفتاحية
    /// تبحث في الكتب وحدها، والأسماء كما في النص فقط، بلا تعرف
    /// على وجوه وبلا حكم على ما ليس في النص.
    private func answerTranscriptComment(_ original: String,
                                         speakAnswer: Bool) async {
        setAnsweringIfCurrent(true)
        defer { clearAnswerStateIfCurrent() }
        let keywords = SheikhMind.keywords(from: original, limit: 8)
        let query = keywords.joined(separator: " ")
        let found = await store.search(
            query, category: .trusted,
            onBook: { [weak self] title in
                self?.setActivityIfCurrent(.searchingBook(title))
            })
        setActivityIfCurrent(.verifying)
        let ranked = SheikhMind.selfCheck(
            SheikhMind.rank(found, query: query, cap: 4).ranked)
        let passages = ranked.map { $0.passage }
        setLastResultsIfCurrent(passages)
        lastTopic = "تعليق على نص مقطع"
        lastTopicReligious = true
        var lines = ["يا شيخ، أعلق على النص الذي أرفقته أنت وحده، لا على صورة ولا وجه ولا كلام لم يصلني. كلماته المفتاحية: \(keywords.joined(separator: "، ")). والأسماء عندي كما في نصك فقط."]
        lines.append(passages.isEmpty
            ? "بحثت بتلك الكلمات في كتبك فلم أجده في مكتبتك، فلن أخترع رداً دينياً من الويب."
            : "وهذا رد كتبك وحدها بنصه الحرفي ومرجعه المرفقين، قارنه بكلام النص بنفسك؛ إن خالفه فهو مردود بالنص، وإن لم يمسّه فلا أحمّل النص ما لم يقل:")
        memory.remember(topic: "تعليق على نص مقطع",
                        sources: passages.map {
                            "\($0.bookTitle) — \($0.locator)" })
        saveMemory()
        let reviewed = SheikhDoctrineGuard.review(
            question: original,
            generated: lines.joined(separator: "\n"),
            evidence: passages)
        appendIfCurrent(ChatMessage(
            isUser: false, text: reviewed.text,
            passages: passages))
        memory.recordAssistant(reviewed.text)
        saveMemory()
        if speakAnswer {
            await speakIfCurrent(
                String(reviewed.text.prefix(800)))
        }
    }

    /// محرك ادعاءات ودفاع: ثلاثة أشياء منفصلة لا تختلط —
    /// 1) ثبوت النسبة لفلان من الويب بمصادر أو «لم تثبت»،
    /// 2) نص الادعاء كما قاله المستخدم،
    /// 3) الرد الديني من الكتب المضافة فقط باقتباسات حرفية
    /// ومراجع وثقة، وإن غاب الدليل «لم أجده في مكتبتك».
    /// لا اختراع ولا تشهير ولا تهديد ولا دين من الويب.
    private func answerClaim(_ claim: SheikhClaim,
                             speakAnswer: Bool) async {
        lastTopic = claim.claim
        lastTopicReligious = claim.religious
        discussionTopic = nil
        setAnsweringIfCurrent(true)
        defer { clearAnswerStateIfCurrent() }
        // النسبة: استعلام القائل وكلمات الادعاء وحده يذهب إلى Tavily.
        var records: [ExternalRecord] = []
        var failures: [String] = []
        if claim.speaker != "غير مسمى" {
            let query = claim.speaker + " " + claim.claim
            let outcome = await searchExternal(query)
            records = outcome.records
            failures = outcome.failures
        }
        // الرد: الكتب وحدها إن كان الادعاء دينياً.
        var passages: [DisplayPassage] = []
        var confidence = ""
        if claim.religious {
            let found = await store.search(
                claim.claim, category: .trusted,
                onBook: { [weak self] title in
                    self?.setActivityIfCurrent(.searchingBook(title))
                })
            setActivityIfCurrent(.verifying)
            let ranked = SheikhMind.selfCheck(
                SheikhMind.rank(found, query: claim.claim, cap: 4).ranked)
            passages = ranked.map { $0.passage }
            confidence = ranked.first?.confidence ?? ""
            setLastResultsIfCurrent(passages)
        }
        var lines = ["يا شيخ، أفصل لك ثلاثة أشياء لا أخلطها:"]
        lines.append("أولاً — ثبوت النسبة: "
            + SheikhUniversal.attributionVerdict(
                claim: claim, records: records))
        if !failures.isEmpty {
            lines.append("تعذّر في بحث النسبة: \(failures.joined(separator: "؛ ")).")
        }
        // ادعاء معادٍ فيه إساءة إلى محمي يوصف محايداً مختصراً،
        // ولا يتكرر لفظ سبّه في العرض ولا النطق ولا الذاكرة.
        if SheikhGuard.isHostileInsult(claim.claim) {
            lines.append("ثانياً — الادعاء كما وصلني فيه إساءة إلى الصحابة رضي الله عنهم أو أمهات المؤمنين أو الأنبياء عليهم السلام أو رموز الدين، منسوباً إلى «\(claim.speaker)»؛ وصفته ولم أكرر لفظه.")
        } else {
            lines.append("ثانياً — الادعاء كما قلته أنت: «\(claim.claim)» منسوباً إلى «\(claim.speaker)».")
        }
        if claim.religious {
            if passages.isEmpty {
                lines.append("ثالثاً — الرد من القرآن وكتبك: لم أجده في مكتبتك، فلن أخترع رداً دينياً من الويب ولا من عندي. جرّب كلمات أقرب للفظ النصوص في الادعاء.")
            } else {
                lines.append("ثالثاً — الرد من القرآن وكتبك وحدها، ثقة أقوى مقطع \(confidence)، والنصوص المرفقة حرفية بمراجعها، وهي الحكم لا كلامي ولا كلام الويب:")
                for passage in passages {
                    lines.append("• \(passage.bookTitle) — \(passage.locator)")
                }
                lines.append("اقرأ لفظ النص وقارنه بالادعاء بنفسك يا شيخ؛ إن خالفه فالادعاء مردود بالنص، وإن لم يمسّه فلا أحمّل النص ما لم يقل. قل «هات الدليل» لأعيد أقواها أو «درس» أعلّمك منه.")
            }
        } else {
            lines.append("ثالثاً — هذا ادعاء واقعي لا ديني، ففحصه من المصادر المرفقة بعناوينها وروابطها وتواريخها، لا من كتبك ولا من رأيي.")
            let synthesis = SheikhUniversal.webSynthesis(
                records, query: claim.claim)
            if !synthesis.isEmpty { lines.append(synthesis) }
        }
        memory.remember(
            topic: claim.claim,
            sources: records.map { "\($0.title) — \($0.urlString)" }
                + passages.map { "\($0.bookTitle) — \($0.locator)" })
        saveMemory()
        let reviewed = claim.religious
            ? SheikhDoctrineGuard.review(
                question: claim.claim,
                generated: lines.joined(separator: "\n"),
                evidence: passages,
                externalTexts: records.map {
                    $0.title + " " + $0.snippet
                })
            : nil
        appendIfCurrent(ChatMessage(
            isUser: false,
            text: reviewed?.text ?? lines.joined(separator: "\n"),
            passages: passages, externalRecords: records))
        memory.recordAssistant(
            reviewed?.text ?? lines.joined(separator: "\n"))
        saveMemory()
        if speakAnswer {
            await speakIfCurrent(String(
                (reviewed?.text ?? lines.joined(separator: " "))
                    .prefix(900)))
        }
    }

    /// مقارنة دينية: دليل كل طرف من الكتب وحده، مرتباً بلا تكرار،
    /// والفرق يُقرأ من النصين الحرفيين لا من شرح مخترع.
    private func answerComparison(_ first: String, _ second: String,
                                  speakAnswer: Bool) async {
        lastTopic = "\(first) و\(second)"
        lastTopicReligious = true
        setAnsweringIfCurrent(true)
        defer { clearAnswerStateIfCurrent() }
        var allPassages: [DisplayPassage] = []
        var lines = ["يا شيخ، أقارن من القرآن وكتبك وحدها: «\(first)» و«\(second)». الفرق يقرأ من لفظ النصين المرفقين، لا أخترع فرقاً من عندي:"]
        for side in [first, second] {
            let found = await store.search(side, category: .trusted,
                                           onBook: { [weak self] title in
                                               self?.setActivityIfCurrent(.searchingBook(title))
                                           })
            setActivityIfCurrent(.verifying)
            let ranked = SheikhMind.selfCheck(
                SheikhMind.rank(found, query: side, cap: 3).ranked)
            if ranked.isEmpty {
                lines.append("• «\(side)»: لم أجده في مكتبتك.")
            } else {
                lines.append("• «\(side)»: \(SheikhEntityPolicy.counted(ranked.count, one: "مقطع واحد", two: "مقطعان", few: "مقاطع", many: "مقطعاً", hundred: "مقطع"))، ثقة أقواها \(ranked[0].confidence)، من \(ranked[0].passage.bookTitle) — \(ranked[0].passage.locator).")
                allPassages.append(contentsOf: ranked.map { $0.passage })
            }
        }
        setLastResultsIfCurrent(allPassages)
        memory.remember(topic: lastTopic ?? first,
                        sources: allPassages.map {
                            "\($0.bookTitle) — \($0.locator)" })
        saveMemory()
        let reviewed = SheikhDoctrineGuard.review(
            question: "\(first) و\(second)",
            generated: lines.joined(separator: "\n"),
            evidence: allPassages)
        appendIfCurrent(ChatMessage(isUser: false,
                                    text: reviewed.text,
                                    passages: allPassages))
        memory.recordAssistant(reviewed.text)
        saveMemory()
        if speakAnswer {
            await speakIfCurrent(reviewed.text)
        }
    }

    private func answer(_ query: String, speakAnswer: Bool) async {
        guard requestIsCurrent else { return }
        lastTopic = query
        lastTopicReligious = true
        setAnsweringIfCurrent(true)
        defer { clearAnswerStateIfCurrent() }
        setActivityIfCurrent(.thinking)
        let incident = SheikhDirectAnswer.describedIncident(query)
        if let incident, incident.searchQuery.isEmpty {
            let plain = SheikhDirectAnswer.describedVerdict(
                incident, ranked: [])
            let plainText = plain.headline + "\n" + plain.explanation
            appendIfCurrent(ChatMessage(isUser: false, text: plainText))
            memory.recordAssistant(plainText)
            saveMemory()
            if speakAnswer { await speakIfCurrent(plainText) }
            return
        }
        let rankQuery = incident?.searchQuery ?? query
        // استعلامات معلنة إلى لفظ الدليل الحاسم في الكتب، كل
        // لفظ بحث مستقل تُدمج نتائجه بلا تكرار، حتى تصل الآية
        // والحديث معاً لا مقاطع حول الموضوع فقط.
        var trusted: [DisplayPassage] = []
        var seenIDs: Set<String> = []
        // تفكير متعدد المراحل: تفسيرات واستعلامات من القصد
        // والموضوع والكيانات تضاف لاستعلامات لفظ الدليل،
        // والنتائج من السجلات وحدها بمعرفاتها.
        // الاستعلام الواصل نهائي: متابعة الضمير ربطها التوجيه
        // بنصها، فخطة البحث بلا موضوع ذاكرة سابق حتى لا يعيد
        // resolvedFollowUp داخلها لصق سؤال قديم ببحث جديد.
        var planMemory = memory
        planMemory.topic = nil
        let plan = SheikhThinker.plan(
            text: query, memory: planMemory, lastTopicReligious: true)
        // ترتيب تناوبي بلا احتكار مصدر، والباقي لمراجعة ثانية
        // إن ضعف الدليل؛ لا قصّ صامت لاستعلامات الخطة.
        let ordered = SheikhThinker.orderedQueries(
            direct: (incident.map { [$0.searchQuery] } ?? [])
                + SheikhDirectAnswer.searchQueries(query),
            planned: plan.queries)
        func collect(_ queries: [String]) async {
            for searchQuery in queries {
                let found = await store.search(
                    searchQuery, category: .trusted,
                    onBook: { [weak self] title in
                        self?.setActivityIfCurrent(.searchingBook(title))
                    })
                for passage in found
                where !seenIDs.contains(passage.id) {
                    seenIDs.insert(passage.id)
                    trusted.append(passage)
                }
            }
        }
        setActivityIfCurrent(.executing(
            "أبحث في كتبك عن سؤالك الحالي…"))
        await collect(ordered.first)
        setActivityIfCurrent(.verifying)
        // ترتيب أدلة وإزالة تكرار وفحص ذاتي للمعرفات والعزل قبل
        // أي عرض؛ المعروض دليل أو دليلان والباقي مطوي.
        var ranked = SheikhMind.selfCheck(
            SheikhMind.rank(trusted, query: rankQuery, cap: 8).ranked)
        // مراجعة المدبر لجوابه قبل عرضه: إن فرغ الدليل، أو
        // غاب لفظ الحسم عن سؤال حكم، أعيد البحث ببقية
        // الاستعلامات (حتى أربعة) وقُبلت النتيجة فقط بتحسّن
        // مثبت، وإلا بقي الترتيب الأول كما هو.
        let intentEarly = PrivateBrain.intent(
            LibraryStore.normalized(query))
        let hadVerdict = SheikhDirectAnswer.hasVerdict(
            query: query, ranked: ranked)
        let firstSufficiency = SheikhMind.sufficiency(ranked)
        let weak = ranked.isEmpty
            || firstSufficiency.decision != .answer
            || (intentEarly == .question && !hadVerdict)
        if weak, !ordered.rest.isEmpty {
            setActivityIfCurrent(.executing(
                "الدليل ضعيف الصلة بسؤالك؛ أعيد البحث بصيغ أخرى بلا سياق سابق…"))
            let trustedBefore = trusted
            let seenBefore = seenIDs
            await collect(Array(ordered.rest.prefix(4)))
            let retryRanked = SheikhMind.selfCheck(
                SheikhMind.rank(trusted, query: rankQuery, cap: 8).ranked)
            let nowVerdict = SheikhDirectAnswer.hasVerdict(
                query: query, ranked: retryRanked)
            let retrySufficiency = SheikhMind.sufficiency(retryRanked)
            if SheikhThinker.acceptRetry(
                wasEmpty: ranked.isEmpty, hadVerdict: hadVerdict,
                nowEmpty: retryRanked.isEmpty,
                nowVerdict: nowVerdict)
                || retrySufficiency.score > firstSufficiency.score {
                ranked = retryRanked
            } else {
                trusted = trustedBefore
                seenIDs = seenBefore
            }
            setActivityIfCurrent(.verifying)
        }
        // كفاية مخطط كلاود: صلة عابرة دون العتبة وبلا لفظ
        // حسم لا تصير جواباً واثقاً بعد الجولة التصحيحية.
        if SheikhMind.sufficiency(ranked).decision == .abstain,
           !SheikhDirectAnswer.hasVerdict(query: query, ranked: ranked) {
            ranked = []
        }
        setActivityIfCurrent(.executing("أفحص خانة الكتب المعادية للتحذير…"))
        let hostile = await store.search(query, category: .hostile)
        setActivityIfCurrent(.verifying)
        let passages = ranked.map { $0.passage }
        setLastResultsIfCurrent(passages)
        memory.remember(topic: query,
                        sources: passages.map {
                            "\($0.bookTitle) — \($0.locator)" })
        saveMemory()
        if passages.isEmpty {
            appendIfCurrent(ChatMessage(
                isUser: false,
                text: incident.map {
                    let r = SheikhDirectAnswer.describedVerdict($0, ranked: [])
                    return r.headline + "\n" + r.explanation
                        + " " + store.libraryStateText
                } ?? "يا شيخ، لم أجده في مكتبتك. \(store.libraryStateText) لن أخترع جواباً من خارجها. جرّب كلمات أقرب للفظ الكتب أو حدد الموضوع، وإن قصدت غيره قل «لا أقصد هذا، قصدي كذا».",
                hostilePassages: hostile))
            memory.recordAssistant("لم أجده في مكتبتك: \(query)")
            saveMemory()
            if speakAnswer { await speakIfCurrent("يا شيخ، لم أجده في مكتبتك.") }
            return
        }
        let intent = PrivateBrain.intent(LibraryStore.normalized(query))
        if intent != .question, let first = passages.first {
            if intent == .lesson {
                memory.curriculum = SheikhCurriculum.recordLesson(
                    memory.curriculum ?? [], topic: query,
                    now: Date().timeIntervalSince1970)
            }
            var text = intent == .lesson
                ? SheikhMind.adaptiveLesson(topic: query, passage: first,
                                            level: memory.quizLevel)
                : SheikhMind.adaptiveQuiz(topic: query, passage: first,
                                          level: memory.quizLevel)
            if intent == .lesson,
               let progress = SheikhCurriculum.progressLine(
                   memory.curriculum ?? [], topic: query) {
                text += "\n" + progress
            }
            if intent == .quiz {
                pendingQuiz = (topic: query, passageID: first.id,
                               keywords: SheikhMind.keywords(from: first.text),
                               level: memory.quizLevel)
            }
            let reviewedLesson = SheikhDoctrineGuard.review(
                question: query, generated: text, evidence: [first])
            appendIfCurrent(ChatMessage(
                isUser: false, text: reviewedLesson.text,
                passages: [first], hostilePassages: []))
            memory.recordAssistant(reviewedLesson.text)
            saveMemory()
            if speakAnswer {
                await speakIfCurrent(reviewedLesson.text)
            }
            return
        }
        // جواب مباشر أولاً من لفظ نص راجع بمعرفه، ثم دليل أو
        // دليلان قصيران، والباقي خلف «المزيد من الأدلة».
        let direct = incident.map {
            SheikhDirectAnswer.describedVerdict($0, ranked: ranked)
        } ?? SheikhDirectAnswer.compose(
            query: query, ranked: ranked,
            prefersLong: memory.prefersLong)
        let text = direct.headline + "\n" + direct.explanation
        // روابط ذاكرة العلم خلف «المزيد من الأدلة»: تفسير
        // الآية وشرح الحديث بسببهما وثقتهما، لا في وجه الجواب.
        setActivityIfCurrent(.executing("أربط الدليل بتفسيره وشرحه وما يستشهد به…"))
        let related = await store.relatedEvidence(for: direct.primary)
            .filter { candidate in
                !direct.primary.contains(where: { $0.id == candidate.id })
                    && !direct.more.contains(where: { $0.id == candidate.id })
            }
        let more = related + direct.more
        setLastResultsIfCurrent(direct.primary + more)
        // حارس ديني شامل قبل العرض والنطق: إن خالف الجواب
        // سجلاً أو ميّع نصاً واضحاً أو قبل مقدمة موجهة أعيد
        // بناؤه من السجلات، ولا يخرج بصوته ما حُذف من عرضه.
        let reviewed = SheikhDoctrineGuard.review(
            question: query, generated: text,
            evidence: direct.primary, more: more,
            includeFoundationLine: true)
        appendIfCurrent(ChatMessage(
            isUser: false, text: reviewed.text,
            passages: direct.primary,
            morePassages: more,
            hostilePassages: Array(hostile.prefix(2))))
        memory.recordAssistant(reviewed.text)
        saveMemory()
        if speakAnswer {
            if reviewed.rebuilt || !reviewed.violations.isEmpty {
                await speakIfCurrent(
                    String(reviewed.text.prefix(900)))
            } else {
                let evidence = direct.primary.first.map {
                    " والدليل من \($0.bookTitle)، \($0.locator): \(String($0.text.prefix(320)))"
                } ?? ""
                await speakIfCurrent(
                    String((direct.headline + evidence).prefix(900)))
            }
        }
    }

    private static func firstNumber(in text: String) -> Int? {
        let converted = String(text.unicodeScalars.map { scalar -> Character in
            switch scalar.value {
            case 0x660...0x669: return Character(String(scalar.value - 0x660))
            case 0x6F0...0x6F9: return Character(String(scalar.value - 0x6F0))
            default: return Character(scalar)
            }
        })
        return converted.components(separatedBy: CharacterSet.decimalDigits.inverted)
            .compactMap(Int.init).first
    }
}
