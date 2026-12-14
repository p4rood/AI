import Combine
import Foundation
import PDFKit

// MARK: - نماذج محفوظة من النسخ الأولى

struct Passage: Codable, Identifiable, Hashable {
    var id = UUID()
    let page: Int
    let text: String
}

enum BookCategory: String, Codable, Hashable, Sendable {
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
    /// الحجم الخام المفحوص عند تثبيت الرابط بالتزام؛ صفر يعني
    /// غير مثبت، فلا يدخل المزامنة التلقائية حتى يثبت حجمه
    /// ويحسب ضد سقف التخزين قبل التنزيل لا بعده.
    var expectedBytes: Int64 = 0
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

/// مجالات تنظيمية لخريطة التغطية: وصف للكتاب لا حكم من
/// المبرمج، ووجود كتاب في مجال لا يعني كل المجال ولا كل الدين.
enum LibraryDomain: String, CaseIterable {
    case quran, hadith, creed, fiqh, sira, purification, sects
    case language, afterlife

    var title: String {
        switch self {
        case .quran: return "القرآن والتفسير"
        case .hadith: return "الحديث وشرحه ومصطلحه"
        case .creed: return "العقيدة والتوحيد"
        case .fiqh: return "الفقه وأصوله وقواعده"
        case .sira: return "السيرة والصحابة"
        case .purification: return "التزكية والآداب"
        case .sects: return "الفرق والردود"
        case .language: return "اللغة والمعجم"
        case .afterlife: return "الآخرة والقبر"
        }
    }
}

/// صف خريطة مجال واحد من حالة التثبيت الفعلية لا الكتالوج وحده:
/// المحجوب والمحذوف صراحة لا يحسبان تغطية، وغير المثبت متاح
/// يسمى باسمه حتى لا يدعى علم بكتاب لم ينزل بعد.
struct LibraryCoverageRow: Equatable {
    let domain: LibraryDomain
    var installedTitles: [String] = []
    var availableTitles: [String] = []
    var blockedTitles: [String] = []
    var deletedTitles: [String] = []
}

enum LibraryCoverage {
    static func report(books: [CatalogBook],
                       domains: [String: [LibraryDomain]],
                       installed: Set<String>,
                       explicitlyDeleted: Set<String>,
                       quranReady: Bool) -> [LibraryCoverageRow] {
        LibraryDomain.allCases.map { domain in
            var row = LibraryCoverageRow(domain: domain)
            for book in books
            where (domains[book.id] ?? []).contains(domain) {
                if book.isBlocked {
                    row.blockedTitles.append(book.title)
                } else if book.id == "quran-tanzil" {
                    if quranReady {
                        row.installedTitles.append(book.title)
                    } else {
                        row.availableTitles.append(book.title)
                    }
                } else if installed.contains(book.id) {
                    row.installedTitles.append(book.title)
                } else if explicitlyDeleted.contains(book.id) {
                    row.deletedTitles.append(book.title)
                } else {
                    row.availableTitles.append(book.title)
                }
            }
            return row
        }
    }

    static func text(books: [CatalogBook],
                     domains: [String: [LibraryDomain]],
                     installed: Set<String>,
                     explicitlyDeleted: Set<String>,
                     quranReady: Bool,
                     focus: LibraryDomain?) -> String {
        let rows = report(books: books, domains: domains,
                          installed: installed,
                          explicitlyDeleted: explicitlyDeleted,
                          quranReady: quranReady)
            .filter { focus == nil || $0.domain == focus }
        func names(_ titles: [String]) -> String {
            let shown = titles.prefix(6).joined(separator: "، ")
            return titles.count > 6
                ? shown + "، و\(titles.count - 6) أخرى" : shown
        }
        var lines = ["خريطة مكتبتك الآن يا شيخ، من الكتب المثبتة فعلاً على جهازك لا من قائمة الكتالوج وحدها. النصوص مؤقتة غير مدققة وتنبيه كل كتاب في وصفه بالمكتبة، ووجود كتاب في مجال لا يعني كل المجال ولا أني عالم به:"]
        for row in rows {
            var line = "• \(row.domain.title): "
            if row.installedTitles.isEmpty {
                line += "لا كتاب مثبت فيه بعد"
            } else {
                line += "مثبت \(row.installedTitles.count) (\(names(row.installedTitles)))"
            }
            if !row.availableTitles.isEmpty {
                line += "؛ متاح غير مثبت \(row.availableTitles.count) (\(names(row.availableTitles)))"
            }
            if !row.deletedTitles.isEmpty {
                line += "؛ حذفته صراحة \(row.deletedTitles.count) فلا أحسبه تغطية"
            }
            if !row.blockedTitles.isEmpty {
                line += "؛ محجوب \(row.blockedTitles.count) (\(names(row.blockedTitles)))"
            }
            lines.append(line + ".")
        }
        lines.append("ما لا كتاب مثبتاً فيه أقول فيه «لم أجده في مكتبتك» ولا أخترع، والحكم دائماً بنص الكتاب المثبت ومرجعه.")
        return lines.joined(separator: "\n")
    }
}

/// خطة مزامنة مكتبة واحدة: ما ينزّل الآن بترتيب الكتالوج،
/// وما تخطي ولماذا. نقية قابلة للاختبار بلا شبكة.
struct LibrarySyncPlan: Equatable {
    var queue: [String] = []
    var skippedInstalled: [String] = []
    var skippedBlocked: [String] = []
    var skippedDeleted: [String] = []
    var deferredOverCap: [String] = []
    /// تقدير التخزين الدائم للمخطط: الخام × معامل المشتقات.
    var estimatedBytes: Int64 = 0
}

/// مزامنة تلقائية عند فتح التطبيق (طلب المستخدم 2026-12-13
/// 11:25: كل الكتب المتفق عليها محملة تلقائياً لا كل مرة):
/// القرآن أولاً بمخزنه الموثق، ثم كل كتاب متاح قانوناً وغير
/// مثبت، كتاباً بعد كتاب لا بالتوازي. المثبت السليم لا يعاد،
/// والمحجوب لا يدخل أبداً، وما حذفه المستخدم صراحة لا تعيده
/// المزامنة صامتاً بل بطلب يدوي صريح، وفشل كتاب لا يوقف
/// الباقي ولا يمسح مثبتاً، ولا حلقة إعادة سريعة: الناقص
/// يعاد في فتح لاحق أو بطلب. سقف التخزين الدائم الذي يديره
/// التطبيق 7,000,000,000 بايت (طلب 11:34، تخزين لا RAM):
/// يحسب قبل التنزيل بالخام المثبت ×4 تقديراً للمقاطع والفهرس
/// وعقد المعرفة، وما كسر السقف أو جهل حجمه يؤجل معلناً
/// ويكمل الأصغر اللاحق إن وسعه السقف.
enum LibrarySyncPlanner {
    static let storageCapBytes: Int64 = 7_000_000_000
    static let derivedMultiplier: Int64 = 4

    static func plan(books: [CatalogBook], installed: Set<String>,
                     explicitlyDeleted: Set<String>,
                     includeDeleted: Bool, currentBytes: Int64,
                     capBytes: Int64 = storageCapBytes) -> LibrarySyncPlan {
        var result = LibrarySyncPlan()
        var seen: Set<String> = []
        var projected = currentBytes
        for book in books {
            // القرآن له مخزنه الموثق بالبصمة ويزامن قبل الكتب.
            if book.id == "quran-tanzil" { continue }
            guard seen.insert(book.id).inserted else { continue }
            if book.isBlocked {
                result.skippedBlocked.append(book.id)
                continue
            }
            if installed.contains(book.id) {
                result.skippedInstalled.append(book.id)
                continue
            }
            if explicitlyDeleted.contains(book.id), !includeDeleted {
                result.skippedDeleted.append(book.id)
                continue
            }
            let raw = book.files.reduce(Int64(0)) { $0 + $1.expectedBytes }
            // حجم غير مثبت أو كاسر للسقف: تأجيل معلن لا تنزيل أعمى.
            guard raw > 0 else {
                result.deferredOverCap.append(book.id)
                continue
            }
            let estimate = raw * derivedMultiplier
            guard projected + estimate <= capBytes else {
                result.deferredOverCap.append(book.id)
                continue
            }
            projected += estimate
            result.estimatedBytes += estimate
            result.queue.append(book.id)
        }
        return result
    }

