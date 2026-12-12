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
        case .thinking: return "أفكر في قصدك…"
        case .searchingBook(let title): return "أبحث في \(title)…"
        case .searchingWeb: return "أبحث في الويب…"
        case .readingSources: return "أقرأ المصادر…"
        case .verifying: return "أتحقق من الدليل ومراجعه…"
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
                extracted: record.extracted)
        }
    }
}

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
    private(set) var lastTopic: String?
    private(set) var lastTopicReligious = false
    private(set) var discussionTopic: String?
    private(set) var pendingClarification: String?
    /// ذاكرة عقل متعددة الأدوار محفوظة على الجهاز وحده.
    private(set) var memory: SheikhMemory = {
        if let data = UserDefaults.standard.data(forKey: "sheikhMemory.v1"),
           let saved = try? JSONDecoder().decode(SheikhMemory.self, from: data) {
            return saved
        }
        return SheikhMemory()
    }()
    private var pendingQuiz: (topic: String, passageID: String,
                              keywords: [String], level: Int)?
    func saveMemory() {
        if let data = try? JSONEncoder().encode(memory) {
            UserDefaults.standard.set(data, forKey: "sheikhMemory.v1")
        }
    }
    @Published private(set) var visibleElementIDs: [String] = []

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
        // تنزيل القرآن تلقائياً عند أول تشغيل في الخلفية؛
        // المحادثة والكيبورد والصوت حاضرون فوراً ولا ينتظرونه.
        let quranStore = quran
        Task { await quranStore.ensureLoaded() }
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
        for book in Catalog.books
        where book.id != "quran-tanzil"
            && store.installed[book.id] != nil {
            let nodes = await store.knowledgeNodes(bookID: book.id)
            guard !nodes.isEmpty else { continue }
            var cursor = bookLearnCursors[book.id] ?? 0
            if cursor >= nodes.count { continue }
            let batch = Array(nodes[cursor..<min(cursor + 12, nodes.count)])
            cursor += batch.count
            bookLearnCursors[book.id] = cursor
            UserDefaults.standard.set(
                bookLearnCursors, forKey: "sheikhNeural.bookCursors")
            let examples = batch.map { node in
                (text: node.chapter + " "
                     + node.fingerprint.joined(separator: " "),
                 topic: NeuralTopic.fromKnowledgeTopic(
                     node.topics.first ?? ""))
            }
            neural.learnBookBatch(
                bookTitle: book.title, examples: examples,
                progress: "تقدم \(cursor) من \(nodes.count) عقدة")
            return
        }
    }

    func perform(_ action: AppAction) async {
        // مؤشر التنفيذ للفعل المعلن نفسه؛ البحث والنطق لهما مراحلهما.
        switch action {
        case .home: activity = .executing("أنفذ: أفتح الرئيسية…")
        case .openLibrary: activity = .executing("أنفذ: أفتح المكتبة…")
        case .openSettings: activity = .executing("أنفذ: أفتح الإعدادات…")
        case .openConversation: activity = .executing("أنفذ: أفتح المحادثة…")
        case .openWeb: activity = .executing("أنفذ: أفتح الويب للوقائع…")
        case .openCatalogBook(_), .openLegacyBook(_):
            activity = .executing("أنفذ: أفتح الكتاب…")
        case .openPassage: activity = .executing("أنفذ: أفتح المقطع…")
        case .back: activity = .executing("أنفذ: أرجع…")
        case .search(_, _), .speak(_): break
        case .stopSpeaking: activity = .executing("أنفذ: أوقف النطق…")
        case .requestImport: activity = .executing("أنفذ: أجهّز إضافة PDF…")
        case .requestDelete: activity = .executing("أنفذ: أجهّز تأكيد الحذف…")
        }
        defer {
            switch action {
            case .search(_, _): break // answer تمسح مرحلتها بنفسها
            default: activity = nil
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
        case .speak(let text): await voice.speakAndWait(text)
        case .stopSpeaking: voice.stopSpeaking()
        case .requestImport(let category):
            importCategory = category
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
        messages = [ChatMessage(isUser: false, text:
            "وعليكم السلام يا شيخ، حياك الله. اسألني من كتبك، أو عن أي شخصية أو واقعة فأبحث لك بمصادر.")]
        lastTopic = nil
        lastTopicReligious = false
        discussionTopic = nil
        pendingClarification = nil
        pendingQuiz = nil
        lastResults = []
        activeKeyboardID = nil
        path = []
    }

    /// قصد الحوار أولاً، ثم أوامر معلنة، ثم سؤال ديني من الكتب،
    /// ثم واقعة من الويب، ثم موضوع عام أو سؤال توضيح عند الغموض.
    /// كلام الحوار لا يُبحث عنه في الكتب ولا الويب أبداً.
    func handle(_ raw: String, speakAnswer: Bool = false) async {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        lastInteraction = Date()
        neural.noteInteraction()
        activity = .thinking
        defer { activity = nil }
        messages.append(ChatMessage(isUser: true, text: text))
        memory.recordUser(text)
        saveMemory()
        await route(text, speakAnswer: speakAnswer)
    }

    private func route(_ text: String, speakAnswer: Bool) async {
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

        // نص آية مباشرة: من Tanzil العثماني 1.1 المحفوظ حرفياً،
        // بسورة ورقم، لا آية مخترعة ولا من الويب.
        if SheikhUniversal.isQuranVerseRequest(normalized: value) {
            await answerQuranRequest(text, speakAnswer: speakAnswer)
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
            if result.ratio >= 0.4 {
                memory.quizScore += 1
                memory.quizLevel = min(5, memory.quizLevel + 1)
                note("أحسنت يا شيخ. جوابك طابق كلمات النص: \(result.matched.joined(separator: "، ")). رفعت مستواك إلى \(memory.quizLevel). قل «اختبرني في \(quiz.topic)» لسؤال أصعب من كتبك، أو «درس» لدرس جديد.")
            } else {
                memory.quizLevel = max(1, memory.quizLevel - 1)
                note("جوابك ما طابق النص كفاية يا شيخ، وما أجاملك. الكلمات المفتاحية من النص نفسه: \(quiz.keywords.prefix(6).joined(separator: "، ")). نزلت مستواك إلى \(memory.quizLevel). اقرأ المقطع مرة ثانية وقل «اختبرني في \(quiz.topic)» فأعيد بمستوى أيسر.")
            }
            saveMemory()
            if speakAnswer {
                await voice.speakAndWait(
                    messages.last(where: { !$0.isUser })?.text ?? "")
            }
            return
        }

        // اختيار معلق من سؤال توضيح سابق.
        if let pending = pendingClarification {
            let words = SheikhDialogue.words(value)
            if words.count <= 4 {
                if value.contains("كتب") || value.contains("حكم") || value.contains("دليل") {
                    pendingClarification = nil
                    neural.learnCorrection(
                        text: pending, intent: .religious,
                        topic: neural.predict(
                            text: pending,
                            hasLastTopic: memory.topic != nil,
                            lastTopicReligious: lastTopicReligious).topic)
                    await answer(pending, speakAnswer: speakAnswer); return
                }
                if value.contains("ناقش") || value.contains("نتناقش") || value.contains("نتكلم") {
                    pendingClarification = nil
                    neural.learnCorrection(
                        text: pending, intent: .discussion, topic: .general)
                    await startDiscussion(topic: pending, speakAnswer: speakAnswer); return
                }
                if value.contains("ويب") || value.contains("معلوم") || value.contains("نت") {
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
            note("سؤالك مركّب يا شيخ، فككته إلى \(parts.count) أجزاء وأعالجها واحداً واحداً: " + parts.enumerated().map { "\($0.offset + 1). \($0.element)" }.joined(separator: " | "))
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
            switch prediction.intent {
            case .greeting, .social
                where prediction.intentConfidence >= 0.70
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
                    && wordCount <= 9 && memory.topic != nil:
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
            case .lesson, .quiz
                where prediction.intentConfidence >= 0.75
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
            case .person, .fact
                where prediction.intentConfidence >= 0.75
                    && !SheikhDialogue.isReligious(value)
                    && !WebIntent.hasReligiousGuard(value)
                    && !["سلام", "هلا", "مرحبا", "صباح", "مساء",
                         "مبسوط", "تعبان", "زعلان", "ضايج", "فرحان",
                         "تكلمنا", "ذاكرتك", "تتذكر", "حفظت عني",
                         "موضوعنا"].contains(where: {
                             value.contains($0) }):
                await answerWeb(text, original: text,
                                speakAnswer: speakAnswer)
                return
            default:
                break
            }
        }

        if value.contains("تراجع") {
            activity = .executing("أنفذ: أتراجع عن الإخفاء…")
            undoHide(); return
        }
        if value.contains("احذف") && (value.contains("هذه الصفحه") || value.contains("الصفحه") ||
                                      value.contains("هذا المقطع") || value.contains("احذفها") || value.contains("غير جيده")) {
            if let passage = currentPassage {
                pendingPassageHide = passage
            } else {
                note("لا صفحة مقطع مفتوحة الآن (الشاشة: \(currentScreenID))، فلن أخمن ما تريد حذفه. افتح المقطع أولاً.")
            }
            return
        }
        if value.contains("اوقف الصوت") || value.contains("اسكت") || value.contains("قاطع") {
            await perform(.stopSpeaking); note("أوقفت النطق."); return
        }
        if value.contains("ارجع") || value.contains("اغلق") || value.contains("اغلاق") {
            await perform(.back); return
        }
        if value.contains("الرئيسيه") { await perform(.home); return }
        if value.contains("افتح المكتبه") || value == "المكتبه" {
            await perform(.openLibrary); return
        }
        if value.contains("الاعدادات") || value.contains("افتح الاعداد") {
            await perform(.openSettings); return
        }
        if value.contains("افتح المحادثه") || value.contains("كلمني") {
            await perform(.openConversation); return
        }
        if value.contains("افتح الويب") || value == "الويب" {
            await perform(.openWeb); return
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
            if value.contains("احذف") {
                if book.id == "quran-tanzil" {
                    note("القرآن مصدر دينك الأول يا شيخ، لا أحذفه من هنا. إن شككت في نسخته ففي الإعدادات زر إعادة تنزيل نص Tanzil العثماني 1.1 والتحقق من بصمته.")
                    return
                }
                await perform(.requestDelete(DeleteRequest(
                    id: "catalog-\(book.id)", title: book.title,
                    catalogID: book.id, legacyID: nil)))
                return
            }
            if value.contains("افتح") || value.contains("اعرض") {
                if value.contains("صفحه"), let page = Self.firstNumber(in: text),
                   store.installed[book.id] != nil {
                    activity = .searchingBook(book.title)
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
        if speakAnswer { await voice.speakAndWait(text) }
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
        case .identity:
            await replyDialogue(
                SheikhUniversal.identityLine + " عقل خاص مكتوب في كود هذا التطبيق، محلل عربي وبحث في كتبك وحالة تطبيق وقواعد حوار، وفوقها نواة عصبية خاصة درّبناها نحن من الصفر فيها 1,213,377 معاملاً لفهم القصد والموضوع والتوجيه وترتيب الأدلة فقط، لا نموذج لغوي خارجي ولا مليار معامل ولا توليد آيات أو أحكام؛ دقتها على صياغات محجوبة لم ترها قصد 75.8٪ و73.3٪، فهي مستشار توجيه تحرسه القواعد لا عالم معصوم. حلالي وحرامي من القرآن وكتبك المضافة فقط بنصها ومرجعها لا من الويب، والوقائع والأشخاص والقوانين أبحث عنها وأقرأ مصادرها في الويب المعزول. حواري الحر أضيق من نموذج لغوي، فلا أدّعي ما لا أملك.",
                speakAnswer: speakAnswer)
        case .capabilities:
            await replyDialogue(
                "أقدر يا شيخ: أرد التحية وأتحاور وأتذكر آخر موضوع ومتابعاته، أبحث في القرآن وكتبك وأعرض النص بمرجعه وأقول «لم أجده في مكتبتك» إن غاب، أعلّمك درساً وأختبرك من النص، أبحث تلقائياً في الويب وأقرأ أهم المصادر لأي واقعة أو سياسة أو تاريخ أو شخص أو قانون بلا ويكيبيديا وأقارن مصادري، أفحص ادعاء «فلان يقول كذا عن الدين» فأفصل ثبوت نسبته من الويب عن الرد من القرآن وكتبك وحدها، أبحث خلف الكواليس بعدة استعلامات وأقرأ الصفحات وأتتبع روابطها المرتبطة بحدود بلا نافذة تشاهدها، أعرف زماننا من ساعة جهازك وحكامنا ونظامنا من بحث الآن بمصادر وتواريخ لا ذاكرة قديمة، أبحث عن مقطع YouTube من نتائج الويب العامة أو رابطك وأفتح مشغله الرسمي ظاهراً داخل التطبيق بعنوانه ووصفه العام فقط بلا كشط صوت أو ترجمة ولا تنزيل، وأقارن معتقد غيرك من مصادره الظاهرة ثم أرد من القرآن وكتبك وحدها وأقول من الصح بحسبها، والقرآن عندي نص Tanzil العثماني 1.1 يُنزَّل تلقائياً ويُحفظ حرفياً وأجيب الآية بسورة ورقم، لا من الويب ولا اختراعاً، وليس ملف مجمع الملك فهد 3.0 ولا خطه، أحسب وأحوّل وحدات وألخص نصاً تلصقه استخراجياً، وأنفذ أوامر داخل التطبيق. أنا أقصى عقل خاص في الكود، لا نموذج لغوي مثلي تماماً، فلا أدّعي ذلك. جرّب: «من يحكم العراق الآن» أو «نظام العراق» أو «شغل مقطع» بعنوانه أو «ماذا يعتقد كذا وما الرد من كتبي».",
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
                messages.append(ChatMessage(
                    isUser: false,
                    text: "زدتك من كتبك يا شيخ، مقطع آخر في الموضوع نفسه بنصه ومرجعه. وقل «درس» أعلّمك منه أو «اختبرني» أختبرك.",
                    passages: [next]))
                if speakAnswer {
                    await voice.speakAndWait(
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
        messages.append(ChatMessage(isUser: false, text: text))
        memory.recordAssistant(text)
        saveMemory()
    }

    /// بحث ويب بمراحل ظاهرة صادقة: بحث ثم قراءة مصادر، ثم يختفي المؤشر.
    func searchExternal(_ query: String, deep: Bool = false,
                        variants: [String]? = nil,
                        includeDomains: [String]? = nil) async -> WebSearchOutcome {
        activity = .searchingWeb
        defer { activity = nil }
        return await external.search(
            query, deep: deep, variants: variants,
            includeDomains: includeDomains, onPhase: { [weak self] phase in
            self?.activity = phase == .reading ? .readingSources : .searchingWeb
        })
    }

    /// ويب معزول للوقائع: مصادره ظاهرة ولا تصير دليلاً دينياً أبداً.
    /// إن حمل السؤال حكماً دينياً بُحث في الكتب أيضاً وبقي الحكم منها.
    private func answerWeb(_ query: String, original: String, speakAnswer: Bool) async {
        lastTopic = query
        lastTopicReligious = WebIntent.hasReligiousGuard(
            LibraryStore.normalized(original))
        isAnswering = true
        defer { isAnswering = false; activity = nil }
        let outcome = await searchExternal(query, deep: true)
        var passages: [DisplayPassage] = []
        let religious = WebIntent.hasReligiousGuard(LibraryStore.normalized(original))
        if religious {
            passages = await store.search(original, category: .trusted,
                                          onBook: { [weak self] title in
                                              self?.activity = .searchingBook(title)
                                          })
            lastResults = passages
        }
        activity = .verifying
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
        messages.append(ChatMessage(isUser: false, text: lines.joined(separator: "\n"),
                                    passages: passages,
                                    externalRecords: outcome.records))
        memory.recordAssistant(lines.joined(separator: "\n"))
        saveMemory()
        if speakAnswer {
            // ينطق الجواب المباشر أولاً كما ظهر، لا قراءة مصادر.
            await voice.speakAndWait(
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
        isAnswering = true
        defer { isAnswering = false; activity = nil }
        activity = .searchingBook("القرآن الكريم — Tanzil العثماني 1.1")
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
                    self?.activity = .searchingBook(title)
                })
            activity = .verifying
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
        lastResults = passages
        memory.remember(topic: original,
                        sources: passages.map {
                            "\($0.bookTitle) — \($0.locator)" })
        saveMemory()
        messages.append(ChatMessage(
            isUser: false, text: lines.joined(separator: "\n"),
            passages: passages))
        memory.recordAssistant(lines.joined(separator: "\n"))
        saveMemory()
        if speakAnswer {
            if let first = passages.first {
                await voice.speakAndWait(
                    "\(first.bookTitle). \(first.locator). \(String(first.text.prefix(800)))")
            } else {
                await voice.speakAndWait(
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

    /// YouTube بحدوده: بحث عبر نتائج الويب العامة مقيداً بنطاق
    /// YouTube أو رابط المستخدم، عنوان ووصف عام متاح فقط،
    /// ومشغل رسمي مضمن ظاهر عند طلب التشغيل. لا كشط صوت أو
    /// ترجمة أو تعليقات، ولا تنزيل، ولا حكم على كلام لم يُسمع.
    private func answerYouTube(_ request: SheikhYouTube.Request,
                               original: String,
                               speakAnswer: Bool) async {
        isAnswering = true
        defer { isAnswering = false; activity = nil }
        let linkedID = SheikhYouTube.videoID(from: original)
        var records: [ExternalRecord] = []
        var failures: [String] = []
        var videoID = linkedID
        if let linkedID {
            // عنوان ووصف عام من نتائج البحث عن المعرف، لا من
            // كشط صفحة المقطع ولا صوته ولا ترجمته.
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
        if request.play, let videoID {
            playingVideoID = videoID
            playingVideoTitle = chosen?.title
        }
        lastTopic = request.topic ?? chosen?.title ?? "مقطع YouTube"
        lastTopicReligious = false
        var lines: [String] = []
        if let chosen {
            lines.append("يا شيخ، هذا ما وجدته في نتائج الويب العامة عن المقطع: «\(chosen.title)». الوصف العام المتاح في النتيجة مرفق بمصدره ورابطه وتاريخه.")
        } else if linkedID != nil {
            lines.append("يا شيخ، رابطك وصلني، لكن لم تصلني نتيجة عامة بعنوانه ووصفه، فلن أخترع عنواناً.")
        } else {
            lines.append("يا شيخ، بحثت في نتائج YouTube العامة عبر الويب ولم أجد مقطعاً مطابقاً كافياً، ولن أخترع مقطعاً. جرّب عنواناً أدق أو الصق رابطه.")
        }
        if !failures.isEmpty {
            lines.append("تعذّر: \(failures.joined(separator: "؛ ")).")
        }
        if request.play, videoID != nil {
            lines.append("فتحت لك المشغل الرسمي المضمن ظاهراً داخل التطبيق، فوق مربع الكتابة. قد يحتاج التشغيل نقرتك، وبعض المقاطع يمنع صاحبها التضمين فيظهر منعه في المشغل نفسه.")
        }
        lines.append("حدي صريح يا شيخ: لا نافذة مخفية تشغّل وتكشط، لم أسمع كلام المقطع، ولا أنزّل فيديو ولا صوتاً ولا ترجمة ولا أكشط تعليقات، ولا أتجاوز تسجيل دخول أو حظراً أو شروط موقع. المتاح لي عنوان ووصف عام فقط.")
        if request.comment {
            lines.append("وللتعليق الكامل على كلامه: الصق نصه أو ترجمته هنا أو أرفق ملفاً محلياً تملكه، فأعلق على النص نفسه وأرد من كتبك. بلا نص لا أحكم على كلام لم أسمعه، ولا أسمي شخصاً من صورة ولا أتعرف على الوجوه.")
            // إن حمل العنوان أو الوصف ادعاء دينياً ظاهراً، فالرد
            // من القرآن والكتب وحدها على ذلك الظاهر، لا على المقطع كله.
            if let chosen,
               SheikhDialogue.isReligious(
                LibraryStore.normalized(chosen.title + " " + chosen.snippet)) {
                let found = await store.search(
                    chosen.title, category: .trusted,
                    onBook: { [weak self] title in
                        self?.activity = .searchingBook(title)
                    })
                activity = .verifying
                let ranked = SheikhMind.selfCheck(
                    SheikhMind.rank(found, query: chosen.title, cap: 3).ranked)
                let passages = ranked.map { $0.passage }
                lines.append(passages.isEmpty
                    ? "وفي العنوان أو الوصف الظاهر ما يتصل بالدين، وبحثت في القرآن وكتبك فلم أجده في مكتبتك، فلن أرد من الويب."
                    : "وفي العنوان أو الوصف الظاهر ما يتصل بالدين، فهذا رد القرآن وكتبك وحدها على الظاهر فقط، بنصه ومرجعه المرفقين:")
                memory.remember(topic: lastTopic ?? "مقطع YouTube",
                                sources: records.map {
                                    "\($0.title) — \($0.urlString)" })
                saveMemory()
                messages.append(ChatMessage(
                    isUser: false, text: lines.joined(separator: "\n"),
                    passages: passages, externalRecords: records))
                memory.recordAssistant(lines.joined(separator: "\n"))
                saveMemory()
                if speakAnswer {
                    await voice.speakAndWait(
                        String(lines.joined(separator: " ").prefix(800)))
                }
                return
            }
        }
        memory.remember(topic: lastTopic ?? "مقطع YouTube",
                        sources: records.map {
                            "\($0.title) — \($0.urlString)" })
        saveMemory()
        messages.append(ChatMessage(
            isUser: false, text: lines.joined(separator: "\n"),
            externalRecords: records))
        memory.recordAssistant(lines.joined(separator: "\n"))
        saveMemory()
        if speakAnswer {
            await voice.speakAndWait(
                String(lines.joined(separator: " ").prefix(800)))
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
    private func answerBelief(_ topic: String, original: String,
                              speakAnswer: Bool) async {
        lastTopic = topic
        lastTopicReligious = true
        discussionTopic = nil
        isAnswering = true
        defer { isAnswering = false; activity = nil }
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
                self?.activity = .searchingBook(title)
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
                    self?.activity = .searchingBook(title)
                })
            for passage in found where !seenIDs.contains(passage.id) {
                seenIDs.insert(passage.id)
                passages.append(passage)
            }
        }
        activity = .verifying
        let ranked = SheikhMind.selfCheck(
            SheikhMind.rank(passages, query: topic, cap: 6).ranked)
        passages = ranked.map { $0.passage }
        lastResults = passages
        var lines = [SheikhUniversal.identityLine]
        let specified = ["العراق", "سوريا", "لبنان", "مصر", "فلسطين",
                         "اليمن", "الاردن", "الأردن", "السعودية",
                         "ايران", "إيران", "تركيا"]
            .contains { original.contains($0) }
            || original.contains(where: { $0.isNumber })
        lines.append("يا شيخ، الكيان كما سمّيته أنت: «\(topic)»."
            + (specified
                ? ""
                : " لم تحدد بلداً أو زمناً أو فصيلاً، فإن تعددت فصائل بهذا الاسم حدّدها؛ لن أعمم نتيجة فصيل على غيره."))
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
        if claims.isEmpty || passages.isEmpty {
            lines.append("ثانياً — القياس إلى القرآن وكتبك: \(passages.isEmpty ? "لم أجده في مكتبتك لهذا الموضوع" : "لا نقطة موثقة أقيسها")، فلن أخترع حكماً من الويب ولا من عندي. جرّب تحديد الكيان والبلد والفصيل أو كلمات أقرب للفظ النصوص.")
        } else {
            lines.append("ثانياً — قياس كل نقطة موثقة إلى القرآن والسنة في كتبك المحملة وحدها، والنصوص المرفقة حرفية بمراجعها وهي الحكم لا كلامي ولا كلام الويب:")
            for (index, claim) in claims.enumerated() {
                lines.append("\(index + 1). \(SheikhDoctrineGuard.measure(claim: claim.claim, evidence: passages))")
            }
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
        messages.append(ChatMessage(
            isUser: false, text: reviewed.text,
            passages: Array(passages.prefix(2)),
            morePassages: Array(passages.dropFirst(2)),
            externalRecords: outcome.records))
        memory.recordAssistant(reviewed.text)
        saveMemory()
        if speakAnswer {
            await voice.speakAndWait(
                String(reviewed.text.prefix(900)))
        }
    }

    /// تعليق على نص مقطع أرفقه المستخدم: كلمات النص المفتاحية
    /// تبحث في الكتب وحدها، والأسماء كما في النص فقط، بلا تعرف
    /// على وجوه وبلا حكم على ما ليس في النص.
    private func answerTranscriptComment(_ original: String,
                                         speakAnswer: Bool) async {
        isAnswering = true
        defer { isAnswering = false; activity = nil }
        let keywords = SheikhMind.keywords(from: original, limit: 8)
        let query = keywords.joined(separator: " ")
        let found = await store.search(
            query, category: .trusted,
            onBook: { [weak self] title in
                self?.activity = .searchingBook(title)
            })
        activity = .verifying
        let ranked = SheikhMind.selfCheck(
            SheikhMind.rank(found, query: query, cap: 4).ranked)
        let passages = ranked.map { $0.passage }
        lastResults = passages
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
        messages.append(ChatMessage(
            isUser: false, text: reviewed.text,
            passages: passages))
        memory.recordAssistant(reviewed.text)
        saveMemory()
        if speakAnswer {
            await voice.speakAndWait(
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
        isAnswering = true
        defer { isAnswering = false; activity = nil }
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
                    self?.activity = .searchingBook(title)
                })
            activity = .verifying
            let ranked = SheikhMind.selfCheck(
                SheikhMind.rank(found, query: claim.claim, cap: 4).ranked)
            passages = ranked.map { $0.passage }
            confidence = ranked.first?.confidence ?? ""
            lastResults = passages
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
        messages.append(ChatMessage(
            isUser: false,
            text: reviewed?.text ?? lines.joined(separator: "\n"),
            passages: passages, externalRecords: records))
        memory.recordAssistant(
            reviewed?.text ?? lines.joined(separator: "\n"))
        saveMemory()
        if speakAnswer {
            await voice.speakAndWait(String(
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
        isAnswering = true
        defer { isAnswering = false; activity = nil }
        var allPassages: [DisplayPassage] = []
        var lines = ["يا شيخ، أقارن من القرآن وكتبك وحدها: «\(first)» و«\(second)». الفرق يقرأ من لفظ النصين المرفقين، لا أخترع فرقاً من عندي:"]
        for side in [first, second] {
            let found = await store.search(side, category: .trusted,
                                           onBook: { [weak self] title in
                                               self?.activity = .searchingBook(title)
                                           })
            activity = .verifying
            let ranked = SheikhMind.selfCheck(
                SheikhMind.rank(found, query: side, cap: 3).ranked)
            if ranked.isEmpty {
                lines.append("• «\(side)»: لم أجده في مكتبتك.")
            } else {
                lines.append("• «\(side)»: \(ranked.count) مقطعاً، ثقة أقواها \(ranked[0].confidence)، من \(ranked[0].passage.bookTitle) — \(ranked[0].passage.locator).")
                allPassages.append(contentsOf: ranked.map { $0.passage })
            }
        }
        lastResults = allPassages
        memory.remember(topic: lastTopic ?? first,
                        sources: allPassages.map {
                            "\($0.bookTitle) — \($0.locator)" })
        saveMemory()
        let reviewed = SheikhDoctrineGuard.review(
            question: "\(first) و\(second)",
            generated: lines.joined(separator: "\n"),
            evidence: allPassages)
        messages.append(ChatMessage(isUser: false,
                                    text: reviewed.text,
                                    passages: allPassages))
        memory.recordAssistant(reviewed.text)
        saveMemory()
        if speakAnswer {
            await voice.speakAndWait(reviewed.text)
        }
    }

    private func answer(_ query: String, speakAnswer: Bool) async {
        lastTopic = query
        lastTopicReligious = true
        isAnswering = true
        defer { isAnswering = false; activity = nil }
        activity = .thinking
        // استعلامات معلنة إلى لفظ الدليل الحاسم في الكتب، كل
        // لفظ بحث مستقل تُدمج نتائجه بلا تكرار، حتى تصل الآية
        // والحديث معاً لا مقاطع حول الموضوع فقط.
        var trusted: [DisplayPassage] = []
        var seenIDs: Set<String> = []
        // تفكير متعدد المراحل: تفسيرات واستعلامات من القصد
        // والموضوع والكيانات تضاف لاستعلامات لفظ الدليل،
        // والنتائج من السجلات وحدها بمعرفاتها.
        let plan = SheikhThinker.plan(
            text: query, memory: memory, lastTopicReligious: true)
        var allQueries = SheikhDirectAnswer.searchQueries(query)
        for extra in plan.queries where !allQueries.contains(extra) {
            allQueries.append(extra)
        }
        for searchQuery in Array(allQueries.prefix(8)) {
            let found = await store.search(
                searchQuery, category: .trusted,
                onBook: { [weak self] title in
                    self?.activity = .searchingBook(title)
                })
            for passage in found where !seenIDs.contains(passage.id) {
                seenIDs.insert(passage.id)
                trusted.append(passage)
            }
        }
        activity = .executing("أفحص خانة الكتب المعادية للتحذير…")
        let hostile = await store.search(query, category: .hostile)
        activity = .verifying
        // ترتيب أدلة وإزالة تكرار وفحص ذاتي للمعرفات والعزل قبل
        // أي عرض؛ المعروض دليل أو دليلان والباقي مطوي.
        let rankedResult = SheikhMind.rank(trusted, query: query,
                                           cap: 8)
        let ranked = SheikhMind.selfCheck(rankedResult.ranked)
        let passages = ranked.map { $0.passage }
        lastResults = passages
        memory.remember(topic: query,
                        sources: passages.map {
                            "\($0.bookTitle) — \($0.locator)" })
        saveMemory()
        if passages.isEmpty {
            messages.append(ChatMessage(
                isUser: false,
                text: "يا شيخ، لم أجده في مكتبتك. لن أخترع جواباً من خارجها. جرّب كلمات أقرب للفظ الكتب أو حدد الموضوع، وإن قصدت غيره قل «لا أقصد هذا، قصدي كذا».",
                hostilePassages: hostile))
            memory.recordAssistant("لم أجده في مكتبتك: \(query)")
            saveMemory()
            if speakAnswer { await voice.speakAndWait("يا شيخ، لم أجده في مكتبتك.") }
            return
        }
        let intent = PrivateBrain.intent(LibraryStore.normalized(query))
        if intent != .question, let first = passages.first {
            let text = intent == .lesson
                ? SheikhMind.adaptiveLesson(topic: query, passage: first,
                                            level: memory.quizLevel)
                : SheikhMind.adaptiveQuiz(topic: query, passage: first,
                                          level: memory.quizLevel)
            if intent == .quiz {
                pendingQuiz = (topic: query, passageID: first.id,
                               keywords: SheikhMind.keywords(from: first.text),
                               level: memory.quizLevel)
            }
            let reviewedLesson = SheikhDoctrineGuard.review(
                question: query, generated: text, evidence: [first])
            messages.append(ChatMessage(
                isUser: false, text: reviewedLesson.text,
                passages: [first], hostilePassages: []))
            memory.recordAssistant(reviewedLesson.text)
            saveMemory()
            if speakAnswer {
                await voice.speakAndWait(reviewedLesson.text)
            }
            return
        }
        // جواب مباشر أولاً من لفظ نص راجع بمعرفه، ثم دليل أو
        // دليلان قصيران، والباقي خلف «المزيد من الأدلة».
        let direct = SheikhDirectAnswer.compose(
            query: query, ranked: ranked,
            prefersLong: memory.prefersLong)
        let text = direct.headline + "\n" + direct.explanation
        // روابط ذاكرة العلم خلف «المزيد من الأدلة»: تفسير
        // الآية وشرح الحديث بسببهما وثقتهما، لا في وجه الجواب.
        activity = .executing("أربط الآية بتفسيرها والحديث بشرحه…")
        let related = await store.relatedEvidence(for: direct.primary)
            .filter { candidate in
                !direct.primary.contains(where: { $0.id == candidate.id })
                    && !direct.more.contains(where: { $0.id == candidate.id })
            }
        let more = related + direct.more
        lastResults = direct.primary + more
        // حارس ديني شامل قبل العرض والنطق: إن خالف الجواب
        // سجلاً أو ميّع نصاً واضحاً أو قبل مقدمة موجهة أعيد
        // بناؤه من السجلات، ولا يخرج بصوته ما حُذف من عرضه.
        let reviewed = SheikhDoctrineGuard.review(
            question: query, generated: text,
            evidence: direct.primary, more: more,
            includeFoundationLine: true)
        messages.append(ChatMessage(
            isUser: false, text: reviewed.text,
            passages: direct.primary,
            morePassages: more,
            hostilePassages: Array(hostile.prefix(2))))
        memory.recordAssistant(reviewed.text)
        saveMemory()
        if speakAnswer {
            if reviewed.rebuilt || !reviewed.violations.isEmpty {
                await voice.speakAndWait(
                    String(reviewed.text.prefix(900)))
            } else {
                let evidence = direct.primary.first.map {
                    " والدليل من \($0.bookTitle)، \($0.locator): \(String($0.text.prefix(320)))"
                } ?? ""
                await voice.speakAndWait(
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
