import Combine
import Foundation
import SwiftUI
import WebKit

// MARK: - الويب المعزول للوقائع والأشخاص (Tavily keyless)
//
// جدار عزل صارم: مادة هذا الملف خارجية منفصلة
// (Documents/AlBayanExternal) لا تدخل الفهرس الديني ولا التعلم الديني
// ولا تُقتبس دليلاً. الحلال والحرام وكل الدين من الكتب المحملة فقط.
// البحث والقراءة عبر Tavily الرسمي بلا حساب ولا مفتاح
// (X-Tavily-Access-Mode: keyless) وله حد استعمال غير معلن؛ عند بلوغه
// يظهر الخطأ بصراحة ولا يُخترع جواب. Tavily محرك بحث وقراءة صفحات فقط،
// ليس عقل الإجابة: لا يُطلب جوابه المولّد (include_answer: false) ولا
// يُستعمل إن وصل، بل نتائج البحث ونصوص الصفحات ومصادرها، والترتيب
// والعرض بقوالب عقلنا. لا ويكيبيديا ولا ويكي بيانات (مستبعدة من البحث
// ومصفّاة عند الوصول) ولا Brave ولا مفتاح ولا نافذة Google.
// الخصوصية: يذهب إلى Tavily استعلام السؤال الواقعي وحده، ثم روابط أهم
// النتائج لقراءتها؛ لا تُرسل كتب ولا محادثة كاملة.

struct ExternalRecord: Codable, Identifiable, Hashable {
    let id: UUID
    let query: String
    let title: String
    let snippet: String
    let urlString: String
    let sourceLabel: String
    let fetchedAt: Date
    // اختيارية لتوافق سجلات محفوظة قبل Tavily.
    var publishedDate: String?
    var extracted: Bool?

    var url: URL? { URL(string: urlString) }
}

/// مرحلتا عمل الويب الفعليتان، لعرضهما بصدق أثناء حدوثهما.
enum ExternalPhase: Equatable {
    case searching
    case reading
}

struct WebSearchOutcome {
    var records: [ExternalRecord] = []
    var searched: [String] = []
    var failures: [String] = []
}

/// متى يُسأل الويب ومتى تبقى الكتب وحدها.
/// سؤال الحكم الديني لا يذهب للويب إلا إن طلب المستخدم الويب صراحة،
/// وحينها يُبحث في الكتب أيضاً ويبقى الحكم منها وحدها.
enum WebIntent {
    static let religiousGuards = ["حلال", "حرام", "حكم", "يجوز", "فتوي", "حديث",
                                  "قال الله", "قال الرسول", "عقيده", "توحيد", "شرك"]
    static let explicitTriggers = ["في الويب", "من الويب", "علي الانترنت", "في الانترنت",
                                   "خارج كتبي", "ابحث خارج", "في النت", "علي النت"]
    /// أي سؤال واقعي/سياسي/تاريخي/جغرافي/علمي/اقتصادي/قانوني/
    /// شخصية/خبر يذهب تلقائياً للبحث وقراءة الصفحات، حتى إن لم
    /// يقل المستخدم «ابحث». الدين وحده محروس للكتب.
    static let factualTriggers = ["الحاكم الحالي", "رئيس", "ملك", "قانون", "دستور",
                                  "اخبار", "اليوم", "سعر", "عاصمه", "عدد سكان",
                                  "انتخابات", "حكومه", "وزير", "برلمان", "محكمه",
                                  "سياسه", "سياسي", "حزب", "معارضه", "دوله",
                                  "تاريخ", "حدث", "حرب", "معركه", "ثوره",
                                  "جغرافيا", "مدينه", "نهر", "جبل", "بحر",
                                  "اقتصاد", "تضخم", "بطاله", "نفط", "عمله",
                                  "دينار", "دولار", "بورصه", "تجاره",
                                  "علم", "فيزياء", "كيمياء", "احياء", "فضاء",
                                  "كوكب", "طقس", "مناخ", "زلزال", "مرض",
                                  "صحه", "دواء", "تقنيه", "ذكاء اصطناعي",
                                  "رياضه", "مباراه", "بطوله", "فريق",
                                  "من حكم", "حكم بغداد", "حكم العراق",
                                  "متى حدث", "اين تقع", "اين يقع",
                                  "كم عدد", "كم يبلغ", "ما سبب",
                                  "كيف يعمل", "كيف تعمل", "اشرح",
                                  "ما معنى", "شنو يعني", "عرف لي",
                                  "من اسس", "من اخترع", "من اكتشف",
                                  "سكان", "مساحه", "حدود الدوله",
                                  "امس", "البارحه", "الان في", "حاليا",
                                  "اخر اخبار", "شنو صار", "ماذا حدث"]