    /// تنفيذ متسلسل بترتيب الخطة: فشل كتاب يسجل ويكمل
    /// التالي، والمعرف المكرر لا ينفذ مرتين.
    static func runQueue(_ ids: [String],
                         install: (String) async -> Bool)
        async -> (succeeded: [String], failed: [String]) {
        var succeeded: [String] = []
        var failed: [String] = []
        var seen: Set<String> = []
        for id in ids where seen.insert(id).inserted {
            if await install(id) { succeeded.append(id) }
            else { failed.append(id) }
        }
        return (succeeded, failed)
    }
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

struct DisplayPassage: Codable, Hashable, Identifiable, Sendable {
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
/// مؤشر قراءة داخل المخزن لا حذف من أوله مع كل سطر: الحذف
/// كان يزيح بقية قطعة 64KB كلها عند كل سطر، فقراءة فهرس
/// كتاب من مئات آلاف الأسطر تنسخ أضعاف حجمه. يُضغط المخزن
/// مرة عند تجاوز المؤشر 64KB فيبقى سقفه قطعتين وسطراً.
final class LineReader {
    private let handle: FileHandle
    private var buffer = Data()
    /// موضع بدء السطر التالي داخل المخزن.
    private var cursor = 0
    private var finished = false
    /// إزاحة البايت التي بدأ عندها آخر سطر أُرجع، لبناء فهرس المقاطع.
    private(set) var lineStartOffset: Int64 = 0
    /// إزاحة أول بايت في المخزن داخل الملف.
    private var bufferOffset: Int64 = 0

    init?(_ url: URL, offset: Int64 = 0) {
        guard offset >= 0,
              let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        if offset > 0 {
            do { try handle.seek(toOffset: UInt64(offset)) }
            catch { return nil }
        }
        self.handle = handle
        self.bufferOffset = offset
        self.lineStartOffset = offset
    }

    private func compactIfNeeded() {
        guard cursor >= 64 * 1024 || cursor == buffer.count,
              cursor > 0 else { return }
        buffer = Data(buffer.dropFirst(cursor))
        bufferOffset += Int64(cursor)
        cursor = 0
    }

    func nextLine() -> String? {
        while true {
            let start = buffer.index(buffer.startIndex, offsetBy: cursor)
            if let newline = buffer[start...].firstIndex(of: 0x0A) {
                var line = buffer[start..<newline]
                lineStartOffset = bufferOffset + Int64(cursor)
                cursor = newline - buffer.startIndex + 1
                // قصّ \r من الطرفين بالبايت كما كان
                // trimmingCharacters، بلا إنشاء CharacterSet
                // ومسح نص عند كل سطر من مئات الآلاف.
                while line.first == 0x0D { line = line.dropFirst() }
                while line.last == 0x0D { line = line.dropLast() }
                let text = String(decoding: line, as: UTF8.self)
                compactIfNeeded()
                return text
            }
            if finished {
                guard cursor < buffer.count else { return nil }
                lineStartOffset = bufferOffset + Int64(cursor)
                let text = String(decoding: buffer[start...],
                                  as: UTF8.self)
                cursor = buffer.count
                compactIfNeeded()
                return text
            }
            compactIfNeeded()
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
    /// كتب حذفها المستخدم صراحة: المزامنة التلقائية لا تعيدها
    /// صامتاً، وتنزيل يدوي صريح وحده يلغي العلامة.
    @Published private(set) var explicitlyDeleted: Set<String> = []
    /// حالة مزامنة المكتبة الظاهرة: تقدم وملخص وفشل معلن.
    @Published private(set) var syncStatus: String?
    @Published private(set) var isSyncing = false
    /// حالة المكتبة بلغة واضحة: مثبت من متاح، ومزامنة أو فشل.
    var libraryStateText: String {
        var available: Int = 0
        for book in Catalog.books
        where book.id != "quran-tanzil" && !book.isBlocked {
            available += 1
        }
        var text: String = "المكتبة: مثبت \(installed.count) من \(SheikhEntityPolicy.counted(available, one: "كتاب واحد متاح", two: "كتابين متاحين", few: "كتب متاحة", many: "كتاباً متاحاً", hundred: "كتاب متاح"))."
        if isSyncing { text += " المزامنة جارية الآن في الخلفية." }
        if let syncStatus { text += " " + syncStatus }
        return text
    }

    private var documents: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
    }
    private var legacyURL: URL { documents.appendingPathComponent("albayan-library.json") }
    private var manifestURL: URL { documents.appendingPathComponent("albayan-catalog.json") }
    private var hiddenURL: URL { documents.appendingPathComponent("albayan-hidden.json") }
    private var deletedURL: URL { documents.appendingPathComponent("albayan-deleted-catalog.json") }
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
    nonisolated static func termsDirectoryURL(_ bookID: String) -> URL {
        booksDirectory.appendingPathComponent(bookID, isDirectory: true)
            .appendingPathComponent("terms.tsv")
    }
    /// فهرس عبارات ثلاثية الكلمات الشائعة ودليل كلمتها الأولى،
    /// بجانب فهرس الكلمات؛ يدخلان حساب سقف 7GB القائم.
    nonisolated static func phrasesURL(_ bookID: String) -> URL {
        booksDirectory.appendingPathComponent(bookID, isDirectory: true)
            .appendingPathComponent("phrases.tsv")
    }
    nonisolated static func phrasesDirectoryURL(_ bookID: String) -> URL {
        booksDirectory.appendingPathComponent(bookID, isDirectory: true)
            .appendingPathComponent("phrases-dir.tsv")
    }
    /// ذاكرة العلم لكل كتاب: عقدة لكل مقطع بمعرفه وبابه
    /// وموضوعاته وأحكامه ومراجع آياته وأحاديثه وبصمته.
    nonisolated static func knowledgeURL(_ bookID: String) -> URL {
        booksDirectory.appendingPathComponent(bookID, isDirectory: true)
            .appendingPathComponent("knowledge.jsonl")
    }
    /// فهرس مفردات دائم لكتاب PDF رفعه المستخدم: مجلد مستقل
    /// بمعرف الكتاب، فيدخل حجمه في حساب سقف 7GB القائم.
    nonisolated static func pdfIndexURL(_ bookID: UUID) -> URL {
        booksDirectory
            .appendingPathComponent(
                "pdf-" + bookID.uuidString.lowercased(),
                isDirectory: true)
            .appendingPathComponent("index.tsv")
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
        if let data = try? Data(contentsOf: deletedURL),
           let saved = try? JSONDecoder().decode(Set<String>.self, from: data) {
            // علامة حذف لكتاب صار مثبتاً لا معنى لها.
            explicitlyDeleted = saved.filter { installed[$0] == nil }
        }
        // كتب PDF القديمة بلا فهرس دائم: يُبنى مرة في الخلفية،
        // والبحث قبل اكتماله يمسح المقاطع كما كان، فلا نتيجة
        // ناقصة ولا انتظار في أول سؤال.
        let legacyBooks = books
        if !legacyBooks.isEmpty {
            Task.detached(priority: .utility) {
                for book in legacyBooks
                where !Self.pdfIndexIsValid(
                    book, at: Self.pdfIndexURL(book.id)) {
                    _ = Self.buildPDFIndex(
                        book, at: Self.pdfIndexURL(book.id))
                }
            }
        }
    }

    private func saveDeleted() {
        if let data = try? JSONEncoder().encode(explicitlyDeleted) {
            try? data.write(to: deletedURL, options: .atomic)
        }
    }

    /// الحجم الفعلي الحالي لملفات الكتب المدارة (مقاطع وفهارس
    /// وعقد)، بعدّ أحجام الملفات لا قراءة محتواها، لحساب
    /// سقف 7GB قبل أي تنزيل جديد.
    private func currentManagedBytes() -> Int64 {
        guard let walker = FileManager.default.enumerator(
            at: Self.booksDirectory,
            includingPropertiesForKeys: [.fileSizeKey, .isRegularFileKey])
        else { return 0 }
        var total: Int64 = 0
        for case let url as URL in walker {
            let values = try? url.resourceValues(
                forKeys: [.fileSizeKey, .isRegularFileKey])
            if values?.isRegularFile == true {
                total += Int64(values?.fileSize ?? 0)
            }
        }
        return total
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

    /// explicit: طلب يدوي من المستخدم يلغي علامة حذفه الصريح
    /// عند النجاح؛ المزامنة التلقائية تمرر false فلا تلغيها.
    @discardableResult
    func install(_ book: CatalogBook, explicit: Bool = true) async -> Bool {
        // القرآن له مخزنه الموثق بالبصمة، لا محلل كتب OpenITI.
        guard book.id != "quran-tanzil",
              !book.isBlocked, !busy.contains(book.id) else { return false }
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
            if explicit, explicitlyDeleted.remove(book.id) != nil {
                saveDeleted()
            }
            return true
        } catch {
            try? FileManager.default.removeItem(at: temporary)
            status[book.id] = "تعذّر التنزيل أو الفهرسة: \(error.localizedDescription)"
            return false
        }
    }

    /// مزامنة تلقائية عند الفتح: الناقص المتاح قانوناً فقط،
    /// متسلسلاً في الخلفية بلا حجب المحادثة. نداءان متزامنان
    /// لا ينتجان تنزيلين: الثاني يرجع فوراً. فشل كتاب يعلن
    /// في حالته ويكمل الباقي، ويعاد الناقص في فتح لاحق.
    func syncLibraryAutomatically() async {
        await runSync(includeDeleted: false, automatic: true)
    }

    /// زر يدوي صريح: يشمل ما حذفه المستخدم صراحة لأنه طلبه
    /// الآن بنفسه، والمحجوب لا يدخل حتى هنا.
    func installAllAvailable() async {
        await runSync(includeDeleted: true, automatic: false)
    }

    private func runSync(includeDeleted: Bool, automatic: Bool) async {
        guard !isSyncing else { return }
        isSyncing = true
        defer { isSyncing = false }
        let plan = LibrarySyncPlanner.plan(
            books: Catalog.books,
            installed: Set(installed.keys),
            explicitlyDeleted: explicitlyDeleted,
            includeDeleted: includeDeleted,
            currentBytes: currentManagedBytes())
        guard !plan.queue.isEmpty else {
            if automatic {
                syncStatus = plan.deferredOverCap.isEmpty
                    ? "المكتبة مكتملة محلياً؛ لا تنزيل عند هذا الفتح."
                    : "أُجّل \(SheikhEntityPolicy.counted(plan.deferredOverCap.count, one: "كتاب واحد", two: "كتابان", few: "كتب", many: "كتاباً", hundred: "كتاب")) لسقف التخزين 7GB أو حجم غير مثبت."
            }
            return
        }
        // الأساسية الصغيرة أولاً حتى يجيب من كتب حقيقية بسرعة،
        // لا أن يبدأ بالطبري وفتح الباري الضخمين فيبدو فارغاً.
        let priority: [String] = ["wasitiyah", "tawhid", "bukhari", "muslim"]
        var queue: [String] = []
        for id in priority where plan.queue.contains(id) { queue.append(id) }
        for id in plan.queue where !priority.contains(id) { queue.append(id) }
        var done = 0
        let outcome = await LibrarySyncPlanner.runQueue(queue) { id in
            guard let book = Catalog.books.first(where: { $0.id == id })
            else { return false }
            done += 1
            self.syncStatus = "مزامنة المكتبة: \(book.title) "
                + "(\(done) من \(queue.count))… أول مرة تحتاج "
                + "اتصالاً وقد تطول، والمحادثة تعمل أثناءها."
            return await self.install(book, explicit: !automatic)
        }
        var parts = ["ثُبّت \(outcome.succeeded.count)"]
        if !outcome.failed.isEmpty {
            parts.append("تعذّر \(outcome.failed.count) وسيعاد الناقص في فتح لاحق أو بطلبك")
        }
        if !plan.deferredOverCap.isEmpty {
            parts.append("أُجّل \(plan.deferredOverCap.count) لسقف 7GB")
        }
        if !plan.skippedDeleted.isEmpty {
            parts.append("الباقي محذوفاً بطلبك لا يعود تلقائياً: \(SheikhEntityPolicy.counted(plan.skippedDeleted.count, one: "كتاب واحد", two: "كتابان", few: "كتب", many: "كتاباً", hundred: "كتاب"))")
        }
        syncStatus = "مزامنة المكتبة: " + parts.joined(separator: "، ") + "."
    }

    func removeCatalog(_ book: CatalogBook) {
        guard book.id != "quran-tanzil" else { return }
        KnowledgeCache.shared.invalidate(bookID: book.id)
        try? FileManager.default.removeItem(
            at: Self.booksDirectory.appendingPathComponent(book.id, isDirectory: true))
        installed[book.id] = nil
        explicitlyDeleted.insert(book.id)
        saveDeleted()
        status[book.id] = "حُذف من الجهاز بطلبك، ولن تعيده المزامنة التلقائية. تنزيل يدوي صريح وحده يعيده أو يستبدل طبعته."
        saveManifest()
    }

    func remove(_ book: Book) {
        KnowledgeCache.shared.invalidate()
        books.removeAll { $0.id == book.id }
        try? FileManager.default.removeItem(
            at: Self.pdfIndexURL(book.id).deletingLastPathComponent())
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
            let book = Book(
                title: url.deletingPathExtension().lastPathComponent,
                passages: passages, category: category)
            // فهرس مفردات دائم يبنى مع الاستيراد نفسه، فلا
            // تُمسح مقاطع الكتاب وتُطبّع كلها في كل بحث بعده.
            // فشله لا يفشل الاستيراد: البحث يرجع للمسح.
            _ = Self.buildPDFIndex(book, at: Self.pdfIndexURL(book.id))
            return book
        }.value
        guard let imported else {
            message = "تعذّرت قراءة PDF أو لا نص قابلاً للاستخراج فيه؛ قد يكون مصوراً ويحتاج OCR."
            return
        }
        KnowledgeCache.shared.invalidate()
        for old in books
        where old.title == imported.title
            && old.effectiveCategory == category {
            try? FileManager.default.removeItem(
                at: Self.pdfIndexURL(old.id).deletingLastPathComponent())
        }
        books.removeAll { $0.title == imported.title && $0.effectiveCategory == category }
        books.append(imported)
        books.sort { $0.title < $1.title }
        saveLegacy()
        message = "أُضيف «\(imported.title)» وفُهرس محلياً."
    }

