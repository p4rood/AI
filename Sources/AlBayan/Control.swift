import Combine
import Foundation

enum Route: Hashable {
    case library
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
    var hostilePassages: [DisplayPassage] = []
    var externalRecords: [ExternalRecord] = []
}

@MainActor
final class AppModel: ObservableObject {
    let store = LibraryStore()
    let voice = VoiceController()
    let external = ExternalStore()
    @Published var path: [Route] = []
    @Published var messages: [ChatMessage] = []
    @Published var importing = false
    @Published var importCategory = BookCategory.trusted
    @Published var pendingDelete: DeleteRequest?
    @Published var isAnswering = false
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
        case nil: return "screen:home"
        case .library?: return "screen:library"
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

    init() {
        store.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
        voice.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
        external.objectWillChange.sink { [weak self] _ in self?.objectWillChange.send() }
            .store(in: &cancellables)
        voice.onTranscript = { [weak self] text in
            await self?.handle(text, speakAnswer: true)
        }
        messages = [ChatMessage(isUser: false, text:
            "حياك الله يا شيخ. أنا شيخ، عقل خاص في الكود: محلل عربي وبحث TF-IDF وحالة تطبيق، لا نموذج خارجي ولا أوزان. فهمي الحر أضيق من نموذج لغوي، ولست نموذج فتوى. أبحث في الكتب المثبتة فقط للدين وأعرض مقاطعها بمراجعها، وأبحث في الويب المعزول للوقائع والأشخاص والقوانين بمصادر ظاهرة دون أن يكون دليلاً دينياً، وأنفذ أوامر داخل التطبيق مثل: افتح المكتبة، افتح البخاري، افتح مسلم صفحة 10، ارجع، أوقف الصوت.")]
    }

