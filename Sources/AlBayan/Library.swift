import Combine
import Foundation
import PDFKit

// MARK: - نماذج محفوظة من النسخ الأولى

struct Passage: Codable, Identifiable, Hashable {
    var id = UUID()
    let page: Int
    let text: String
}

enum BookCategory: String, Codable, Hashable {
    case trusted
    case hostile
}

struct Book: Codable, Identifiable, Hashable {
    var id = UUID()
    let title: String
    let passages: [Passage]
    // Optional so libraries saved by 0.1.1 still decode.
    var category: BookCategory? = .trusted
    var effectiveCategory: BookCategory { category ?? .trusted }
}

// MARK: - كتب مرشحة للتنزيل الصريح

struct CatalogFile {
    let label: String
    let url: String
}

struct CatalogBook: Identifiable {
    let id: String
    let title: String
    let author: String
    let aliases: [String]
    let files: [CatalogFile]
    let blockedReason: String?

    var isBlocked: Bool { blockedReason != nil }
}

struct StoredChunk: Codable {
    let id: String
    let volume: Int?
    let page: Int?
    let heading: String
    let text: String
    let search: String

    var locator: String {
        switch (volume, page) {
        case let (volume?, page?) where page > 0:
            return "المجلد \(volume)، صفحة المصدر الرقمي \(page)"
        case let (_, page?) where page > 0:
            return "صفحة المصدر الرقمي \(page)"
        default:
            return "بلا علامة صفحة في المصدر الرقمي"
        }
    }
}

struct DisplayPassage: Codable, Hashable, Identifiable {
    let id: String
    let bookID: String
    let bookTitle: String
    let locator: String
    let heading: String
    /// المعروض في المحادثة: اقتباس قصير حرفي عادة، لا جدار نص.
    let text: String
    let category: BookCategory
    let provisional: Bool
    /// النص الكامل خلف فتح المقطع إن كان المعروض مقتطفاً منه.
    var fullText: String? = nil
}

struct InstalledInfo: Codable {
    let chunkCount: Int
    let bytes: Int64
    let installedAt: Date
}

/// قارئ أسطر متدفق: لا يحمل كتاباً كاملاً في الذاكرة.
final class LineReader {
    private let handle: FileHandle
    private var buffer = Data()
    private var finished = false
    /// إزاحة البايت التي بدأ عندها آخر سطر أُرجع، لبناء فهرس المقاطع.
    private(set) var lineStartOffset: Int64 = 0
    private var offset: Int64 = 0

    init?(_ url: URL) {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        self.handle = handle
    }

    func nextLine() -> String? {
        while true {
            if let newline = buffer.firstIndex(of: 0x0A) {
                let line = buffer[..<newline]
                lineStartOffset = offset
                offset += Int64(newline - buffer.startIndex + 1)
                buffer.removeSubrange(...newline)
                return String(decoding: line, as: UTF8.self)
                    .trimmingCharacters(in: CharacterSet(charactersIn: "\r"))
            }
            if finished {
                guard !buffer.isEmpty else { return nil }
                lineStartOffset = offset
                offset += Int64(buffer.count)
                defer { buffer.removeAll() }
                return String(decoding: buffer, as: UTF8.self)
            }
            // read(upToCount:) يرمي خطأ Swift قابلاً للالتقاط، بخلاف
            // readData(ofLength:) الذي قد يرفع استثناء Objective-C يُنهي التطبيق.
            let piece = (try? handle.read(upToCount: 64 * 1024)) ?? nil
            if let piece, !piece.isEmpty { buffer.append(piece) } else { finished = true }
        }
    }

    func close() { try? handle.close() }
}

@MainActor
final class LibraryStore: ObservableObject {
    @Published private(set) var books: [Book] = []
    @Published private(set) var installed: [String: InstalledInfo] = [:]
    @Published private(set) var status: [String: String] = [:]
    @Published private(set) var busy: Set<String> = []
    @Published var message: String?
    @Published var searchStatus: String?
    /// مقاطع أخفاها المستخدم من نسخته المحلية؛ المصدر نفسه لا يُحرَّف.
    @Published private(set) var hiddenPassageIDs: Set<String> = []