    /// بصمة كتاب PDF من معرفات مقاطعه وصفحاتها وأطوالها
    /// وطرفي نصوصها: مقاطع الكتاب لا تتغير بعد استيراده،
    /// فتكفي لاكتشاف فهرس كتاب آخر أو نسخة مستبدلة بلا
    /// قراءة النص كله في كل بحث.
    nonisolated static func pdfFingerprint(_ book: Book) -> String {
        var hash: UInt64 = 14695981039346656037
        func mix(_ text: String) {
            for byte in text.utf8 {
                hash ^= UInt64(byte)
                hash &*= 1099511628211
            }
        }
        for passage in book.passages {
            mix(passage.id.uuidString)
            mix("|")
            mix(String(passage.page))
            mix("|")
            mix(String(passage.text.utf8.count))
            mix("|")
            mix(String(passage.text.prefix(16)))
            mix("|")
            mix(String(passage.text.suffix(16)))
            mix(";")
        }
        return String(hash, radix: 16)
    }

    /// يبني فهرس مفردات كتاب PDF: ترويسة بعدد المقاطع
    /// وبصمتها، ثم سطر لكل كلمة مطبعة بأرقام مقاطعها.
    /// كلمات من حرفين إلى 128؛ الأقصر لا تطابق صيغة بحث،
    /// والأطول ملتصقة استخراجاً يبقى مسحها عند الحاجة.
    /// الكتابة مؤقتة ثم استبدال، فلا فهرس نصف مكتوب.
    nonisolated static func buildPDFIndex(
        _ book: Book, at url: URL
    ) -> Bool {
        var postings: [String: [Int]] = [:]
        for (ordinal, passage) in book.passages.enumerated() {
            var seen: Set<String> = []
            let words: [String] = normalized(passage.text)
                .components(
                    separatedBy: CharacterSet.alphanumerics.inverted)
            for word in words
            where word.count >= 2 && word.count <= 128
                && seen.insert(word).inserted {
                postings[word, default: []].append(ordinal)
            }
        }
        let directory: URL = url.deletingLastPathComponent()
        do {
            try FileManager.default.createDirectory(
                at: directory, withIntermediateDirectories: true)
        } catch { return false }
        let temporary: URL = url.appendingPathExtension("tmp")
        try? FileManager.default.removeItem(at: temporary)
        guard FileManager.default.createFile(
                atPath: temporary.path, contents: nil),
              let output = try? FileHandle(forWritingTo: temporary)
        else { return false }
        var ok: Bool = true
        func write(_ text: String) {
            guard ok else { return }
            do {
                try output.write(contentsOf: Data(text.utf8))
            } catch { ok = false }
        }
        write("#pdf1\t\(book.passages.count)\t"
              + pdfFingerprint(book) + "\n")
        var batch: String = ""
        for word in postings.keys.sorted() {
            let ordinals: [Int] = postings[word] ?? []
            let list: String = ordinals.map { String($0) }
                .joined(separator: ",")
            batch += word + "\t" + list + "\n"
            if batch.utf8.count > 64 * 1024 {
                write(batch)
                batch = ""
            }
        }
        write(batch)
        try? output.close()
        guard ok else {
            try? FileManager.default.removeItem(at: temporary)
            return false
        }
        try? FileManager.default.removeItem(at: url)
        do {
            try FileManager.default.moveItem(at: temporary, to: url)
            return true
        } catch {
            try? FileManager.default.removeItem(at: temporary)
            return false
        }
    }