    static func hasReligiousGuard(_ normalized: String) -> Bool {
        religiousGuards.contains { normalized.contains($0) }
    }

    /// «من حكم بغداد» واقعة تاريخية لا حكم شرعي؛ كلمة «حكم»
    /// وحدها لا تحبس السؤال في الكتب إن كان عن حاكم ومكان.
    static func isRulerQuestion(_ normalized: String) -> Bool {
        let ruler = ["من حكم", "حكم بغداد", "حكم العراق", "حكم مصر",
                     "حكم الشام", "حكم الدوله", "حكم البلاد"]
            .contains { normalized.contains($0) }
        let strongReligious = ["حلال", "حرام", "يجوز", "فتوي", "توحيد",
                               "شرك", "عقيده"]
            .contains { normalized.contains($0) }
        return ruler && !strongReligious
    }

    /// يعيد استعلام الويب إن كان السؤال واقعياً أو صريح الويب، وإلا nil.
    static func query(for raw: String) -> String? {
        let value = LibraryStore.normalized(raw)
        let explicit = explicitTriggers.contains { value.contains($0) }
        let person = value.hasPrefix("هل تعرف") || value.contains("من هو") || value.contains("من هي")
            || value.contains("منو هو") || value.contains("منو هي")
        let factual = factualTriggers.contains { value.contains($0) }
            || isRulerQuestion(value)
        guard explicit || person || factual else { return nil }
        // شرح مفهوم ديني للكتب، وشرح مفهوم واقعي للويب بمصادر.
        if value.contains("اشرح"), !explicit,
           SheikhDialogue.isReligious(value) { return nil }
        if hasReligiousGuard(value), !explicit,
           !isRulerQuestion(value) { return nil }
        if person, !explicit,
           value.contains("الله") || value.contains("النبي") || value.contains("الرسول") {
            return nil
        }
        return cleaned(raw)
    }

    private static func cleaned(_ raw: String) -> String {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let prefixes = ["ابحث في الويب عن ", "ابحث على الإنترنت عن ", "ابحث في الإنترنت عن ",
                        "ابحث خارج كتبي عن ", "ابحث في النت عن ", "هل تعرف ",
                        "من هو ", "من هي ", "ابحث عن ", "ابحث "]
        for prefix in prefixes where text.hasPrefix(prefix) {
            text = String(text.dropFirst(prefix.count))
            break
        }
        return text.trimmingCharacters(in: CharacterSet(charactersIn: " ؟?،."))
    }
}

// MARK: - مخزن خارجي معزول + Tavily keyless

@MainActor
final class ExternalStore: ObservableObject {
    @Published private(set) var records: [ExternalRecord] = []
    @Published private(set) var lastRecords: [ExternalRecord] = []
    @Published private(set) var status: String?
    @Published private(set) var isSearching = false
    @Published var browserURL: URL?

    private var directory: URL {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("AlBayanExternal", isDirectory: true)
    }
    private var recordsURL: URL { directory.appendingPathComponent("external-inbox.json") }

    init() {
        if let data = try? Data(contentsOf: recordsURL),
           let decoded = try? JSONDecoder().decode([ExternalRecord].self, from: data) {
            // تطهير إرث الطريق القديم: لا ويكيبيديا ولا ويكي بيانات ولا Brave.
            records = decoded.filter {
                !$0.sourceLabel.contains("ويكي") && !$0.sourceLabel.hasPrefix("Brave")
                    && !Self.isExcludedHost($0.urlString)
            }
            if records.count != decoded.count {
                // كتابة مباشرة هنا بدل استدعاء دالة معزولة من المهيّئ.
                if let data = try? JSONEncoder().encode(records) {
                    try? data.write(to: recordsURL, options: .atomic)
                }
            }
        }
    }