    func perform(_ action: AppAction) async {
        // مؤشر التنفيذ للفعل المعلن نفسه؛ البحث والنطق لهما مراحلهما.
        switch action {
        case .home: activity = .executing("أنفذ: أفتح الرئيسية…")
        case .openLibrary: activity = .executing("أنفذ: أفتح المكتبة…")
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
        case .home: path = []
        case .openLibrary: if path.last != .library { path.append(.library) }
        case .openConversation: if path.last != .conversation { path.append(.conversation) }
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

    /// قصد الحوار أولاً، ثم أوامر معلنة، ثم سؤال ديني من الكتب،
    /// ثم واقعة من الويب، ثم موضوع عام أو سؤال توضيح عند الغموض.
    /// كلام الحوار لا يُبحث عنه في الكتب ولا الويب أبداً.
    func handle(_ raw: String, speakAnswer: Bool = false) async {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        activity = .thinking
        defer { activity = nil }
        messages.append(ChatMessage(isUser: true, text: text))
        await route(text, speakAnswer: speakAnswer)
    }

    private func route(_ text: String, speakAnswer: Bool) async {
        let value = LibraryStore.normalized(text)

        // اختيار معلق من سؤال توضيح سابق.
        if let pending = pendingClarification {
            let words = SheikhDialogue.words(value)
            if words.count <= 4 {
                if value.contains("كتب") || value.contains("حكم") || value.contains("دليل") {
                    pendingClarification = nil
                    await answer(pending, speakAnswer: speakAnswer); return
                }
                if value.contains("ناقش") || value.contains("نتناقش") || value.contains("نتكلم") {
                    pendingClarification = nil
                    await startDiscussion(topic: pending, speakAnswer: speakAnswer); return
                }
                if value.contains("ويب") || value.contains("معلوم") || value.contains("نت") {
                    pendingClarification = nil
                    await answerWeb(pending, original: pending,
                                    speakAnswer: speakAnswer); return
                }
            }
            pendingClarification = nil // كلام جديد يلغي الاختيار المعلق
        }

        if let dialogue = SheikhDialogue.classify(normalized: value, original: text) {
            await handleDialogue(dialogue.kind, original: text,
                                 speakAnswer: speakAnswer)
            return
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
        // سؤال عام واقعي (ما/كيف/متى/أين/شنو/ليش): الويب بمصادر.
        let questionWords = ["ما ", "ماذا", "كيف", "متى", "اين", "شنو",
                             "ليش", "لماذا", "كم ", "هل "]
        if questionWords.contains(where: { value.hasPrefix($0) || value.contains(" " + $0) }) {
            await answerWeb(query, original: text, speakAnswer: speakAnswer)
            return
        }
        // كلام قصير غامض: اسأل ولا ترمِ مقاطع عشوائية.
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
        await replyDialogue(
            "فهمت عليك يا شيخ، تحجي عن «\(text)». شنو موقفك منه وشنو أسبابك؟ وإذا تريد نوصل لنتيجة: قل «ناقشني» فنتناقش، أو «من الكتب» فأجيب الدليل من مكتبتك، أو «من الويب» فأبحث وأقرأ المصادر بنفسي.",
            speakAnswer: speakAnswer)
    }

    private func replyDialogue(_ text: String, speakAnswer: Bool) async {
        note(text)
        if speakAnswer { await voice.speakAndWait(text) }
    }

    private func startDiscussion(topic: String?, speakAnswer: Bool) async {
        guard let topic, !topic.isEmpty else {
            await replyDialogue(
                "تمام يا شيخ، نتناقش. اختر الموضوع: دين من كتبك، لو واقعة وشخص وقانون من الويب بمصادر، لو موضوع عام برأيك؟ قل الموضوع وأبدأ وياك، واسألني «هات الدليل» متى ما تريد النص.",
                speakAnswer: speakAnswer)
            return
        }
        discussionTopic = topic
        lastTopic = topic
        lastTopicReligious = SheikhDialogue.isReligious(
            LibraryStore.normalized(topic))
        let source = lastTopicReligious
            ? "وإذا اختلفنا فالحكم للدليل من كتبك، قل «هات الدليل» فأجيبه بنصه ومرجعه"
            : "وإذا احتجنا واقعة بحثت وقرأت المصادر بنفسي وعرضتها عليك"
        await replyDialogue(
            "تمام يا شيخ، نتناقش في «\(topic)». شنو رأيك أنت أولاً وشنو أسبابك؟ \(source).",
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
                "أنا شيخ يا شيخ: عقل خاص مكتوب في كود هذا التطبيق، محلل عربي وبحث في كتبك وحالة تطبيق وقواعد حوار، لا نموذج لغوي خارجي ولا أوزان جاهزة. ديني وحلالي وحرامي من الكتب التي عندك فقط بنصها ومرجعها، والوقائع والأشخاص والقوانين أبحث عنها وأقرأ مصادرها في الويب المعزول. حواري الحر أضيق من نموذج لغوي، فلا أدّعي ما لا أملك.",
                speakAnswer: speakAnswer)
        case .capabilities:
            await replyDialogue(
                "أقدر يا شيخ: أرد التحية وأتحاور وأتذكر آخر موضوع ومتابعاته، أبحث في كتبك وأعرض النص بمرجعه وأقول «لم أجده في مكتبتك» إن غاب، أعلّمك درساً وأختبرك من النص، أبحث في الويب وأقرأ أهم المصادر للوقائع والأشخاص والقوانين بلا ويكيبيديا، وأنفذ أوامر داخل التطبيق: افتح المكتبة، افتح البخاري، ارجع، أوقف الصوت. جرّب: «ناقشني في التوحيد» أو «ما حكم من لم يحكم بما أنزل الله» أو «من هو فلان».",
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
                    "رأيي في شنو يا شيخ؟ حدد الموضوع، وإن كان دينياً فالحكم من كتبك لا من رأيي.",
                    speakAnswer: speakAnswer)
                return
            }
            if SheikhDialogue.isReligious(LibraryStore.normalized(topic)) {
                note("رأيي ما ينفعك يا شيخ، الحكم من كتبك وحدها:")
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
            await replyDialogue(
                "سمعتك يا شيخ: «\(said)». احجي لي أكثر: شنو صار وشنو اللي ببالك؟ أنا أسمعك ونتناقش، وإذا تريد كلام كتبك في حالك قل «هات الدليل» فأبحث فيها، وإذا تريد واقعة من الويب قلها.",
                speakAnswer: speakAnswer)
        case .confession(let query):
            note("يا شيخ، ما أجاملك في دينك ولا أميّع الحكم. هذا كلام كتبك بنصه، اقرأه وارجع:")
            await answer(query, speakAnswer: speakAnswer)
        case .ack:
            if let topic = discussionTopic {
                await replyDialogue(
                    "تمام يا شيخ. نكمل في «\(topic)»: شنو النقطة اللي بعدها عندك، لو تريد الدليل؟",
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
                note("ليش؟ الجواب من نص كتبك نفسه لا من عندي يا شيخ:")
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
    }

    /// بحث ويب بمراحل ظاهرة صادقة: بحث ثم قراءة مصادر، ثم يختفي المؤشر.
    func searchExternal(_ query: String) async -> WebSearchOutcome {
        activity = .searchingWeb
        defer { activity = nil }
        return await external.search(query, onPhase: { [weak self] phase in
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
        let outcome = await searchExternal(query)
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
        var lines = ["يا شيخ، بحثت فعلاً في: \(outcome.searched.joined(separator: "، "))."]
        if !outcome.failures.isEmpty {
            lines.append("تعذّر: \(outcome.failures.joined(separator: "؛ ")).")
        }
        if outcome.records.isEmpty {
            lines.append("لم أجد نتيجة كافية، وهذا لا يعني عدم الوجود، ولن أخترع جواباً. الاستعلام وحده ذهب إلى Tavily، لا كتبك ولا محادثتك.")
        } else {
            lines.append("هذه وقائع قرأتها من مصادر خارجية منسوبة إليها بعناوينها وروابطها وتاريخها، ليست دليلاً دينياً ولا تدخل مكتبتك. الاستعلام وحده ذهب إلى Tavily. عن الأشخاص لا مدح ولا ذم من عندي؛ فرّق في المصدر بين كلام الشخص نفسه وكلام غيره عنه، وانتبه للتعارض وعدم التحقق.")
        }
        if religious {
            lines.append(passages.isEmpty
                ? "أما الحكم الديني فلم أجده في مكتبتك، ولن آخذه من الويب."
                : "أما الحكم الديني فمن مقاطع كتبك المرفقة وحدها، لا من الويب.")
        }
        messages.append(ChatMessage(isUser: false, text: lines.joined(separator: "\n"),
                                    passages: passages,
                                    externalRecords: outcome.records))
        if speakAnswer {
            if outcome.records.isEmpty {
                await voice.speakAndWait("يا شيخ، بحثت في الويب ولم أجد نتيجة كافية، ولن أخترع جواباً.")
            } else {
                // ينطق أهم مصدرين بعنوانيهما؛ بقية المصادر وروابطها في المحادثة.
                let spoken = outcome.records.prefix(2).map {
                    "من مصدر: \($0.title). \(String($0.snippet.prefix(450)))"
                }.joined(separator: " ومصدر آخر: ")
                await voice.speakAndWait(spoken)
            }
        }
    }

    private func answer(_ query: String, speakAnswer: Bool) async {
        lastTopic = query
        lastTopicReligious = true
        isAnswering = true
        defer { isAnswering = false; activity = nil }
        activity = .thinking
        let trusted = await store.search(query, category: .trusted,
                                         onBook: { [weak self] title in
                                             self?.activity = .searchingBook(title)
                                         })
        lastResults = trusted
        activity = .executing("أفحص خانة الكتب المعادية للتحذير…")
        let hostile = await store.search(query, category: .hostile)
        activity = .verifying
        if trusted.isEmpty {
            messages.append(ChatMessage(
                isUser: false,
                text: "يا شيخ، لم أجده في مكتبتك. لن أخترع جواباً من خارجها.",
                hostilePassages: hostile))
            if speakAnswer { await voice.speakAndWait("يا شيخ، لم أجده في مكتبتك.") }
            return
        }
        let intent = PrivateBrain.intent(LibraryStore.normalized(query))
        if intent != .question, let first = trusted.first {
            messages.append(ChatMessage(
                isUser: false,
                text: intent == .lesson
                    ? PrivateBrain.lessonText(topic: query, passage: first)
                    : PrivateBrain.quizText(topic: query, passage: first),
                passages: [first], hostilePassages: []))
            if speakAnswer { await voice.speakAndWait(String(first.text.prefix(800))) }
            return
        }
        messages.append(ChatMessage(
            isUser: false,
            text: "يا شيخ، هذه مقاطع وجدتها في كتبك كما في مصادرها الرقمية، بلا شرح من عندي وبلا فتوى. النصوص الموسومة مؤقتة غير مدققة وليست الطبعات المطبوعة المرشحة.",
            passages: trusted, hostilePassages: hostile))
        if speakAnswer, let first = trusted.first {
            await voice.speakAndWait("\(first.bookTitle). \(first.locator). \(String(first.text.prefix(800)))")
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