    /// ترويسة الفهرس تطابق هذا الكتاب بعينه، وإلا لا يُستعمل.
    nonisolated static func pdfIndexIsValid(
        _ book: Book, at url: URL
    ) -> Bool {
        guard let reader = LineReader(url) else { return false }
        defer { reader.close() }
        guard let header = reader.nextLine() else { return false }
        let head: [Substring] = header.split(separator: "\t")
        return head.count == 3 && head[0] == "#pdf1"
            && Int(head[1]) == book.passages.count
            && String(head[2]) == pdfFingerprint(book)
    }

    /// أرقام مقاطع PDF التي قد تطابق صيغ البحث، من مفردات
    /// الفهرس وحده وبمطابقة الكلمة نفسها في المسح، فالدرجة
    /// بعدها على المرشحين فقط ولا تتغير النتيجة ولا الترتيب.
    /// nil عند غياب الفهرس أو فساده أو صيغة من حرف واحد،
    /// فيرجع المستدعي لمسح المقاطع كما كان.
    nonisolated static func pdfIndexCandidates(
        _ book: Book, groups: [[String]], at url: URL
    ) -> [Int]? {
        var forms: [String] = []
        for group in groups { forms.append(contentsOf: group) }
        guard !forms.isEmpty,
              forms.allSatisfy({ $0.count >= 2 }) else { return nil }
        guard let reader = LineReader(url) else { return nil }
        defer { reader.close() }
        guard let header = reader.nextLine() else { return nil }
        let head: [Substring] = header.split(separator: "\t")
        guard head.count == 3, head[0] == "#pdf1",
              Int(head[1]) == book.passages.count,
              String(head[2]) == pdfFingerprint(book)
        else { return nil }
        let matcher = PrivateBrain.FormMatcher(forms: forms)
        var found: Set<Int> = []
        while let line = reader.nextLine() {
            guard let tab = line.firstIndex(of: "\t") else {
                return nil
            }
            let word: String = String(line[..<tab])
            if matcher.matchingForms(in: word).isEmpty { continue }
            let tail: Substring = line[line.index(after: tab)...]
            for part in tail.split(separator: ",") {
                guard let ordinal = Int(part),
                      ordinal >= 0,
                      ordinal < book.passages.count
                else { return nil }
                found.insert(ordinal)
            }
        }
        return found.sorted()
    }

    /// مرشحو عبارة دقيقة في كتاب PDF: تقاطع مقاطع كلماتها
    /// من الفهرس، والتحقق من التتابع بعدها على المرشحين.
    /// كلمة غائبة من الفهرس تعني عبارة غائبة فتُرجع فارغة،
    /// وnil للفساد أو كلمة خارج حدود الفهرس فيُمسح الكتاب.
    nonisolated static func pdfExactCandidates(
        _ book: Book, words: [String], at url: URL
    ) -> [Int]? {
        guard !words.isEmpty,
              words.allSatisfy({ $0.count >= 2 && $0.count <= 128 })
        else { return nil }
        guard let reader = LineReader(url) else { return nil }
        defer { reader.close() }
        guard let header = reader.nextLine() else { return nil }
        let head: [Substring] = header.split(separator: "\t")
        guard head.count == 3, head[0] == "#pdf1",
              Int(head[1]) == book.passages.count,
              String(head[2]) == pdfFingerprint(book)
        else { return nil }
        let wanted: Set<String> = Set(words)
        var postings: [String: Set<Int>] = [:]
        while let line = reader.nextLine() {
            guard let tab = line.firstIndex(of: "\t") else {
                return nil
            }
            let word: String = String(line[..<tab])
            if !wanted.contains(word) { continue }
            var ordinals: Set<Int> = []
            let tail: Substring = line[line.index(after: tab)...]
            for part in tail.split(separator: ",") {
                guard let ordinal = Int(part),
                      ordinal >= 0,
                      ordinal < book.passages.count
                else { return nil }
                ordinals.insert(ordinal)
            }
            postings[word] = ordinals
            if postings.count == wanted.count { break }
        }
        guard postings.count == wanted.count else { return [] }
        var result: Set<Int>? = nil
        for word in wanted {
            let ordinals: Set<Int> = postings[word] ?? []
            if let current = result {
                result = current.intersection(ordinals)
            } else {
                result = ordinals
            }
        }
        return (result ?? []).sorted()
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

    /// عمل مستقل لكل كتاب بتوازٍ محدود: ثلاثة كتب معاً على الأكثر
    /// مهما كثرت المثبتة، فلا تتضاعف ذاكرة الفهارس وقوائم المرشحين
    /// بلا سقف على جهاز 8GB، ولا ينتظر كتاب صغير كتاباً ضخماً قبله
    /// كما كان في البحث المتسلسل. النتائج تُرجع بترتيب المدخلات
    /// نفسه لا بترتيب الإنجاز، فدمج المصادر وترتيبها لا يتغيران.
    /// onStart يُستدعى على الخيط الرئيس قبل بدء كل عنصر فعلاً.
    nonisolated static func boundedParallel<T: Sendable>(
        count: Int, limit: Int,
        onStart: (@MainActor (Int) -> Void)? = nil,
        work: @escaping @Sendable (Int) -> T
    ) async -> [T] {
        guard count > 0 else { return [] }
        let window = max(1, min(limit, count))
        return await withTaskGroup(of: (Int, T).self) { group in
            var results = [T?](repeating: nil, count: count)
            var next = 0
            while next < window {
                let index = next
                next += 1
                await onStart?(index)
                group.addTask(priority: .userInitiated) {
                    (index, work(index))
                }
            }
            while let (index, value) = await group.next() {
                results[index] = value
                if next < count {
                    let following = next
                    next += 1
                    await onStart?(following)
                    group.addTask(priority: .userInitiated) {
                        (following, work(following))
                    }
                }
            }
            return results.compactMap { $0 }
        }
    }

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
            // الكتب ملفاتها وفهارسها مستقلة، فتُبحث ثلاثة معاً
            // بسقف ذاكرة، وتُلحق نتائجها بترتيب الكتالوج نفسه.
            let targets = Catalog.books.filter {
                $0.id != "quran-tanzil" && installed[$0.id] != nil
            }
            let targetIDs = targets.map { $0.id }
            let targetTitles = targets.map { $0.title }
            let perBook = await Self.boundedParallel(
                count: targets.count, limit: 3,
                onStart: { [weak self] index in
                    self?.searchStatus = "يبحث في \(targetTitles[index])…"
                    onBook?(targetTitles[index])
                },
                work: { index in
                    Self.searchChunks(bookID: targetIDs[index],
                                      title: targetTitles[index],
                                      query: query, groups: groups,
                                      hidden: hidden)
                })
            for found in perBook {
                scored.append(contentsOf: found)
            }
        }
        searchStatus = nil

        for book in books where book.effectiveCategory == category {
            onBook?(book.title)
            // فهرس PDF الدائم يعطي المرشحين وحدهم للدرجة
            // نفسها؛ غيابه أو فساده يرجع لمسح المقاطع كلها.
            var targets: [Passage] = book.passages
            if let ordinals = Self.pdfIndexCandidates(
                book, groups: groups, at: Self.pdfIndexURL(book.id)) {
                targets = []
                for ordinal in ordinals {
                    targets.append(book.passages[ordinal])
                }
            }
            for passage in targets where !hiddenPassageIDs.contains(passage.id.uuidString) {
                let score = Self.score(Self.normalized(passage.text), groups: groups)
                guard score > 0 else { continue }
                scored.append((score, DisplayPassage(
                    id: passage.id.uuidString, bookID: book.id.uuidString,
                    bookTitle: book.title, locator: "صفحة PDF \(passage.page)",
                    heading: "", text: passage.text, category: category, provisional: false)))
            }
        }
        let result = Self.mergeScored(scored, groups: groups, limit: 14)
        KnowledgeCache.shared.store(result, for: cacheKey)
        return result
    }