    /// حذف المخزن الخارجي كله لا يغيّر أي جواب ديني، لأنه لا يلتقي بالكتب.
    func clearExternal() {
        records = []
        lastRecords = []
        try? FileManager.default.removeItem(at: recordsURL)
        status = "حُذف المخزن الخارجي كله. كتبك وأجوبتها لم تتغير."
    }

    func openBrowser(_ url: URL) { browserURL = url }

    private static func isExcludedHost(_ urlString: String) -> Bool {
        guard let host = URL(string: urlString)?.host?.lowercased() else { return true }
        return host == "wikipedia.org" || host.hasSuffix(".wikipedia.org")
            || host == "wikidata.org" || host.hasSuffix(".wikidata.org")
    }

    /// التطبيق نفسه يبحث ويقرأ: Tavily Search ثم Extract لأهم الصفحات،
    /// وترتيب المقاطع ذات الصلة عندنا. لا جواب مولّد من Tavily.
    func search(_ query: String,
                onPhase: (@MainActor (ExternalPhase) -> Void)? = nil) async -> WebSearchOutcome {
        isSearching = true
        defer { isSearching = false }
        var outcome = WebSearchOutcome()
        let trimmed = String(query.trimmingCharacters(in: .whitespacesAndNewlines).prefix(400))
        guard !trimmed.isEmpty else {
            outcome.failures.append("الاستعلام فارغ")
            return outcome
        }

        onPhase?(.searching)
        outcome.searched.append("Tavily بحثاً (بلا مفتاح)")
        let hits: [TavilyHit]
        do {
            hits = try await tavilySearch(trimmed)
        } catch {
            outcome.failures.append("Tavily بحثاً: \(error.localizedDescription)")
            lastRecords = []
            status = "تعذّر البحث: \(outcome.failures.joined(separator: "؛ ")). لم أخترع جواباً."
            return outcome
        }

        // ترتيبنا: درجة Tavily أساساً، وتصفية ويكي دفاعاً ثانياً، وإزالة تكرار.
        var seen = Set<String>()
        var ranked = hits
            .filter { !Self.isExcludedHost($0.url) }
            .filter { seen.insert($0.url).inserted }
            .sorted { ($0.score ?? 0) > ($1.score ?? 0) }
        ranked = Array(ranked.prefix(8))

        var extractedText: [String: String] = [:]
        if !ranked.isEmpty {
            onPhase?(.reading)
            outcome.searched.append("Tavily قراءةً لأهم \(min(4, ranked.count)) صفحات")
            do {
                extractedText = try await tavilyExtract(
                    urls: ranked.prefix(4).map(\.url), query: trimmed)
            } catch {
                // فشل القراءة لا يلغي نتائج البحث؛ يُقال صراحة ونعرض المقتطفات.
                outcome.failures.append("قراءة الصفحات: \(error.localizedDescription)")
            }
        }

        outcome.records = ranked.map { hit in
            let page = extractedText[hit.url]
            let snippet = page.map { Self.bestPassages(from: $0, query: trimmed) }
                ?? String(Self.cleaned(hit.content ?? "").prefix(700))
            return ExternalRecord(
                id: UUID(), query: trimmed, title: hit.title,
                snippet: snippet, urlString: hit.url,
                sourceLabel: page == nil ? "Tavily — مقتطف بحث" : "Tavily — صفحة مقروءة",
                fetchedAt: Date(), publishedDate: hit.publishedDate,
                extracted: page != nil)
        }
        lastRecords = outcome.records

        // يُحفظ في المخزن المعزول عنوان المصدر ورابطه وتاريخه فقط؛ نص
        // الصفحات للجلسة الحالية، فلا نبني قاعدة ويب دائمة بلا تحقق شروط.
        if !outcome.records.isEmpty {
            let metadata = outcome.records.map {
                ExternalRecord(id: $0.id, query: $0.query, title: $0.title,
                               snippet: "", urlString: $0.urlString,
                               sourceLabel: $0.sourceLabel, fetchedAt: $0.fetchedAt,
                               publishedDate: $0.publishedDate, extracted: $0.extracted)
            }
            let urls = Set(metadata.map(\.urlString))
            records = metadata + records.filter { !urls.contains($0.urlString) }
            records = Array(records.prefix(200))
            persist()
        }
        status = outcome.records.isEmpty
            ? "بحثت في Tavily ولم أجد نتيجة كافية. هذا لا يعني عدم الوجود."
            : "بحثت وقرأت عبر Tavily بلا مفتاح. الاستعلام وحده ذهب إليه، لا كتبك ولا محادثتك."
        return outcome
    }