    private var documents: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }
    private var legacyURL: URL { documents.appendingPathComponent("albayan-library.json") }
    private var manifestURL: URL { documents.appendingPathComponent("albayan-catalog.json") }
    private var hiddenURL: URL { documents.appendingPathComponent("albayan-hidden.json") }
    nonisolated static var booksDirectory: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("AlBayanBooks", isDirectory: true)
    }
    nonisolated static func chunksURL(_ bookID: String) -> URL {
        booksDirectory.appendingPathComponent(bookID, isDirectory: true)
            .appendingPathComponent("chunks.jsonl")
    }
    nonisolated static func indexURL(_ bookID: String) -> URL {
        booksDirectory.appendingPathComponent(bookID, isDirectory: true)
            .appendingPathComponent("index.tsv")
    }
    /// ذاكرة العلم لكل كتاب: عقدة لكل مقطع بمعرفه وبابه
    /// وموضوعاته وأحكامه ومراجع آياته وأحاديثه وبصمته.
    nonisolated static func knowledgeURL(_ bookID: String) -> URL {
        booksDirectory.appendingPathComponent(bookID, isDirectory: true)
            .appendingPathComponent("knowledge.jsonl")
    }

    init() {
        if let data = try? Data(contentsOf: legacyURL),
           let saved = try? JSONDecoder().decode([Book].self, from: data) {
            books = saved
        }
        if let data = try? Data(contentsOf: manifestURL),
           let saved = try? JSONDecoder().decode([String: InstalledInfo].self, from: data) {
            // لا نصدق سجلاً ذهب ملفه.
            installed = saved.filter {
                FileManager.default.fileExists(atPath: Self.chunksURL($0.key).path)
            }
        }
        if let data = try? Data(contentsOf: hiddenURL),
           let saved = try? JSONDecoder().decode(Set<String>.self, from: data) {
            hiddenPassageIDs = saved
        }
    }

    func hidePassage(_ id: String) {
        KnowledgeCache.shared.invalidate()
        hiddenPassageIDs.insert(id)
        if let data = try? JSONEncoder().encode(hiddenPassageIDs) {
            try? data.write(to: hiddenURL, options: .atomic)
        }
    }

    func restorePassage(_ id: String) {
        KnowledgeCache.shared.invalidate()
        hiddenPassageIDs.remove(id)
        if let data = try? JSONEncoder().encode(hiddenPassageIDs) {
            try? data.write(to: hiddenURL, options: .atomic)
        }
    }

    // MARK: تنزيل وفهرسة كتاب مرشح

    func install(_ book: CatalogBook) async {
        // القرآن له مخزنه الموثق بالبصمة، لا محلل كتب OpenITI.
        guard book.id != "quran-tanzil",
              !book.isBlocked, !busy.contains(book.id) else { return }
        busy.insert(book.id)
        defer { busy.remove(book.id) }
        let directory = Self.booksDirectory.appendingPathComponent(book.id, isDirectory: true)
        let temporary = directory.appendingPathComponent("chunks.tmp")
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
            try? FileManager.default.removeItem(at: temporary)
            guard FileManager.default.createFile(atPath: temporary.path, contents: nil) else {
                throw CocoaError(.fileWriteUnknown)
            }
            var totalChunks = 0
            var totalBytes: Int64 = 0
            for (index, file) in book.files.enumerated() {
                status[book.id] = "ينزّل \(file.label) (\(index + 1) من \(book.files.count))…"
                guard let url = URL(string: file.url) else { throw URLError(.badURL) }
                let (downloaded, response) = try await URLSession.shared.download(from: url)
                if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                    throw URLError(.badServerResponse)
                }
                if let attributes = try? FileManager.default.attributesOfItem(atPath: downloaded.path),
                   let size = attributes[.size] as? NSNumber {
                    totalBytes += size.int64Value
                }
                status[book.id] = "يفهرس \(file.label)… قد يطول في الكتب الضخمة."
                // يُفتح مقبض الإخراج داخل المهمة المنفصلة نفسها، فلا يعبر
                // FileHandle غير القابل للإرسال حدود التزامن.
                let count = try await Task.detached(priority: .utility) {
                    try Self.parseMarkdown(source: downloaded, bookID: book.id,
                                           fileIndex: index, outputURL: temporary)
                }.value
                totalChunks += count
                try? FileManager.default.removeItem(at: downloaded)
            }
            guard totalChunks > 0 else { throw CocoaError(.fileReadCorruptFile) }
            let destination = Self.chunksURL(book.id)
            try? FileManager.default.removeItem(at: destination)
            try FileManager.default.moveItem(at: temporary, to: destination)
            installed[book.id] = InstalledInfo(chunkCount: totalChunks, bytes: totalBytes, installedAt: Date())
            KnowledgeCache.shared.invalidate(bookID: book.id)
            saveManifest()
            status[book.id] = "يبني فهرس البحث السريع…"
            // فشل الفهرس لا يلغي التثبيت: البحث يبنيه عند أول استعمال
            // أو يرجع للمسح الكامل، فلا يضيع كتاب نُزّل فعلاً.
            let indexed = await Task.detached(priority: .utility) {
                Self.buildIndex(bookID: book.id)
            }.value
            status[book.id] = indexed
                ? "مثبت محلياً مع فهرس بحث سريع: \(totalChunks) مقطعاً. نص رقمي مؤقت غير مدقق."
                : "مثبت محلياً: \(totalChunks) مقطعاً. نص رقمي مؤقت غير مدقق. سيُبنى فهرس البحث عند أول بحث."
        } catch {
            try? FileManager.default.removeItem(at: temporary)
            status[book.id] = "تعذّر التنزيل أو الفهرسة: \(error.localizedDescription)"
        }
    }

    func installAllAvailable() async {
        for book in Catalog.books where book.id != "quran-tanzil"
            && !book.isBlocked && installed[book.id] == nil {
            await install(book)
        }
    }

    func removeCatalog(_ book: CatalogBook) {
        guard book.id != "quran-tanzil" else { return }
        KnowledgeCache.shared.invalidate(bookID: book.id)
        try? FileManager.default.removeItem(
            at: Self.booksDirectory.appendingPathComponent(book.id, isDirectory: true))
        installed[book.id] = nil
        status[book.id] = "حُذف من الجهاز. يمكن تنزيله أو استبدال طبعته لاحقاً."
        saveManifest()
    }

    func remove(_ book: Book) {
        KnowledgeCache.shared.invalidate()
        books.removeAll { $0.id == book.id }
        saveLegacy()
    }

    private func saveManifest() {
        if let data = try? JSONEncoder().encode(installed) {
            try? data.write(to: manifestURL, options: .atomic)
        }
    }

    private func saveLegacy() {
        do {
            try JSONEncoder().encode(books).write(to: legacyURL, options: .atomic)
        } catch {
            message = "تعذّر حفظ المكتبة محلياً."
        }
    }

    // MARK: PDF المستخدم

    func importPDF(_ url: URL, category: BookCategory) async {
        message = "يفهرس PDF محلياً…"
        let imported = await Task.detached(priority: .utility) { () -> Book? in
            let scoped = url.startAccessingSecurityScopedResource()
            defer { if scoped { url.stopAccessingSecurityScopedResource() } }
            guard let document = PDFDocument(url: url) else { return nil }
            var passages: [Passage] = []
            for index in 0..<document.pageCount {
                guard let raw = document.page(at: index)?.string else { continue }
                let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
                guard !text.isEmpty else { continue }
                var start = text.startIndex
                while start < text.endIndex {
                    let end = text.index(start, offsetBy: 1000, limitedBy: text.endIndex) ?? text.endIndex
                    passages.append(Passage(page: index + 1, text: String(text[start..<end])))
                    start = end
                }
            }
            guard !passages.isEmpty else { return nil }
            return Book(title: url.deletingPathExtension().lastPathComponent,
                        passages: passages, category: category)
        }.value
        guard let imported else {
            message = "تعذّرت قراءة PDF أو لا نص قابلاً للاستخراج فيه؛ قد يكون مصوراً ويحتاج OCR."
            return
        }
        KnowledgeCache.shared.invalidate()
        books.removeAll { $0.title == imported.title && $0.effectiveCategory == category }
        books.append(imported)
        books.sort { $0.title < $1.title }
        saveLegacy()
        message = "أُضيف «\(imported.title)» وفُهرس محلياً."
    }

    // MARK: تصفح كتاب مثبت

    func loadChunks(bookID: String, skip: Int, limit: Int = 40) async -> [StoredChunk] {
        await Task.detached(priority: .utility) {
            guard let reader = LineReader(Self.chunksURL(bookID)) else { return [] }
            defer { reader.close() }
            var seen = 0
            var result: [StoredChunk] = []
            let decoder = JSONDecoder()
            while let line = reader.nextLine(), result.count < limit {
                if seen < skip { seen += 1; continue }
                if let chunk = try? decoder.decode(StoredChunk.self, from: Data(line.utf8)) {
                    result.append(chunk)
                }
            }
            return result
        }.value
    }

    func chunk(bookID: String, digitalPage: Int) async -> StoredChunk? {
        await Task.detached(priority: .utility) {
            guard let reader = LineReader(Self.chunksURL(bookID)) else { return nil }
            defer { reader.close() }
            let decoder = JSONDecoder()
            while let line = reader.nextLine() {
                if let chunk = try? decoder.decode(StoredChunk.self, from: Data(line.utf8)),
                   chunk.page == digitalPage {
                    return chunk
                }
            }
            return nil
        }.value
    }

    // MARK: بحث استخراجي

    /// onBook يُستدعى قبل مسح كل كتاب فعلاً، ليعرض المؤشر اسم الكتاب
    /// الجاري بحثه لا مرحلة مخترعة.
    func search(_ query: String, category: BookCategory,
                onBook: (@MainActor (String) -> Void)? = nil) async -> [DisplayPassage] {
        let tokens = Self.tokens(query)
        guard !tokens.isEmpty else { return [] }
        // كاش سريع بمفتاح حالة المكتبة: كتب مثبتة ومقاطع مخفية
        // وكتب PDF، فلا نتيجة قديمة بعد حذف أو إخفاء أو إضافة.
        let cacheKey = [
            category.rawValue, Self.normalized(query),
            installed.keys.sorted().joined(separator: ","),
            String(hiddenPassageIDs.count),
            books.map { "\($0.id.uuidString):\($0.passages.count)" }
                .joined(separator: ","),
            QuranStore.shared.isReady ? "quran" : "noquran",
        ].joined(separator: "|")
        if let cached = KnowledgeCache.shared.result(for: cacheKey) {
            return cached
        }
        let groups = PrivateBrain.queryGroups(tokens)
        let hidden = hiddenPassageIDs
        var scored: [(Double, DisplayPassage)] = []

        if category == .trusted {
            // القرآن مصدر الدين الأول مع الكتب: آياته الحرفية
            // بسورة ورقم تتقدم مقاطع الكتب في كل بحث موثوق.
            onBook?("القرآن الكريم — Tanzil العثماني 1.1")
            await QuranStore.shared.ensureLoaded()
            let verses = QuranStore.shared.search(query)
            if !verses.isEmpty {
                // درجة أعلى من أي مقطع كتاب، وترتيب الآيات بينها
                // كما رتبها بحث القرآن.
                scored.append(contentsOf: verses.enumerated().map {
                    (10_000.0 - Double($0.offset), $0.element)
                })
            }
            for book in Catalog.books where book.id != "quran-tanzil"
                && installed[book.id] != nil {
                searchStatus = "يبحث في \(book.title)…"
                onBook?(book.title)
                let found = await Task.detached(priority: .userInitiated) {
                    Self.searchChunks(bookID: book.id, title: book.title,
                                      query: query, groups: groups, hidden: hidden)
                }.value
                scored.append(contentsOf: found)
            }
        }
        searchStatus = nil

        for book in books where book.effectiveCategory == category {
            onBook?(book.title)
            for passage in book.passages where !hiddenPassageIDs.contains(passage.id.uuidString) {
                let score = Self.score(Self.normalized(passage.text), groups: groups)
                guard score > 0 else { continue }
                scored.append((score, DisplayPassage(
                    id: passage.id.uuidString, bookID: book.id.uuidString,
                    bookTitle: book.title, locator: "صفحة PDF \(passage.page)",
                    heading: "", text: passage.text, category: category, provisional: false)))
            }
        }
        let result = scored.sorted { $0.0 > $1.0 }.prefix(10).map { $0.1 }
        KnowledgeCache.shared.store(result, for: cacheKey)
        return result
    }

    /// بحث موجه في كتاب واحد لروابط ذاكرة العلم: آية إلى
    /// تفسير الطبري، وحديث إلى شرح فتح الباري، بمرجع اللفظ
    /// وبصمته. الرابط مرشح بسببه وثقته، لا ادعاء مضمون.
    func relatedEvidence(for primary: [DisplayPassage]) async -> [DisplayPassage] {
        var related: [DisplayPassage] = []
        for passage in primary {
            let targetID: String?
            switch passage.bookID {
            case "quran-tanzil": targetID = "tabari"
            case "bukhari": targetID = "fath-al-bari"
            default: targetID = nil
            }
            guard let targetID, installed[targetID] != nil,
                  let target = Catalog.books.first(where: { $0.id == targetID })
            else { continue }
            let query = SheikhKnowledge.linkQuery(for: passage)
            let tokens = Self.tokens(query)
            guard !tokens.isEmpty else { continue }
            let groups = PrivateBrain.queryGroups(tokens)
            let hidden = hiddenPassageIDs
            let found = await Task.detached(priority: .utility) {
                Self.searchChunks(bookID: targetID, title: target.title,
                                  query: query, groups: groups, hidden: hidden)
            }.value
            let sourceNode = SheikhKnowledge.node(for: passage)
            for (_, candidate) in found.prefix(4) {
                let candidateNode = SheikhKnowledge.node(for: candidate)
                guard let link = SheikhKnowledge.link(
                    from: sourceNode, to: candidateNode),
                      !related.contains(where: { $0.id == candidate.id })
                else { continue }
                let labelled = DisplayPassage(
                    id: candidate.id, bookID: candidate.bookID,
                    bookTitle: candidate.bookTitle,
                    locator: candidate.locator,
                    heading: "\(link.relation) — \(link.reason) (ثقة الرابط \(link.confidence)٪). "
                        + candidate.heading,
                    text: candidate.text, category: candidate.category,
                    provisional: candidate.provisional,
                    fullText: candidate.fullText)
                related.append(labelled)
                break
            }
        }
        return related
    }

    /// عقد ذاكرة علم كتاب مثبت من ملفها الدائم، بكاش ذاكرة.
    /// إن غابت (كتاب قبل هذه النسخة) بُنيت مع فهرس البحث.
    func knowledgeNodes(bookID: String) async -> [KnowledgeNode] {
        if let cached = KnowledgeCache.shared.nodes(for: bookID) {
            return cached
        }
        let nodes = await Task.detached(priority: .utility) { () -> [KnowledgeNode] in
            if !FileManager.default.fileExists(
                atPath: Self.knowledgeURL(bookID).path) {
                _ = Self.buildIndex(bookID: bookID)
            }
            guard let reader = LineReader(Self.knowledgeURL(bookID))
            else { return [] }
            defer { reader.close() }
            let decoder = JSONDecoder()
            var result: [KnowledgeNode] = []
            while let line = reader.nextLine() {
                if let node = try? decoder.decode(
                    KnowledgeNode.self, from: Data(line.utf8)) {
                    result.append(node)
                }
            }
            return result
        }.value
        KnowledgeCache.shared.storeNodes(nodes, for: bookID)
        return nodes
    }

    // MARK: فهرس مقلوب دائم

    /// يبني `index.tsv` بجانب مقاطع الكتاب: سطر ترويسة فيه عدد المقاطع
    /// وحجم ملفها (لاكتشاف أي تغيير)، وسطر إزاحات بايت لكل مقطع، ثم
    /// سطر لكل كلمة مطبعة: الكلمة ثم `رقم المقطع:تكرارها فيه` مفصولة
    /// بفواصل. البحث بعدها يقرأ قوائم الكلمات المطلوبة فقط ويقفز
    /// بالإزاحة إلى المقاطع المرشحة، بدل فك JSON الكتاب كله في كل
    /// سؤال. ذاكرة البناء: قوائم أزواج أعداد صحيحة لكتاب واحد في كل
    /// مرة وتُحرَّر بعد الكتابة؛ لا كتاب كامل ولا نصوص في الذاكرة.
    /// يعيد false عند أي فشل، فيرجع البحث للمسح الكامل كما كان.
    nonisolated static func buildIndex(bookID: String) -> Bool {
        let chunks = chunksURL(bookID)
        guard let reader = LineReader(chunks) else { return false }
        defer { reader.close() }
        let decoder = JSONDecoder()
        let encoder = JSONEncoder()
        var postings: [String: [(Int, Int)]] = [:]
        var offsets: [Int64] = []
        var ordinal = 0
        // عقد ذاكرة العلم تُكتب متدفقة بجانب الفهرس، فلا تُحمل
        // عقد كتاب ضخم كلها في الذاكرة أثناء البناء.
        let knowledgeDestination = knowledgeURL(bookID)
        let knowledgeTemporary = knowledgeDestination
            .appendingPathExtension("tmp")
        try? FileManager.default.removeItem(at: knowledgeTemporary)
        let knowledgeOutput = FileManager.default.createFile(
            atPath: knowledgeTemporary.path, contents: nil)
            ? try? FileHandle(forWritingTo: knowledgeTemporary) : nil
        var knowledgeOK = knowledgeOutput != nil
        while let line = reader.nextLine() {
            offsets.append(reader.lineStartOffset)
            if let chunk = try? decoder.decode(StoredChunk.self, from: Data(line.utf8)) {
                var counts: [String: Int] = [:]
                for word in chunk.search.components(
                    separatedBy: CharacterSet.alphanumerics.inverted)
                where word.count >= 2 && word.count <= 30 {
                    counts[word, default: 0] += 1
                }
                // مداخل ذاكرة العلم في الفهرس المقلوب نفسه:
                // موضوع وحكم ومرجع آية وحديث وباب، فيصلها
                // البحث بلا مسح عقد الكتاب كلها.
                let node = SheikhKnowledge.node(
                    bookID: bookID, ordinal: ordinal, chunk: chunk)
                for topic in node.topics { counts["__topic_\(topic)"] = 1 }
                for ruling in node.rulings { counts["__ruling_\(ruling)"] = 1 }
                for ref in node.verseRefs {
                    counts["__verse_" + ref.replacingOccurrences(
                        of: ":", with: "_")] = 1
                }
                for ref in node.hadithRefs {
                    counts["__hadith_" + ref.filter { $0.isNumber }] = 1
                }
                if !node.chapter.isEmpty {
                    counts["__chapter"] = 1
                }
                for (word, count) in counts {
                    postings[word, default: []].append((ordinal, count))
                }
                if knowledgeOK, let knowledgeOutput {
                    do {
                        try knowledgeOutput.write(
                            contentsOf: encoder.encode(node))
                        try knowledgeOutput.write(contentsOf: Data([0x0A]))
                    } catch { knowledgeOK = false }
                }
            }
            ordinal += 1
        }
        if let knowledgeOutput { try? knowledgeOutput.close() }
        if knowledgeOK {
            try? FileManager.default.removeItem(at: knowledgeDestination)
            knowledgeOK = (try? FileManager.default.moveItem(
                at: knowledgeTemporary, to: knowledgeDestination)) != nil
        }
        if !knowledgeOK {
            try? FileManager.default.removeItem(at: knowledgeTemporary)
        }
        guard ordinal > 0,
              let attributes = try? FileManager.default.attributesOfItem(atPath: chunks.path),
              let size = attributes[.size] as? NSNumber else { return false }
        let destination = indexURL(bookID)
        let temporary = destination.appendingPathExtension("tmp")
        try? FileManager.default.removeItem(at: temporary)
        guard FileManager.default.createFile(atPath: temporary.path, contents: nil),
              let output = try? FileHandle(forWritingTo: temporary) else { return false }
        var ok = true
        func write(_ text: String) {
            guard ok else { return }
            do { try output.write(contentsOf: Data(text.utf8)) } catch { ok = false }
        }
        write("#v2\t\(ordinal)\t\(size.int64Value)\n")
        write(offsets.map { String($0) }.joined(separator: ",") + "\n")
        var batch = ""
        for word in postings.keys.sorted() {
            let list = (postings[word] ?? []).map { "\($0.0):\($0.1)" }
                .joined(separator: ",")
            batch += word + "\t" + list + "\n"
            if batch.utf8.count > 64 * 1024 { write(batch); batch = "" }
        }
        write(batch)
        try? output.close()
        guard ok else { try? FileManager.default.removeItem(at: temporary); return false }
        try? FileManager.default.removeItem(at: destination)
        do {
            try FileManager.default.moveItem(at: temporary, to: destination)
            return true
        } catch {
            try? FileManager.default.removeItem(at: temporary)
            return false
        }
    }

    /// بحث بالفهرس المقلوب بنفس ترتيب TF-IDF وشرط المجموعات في المسح
    /// الكامل. يعيد nil إن غاب الفهرس أو فسد أو تغيّر ملف المقاطع
    /// بعده، فيبنيه المستدعي أو يرجع للمسح. مطابقة الصيغة داخل الكلمة
    /// كما في المسح (`contains`)، فلا تضيع صيغ الجذع والمرادفات.
    /// فرق معلن وحيد: تكرار الوثائق وعددها يشملان مقاطع أخفاها
    /// المستخدم (تُستبعد من النتائج كما كانت)، أثره في الترتيب هامشي.
    nonisolated private static func searchIndexed(
        bookID: String, title: String, query: String,
        groups: [[String]], hidden: Set<String>
    ) -> [(Double, DisplayPassage)]? {
        guard let reader = LineReader(indexURL(bookID)) else { return nil }
        defer { reader.close() }
        guard let header = reader.nextLine() else { return nil }
        let head = header.split(separator: "\t")
        guard head.count == 3, head[0] == "#v2",
              let chunkCount = Int(head[1]), let chunksBytes = Int64(head[2]),
              let attributes = try? FileManager.default.attributesOfItem(
                  atPath: chunksURL(bookID).path),
              let size = attributes[.size] as? NSNumber,
              size.int64Value == chunksBytes,
              let offsetsLine = reader.nextLine() else { return nil }
        let offsets = offsetsLine.split(separator: ",").compactMap { Int64($0) }
        guard offsets.count == chunkCount else { return nil }

        // صيغة ← مجموعاتها (قد تتكرر الصيغة بين مجموعتين بمرادفاتها).
        var formGroups: [String: [Int]] = [:]
        for (index, group) in groups.enumerated() {
            for form in group { formGroups[form, default: []].append(index) }
        }
        let forms = Array(formGroups.keys)
        // مداخل ذاكرة العلم المطلوبة من سؤال المستخدم نفسه:
        // موضوعاته وأحكامه ومراجع آياته وأحاديثه الصريحة.
        let normalizedQuery = QuranText.searchNormalized(query)
        var wantedSpecial: Set<String> = []
        for topic in SheikhKnowledge.topicIDs(in: normalizedQuery) {
            wantedSpecial.insert("__topic_\(topic)")
        }
        for ruling in SheikhKnowledge.rulingIDs(in: normalizedQuery) {
            wantedSpecial.insert("__ruling_\(ruling)")
        }
        for ref in SheikhKnowledge.verseRefs(in: query) {
            wantedSpecial.insert("__verse_" + ref.replacingOccurrences(
                of: ":", with: "_"))
        }
        for ref in SheikhKnowledge.hadithRefs(in: query) {
            wantedSpecial.insert("__hadith_" + ref.filter { $0.isNumber })
        }
        var knowledgeBoost: [Int: Double] = [:]
        // رقم المقطع ← صيغة ← مجموع مرات ظهورها فيه (بسقف المسح 20).
        var totals: [Int: [String: Int]] = [:]
        while let line = reader.nextLine() {
            guard let tab = line.firstIndex(of: "\t") else { continue }
            let word = String(line[..<tab])
            if wantedSpecial.contains(word) {
                for pair in line[line.index(after: tab)...].split(separator: ",") {
                    let parts = pair.split(separator: ":")
                    if parts.count == 2, let ord = Int(parts[0]) {
                        knowledgeBoost[ord, default: 0] +=
                            word.hasPrefix("__verse_")
                            || word.hasPrefix("__hadith_") ? 12 : 4
                    }
                }
                continue
            }
            if word.hasPrefix("__") { continue }
            let matching = forms.filter { word.contains($0) }
            guard !matching.isEmpty else { continue }
            for pair in line[line.index(after: tab)...].split(separator: ",") {
                let parts = pair.split(separator: ":")
                guard parts.count == 2, let ord = Int(parts[0]),
                      let count = Int(parts[1]), ord >= 0, ord < chunkCount
                else { continue }
                for form in matching {
                    let add = count * PrivateBrain.occurrences(of: form, in: word)
                    totals[ord, default: [:]][form] =
                        min(20, (totals[ord]?[form] ?? 0) + add)
                }
            }
        }
        let required = max(1, (groups.count + 1) / 2)
        var documentFrequency = [Int](repeating: 0, count: groups.count)
        var candidates: [(Double, Int)] = []
        // تكرار الوثائق أولاً لكل مجموعة، ثم الدرجات.
        var frequenciesByOrd: [Int: [Int]] = [:]
        for (ord, byForm) in totals {
            var frequencies = [Int](repeating: 0, count: groups.count)
            for (form, total) in byForm {
                for index in formGroups[form] ?? [] {
                    frequencies[index] = max(frequencies[index], total)
                }
            }
            for index in groups.indices where frequencies[index] > 0 {
                documentFrequency[index] += 1
            }
            frequenciesByOrd[ord] = frequencies
        }
        for (ord, frequencies) in frequenciesByOrd
        where frequencies.filter({ $0 > 0 }).count >= required {
            var value = 0.0
            for index in groups.indices where frequencies[index] > 0 {
                let idf = log(Double(chunkCount + 1) / Double(documentFrequency[index] + 1)) + 1
                value += (1 + log(Double(frequencies[index]))) * idf
            }
            if frequencies.allSatisfy({ $0 > 0 }) { value += 3 }
            value += knowledgeBoost[ord] ?? 0
            candidates.append((value, ord))
        }
        // مقطع يعرفه فهرس الموضوع/الحكم/المرجع وإن فاتته صيغ
        // الكلمات: يدخل مرشحاً بدرجة مدخله وحده.
        let candidateOrds = Set(candidates.map { $0.1 })
        for (ord, boost) in knowledgeBoost
        where !candidateOrds.contains(ord) && boost >= 8 {
            candidates.append((boost, ord))
        }
        candidates.sort { $0.0 > $1.0 }
        // جلب المرشحين بالإزاحة بترتيب الدرجة حتى 10 غير مخفية؛
        // أي فشل فك يعني فهرساً لا يطابق المقاطع، فنرجع للمسح.
        guard let handle = try? FileHandle(forReadingFrom: chunksURL(bookID))
        else { return nil }
        defer { try? handle.close() }
        let decoder = JSONDecoder()
        var result: [(Double, DisplayPassage)] = []
        for (value, ord) in candidates.prefix(80) where result.count < 10 {
            guard let chunk = readChunk(handle: handle, offset: offsets[ord],
                                        decoder: decoder) else { return nil }
            guard !hidden.contains(chunk.id) else { continue }
            result.append((value, DisplayPassage(
                id: chunk.id, bookID: bookID, bookTitle: title, locator: chunk.locator,
                heading: chunk.heading, text: chunk.text, category: .trusted,
                provisional: true)))
        }
        return result
    }

    /// يقرأ سطر مقطع واحد من إزاحته ويفكه؛ nil عند أي فساد.
    nonisolated private static func readChunk(
        handle: FileHandle, offset: Int64, decoder: JSONDecoder
    ) -> StoredChunk? {
        do { try handle.seek(toOffset: UInt64(offset)) } catch { return nil }
        var data = Data()
        while data.count < 1024 * 1024 {
            let piece = (try? handle.read(upToCount: 16 * 1024)) ?? nil
            guard let piece, !piece.isEmpty else { break }
            if let newline = piece.firstIndex(of: 0x0A) {
                data.append(piece[..<newline])
                return try? decoder.decode(StoredChunk.self, from: data)
            }
            data.append(piece)
        }
        guard !data.isEmpty else { return nil }
        return try? decoder.decode(StoredChunk.self, from: data)
    }

    /// TF-IDF داخل الكتاب: الفهرس المقلوب أولاً، فإن غاب بُني مرة
    /// (كتب ثبتت قبل هذه النسخة)، فإن تعذر فمسح متدفق كامل كما كان.
    nonisolated private static func searchChunks(
        bookID: String, title: String, query: String,
        groups: [[String]], hidden: Set<String>
    ) -> [(Double, DisplayPassage)] {
        if let indexed = searchIndexed(bookID: bookID, title: title,
                                       query: query, groups: groups,
                                       hidden: hidden) {
            return indexed
        }
        if buildIndex(bookID: bookID),
           let indexed = searchIndexed(bookID: bookID, title: title,
                                       query: query, groups: groups,
                                       hidden: hidden) {
            return indexed
        }
        guard let reader = LineReader(chunksURL(bookID)) else { return [] }
        defer { reader.close() }
        let decoder = JSONDecoder()
        let required = max(1, (groups.count + 1) / 2)
        var documents = 0
        var documentFrequency = [Int](repeating: 0, count: groups.count)
        var candidates: [([Int], DisplayPassage)] = []
        while let line = reader.nextLine() {
            guard let chunk = try? decoder.decode(StoredChunk.self, from: Data(line.utf8)),
                  !hidden.contains(chunk.id) else { continue }
            documents += 1
            let frequencies = groups.map { group in
                group.map { PrivateBrain.occurrences(of: $0, in: chunk.search) }.max() ?? 0
            }
            for index in groups.indices where frequencies[index] > 0 {
                documentFrequency[index] += 1
            }
            guard frequencies.filter({ $0 > 0 }).count >= required else { continue }
            candidates.append((frequencies, DisplayPassage(
                id: chunk.id, bookID: bookID, bookTitle: title, locator: chunk.locator,
                heading: chunk.heading, text: chunk.text, category: .trusted, provisional: true)))
        }
        let scored = candidates.map { frequencies, passage -> (Double, DisplayPassage) in
            var value = 0.0
            for index in groups.indices where frequencies[index] > 0 {
                let idf = log(Double(documents + 1) / Double(documentFrequency[index] + 1)) + 1
                value += (1 + log(Double(frequencies[index]))) * idf
            }
            if frequencies.allSatisfy({ $0 > 0 }) { value += 3 }
            return (value, passage)
        }
        return Array(scored.sorted { $0.0 > $1.0 }.prefix(10))
    }

    nonisolated static func score(_ haystack: String, groups: [[String]]) -> Double {
        let matched = groups.filter { group in group.contains { haystack.contains($0) } }
        let required = max(1, (groups.count + 1) / 2)
        guard matched.count >= required else { return 0 }
        return Double(matched.count * 10 + (matched.count == groups.count ? 15 : 0))
    }

    nonisolated static func normalized(_ text: String) -> String {
        var value = text.folding(options: [.diacriticInsensitive, .caseInsensitive],
                                 locale: Locale(identifier: "ar"))
        for (from, to) in [("إ", "ا"), ("أ", "ا"), ("آ", "ا"), ("ٱ", "ا"),
                           ("ى", "ي"), ("ة", "ه"), ("ـ", "")] {
            value = value.replacingOccurrences(of: from, with: to)
        }
        return value
    }

    nonisolated static func tokens(_ text: String) -> [String] {
        // القائمة بصيغة ما بعد التطبيع: «على» تصبح «علي» و«إلى» تصبح «الي».
        // كلمات سؤال وحشو فصحى وعراقية: «شنو حكم الغناء» يبحث عن
        // حكم وغناء لا عن شنو، فلا تستهلك مجموعة مطلوبة في الترتيب.
        let stop: Set<String> = ["ما", "ماذا", "كيف", "هل", "في", "من", "الي", "علي", "عن",
                                 "درس", "اختبرني", "اختبار", "علمني", "ان", "هو", "هي", "لي", "اريد", "ابحث", "قول", "قال",
                                 "شنو", "ليش", "شلون", "وين", "منو", "شكد", "هسه", "اكو", "يعني",
                                 "متي", "اين", "لماذا", "الذي", "التي", "هذا", "هذه", "ذلك",
                                 "ايضا", "جدا", "عند", "غير", "كل", "بين", "لدي", "ذو"]
        return Array(Set(normalized(text)
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { $0.count > 1 && !stop.contains($0) }))
    }

    // MARK: محلل OpenITI mARkdown

    /// يلحق بمقاطع الملف الواحد إلى ملف الإخراج المؤقت؛ المقبض يُفتح
    /// ويُغلق هنا داخل المهمة المنفصلة، والكتابة بالصيغة الرامية حتى
    /// يتحول امتلاء القرص إلى خطأ معروض لا انهيار.
    nonisolated private static func parseMarkdown(
        source: URL, bookID: String, fileIndex: Int, outputURL: URL
    ) throws -> Int {
        guard let reader = LineReader(source) else { throw CocoaError(.fileReadUnknown) }
        defer { reader.close() }
        guard let output = try? FileHandle(forWritingTo: outputURL) else {
            throw CocoaError(.fileWriteUnknown)
        }
        defer { try? output.close() }
        _ = try output.seekToEnd()
        let encoder = JSONEncoder()
        let pageRegex = try NSRegularExpression(pattern: #"PageV(\d+)P(\d+)"#)
        let milestoneRegex = try NSRegularExpression(pattern: #"\bms\d+\b|PageEndV\d+P\d+|@Q[BE]@"#)
        var inHeader = true
        var heading = ""
        var volume: Int?
        var page: Int?
        var chunkVolume: Int?
        var chunkPage: Int?
        var current = ""
        var count = 0

        func flush() throws {
            let text = current.trimmingCharacters(in: .whitespacesAndNewlines)
            current = ""
            guard text.count >= 20 else { return }
            count += 1
            let chunk = StoredChunk(
                id: "\(bookID)-\(fileIndex)-\(count)", volume: chunkVolume, page: chunkPage,
                heading: heading, text: text, search: normalized(heading + " " + text))
            try output.write(contentsOf: encoder.encode(chunk))
            try output.write(contentsOf: Data([0x0A]))
        }

        while var line = reader.nextLine() {
            if inHeader {
                if line.contains("#META#Header#End#") { inHeader = false; continue }
                if line.hasPrefix("#META#") || line.hasPrefix("######") ||
                    line.trimmingCharacters(in: .whitespaces).isEmpty { continue }
                inHeader = false
            }
            if let match = pageRegex.matches(
                in: line, range: NSRange(line.startIndex..., in: line)).last,
               let v = Range(match.range(at: 1), in: line),
               let p = Range(match.range(at: 2), in: line) {
                volume = Int(line[v]); page = Int(line[p])
            }
            line = pageRegex.stringByReplacingMatches(
                in: line, range: NSRange(line.startIndex..., in: line), withTemplate: " ")
            line = milestoneRegex.stringByReplacingMatches(
                in: line, range: NSRange(line.startIndex..., in: line), withTemplate: " ")

            let trimmed = line.trimmingCharacters(in: .whitespaces)
            if trimmed.hasPrefix("###") {
                try flush()
                heading = trimmed
                    .replacingOccurrences(of: "#", with: " ")
                    .replacingOccurrences(of: "|", with: " ")
                    .replacingOccurrences(of: "$", with: " ")
                    .trimmingCharacters(in: .whitespaces)
                continue
            }
            var text = trimmed
            if text.hasPrefix("# ") { text = String(text.dropFirst(2)) }
            if text.hasPrefix("~~") { text = String(text.dropFirst(2)) }
            text = text.trimmingCharacters(in: .whitespaces)
            guard !text.isEmpty else { continue }
            if current.isEmpty { chunkVolume = volume; chunkPage = page }
            current += (current.isEmpty ? "" : "\n") + text
            if current.count >= 1200 { try flush() }
        }
        try flush()
        return count
    }
}