    /// بحث عبارة دقيق مطبّع من الفهرس الدائم القائم: عبارات
    /// ثلاثية الكلمات الشائعة إن وجد فهرسها، وإلا قوائم
    /// كلمات العبارة وحدها وتقاطعها من الأندر، ثم تحقق التتابع
    /// في المقاطع المرشحة. لا كلمات وقف محذوفة، ولا مرادفات،
    /// ولا كبت مواضع مكررة. كتب PDF من فهرسها الدائم
    /// بمرشحي تقاطع كلماتها، ومسح مقاطعها عند فساده.
    func searchExactPhrase(_ phrase: String) async -> [DisplayPassage] {
        let words = Self.phraseWords(phrase)
        guard words.count >= 2 else { return [] }
        // مفتاح مفكك بأنواع صريحة: سلاسل + الطويلة بأنواع
        // ضمنية أثقلت فحص أنواع المترجم على iPad.
        let wordsKey: String = words.joined(separator: " ")
        let installedKey: String =
            installed.keys.sorted().joined(separator: ",")
        var bookKeys: [String] = []
        for book in books {
            bookKeys.append("\(book.id.uuidString):\(book.passages.count)")
        }
        let booksKey: String = bookKeys.joined(separator: ",")
        let cacheKey: String = [
            "exact", wordsKey, installedKey,
            String(hiddenPassageIDs.count), booksKey,
        ].joined(separator: "|")
        if let cached = KnowledgeCache.shared.result(for: cacheKey) {
            return cached
        }
        await QuranStore.shared.ensureLoaded()
        var result = QuranStore.shared.search(phrase, limit: 20).filter {
            Self.containsPhrase($0.text, words: words)
        }
        let targets = Catalog.books.filter {
            $0.id != "quran-tanzil" && installed[$0.id] != nil
        }
        let ids = targets.map { $0.id }
        let titles = targets.map { $0.title }
        let hidden = hiddenPassageIDs
        let perBook = await Self.boundedParallel(
            count: targets.count, limit: 3,
            work: { index in
                Self.exactIndexed(bookID: ids[index], title: titles[index],
                                  words: words, hidden: hidden)
            })
        for found in perBook { result.append(contentsOf: found) }
        for book in books where book.effectiveCategory == .trusted {
            var targets: [Passage] = book.passages
            if let ordinals = Self.pdfExactCandidates(
                book, words: words, at: Self.pdfIndexURL(book.id)) {
                targets = []
                for ordinal in ordinals {
                    targets.append(book.passages[ordinal])
                }
            }
            for passage in targets
            where !hidden.contains(passage.id.uuidString)
                && Self.containsPhrase(passage.text, words: words) {
                result.append(DisplayPassage(
                    id: passage.id.uuidString, bookID: book.id.uuidString,
                    bookTitle: book.title,
                    locator: "صفحة PDF \(passage.page)", heading: "",
                    text: passage.text, category: .trusted,
                    provisional: false))
            }
        }
        result = Array(result.prefix(100))
        KnowledgeCache.shared.store(result, for: cacheKey)
        return result
    }

    nonisolated static func phraseWords(_ text: String) -> [String] {
        normalized(text)
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
    }
    nonisolated static func containsPhrase(_ text: String,
                                           words: [String]) -> Bool {
        let hay = " " + phraseWords(text).joined(separator: " ") + " "
        return hay.contains(" " + words.joined(separator: " ") + " ")
    }
    nonisolated private static func exactIndexed(
        bookID: String, title: String, words: [String],
        hidden: Set<String>
    ) -> [DisplayPassage] {
        guard let reader = LineReader(indexURL(bookID)) else { return [] }
        defer { reader.close() }
        guard let header = reader.nextLine() else { return [] }
        let head = header.split(separator: "\t")
        guard head.count == 3, head[0] == "#v2",
              let chunkCount = Int(head[1]),
              let chunksBytes = Int64(head[2]),
              let attributes = try? FileManager.default.attributesOfItem(
                  atPath: chunksURL(bookID).path),
              let size = attributes[.size] as? NSNumber,
              size.int64Value == chunksBytes,
              let offsetsLine = reader.nextLine() else { return [] }
        let offsets = offsetsLine.split(separator: ",")
            .compactMap { Int64($0) }
        guard offsets.count == chunkCount else { return [] }
        // عبارة ثلاث كلمات فأكثر: فهرس العبارات الشائعة يعطي
        // مرشحي تتابعها مباشرة، فلا يجلب تقاطع كلمات شائعة
        // آلاف المقاطع ليتحقق منها واحداً واحداً. غيابه أو
        // فساده أو عدم وجود ثلاثية مخزنة يرجع لتقاطع الكلمات.
        var candidates: Set<Int>? = nil
        if words.count >= 3,
           let ordinals = phraseCandidates(
               bookID: bookID, words: words,
               chunkCount: chunkCount, chunksBytes: chunksBytes) {
            candidates = Set(ordinals)
        }
        if candidates == nil {
        // الفهرس القائم لا يحمل كلمات من حرف واحد؛ التتابع
        // الكامل يتحقق بعد جلب المرشح، فلا تضيع دقته.
        let wanted = Set(words.filter { $0.count >= 2 && $0.count <= 30 })
        guard !wanted.isEmpty else { return [] }
        var postings: [String: Set<Int>] = [:]
        func accept(_ line: String) -> String? {
            guard let tab = line.firstIndex(of: "\t") else { return nil }
            let word = String(line[..<tab])
            if wanted.contains(word) {
                // حلقة صريحة بدل split/compactMap/flatMap/filter
                // متداخلة بأنواع ضمنية: هذا التعبير وحده قيس
                // أبطأ تعبير في Library، وفشل فحص أنواعه على
                // iPad في 0.1.30. السلوك نفسه حرفياً.
                let tail: Substring = line[line.index(after: tab)...]
                var ordinals: Set<Int> = []
                for pair in tail.split(separator: ",") {
                    let fields: [Substring] = pair.split(separator: ":")
                    guard let first: Substring = fields.first,
                          let ordinal: Int = Int(first) else { continue }
                    if ordinal >= 0 && ordinal < chunkCount {
                        ordinals.insert(ordinal)
                    }
                }
                postings[word] = ordinals
            }
            return word
        }
        // دليل بادئات للفهارس الجديدة: قفز لقسم حرفي الكلمة
        // بدل قراءة أسطر الفهرس من أوله. غيابه أو فساده يرجع
        // للمسح القائم، فلا تكسر فهارس قديمة.
        var directory: [String: Int64]? = nil
        if let text = try? String(contentsOf: termsDirectoryURL(bookID),
                                  encoding: .utf8),
           let indexAttributes = try? FileManager.default
               .attributesOfItem(atPath: indexURL(bookID).path),
           let indexSize = indexAttributes[.size] as? NSNumber {
            let lines = text.components(separatedBy: "\n")
            if lines.first == "#d1\t\(chunksBytes)\t\(indexSize.int64Value)" {
                var parsed: [String: Int64] = [:]
                for line in lines.dropFirst() {
                    let parts = line.split(separator: "\t")
                    if parts.count == 2, let offset = Int64(parts[1]),
                       offset >= 0, offset < indexSize.int64Value {
                        parsed[String(parts[0])] = offset
                    }
                }
                if !parsed.isEmpty { directory = parsed }
            }
        }
        if let directory {
            for word in wanted {
                guard let offset = directory[String(word.prefix(2))]
                else { continue }
                guard let section = LineReader(indexURL(bookID),
                                               offset: offset)
                else { continue }
                while let line = section.nextLine() {
                    guard let current = accept(line) else { continue }
                    if current >= word { break }
                }
                section.close()
            }
        } else {
            while let line = reader.nextLine(),
                  postings.count < wanted.count {
                _ = accept(line)
            }
        }
        guard postings.count == wanted.count else { return [] }
        let lists: [Set<Int>] =
            postings.values.sorted { $0.count < $1.count }
        var intersected: Set<Int> = lists[0]
        for list in lists.dropFirst() {
            intersected.formIntersection(list)
        }
        candidates = intersected
        }
        guard let candidates,
              let handle = try? FileHandle(forReadingFrom: chunksURL(bookID))
        else { return [] }
        defer { try? handle.close() }
        let decoder = JSONDecoder()
        var found: [DisplayPassage] = []
        for ord in candidates.sorted() {
            guard let chunk = readChunk(handle: handle,
                                        offset: offsets[ord],
                                        decoder: decoder) else { continue }
            if hidden.contains(chunk.id) { continue }
            let joined: String = chunk.heading + " " + chunk.text
            if !containsPhrase(joined, words: words) { continue }
            found.append(DisplayPassage(
                id: chunk.id, bookID: bookID, bookTitle: title,
                locator: chunk.locator, heading: chunk.heading,
                text: chunk.text, category: .trusted, provisional: true))
        }
        return found
    }