    private func persist() {
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        if let data = try? JSONEncoder().encode(records) {
            try? data.write(to: recordsURL, options: .atomic)
        }
    }

    // MARK: Tavily الرسمي keyless

    private struct TavilyHit {
        let title: String
        let url: String
        let content: String?
        let score: Double?
        let publishedDate: String?
    }

    private struct SearchRequest: Encodable {
        let query: String
        let searchDepth = "basic"
        let maxResults = 8
        let includeAnswer = false
        let includeRawContent = false
        let includeImages = false
        let excludeDomains = ["wikipedia.org", "wikidata.org",
                              "ar.wikipedia.org", "en.wikipedia.org",
                              "www.wikidata.org"]
        enum CodingKeys: String, CodingKey {
            case query
            case searchDepth = "search_depth"
            case maxResults = "max_results"
            case includeAnswer = "include_answer"
            case includeRawContent = "include_raw_content"
            case includeImages = "include_images"
            case excludeDomains = "exclude_domains"
        }
    }

    private struct SearchResponse: Decodable {
        struct Result: Decodable {
            let title: String
            let url: String
            let content: String?
            let score: Double?
            let publishedDate: String?
            enum CodingKeys: String, CodingKey {
                case title, url, content, score
                case publishedDate = "published_date"
            }
        }
        let results: [Result]?
        // حقل answer المولّد لا يُفكّ أصلاً: ليس عقل الإجابة عندنا.
    }

    private struct ExtractRequest: Encodable {
        let urls: [String]
        let query: String
        let chunksPerSource = 3
        let extractDepth = "basic"
        let format = "text"
        let includeImages = false
        enum CodingKeys: String, CodingKey {
            case urls, query, format
            case chunksPerSource = "chunks_per_source"
            case extractDepth = "extract_depth"
            case includeImages = "include_images"
        }
    }

    private struct ExtractResponse: Decodable {
        struct Result: Decodable {
            let url: String
            let rawContent: String?
            enum CodingKeys: String, CodingKey {
                case url
                case rawContent = "raw_content"
            }
        }
        struct Failure: Decodable {
            let url: String?
            let error: String?
        }
        let results: [Result]?
        let failedResults: [Failure]?
        enum CodingKeys: String, CodingKey {
            case results
            case failedResults = "failed_results"
        }
    }

    private func tavilySearch(_ query: String) async throws -> [TavilyHit] {
        let response: SearchResponse = try await tavilyPost(
            path: "/search", body: SearchRequest(query: query))
        return (response.results ?? []).map {
            TavilyHit(title: $0.title, url: $0.url, content: $0.content,
                      score: $0.score, publishedDate: $0.publishedDate)
        }
    }

    private func tavilyExtract(urls: [String], query: String) async throws -> [String: String] {
        let response: ExtractResponse = try await tavilyPost(
            path: "/extract", body: ExtractRequest(urls: urls, query: query))
        var pages: [String: String] = [:]
        for result in response.results ?? [] {
            if let raw = result.rawContent, !raw.isEmpty { pages[result.url] = raw }
        }
        if pages.isEmpty, let failure = response.failedResults?.first {
            throw NSError(domain: "AlBayanWeb", code: 0, userInfo: [
                NSLocalizedDescriptionKey:
                    "لم تُقرأ الصفحات\(failure.error.map { ": \($0)" } ?? "")"])
        }
        return pages
    }