    /// يبني فهرس عبارات ثلاثية كلماتها كلها شائعة في الكتاب
    /// (تكرار وثائقي عند عتبة المستدعي): سطر لكل ثلاثية
    /// مطبعة بأرقام مقاطعها مرتباً، ودليل إزاحة أول سطر لكل
    /// كلمة أولى. الثلاثية ذات كلمة نادرة لا تخزن، فتقاطع
    /// الكلمات عندها محدود أصلاً بقائمة النادرة. سقف أزواج
    /// لكل مقطع يمنع انفجار الحجم؛ تجاوزه أو أي فشل يحذف
    /// الفهرس القديم ولا يترك نصف فهرس، والبحث يرجع لتقاطع
    /// الكلمات كما كان. التسلسل من طبقة بحث المقطع، وهي
    /// تطبيع عنوانه ونصه، والتحقق الأخير على الأصل.
    nonisolated static func buildPhraseIndex(
        bookID: String, commonWords: Set<String>,
        chunkCount: Int, chunksBytes: Int64
    ) -> Bool {
        let destination: URL = phrasesURL(bookID)
        let directoryURL: URL = phrasesDirectoryURL(bookID)
        try? FileManager.default.removeItem(at: destination)
        try? FileManager.default.removeItem(at: directoryURL)
        guard !commonWords.isEmpty, chunkCount > 0,
              let reader = LineReader(chunksURL(bookID))
        else { return false }
        defer { reader.close() }
        let decoder = JSONDecoder()
        var postings: [String: [Int]] = [:]
        var pairs: Int = 0
        let pairCap: Int = max(20_000, chunkCount * 30)
        var ordinal: Int = 0
        while let line = reader.nextLine() {
            if let chunk = try? decoder.decode(
                StoredChunk.self, from: Data(line.utf8)) {
                let sequence: [String] = chunk.search.components(
                    separatedBy: CharacterSet.alphanumerics.inverted)
                    .filter { !$0.isEmpty }
                if sequence.count >= 3 {
                    var seen: Set<String> = []
                    for index in 0...(sequence.count - 3) {
                        let first: String = sequence[index]
                        let second: String = sequence[index + 1]
                        let third: String = sequence[index + 2]
                        guard commonWords.contains(first),
                              commonWords.contains(second),
                              commonWords.contains(third)
                        else { continue }
                        let key: String =
                            first + " " + second + " " + third
                        guard seen.insert(key).inserted else { continue }
                        postings[key, default: []].append(ordinal)
                        pairs += 1
                        if pairs > pairCap { return false }
                    }
                }
            }
            ordinal += 1
        }
        guard ordinal == chunkCount else { return false }
        let temporary: URL = destination.appendingPathExtension("tmp")
        try? FileManager.default.removeItem(at: temporary)
        guard FileManager.default.createFile(
                atPath: temporary.path, contents: nil),
              let output = try? FileHandle(forWritingTo: temporary)
        else { return false }
        var ok: Bool = true
        var written: Int64 = 0
        var directory: [String: Int64] = [:]
        func write(_ text: String) {
            guard ok else { return }
            do {
                try output.write(contentsOf: Data(text.utf8))
                written += Int64(text.utf8.count)
            } catch { ok = false }
        }
        write("#p1\t\(chunkCount)\t\(chunksBytes)\n")
        var batch: String = ""
        for key in postings.keys.sorted() {
            let firstWord: String =
                String(key.split(separator: " ").first ?? "")
            if directory[firstWord] == nil {
                directory[firstWord] =
                    written + Int64(batch.utf8.count)
            }
            let list: String = (postings[key] ?? [])
                .map { String($0) }.joined(separator: ",")
            batch += key + "\t" + list + "\n"
            if batch.utf8.count > 64 * 1024 {
                write(batch)
                batch = ""
            }
        }
        write(batch)
        try? output.close()
        guard ok else {
            try? FileManager.default.removeItem(at: temporary)
            return false
        }
        do {
            try FileManager.default.moveItem(at: temporary, to: destination)
        } catch {
            try? FileManager.default.removeItem(at: temporary)
            return false
        }
        guard let attributes = try? FileManager.default
                .attributesOfItem(atPath: destination.path),
              let phrasesSize = attributes[.size] as? NSNumber
        else {
            try? FileManager.default.removeItem(at: destination)
            return false
        }
        var text: String =
            "#pd1\t\(chunksBytes)\t\(phrasesSize.int64Value)\n"
        for word in directory.keys.sorted() {
            text += "\(word)\t\(directory[word] ?? 0)\n"
        }
        do {
            try text.write(to: directoryURL, atomically: true,
                           encoding: .utf8)
            return true
        } catch {
            try? FileManager.default.removeItem(at: destination)
            return false
        }
    }

    /// مرشحو عبارة من فهرس الثلاثيات: تقاطع قوائم كل ثلاثية
    /// مخزنة في العبارة، فالمقطع الحامل للعبارة في كل قائمة
    /// منها. nil إن غاب الفهرس أو فسد أو لم تخزن أي ثلاثية
    /// من العبارة، فيرجع المستدعي لتقاطع الكلمات؛ وقائمة
    /// فارغة نتيجة مثبتة لا غياب فهرس.
    nonisolated static func phraseCandidates(
        bookID: String, words: [String],
        chunkCount: Int, chunksBytes: Int64
    ) -> [Int]? {
        guard words.count >= 3,
              let attributes = try? FileManager.default
                  .attributesOfItem(atPath: phrasesURL(bookID).path),
              let phrasesSize = attributes[.size] as? NSNumber,
              let directoryText = try? String(
                  contentsOf: phrasesDirectoryURL(bookID),
                  encoding: .utf8)
        else { return nil }
        let directoryLines: [String] =
            directoryText.components(separatedBy: "\n")
        guard directoryLines.first
                == "#pd1\t\(chunksBytes)\t\(phrasesSize.int64Value)"
        else { return nil }
        var directory: [String: Int64] = [:]
        for line in directoryLines.dropFirst() where !line.isEmpty {
            let parts: [Substring] = line.split(separator: "\t")
            guard parts.count == 2,
                  let offset: Int64 = Int64(parts[1]),
                  offset >= 0, offset < phrasesSize.int64Value
            else { return nil }
            directory[String(parts[0])] = offset
        }
        guard let headerReader = LineReader(phrasesURL(bookID))
        else { return nil }
        let header: String? = headerReader.nextLine()
        headerReader.close()
        guard header == "#p1\t\(chunkCount)\t\(chunksBytes)"
        else { return nil }
        var lists: [Set<Int>] = []
        for index in 0...(words.count - 3) {
            let first: String = words[index]
            let second: String = words[index + 1]
            let third: String = words[index + 2]
            // ثلاثية فيها كلمة خارج حدود فهرس الكلمات لا
            // يمكن أن تكون مخزنة، فلا بحث عنها أصلاً.
            guard first.count >= 2, first.count <= 30,
                  second.count >= 2, second.count <= 30,
                  third.count >= 2, third.count <= 30,
                  let offset: Int64 = directory[first],
                  let section = LineReader(
                      phrasesURL(bookID), offset: offset)
            else { continue }
            let key: String = first + " " + second + " " + third
            var found: Set<Int>? = nil
            var corrupt: Bool = false
            while let line = section.nextLine() {
                guard let tab = line.firstIndex(of: "\t") else {
                    corrupt = true
                    break
                }
                let current: String = String(line[..<tab])
                if current > key { break }
                guard current == key else { continue }
                var ordinals: Set<Int> = []
                let tail: Substring = line[line.index(after: tab)...]
                for part in tail.split(separator: ",") {
                    guard let ordinal: Int = Int(part),
                          ordinal >= 0, ordinal < chunkCount
                    else {
                        corrupt = true
                        break
                    }
                    ordinals.insert(ordinal)
                }
                found = ordinals
                break
            }
            section.close()
            if corrupt { return nil }
            if let found { lists.append(found) }
        }
        guard !lists.isEmpty else { return nil }
        let sortedLists: [Set<Int>] =
            lists.sorted { $0.count < $1.count }
        var result: Set<Int> = sortedLists[0]
        for list in sortedLists.dropFirst() {
            result.formIntersection(list)
        }
        return result.sorted()
    }