    private func tavilyPost<Body: Encodable, Response: Decodable>(
        path: String, body: Body
    ) async throws -> Response {
        var components = URLComponents()
        components.scheme = "https"
        components.host = "api.tavily.com"
        components.path = path
        guard let url = components.url else {
            throw NSError(domain: "AlBayanWeb", code: 0, userInfo: [
                NSLocalizedDescriptionKey: "رابط Tavily غير صالح"])
        }
        var request = URLRequest(url: url, timeoutInterval: 30)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("keyless", forHTTPHeaderField: "X-Tavily-Access-Mode")
        request.setValue("AlBayan-iOS (personal library app)", forHTTPHeaderField: "User-Agent")
        request.httpBody = try JSONEncoder().encode(body)
        let (data, response) = try await URLSession.shared.data(for: request)
        if let http = response as? HTTPURLResponse, http.statusCode != 200 {
            throw NSError(domain: "AlBayanWeb", code: http.statusCode, userInfo: [
                NSLocalizedDescriptionKey: Self.tavilyError(status: http.statusCode, data: data)])
        }
        return try JSONDecoder().decode(Response.self, from: data)
    }

    private static func tavilyError(status: Int, data: Data) -> String {
        if status == 429 {
            return "بلغ حد استعمال Tavily بلا مفتاح (429)؛ جرّب لاحقاً. لن أخترع جواباً."
        }
        if status == 401 || status == 403 {
            return "رفض Tavily الوصول بلا مفتاح الآن (\(status))؛ قد يكون حد الاستعمال. لن أخترع جواباً."
        }
        var detail = ""
        if let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            for key in ["detail", "message", "error"] {
                if let text = object[key] as? String, !text.isEmpty {
                    detail = String(text.prefix(200))
                    break
                }
            }
        }
        return "رد Tavily \(status)\(detail.isEmpty ? "" : ": \(detail)")"
    }

    // MARK: ترتيب مقاطع الصفحة عندنا

    private static func cleaned(_ text: String) -> String {
        text.components(separatedBy: .whitespacesAndNewlines)
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    /// أفضل مقطعين من نص الصفحة بحسب كلمات السؤال، بلا إعادة صياغة.
    private static func bestPassages(from page: String, query: String) -> String {
        let queryTokens = LibraryStore.tokens(query)
        var chunks: [String] = []
        for paragraph in page.components(separatedBy: "\n") {
            let text = cleaned(paragraph)
            guard text.count >= 40 else { continue }
            var rest = Substring(text)
            while rest.count > 700 {
                let cut = rest.index(rest.startIndex, offsetBy: 700)
                chunks.append(String(rest[..<cut]))
                rest = rest[cut...]
            }
            if !rest.isEmpty { chunks.append(String(rest)) }
        }
        guard !chunks.isEmpty else { return String(cleaned(page).prefix(900)) }
        let scored = chunks.enumerated().map { index, chunk -> (Int, Int, String) in
            let normalized = LibraryStore.normalized(chunk)
            let hits = queryTokens.filter { normalized.contains($0) }.count
            return (hits, -index, chunk)
        }.sorted { ($0.0, $0.1) > ($1.0, $1.1) }
        var picked: [String] = []
        var seen = Set<String>()
        for entry in scored where picked.count < 2 {
            let key = String(entry.2.prefix(80))
            if seen.insert(key).inserted { picked.append(entry.2) }
        }
        return String(picked.joined(separator: " … ").prefix(1400))
    }
}

// MARK: - متصفح داخل التطبيق لفتح المصدر نفسه

struct WebBrowserView: UIViewRepresentable {
    let url: URL

    final class Coordinator { var loaded: URL? }
    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeUIView(context: Context) -> WKWebView {
        let configuration = WKWebViewConfiguration()
        configuration.allowsInlineMediaPlayback = true
        let view = WKWebView(frame: .zero, configuration: configuration)
        view.allowsBackForwardNavigationGestures = true
        return view
    }

    func updateUIView(_ view: WKWebView, context: Context) {
        guard context.coordinator.loaded != url else { return }
        context.coordinator.loaded = url
        view.load(URLRequest(url: url))
    }
}

struct ExternalWebView: View {
    @ObservedObject var model: AppModel
    @State private var query = ""

    private var external: ExternalStore { model.external }

    var body: some View {
        List {
            Section("عزل صارم") {
                Text("هذا الويب للوقائع والأشخاص والقوانين والأخبار فقط، بمصادر ظاهرة وروابط وتاريخ. لا يدخل فهرس كتبك ولا يُقتبس دليلاً، والحلال والحرام من كتبك وحدها؛ فإن غاب النص قال شيخ: لم أجده في مكتبتك. عن الأشخاص: كلام المصادر منسوب إليها، لا مدح ولا ذم من عند شيخ، وفرّق في المصدر بين كلام الشخص نفسه وكلام غيره عنه.")
                    .font(.caption)
                Text("أبحث وأقرأ بنفسي عبر Tavily الرسمي بلا حساب ولا مفتاح، وله حد استعمال؛ إن بلغناه قلت ذلك ولم أخترع. لا ويكيبيديا ولا ويكي بيانات. يذهب إلى Tavily استعلامك الواقعي وحده ثم روابط أهم النتائج لقراءتها؛ لا تُرسل كتبك ولا محادثتك كاملة. Tavily بحث وقراءة فقط، لا آخذ جوابه المولّد.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("بحث واقعي") {
                SheikhTextField(model: model, placeholder: "شخص، حاكم، قانون، حدث…",
                                text: $query, vertical: true, onSearchBooks: searchBooks,
                                onSubmit: searchWeb, sendDisabled: external.isSearching)
                .listRowInsets(EdgeInsets())
                Button("ابحث واقرأ بنفسك يا شيخ") { searchWeb() }
                .disabled(query.trimmingCharacters(in: .whitespaces).isEmpty || external.isSearching)
                SheikhActivityView(model: model)
                if let status = external.status { Text(status).font(.caption) }
            }
            if !external.lastRecords.isEmpty {
                Section("نتائج خارجية — وقائع فقط، ليست دليلاً دينياً") {
                    ForEach(external.lastRecords) { record in
                        recordRow(record)
                    }
                }
            }
            if let url = external.browserURL {
                Section("المصدر") {
                    Text(url.absoluteString).font(.caption2).foregroundStyle(.secondary)
                        .lineLimit(2)
                    WebBrowserView(url: url)
                        .frame(height: 460)
                    Link("افتح خارج التطبيق", destination: url)
                }
            }
            Section("المخزن الخارجي") {
                Text("عناوين مصادر محفوظة: \(external.records.count) (بلا نصوص صفحات). حذفها لا يغيّر كتبك ولا أي جواب ديني.")
                    .font(.caption)
                Button("احذف المخزن الخارجي كله", role: .destructive) { external.clearExternal() }
            }
        }
        .navigationTitle("الويب للوقائع")
    }

    private func searchWeb() {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !external.isSearching else { return }
        query = ""
        Task { _ = await model.searchExternal(text) }
    }

    /// زر «ابحث في الكتب» في شريط الكيبورد: السؤال نفسه إلى كتب شيخ لا الويب.
    private func searchBooks() {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        query = ""
        Task {
            await model.perform(.openConversation)
            await model.handle(text)
        }
    }

    @ViewBuilder
    private func recordRow(_ record: ExternalRecord) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(record.title).bold()
            if !record.snippet.isEmpty { Text(record.snippet).font(.caption) }
            Text("\(record.sourceLabel) — \(record.fetchedAt.formatted(date: .abbreviated, time: .shortened))\(record.publishedDate.map { " — نشر المصدر: \($0)" } ?? "")")
                .font(.caption2).foregroundStyle(.secondary)
            Text(record.urlString).font(.caption2).foregroundStyle(.secondary).lineLimit(1)
            HStack {
                if let url = record.url {
                    Button("اعرض هنا") { external.openBrowser(url) }
                    Link("افتح المصدر", destination: url)
                }
            }
            .font(.caption)
        }
    }
}