    /// روابط ذاكرة العلم من الدليل المعروض: آية إلى تفسير
    /// الطبري، وبخاري إلى فتح الباري وعكسه، وأي مقطع يستشهد
    /// بآية صراحة إلى نصها من القرآن نفسه، وكتاب عالم يذكر
    /// مرجع حديث برقمه إلى مرشحه في الصحيحين بثقة أدنى مع
    /// بيان احتمال اختلاف الرقم. الرابط مرشح بسببه وثقته،
    /// لا ادعاء مضمون، وسقفه ستة فلا جدار خلف «المزيد».
    func relatedEvidence(for primary: [DisplayPassage]) async -> [DisplayPassage] {
        var related: [DisplayPassage] = []
        func appendLabelled(_ candidate: DisplayPassage,
                            link: KnowledgeLink) {
            guard related.count < 6,
                  !related.contains(where: { $0.id == candidate.id })
            else { return }
            related.append(DisplayPassage(
                id: candidate.id, bookID: candidate.bookID,
                bookTitle: candidate.bookTitle,
                locator: candidate.locator,
                heading: "\(link.relation) — \(link.reason) (ثقة الرابط \(link.confidence)٪). "
                    + candidate.heading,
                text: candidate.text, category: candidate.category,
                provisional: candidate.provisional,
                fullText: candidate.fullText))
        }
        for passage in primary where related.count < 6 {
            let sourceNode = SheikhKnowledge.node(for: passage)
            // آية مستشهد بها بمرجع صريح: نصها الحرفي من
            // القرآن المحمل مباشرة، بلا بحث ولا ملخص.
            if passage.bookID != "quran-tanzil",
               let ref = sourceNode.verseRefs.first {
                await QuranStore.shared.ensureLoaded()
                if let verse = QuranStore.shared.verseDisplay(ref: ref),
                   let link = SheikhKnowledge.link(
                       from: sourceNode,
                       to: SheikhKnowledge.node(for: verse)) {
                    appendLabelled(verse, link: link)
                }
            }
            let targetIDs: [String]
            switch passage.bookID {
            case "quran-tanzil":
                targetIDs = ["tabari"]
            case "bukhari":
                targetIDs = ["fath-al-bari"]
            case "fath-al-bari":
                targetIDs = ["bukhari"]
            case "muslim":
                // لا شرح مسلم محمل، فلا يُنسب فتح الباري إليه؛
                // يبقى رابط الآية المستشهد بها إن وجد.
                targetIDs = []
            default:
                targetIDs = sourceNode.hadithRefs.isEmpty
                    ? [] : ["bukhari", "muslim"]
            }
            for targetID in targetIDs where related.count < 6 {
                guard installed[targetID] != nil,
                      let target = Catalog.books.first(
                          where: { $0.id == targetID })
                else { continue }
                let query = SheikhKnowledge.linkQuery(for: passage)
                let tokens = Self.tokens(query)
                guard !tokens.isEmpty else { continue }
                let groups = PrivateBrain.queryGroups(tokens)
                let hidden = hiddenPassageIDs
                let found = await Task.detached(priority: .utility) {
                    Self.searchChunks(
                        bookID: targetID, title: target.title,
                        query: query, groups: groups, hidden: hidden)
                }.value
                let candidates = found.prefix(10).map { pair in
                    (score: pair.0,
                     node: SheikhKnowledge.node(for: pair.1))
                }
                guard let best = SheikhKnowledge.bestCandidateIndex(
                    from: sourceNode, candidates: candidates)
                else { continue }
                appendLabelled(found[best.index].1, link: best.link)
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
        var written: Int64 = 0
        var directory: [String: Int64] = [:]
        func write(_ text: String) {
            guard ok else { return }
            do {
                try output.write(contentsOf: Data(text.utf8))
                written += Int64(text.utf8.count)
            } catch { ok = false }
        }
        write("#v2\t\(ordinal)\t\(size.int64Value)\n")
        write(offsets.map { String($0) }.joined(separator: ",") + "\n")
        var batch = ""
        for word in postings.keys.sorted() {
            let list = (postings[word] ?? []).map { "\($0.0):\($0.1)" }
                .joined(separator: ",")
            let prefix = String(word.prefix(2))
            if directory[prefix] == nil {
                directory[prefix] = written + Int64(batch.utf8.count)
            }
            batch += word + "\t" + list + "\n"
            if batch.utf8.count > 64 * 1024 { write(batch); batch = "" }
        }
        write(batch)
        try? output.close()
        guard ok else { try? FileManager.default.removeItem(at: temporary); return false }
        try? FileManager.default.removeItem(at: destination)
        do {
            try FileManager.default.moveItem(at: temporary, to: destination)
            // دليل إزاحات بادئات بجانب الفهرس؛ فشله لا يفشل
            // الفهرس، والبحث يرجع للمسح عند غيابه أو فساده.
            if let attributes = try? FileManager.default
                   .attributesOfItem(atPath: destination.path),
               let indexSize = attributes[.size] as? NSNumber {
                var text = "#d1\t\(size.int64Value)\t\(indexSize.int64Value)\n"
                for prefix in directory.keys.sorted() {
                    text += "\(prefix)\t\(directory[prefix] ?? 0)\n"
                }
                try? text.write(to: termsDirectoryURL(bookID),
                                atomically: true, encoding: .utf8)
            }
            // فهرس عبارات الثلاثيات الشائعة؛ فشله لا يفشل
            // فهرس الكلمات، وبحث العبارة يرجع لتقاطعها.
            // الشائعة: في 1٪ من المقاطع على الأقل وبحد
            // أدنى عشرين مقطعاً، من تكرارها الوثائقي القائم.
            let commonThreshold: Int = max(20, ordinal / 100)
            var commonWords: Set<String> = []
            for (word, list) in postings
            where !word.hasPrefix("__")
                && list.count >= commonThreshold {
                commonWords.insert(word)
            }
            _ = buildPhraseIndex(
                bookID: bookID, commonWords: commonWords,
                chunkCount: ordinal, chunksBytes: size.int64Value)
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
        // مسح مفردات فهرس كل كتاب من الـ66: مرشّح بأول حرفين
        // من النمط ثم تحقق wordMatches نفسه، بدل فحص كل صيغة
        // على كل كلمة. النتائج والترتيب كما كانا حرفياً.
        let formMatcher = PrivateBrain.FormMatcher(forms: forms)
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
            let matching = formMatcher.matchingForms(in: word)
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

    /// دمج نتائج المصادر قبل إعادة الترتيب: درجات TF-IDF داخل كل
    /// كتاب ودرجة مقاطع PDF ليست على مقياس واحد، فالقص العالمي
    /// بالدرجة الخام كان يجعل مصدراً واحداً يحتكر المقاعد الباقية
    /// بعد آيات القرآن وتضيع أفضل أدلة الكتب الأخرى قبل أن تراها
    /// إعادة الترتيب أصلاً. الدمج: القرآن أولاً كما كان، ثم تناوب
    /// بين المصادر (أفضل مقطع من كل مصدر قبل الثاني من المصدر
    /// نفسه)، وأولوية المصدر بأعلى تغطية لمجموعات السؤال في أفضل
    /// مقاطعه ثم بترتيب ظهوره. داخل المصدر يبقى ترتيب درجته.
    nonisolated static func mergeScored(
        _ scored: [(Double, DisplayPassage)], groups: [[String]],
        limit: Int
    ) -> [DisplayPassage] {
        var seen: Set<String> = []
        var seenTexts: Set<String> = []
        var unique: [(Double, DisplayPassage)] = []
        for item in scored where seen.insert(item.1.id).inserted {
            // كبت تكرار حرفي بين الكتب قبل حجز المقاعد: مقطع
            // الواسطية داخل مجموع الفتاوى أو رسالة داخل مجموع
            // كان يأخذ مقعدين بمرجعين ويطرد مصدراً آخر. البصمة
            // نص مطبع كاملاً (حركات وعلامات لا تصنع فرقاً)،
            // والأول بترتيب الكتالوج مرجعه المفضل. اختلاف كلمة
            // قيد واحدة يبقي المقطعين، والقصير جداً لا يكبت فقد
            // يكون موضعين مختلفين بلفظ واحد.
            let words = normalized(item.1.text)
                .components(separatedBy: CharacterSet.alphanumerics.inverted)
                .filter { !$0.isEmpty }
            if words.count >= 4 {
                let fingerprint = words.joined(separator: " ")
                guard seenTexts.insert(fingerprint).inserted else {
                    continue
                }
            }
            unique.append(item)
        }
        let quran = unique.filter { $0.1.bookID == "quran-tanzil" }
            .sorted { $0.0 > $1.0 }
        // مخزون داخلي لا عرض: مقعد مضمون لكل مصدر غير القرآن
        // قبل ملء الآيات، فخمس آيات بسقف عشرة لا تُسقط سادس
        // كتاب كامل التغطية منهجياً. أولوية القرآن في العرض
        // باقية في إعادة الترتيب.
        let otherSources = Set(unique.filter {
            $0.1.bookID != "quran-tanzil"
        }.map { $0.1.bookID }).count
        let quranSeats = otherSources == 0 ? limit
            : max(1, limit - min(otherSources, max(0, limit - 1)))
        var result = quran.prefix(quranSeats).map { $0.1 }
        guard result.count < limit else { return result }
        var bySource: [String: [(Double, DisplayPassage)]] = [:]
        var sourceOrder: [String] = []
        for item in unique where item.1.bookID != "quran-tanzil" {
            if bySource[item.1.bookID] == nil {
                sourceOrder.append(item.1.bookID)
            }
            bySource[item.1.bookID, default: []].append(item)
        }
        for source in sourceOrder {
            bySource[source]?.sort { $0.0 > $1.0 }
        }
        func coverage(_ passage: DisplayPassage) -> Double {
            guard !groups.isEmpty else { return 0 }
            let haystack = normalized(passage.heading + " " + passage.text)
            let words = PrivateBrain.haystackWords(haystack,
                                                   groups: groups)
            let matched = groups.filter { group in
                group.contains {
                    PrivateBrain.formMatches($0, in: haystack,
                                             words: words)
                }
            }.count
            return Double(matched) / Double(groups.count)
        }
        let rankedSources = sourceOrder.enumerated().sorted { first, second in
            let firstBest = bySource[first.element]?.first.map {
                coverage($0.1)
            } ?? 0
            let secondBest = bySource[second.element]?.first.map {
                coverage($0.1)
            } ?? 0
            if firstBest != secondBest { return firstBest > secondBest }
            return first.offset < second.offset
        }.map { $0.element }
        var round = 0
        while result.count < limit {
            var added = false
            for source in rankedSources {
                let items = bySource[source] ?? []
                if round < items.count {
                    result.append(items[round].1)
                    added = true
                    if result.count >= limit { break }
                }
            }
            if !added { break }
            round += 1
        }
        for item in quran where result.count < limit
            && !result.contains(where: { $0.id == item.1.id }) {
            result.append(item.1)
        }
        return result
    }

    nonisolated static func score(_ haystack: String, groups: [[String]]) -> Double {
        let words = PrivateBrain.haystackWords(haystack, groups: groups)
        let matched = groups.filter { group in
            group.contains {
                PrivateBrain.formMatches($0, in: haystack, words: words)
            }
        }
        let required = max(1, (groups.count + 1) / 2)
        guard matched.count >= required else { return 0 }
        return Double(matched.count * 10 + (matched.count == groups.count ? 15 : 0))
    }

    nonisolated static func normalized(_ text: String) -> String {
        // نزع الحركات العربية صراحة: folding وحده لا ينزعها في
        // كل بيئة، ف«مَا حُكْمُ الْخَمْرِ» كان يبقى بحركاته ولا
        // يطابق كلمات السؤال ولا نصوص الكتب. الألف الفوقية ألف
        // في البحث (الْعَٰلَمِينَ ← العالمين) لا تحذف.
        var stripped = text
        if text.unicodeScalars.contains(where: {
            (0x064B...0x065F).contains($0.value)
                || (0x06D6...0x06ED).contains($0.value)
                || $0.value == 0x0670
        }) {
            var scalars: [UnicodeScalar] = []
            scalars.reserveCapacity(text.unicodeScalars.count)
            for scalar in text.unicodeScalars {
                switch scalar.value {
                case 0x064B...0x065F, 0x06D6...0x06ED:
                    continue
                case 0x0670:
                    scalars.append("ا")
                default:
                    scalars.append(scalar)
                }
            }
            stripped = String(String.UnicodeScalarView(scalars))
        }
        var value = stripped.folding(options: [.diacriticInsensitive, .caseInsensitive],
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
        // الغناء لا عن شنو، فلا تستهلك مجموعة مطلوبة في الترتيب.
        let stop: Set<String> = ["ما", "ماذا", "كيف", "هل", "في", "من", "الي", "علي", "عن",
                                 "درس", "اختبرني", "اختبار", "علمني", "ان", "هو", "هي", "لي", "اريد", "ابحث", "قول", "قال",
                                 "شنو", "ليش", "شلون", "وين", "منو", "شكد", "هسه", "اكو", "يعني",
                                 "متي", "اين", "لماذا", "الذي", "التي", "هذا", "هذه", "ذلك",
                                 "ايضا", "جدا", "عند", "غير", "كل", "بين", "لدي", "ذو",
                                 "يا", "انا", "اني", "انت", "انته", "احنا", "نحن"]
        let rawWords = normalized(text)
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { $0.count > 1 }
        // نداء «يا شيخ» و«شيخ» أول الكلام إطار مخاطبة لا موضوع،
        // إلا «شيخ الإسلام» فلقب يبقى. بلا هذا كان «يا شيخ ما حكم
        // شرب الخمر» خمس مجموعات وشرطها ثلاثاً فتُرفض آية الخمر
        // نفسها لأنها لا تحمل «يا/شيخ/حكم/شرب».
        var words: [String] = []
        for (index, word) in rawWords.enumerated() {
            if word == "شيخ" || word == "الشيخ" {
                let previous = index > 0 ? rawWords[index - 1] : ""
                let next = index + 1 < rawWords.count
                    ? rawWords[index + 1] : ""
                if previous == "يا"
                    || (index == 0 && next != "الاسلام") {
                    continue
                }
            }
            if !stop.contains(word) { words.append(word) }
        }
        // إطار السؤال والحكم: «حكم/دليل/حديث/آية» ولفظ الحسم
        // «حلال/حرام/يجوز» ليست موضوعاً ما دام بقي موضوع غيرها،
        // فلا تخفف شرط مطابقة المجموعات وترفض النص الحاسم الذي
        // لا يحمل لفظ السؤال. إن كان السؤال كله إطاراً («الفرق
        // بين الحلال والحرام») بقيت كلماته كما هي فهي موضوعه.
        // أسماء الموضوع «الشرك/البدعة/السنة» ليست إطاراً وتبقى.
        let framing: Set<String> = [
            "حكم", "احكام", "دليل", "ادله", "حديث", "احاديث",
            "ايه", "ايات", "سوره", "فرق", "مقارنه", "سؤال", "عندي",
            "كلي", "قلي", "احجي", "احكي", "اشرح", "تشرح", "وضح",
            "فهمني", "عرفني", "اعرف", "اذكر", "هات", "جيب", "ممكن",
            "حلال", "حرام", "يجوز", "جائز", "جايز", "يصير", "ميصير",
            "مايصير", "واجب", "واجبه", "مكروه", "مكروهه", "مباح",
            "ممنوع", "مسموح", "محرم", "محرمه", "مستحب",
        ]
        func canonical(_ word: String) -> String {
            for prefix in ["وال", "بال", "كال", "فال", "لل", "ال"]
            where word.hasPrefix(prefix)
                && word.count > prefix.count + 2 {
                return String(word.dropFirst(prefix.count))
            }
            return word
        }
        let subject = words.filter { !framing.contains(canonical($0)) }
        let chosen = subject.isEmpty ? words : subject
        // ترتيب أول ظهور بلا تكرار: Set كان يخلط ترتيب كلمات
        // السؤال بين تشغيل وآخر فتتغير المجموعات وعرض المطابق.
        var seen: Set<String> = []
        var result: [String] = []
        for word in chosen where seen.insert(word).inserted {
            result.append(word)
        }
        return result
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
