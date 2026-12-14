import Combine
import Foundation
import SwiftUI
import UIKit
import Vision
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
    /// نص الصفحة المقروءة للجلسة فقط (محاضرة رسمية خارج
    /// YouTube مثلاً)؛ لا يُحفظ في المخزن الدائم.
    var fullText: String?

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
                                  "اخر اخبار", "شنو صار", "ماذا حدث",
                                  // زماننا ومكاننا وحكامنا ونظامنا: معرفة
                                  // حالية من بحث الآن، لا محفوظة قديمة.
                                  "من يحكم", "يحكم العراق", "حاكم العراق",
                                  "حكامنا", "حكومتنا", "رئيسنا", "دولتنا",
                                  "نظام العراق", "نظام الحكم", "نظامنا",
                                  "رئيس الوزراء", "رئيس الجمهوريه",
                                  "من الرئيس", "زماننا", "مكاننا",
                                  "وين احنا", "اين نحن", "شنو وضع العراق",
                                  "وضع العراق", "العراق الان", "العراق اليوم"]

    static func hasReligiousGuard(_ normalized: String) -> Bool {
        religiousGuards.contains { normalized.contains($0) }
    }

    /// «من حكم بغداد» واقعة تاريخية لا حكم شرعي؛ كلمة «حكم»
    /// وحدها لا تحبس السؤال في الكتب إن كان عن حاكم ومكان.
    static func isRulerQuestion(_ normalized: String) -> Bool {
        let ruler = ["من حكم", "حكم بغداد", "حكم العراق", "حكم مصر",
                     "حكم الشام", "حكم الدوله", "حكم البلاد",
                     "من يحكم", "يحكم العراق", "حاكم العراق", "حكامنا",
                     "نظام العراق", "نظام الحكم", "نظامنا", "حكومتنا"]
            .contains { normalized.contains($0) }
        let strongReligious = ["حلال", "حرام", "يجوز", "فتوي", "توحيد",
                               "شرك", "عقيده"]
            .contains { normalized.contains($0) }
        return ruler && !strongReligious
    }

    /// سؤال شخصية بصيغه الفصحى والعراقية: «من هو فلان»،
    /// «فلان منو»، «تعرف فلان»، «شنو تعرف عن فلان»،
    /// «حدثني/احجيلي عن فلان». سبب فشل الشخصيات قبلاً أن
    /// التوجيه لم يعرف إلا «من هو/من هي»، فسقطت بقية الصيغ
    /// في التوضيح أو النقاش أو بحث الكتب ولم تصل الويب أبداً.
    static func isPersonQuestion(_ value: String) -> Bool {
        let markers = ["من هو", "من هي", "منو هو", "منو هي",
                       "هل تعرف", "تعرف ", "شنو تعرف عن",
                       "ماذا تعرف عن", "حدثني عن", "احجيلي عن",
                       "احكي لي عن", "كلمني عن", "سيره ", "سيرة "]
        if markers.contains(where: { value.contains($0) }) {
            return true
        }
        // «فلان منو؟» اسم ثم منو في الآخر.
        let words = SheikhDialogue.words(value)
        return words.count >= 2 && words.last == "منو"
    }

    /// يعيد استعلام الويب إن كان السؤال واقعياً أو صريح الويب، وإلا nil.
    /// أي شخصية أو اسم أو واقعة خارج الدين والكتب تذهب تلقائياً
    /// حتى بلا كلمة «ابحث»؛ الدين والحلال والحرام وحدهما محروسان.
    static func query(for raw: String) -> String? {
        let value = LibraryStore.normalized(raw)
        let explicit = explicitTriggers.contains { value.contains($0) }
        let person = isPersonQuestion(value)
        let factual = factualTriggers.contains { value.contains($0) }
            || isRulerQuestion(value)
        guard explicit || person || factual else { return nil }
        // شرح مفهوم ديني للكتب، وشرح مفهوم واقعي للويب بمصادر.
        if value.contains("اشرح"), !explicit, !person,
           SheikhDialogue.isReligious(value) { return nil }
        // حارس الدين القوي وحده يحبس سؤال الشخصية في الكتب:
        // «من هو» مع «حلال/حرام/يجوز/فتوى» حكم لا ترجمة شخص،
        // أما اسم فيه «حديث» أو «توحيد» فشخص يبحث عنه في الويب.
        let strongGuard = ["حلال", "حرام", "يجوز", "فتوي",
                           "حكم شرعي", "ما حكم"]
            .contains { value.contains($0) }
        if strongGuard, !explicit, !isRulerQuestion(value) {
            return nil
        }
        if hasReligiousGuard(value), !explicit, !person,
           !isRulerQuestion(value) { return nil }
        if person, !explicit,
           SheikhDialogue.words(value).count <= 6,
           ["من هو الله", "من هو النبي", "من هو الرسول",
            "من هي عائشه", "من هو ابو بكر", "من هو عمر بن الخطاب",
            "من هو علي بن ابي طالب", "من هو عثمان بن عفان",
            "من هو ابن تيميه", "من هو محمد بن عبد الوهاب",
            "من هو البخاري", "من هو مسلم", "من هو الطبري",
            "من هو ابن حجر", "من هو الحكمي"]
            .contains(where: { value.contains($0) }) {
            return nil // سيرة دينية من القرآن والكتب، لا الويب
        }
        return cleaned(raw)
    }

    private static func cleaned(_ raw: String) -> String {
        var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let prefixes = ["ابحث في الويب عن ", "ابحث على الإنترنت عن ", "ابحث في الإنترنت عن ",
                        "ابحث خارج كتبي عن ", "ابحث في النت عن ", "هل تعرف ",
                        "شنو تعرف عن ", "ماذا تعرف عن ", "حدثني عن ",
                        "احجيلي عن ", "احكي لي عن ", "كلمني عن ",
                        "من هو ", "من هي ", "تعرف ", "ابحث عن ", "ابحث "]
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
    /// آخر استعلام واقعي، لترتيب مقاطع صفحات المتصفح به.
    private(set) var lastQuery = ""
    /// نافذة المتصفح الظاهرة الواحدة، تُبنى عند أول حاجة لا
    /// عند إقلاع التطبيق. API الدمج لغير هذه الشاشة:
    /// openResultsInBrowser(_:query:limit:) وopenInBrowser.
    private var browserSession: SheikhBrowserSession?
    var browser: SheikhBrowserSession {
        if let browserSession { return browserSession }
        let made = SheikhBrowserSession()
        browserSession = made
        return made
    }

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
        browserSession?.close()
        records = []
        lastRecords = []
        try? FileManager.default.removeItem(at: recordsURL)
        status = "حُذف المخزن الخارجي كله. كتبك وأجوبتها لم تتغير."
    }

    /// «اعرض هنا» من أي شاشة: النافذة الظاهرة نفسها تفتح
    /// الصفحة العامة وتستخرجها، والمرفوض يُصرَّح به فيها.
    func openBrowser(_ url: URL) {
        browserURL = url
        browser.open(urlString: url.absoluteString, query: lastQuery,
                     into: self)
    }

    /// API دمج: فتح روابط نتائج Tavily العامة ظاهراً واستخراجها
    /// إلى هذا المخزن المعزول، حتى ثلاث صفحات. يستدعيه Control
    /// بعد searchExternal إن أراد النافذة من المحادثة أيضاً؛
    /// شاشة الويب تستدعيه تلقائياً بعد بحثها.
    func openResultsInBrowser(_ records: [ExternalRecord], query: String,
                              limit: Int = SheikhBrowserPolicy.maxPages) {
        browser.openResults(records, query: query, into: self, limit: limit)
    }

    func openInBrowser(urlString: String, title: String = "",
                       query: String = "") {
        browser.open(urlString: urlString, title: title,
                     query: query.isEmpty ? lastQuery : query, into: self)
    }

    /// صفحة استخرجها المتصفح الظاهر تدخل نتائج الجلسة والمخزن
    /// الخارجي المعزول وحدهما: تحل محل سجل صفحتها إن كان نصها
    /// أطول من قراءة Tavily، وإلا بقيت قراءته. النص للجلسة،
    /// والمحفوظ دائماً عنوان المصدر ورابطه وتاريخه فقط كما
    /// البحث، فلا قاعدة ويب دائمة ولا مساس بالكتب.
    func absorbBrowserPage(_ rawPage: BrowserDOMPage, urlString: String,
                           query: String, usedOCR: Bool) {
        var page = rawPage
        let text = page.text ?? ""
        guard !text.isEmpty else { return }
        let key = Self.canonicalURLKey(urlString)
        let index = lastRecords.firstIndex {
            Self.canonicalURLKey($0.urlString) == key
        }
        if let index {
            if page.published == nil {
                page.published = lastRecords[index].publishedDate
            }
            if (page.title ?? "").isEmpty {
                page.title = lastRecords[index].title
            }
        }
        let snippet = query.isEmpty
            ? String(Self.cleaned(text).prefix(900))
            : Self.bestPassages(from: text, query: query)
        let record = SheikhBrowserPolicy.externalRecord(
            page: page, urlString: urlString, query: query,
            usedOCR: usedOCR, snippet: snippet, fetchedAt: Date())
        if let index {
            if text.count > (lastRecords[index].fullText ?? "").count {
                lastRecords[index] = record
            }
        } else {
            lastRecords.append(record)
        }
        let metadata = ExternalRecord(
            id: record.id, query: record.query, title: record.title,
            snippet: "", urlString: record.urlString,
            sourceLabel: record.sourceLabel, fetchedAt: record.fetchedAt,
            publishedDate: record.publishedDate, extracted: true)
        records = [metadata] + records.filter {
            Self.canonicalURLKey($0.urlString) != key
        }
        records = Array(records.prefix(200))
        persist()
    }

    private static func isExcludedHost(_ urlString: String) -> Bool {
        guard let host = URL(string: urlString)?.host?.lowercased() else { return true }
        return host == "wikipedia.org" || host.hasSuffix(".wikipedia.org")
            || host == "wikidata.org" || host.hasSuffix(".wikidata.org")
    }

    /// مفتاح الصفحة نفسها مهما اختلفت صيغة رابطها: http/https،
    /// www، منفذ افتراضي، شرطة أخيرة، جزء بعد #، ووسوم تتبع.
    /// بقية معلمات الاستعلام تبقى لأنها قد تميز صفحة عن أخرى.
    static func canonicalURLKey(_ urlString: String) -> String {
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard var parts = URLComponents(string: trimmed),
              let rawHost = parts.host?.lowercased() else {
            return trimmed.lowercased()
        }
        var host = rawHost
        if host.hasPrefix("www.") { host = String(host.dropFirst(4)) }
        parts.scheme = "https"
        parts.host = host
        if parts.port == 80 || parts.port == 443 { parts.port = nil }
        parts.fragment = nil
        var path = parts.path
        while path.count > 1 && path.hasSuffix("/") { path.removeLast() }
        parts.path = path.isEmpty ? "/" : path
        let trackers: Set<String> = ["fbclid", "gclid", "dclid", "msclkid",
                                     "mc_cid", "mc_eid", "igshid", "_ga"]
        let kept = (parts.queryItems ?? []).filter {
            !$0.name.lowercased().hasPrefix("utm_")
                && !trackers.contains($0.name.lowercased())
        }.sorted {
            ($0.name, $0.value ?? "") < ($1.name, $1.value ?? "")
        }
        parts.queryItems = kept.isEmpty ? nil : kept
        return parts.string ?? trimmed.lowercased()
    }

    static func hostKey(_ urlString: String) -> String {
        var host = URL(string: urlString)?.host?.lowercased() ?? ""
        if host.hasPrefix("www.") { host = String(host.dropFirst(4)) }
        return host
    }

    /// درجة ترتيب عندنا لا درجة Tavily وحدها: مصدر حكومي/رسمي
    /// النطاق يتقدم، ومنصة اجتماعية تتأخر لأنها ليست مصدراً
    /// أولياً، والحداثة تُحسب فقط إذا طلب السؤال الحال، فلا
    /// يُعاقب مصدر تاريخي في سؤال تاريخي. لا يثبت النطاق وحده
    /// صدق المحتوى؛ هو تقديم قراءة ومقارنة فقط.
    private static func effectiveScore(_ hit: TavilyHit, wantsCurrent: Bool,
                               now: Date) -> Double {
        var value = hit.score ?? 0.3
        let labels = hostKey(hit.url).split(separator: ".").map(String.init)
        let kind = labels.count >= 2 ? labels[labels.count - 2] : ""
        let last = labels.last ?? ""
        if kind == "gov" || last == "gov" { value += 0.18 }
        else if kind == "mil" || last == "mil" { value += 0.12 }
        else if kind == "edu" || last == "edu" || kind == "ac" { value += 0.08 }
        else if last == "int" { value += 0.08 }
        let social: Set<String> = ["facebook.com", "x.com", "twitter.com",
                                   "tiktok.com", "instagram.com"]
        if social.contains(hostKey(hit.url)) { value -= 0.12 }
        if wantsCurrent, let stamp = hit.publishedDate,
           let date = parsePublishedDate(stamp) {
            let age = now.timeIntervalSince(date)
            if age >= 0 && age <= 45 * 86_400 { value += 0.10 }
            else if age > 45 * 86_400 && age <= 400 * 86_400 { value += 0.04 }
            else if age > 5 * 365 * 86_400 { value -= 0.06 }
        }
        return value
    }

    static func parsePublishedDate(_ stamp: String) -> Date? {
        let text = stamp.trimmingCharacters(in: .whitespacesAndNewlines)
        let iso = ISO8601DateFormatter()
        if let date = iso.date(from: text) { return date }
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = iso.date(from: text) { return date }
        let day = DateFormatter()
        day.locale = Locale(identifier: "en_US_POSIX")
        day.timeZone = TimeZone(secondsFromGMT: 0)
        day.dateFormat = "yyyy-MM-dd"
        return day.date(from: String(text.prefix(10)))
    }

    /// دمج نتائج الاستعلامات: بلا ويكي، بلا تكرار صفحة، ترتيب
    /// بدرجتنا، ثم تناوب مواقع (أفضل صفحة من كل موقع قبل
    /// الثانية من الموقع نفسه) حتى تبقى مصادر مستقلة للمقارنة
    /// ولا تستهلك نسخ موقع واحد مقاعد القراءة. موقع واحد وحده
    /// (بحث YouTube مثلاً) يبقى بترتيب درجته كما كان.
    private static func rankedHits(_ hits: [TavilyHit], query: String,
                           limit: Int, now: Date = Date()) -> [TavilyHit] {
        let normalized = LibraryStore.normalized(query)
        let wantsCurrent = ["اليوم", "حاليا", "الان", "اخر", "سعر",
                            "رئيس", "حكومه", "انتخابات", "اخبار"]
            .contains { normalized.contains($0) }
        var bestByPage: [String: (Double, TavilyHit)] = [:]
        for hit in hits where !isExcludedHost(hit.url) {
            let key = canonicalURLKey(hit.url)
            let score = effectiveScore(hit, wantsCurrent: wantsCurrent,
                                       now: now)
            if let existing = bestByPage[key], existing.0 >= score {
                continue
            }
            bestByPage[key] = (score, hit)
        }
        let scored = bestByPage.values.sorted {
            $0.0 != $1.0 ? $0.0 > $1.0 : $0.1.url < $1.1.url
        }
        var queues: [String: [(Double, TavilyHit)]] = [:]
        for entry in scored {
            queues[hostKey(entry.1.url), default: []].append(entry)
        }
        var ranked: [TavilyHit] = []
        while ranked.count < limit {
            let heads = queues.values.compactMap { $0.first }.sorted {
                $0.0 != $1.0 ? $0.0 > $1.0 : $0.1.url < $1.1.url
            }
            if heads.isEmpty { break }
            for head in heads where ranked.count < limit {
                ranked.append(head.1)
                queues[hostKey(head.1.url)]?.removeFirst()
            }
        }
        return ranked
    }

    /// استعلامات متعددة لبحث عميق خلف الكواليس بلا نافذة يشاهدها
    /// المستخدم: الأصلي، ثم صيغة مصدر رسمي، ثم صيغة حداثة.
    /// للعراق وحكامه ونظامه صيغ رسمية مخصصة، فالمعرفة حالية من
    /// بحث الآن بمصادر وتواريخ، لا محفوظة قديمة.
    static func queryVariants(for query: String) -> [String] {
        let value = LibraryStore.normalized(query)
        var variants = [query]
        let iraqRule = value.contains("العراق") || value.contains("حكامنا")
            || value.contains("نظامنا") || value.contains("حكومتنا")
        let ruleTopic = ["يحكم", "حاكم", "حكام", "رئيس", "حكومه",
                         "نظام", "دستور", "قانون", "برلمان"]
            .contains { value.contains($0) }
        if iraqRule && ruleTopic {
            variants.append("رئيس جمهورية العراق الحالي ورئيس مجلس الوزراء العراقي الحالي مصدر رسمي")
            variants.append("نظام الحكم في العراق دستور جمهورية العراق مصدر رسمي")
        } else if iraqRule {
            variants.append(query + " آخر الأخبار اليوم")
            variants.append(query + " مصدر رسمي")
        } else if ["اليوم", "حاليا", "الان", "اخبار", "رئيس", "حكومه",
                   "قانون", "سعر", "انتخابات"]
            .contains(where: { value.contains($0) }) {
            variants.append(query + " مصدر رسمي")
            variants.append(query + " آخر تحديث")
        } else {
            variants.append(query + " مصدر رسمي")
            variants.append(query + " شرح موثق")
        }
        var seen = Set<String>()
        return variants.filter { seen.insert($0).inserted }.prefix(3).map { $0 }
    }

    /// التطبيق نفسه يبحث ويقرأ خلف الكواليس: Tavily Search (بحث
    /// عميق = حتى 3 استعلامات مدموجة بلا تكرار) ثم Extract لأهم
    /// الصفحات، وتتبع حتى رابطين مرتبطين من الصفحات المقروءة
    /// وقراءتهما، وترتيب المقاطع عندنا. لا نافذة مخفية تكشط،
    /// لا تجاوز تسجيل دخول أو حظر أو شروط، لا جواب مولّد.
    /// عند حد الاستعمال (429) يتوقف ولا يُعاد الطرق.
    func search(_ query: String, deep: Bool = false,
                variants customVariants: [String]? = nil,
                includeDomains: [String]? = nil,
                excludeDomains: [String]? = nil,
                onPhase: (@MainActor (ExternalPhase) -> Void)? = nil) async -> WebSearchOutcome {
        isSearching = true
        defer { isSearching = false }
        var outcome = WebSearchOutcome()
        let trimmed = String(query.trimmingCharacters(in: .whitespacesAndNewlines).prefix(400))
        guard !trimmed.isEmpty else {
            outcome.failures.append("الاستعلام فارغ")
            return outcome
        }
        lastQuery = trimmed
        let queries = deep
            ? Array((customVariants ?? Self.queryVariants(for: trimmed))
                .prefix(customVariants == nil ? 3 : 5))
            : [trimmed]

        onPhase?(.searching)
        var allHits: [TavilyHit] = []
        for (offset, variant) in queries.enumerated() {
            outcome.searched.append(
                "Tavily بحثاً \(offset + 1)/\(queries.count): «\(variant)»")
            do {
                allHits += try await tavilySearch(
                    variant, includeDomains: includeDomains,
                    excludeDomains: excludeDomains)
            } catch {
                outcome.failures.append(
                    "Tavily بحثاً «\(variant)»: \(error.localizedDescription)")
                // حد الاستعمال أو رفض الوصول: توقف صريح، لا طرق متكرر.
                if (error as NSError).code == 429
                    || (error as NSError).code == 401
                    || (error as NSError).code == 403 {
                    break
                }
            }
        }
        if allHits.isEmpty {
            lastRecords = []
            status = "تعذّر البحث: \(outcome.failures.joined(separator: "؛ ")). لم أخترع جواباً."
            return outcome
        }

        // دمج الاستعلامات: تصفية ويكي، إزالة تكرار الصفحة نفسها
        // بصيغ رابط مختلفة، تقديم المصدر الرسمي والحديث عند سؤال
        // حالي، وتناوب المواقع حتى لا يحتكر موقع واحد القراءة
        // والمقارنة المستقلة.
        let ranked = Self.rankedHits(allHits, query: trimmed,
                                     limit: deep ? 10 : 8)

        var extractedText: [String: String] = [:]
        let readCount = min(deep ? 6 : 4, ranked.count)
        if readCount > 0 {
            onPhase?(.reading)
            outcome.searched.append("Tavily قراءةً لأهم \(SheikhEntityPolicy.counted(readCount, one: "صفحة واحدة", two: "صفحتين", few: "صفحات", many: "صفحةً", hundred: "صفحة"))")
            do {
                extractedText = try await tavilyExtract(
                    urls: ranked.prefix(readCount).map(\.url), query: trimmed)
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
                extracted: page != nil,
                fullText: page.map { String($0.prefix(60_000)) })
        }

        // تتبع روابط ذات صلة بحدود: حتى رابطان ظاهران في نص
        // الصفحات المقروءة نفسها، لا ويكي ولا YouTube ولا روابط
        // تسجيل دخول، يُقرآن ويوسمان رابطاً مرتبطاً بمصدره.
        if deep, !extractedText.isEmpty {
            let known = Set(ranked.map(\.url))
            var followed: [(url: String, from: String)] = []
            for hit in ranked where followed.count < 2 {
                guard let page = extractedText[hit.url] else { continue }
                for link in Self.links(in: page)
                where followed.count < 2 && !known.contains(link)
                    && !followed.contains(where: { $0.url == link })
                    && !Self.isExcludedHost(link)
                    && SheikhYouTube.videoID(from: link) == nil
                    && !link.lowercased().contains("login")
                    && !link.lowercased().contains("signin") {
                    followed.append((link, hit.title))
                }
            }
            if !followed.isEmpty {
                outcome.searched.append(
                    "تتبع وقراءة \(SheikhEntityPolicy.counted(followed.count, one: "رابط واحد مرتبط", two: "رابطين مرتبطين", few: "روابط مرتبطة", many: "رابطاً مرتبطاً", hundred: "رابط مرتبط")) من الصفحات المقروءة")
                do {
                    let pages = try await tavilyExtract(
                        urls: followed.map(\.url), query: trimmed)
                    for item in followed {
                        guard let page = pages[item.url] else { continue }
                        let host = URL(string: item.url)?.host ?? item.url
                        outcome.records.append(ExternalRecord(
                            id: UUID(), query: trimmed,
                            title: "رابط مرتبط: \(host)",
                            snippet: Self.bestPassages(from: page, query: trimmed),
                            urlString: item.url,
                            sourceLabel: "Tavily — رابط مرتبط من «\(item.from)»",
                            fetchedAt: Date(), publishedDate: nil,
                            extracted: true,
                            fullText: String(page.prefix(60_000))))
                    }
                } catch {
                    outcome.failures.append(
                        "قراءة الروابط المرتبطة: \(error.localizedDescription)")
                }
            }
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
            : "أجريت \(SheikhEntityPolicy.counted(queries.count, one: "استعلاماً واحداً", two: "استعلامين", few: "استعلامات", many: "استعلاماً", hundred: "استعلام")) وقرأت عبر Tavily بلا مفتاح. الاستعلامات وروابط النتائج وحدها ذهبت إليه، لا كتبك ولا محادثتك."
        return outcome
    }

    /// روابط ظاهرة في نص صفحة مقروءة، بلا كشط إضافي.
    private static func links(in text: String) -> [String] {
        guard let regex = try? NSRegularExpression(
            pattern: #"https?://[^\s\)\]"'<>]+"#) else { return [] }
        let range = NSRange(text.startIndex..., in: text)
        return regex.matches(in: text, range: range).compactMap { match in
            guard let matchRange = Range(match.range, in: text) else { return nil }
            var link = String(text[matchRange])
            while let last = link.last, ".,;:!?".contains(last) {
                link.removeLast()
            }
            guard let url = URL(string: link),
                  url.path.count > 1 else { return nil }
            return link
        }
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
        var includeDomains: [String]? = nil
        let searchDepth = "basic"
        let maxResults = 8
        let includeAnswer = false
        let includeRawContent = false
        let includeImages = false
        var excludeDomains = ["wikipedia.org", "wikidata.org",
                              "ar.wikipedia.org", "en.wikipedia.org",
                              "www.wikidata.org"]
        enum CodingKeys: String, CodingKey {
            case query
            case searchDepth = "search_depth"
            case maxResults = "max_results"
            case includeAnswer = "include_answer"
            case includeRawContent = "include_raw_content"
            case includeImages = "include_images"
            case includeDomains = "include_domains"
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

    private func tavilySearch(_ query: String,
                              includeDomains: [String]? = nil,
                              excludeDomains: [String]? = nil) async throws -> [TavilyHit] {
        var request = SearchRequest(query: query)
        request.includeDomains = includeDomains
        if let excludeDomains {
            request.excludeDomains += excludeDomains
        }
        let response: SearchResponse = try await tavilyPost(
            path: "/search", body: request)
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

    /// جمل نص واحد بحدودها، فلا يُقطع مقطع في وسط جملة أو كلمة.
    private static func passageSentences(_ text: String) -> [String] {
        var sentences: [String] = []
        var current = ""
        for character in text {
            current.append(character)
            if ".؟!؛…".contains(character) {
                let sentence = cleaned(current)
                if !sentence.isEmpty { sentences.append(sentence) }
                current = ""
            }
        }
        let tail = cleaned(current)
        if !tail.isEmpty { sentences.append(tail) }
        return sentences
    }

    /// مقاطع الصفحة: فقرات كما هي، والطويلة تُحزم جملاً كاملة
    /// حتى 650 حرفاً، والسطر القصير المفتاحي (تاريخ/اسم) لا يُحذف.
    private static func passageChunks(from page: String) -> [String] {
        var chunks: [String] = []
        let capped = String(page.prefix(120_000))
        for paragraph in capped.components(separatedBy: "\n") {
            let text = cleaned(paragraph)
            guard text.count >= 15 else { continue }
            if text.count <= 650 {
                chunks.append(text)
                continue
            }
            var current = ""
            for sentence in passageSentences(text) {
                if sentence.count > 650 {
                    if !current.isEmpty { chunks.append(current); current = "" }
                    var piece = ""
                    for word in sentence.split(separator: " ") {
                        if piece.count + word.count + 1 > 650, !piece.isEmpty {
                            chunks.append(piece)
                            piece = ""
                        }
                        piece += (piece.isEmpty ? "" : " ") + word
                    }
                    if !piece.isEmpty { chunks.append(piece) }
                } else if current.count + sentence.count + 1 > 650,
                          !current.isEmpty {
                    chunks.append(current)
                    current = sentence
                } else {
                    current += (current.isEmpty ? "" : " ") + sentence
                }
            }
            if !current.isEmpty { chunks.append(current) }
        }
        return chunks
    }

    /// صيغ كلمة مطبّعة بلا لواصق عربية شائعة، فتطابق «وفاته»
    /// «وفاة» و«بالصلاة» «الصلاة»، ولا تطابق «إدارة» «دار» لأن
    /// المطابقة على كلمة كاملة لا على جزء منها.
    private static func passageWordVariants(_ word: String) -> Set<String> {
        var variants: Set<String> = [word]
        let prefixes = ["وال", "فال", "بال", "كال", "لل", "ال",
                        "و", "ف", "ب", "ل", "ك"]
        for _ in 0..<2 {
            for variant in Array(variants) {
                for prefix in prefixes where variant.hasPrefix(prefix) {
                    let rest = String(variant.dropFirst(prefix.count))
                    if rest.count >= 3 { variants.insert(rest) }
                }
            }
        }
        let suffixes = ["ها", "هم", "هن", "نا", "كم", "كن", "ه", "ي", "ك"]
        for variant in Array(variants) {
            for suffix in suffixes where variant.hasSuffix(suffix) {
                let rest = String(variant.dropLast(suffix.count))
                guard rest.count >= 3 else { continue }
                variants.insert(rest)
                if rest.hasSuffix("ت") {
                    variants.insert(String(rest.dropLast()) + "ه")
                }
            }
        }
        return variants
    }

    /// درجة مقطع: كلمات السؤال مجتمعة في جملة واحدة أولاً، ثم
    /// تغطية الكلمات، ثم تكرارها بسقف، فلا يتقدم مقطع نثرت فيه
    /// الكلمات على فقرة كاملة أو قائمة تنقل.
    private static func passageScore(
        _ chunk: String, queryVariants: [Set<String>],
        cache: inout [String: Set<String>]
    ) -> (score: Int, coverage: Int, words: Set<String>) {
        let words = LibraryStore.normalized(chunk)
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { $0.count > 1 }
        var wordVariants: [Set<String>] = []
        for word in words {
            if let cached = cache[word] {
                wordVariants.append(cached)
            } else {
                let variants = passageWordVariants(word)
                cache[word] = variants
                wordVariants.append(variants)
            }
        }
        var coverage = 0
        var frequency = 0
        for query in queryVariants {
            var count = 0
            for variants in wordVariants where !variants.isDisjoint(with: query) {
                count += 1
            }
            if count > 0 {
                coverage += 1
                frequency += min(count, 3)
            }
        }
        var sentenceMax = 0
        if coverage > 0 {
            for sentence in passageSentences(chunk) {
                let sentenceWords = LibraryStore.normalized(sentence)
                    .components(separatedBy: CharacterSet.alphanumerics.inverted)
                    .filter { $0.count > 1 }
                var matched = 0
                for query in queryVariants {
                    var found = false
                    for word in sentenceWords {
                        let variants = cache[word]
                            ?? passageWordVariants(word)
                        if !variants.isDisjoint(with: query) {
                            found = true
                            break
                        }
                    }
                    if found { matched += 1 }
                }
                sentenceMax = max(sentenceMax, matched)
                if sentenceMax == coverage { break }
            }
        }
        let score = coverage == 0 ? 0
            : sentenceMax * 10 + coverage * 4 + frequency
        return (score, coverage, Set(words))
    }

    /// أفضل مقطعين من نص الصفحة بحسب كلمات السؤال، بلا إعادة صياغة،
    /// وبترتيب الصفحة نفسه، وبلا مقطع شبه مكرر يستهلك المقعدين.
    private static func bestPassages(from page: String, query: String) -> String {
        let chunks = passageChunks(from: page)
        guard !chunks.isEmpty else { return String(cleaned(page).prefix(900)) }
        let queryTokens = LibraryStore.tokens(query)
        var queryVariants: [Set<String>] = []
        for token in queryTokens {
            queryVariants.append(passageWordVariants(token))
        }
        var candidates: [(index: Int, score: Int, coverage: Int,
                          chunk: String, words: Set<String>)] = []
        var variantCache: [String: Set<String>] = [:]
        for (index, chunk) in chunks.enumerated() {
            let result = passageScore(chunk, queryVariants: queryVariants,
                                      cache: &variantCache)
            candidates.append((index, result.score, result.coverage,
                               chunk, result.words))
        }
        let ranked = candidates.sorted { left, right in
            if left.score != right.score { return left.score > right.score }
            return left.index < right.index
        }
        // لا كلمة من السؤال في الصفحة: أول مقطع جوهري، لا ترويسة
        // التنقل في أعلى الصفحة تُعرض كأنها الجواب.
        guard let best = ranked.first, best.coverage > 0 else {
            if let substantial = chunks.first(where: { $0.count >= 200 }) {
                return String(substantial.prefix(900))
            }
            let longest = chunks.max { $0.count < $1.count } ?? ""
            return String(longest.prefix(900))
        }
        var picked: [(index: Int, chunk: String, words: Set<String>)] = []
        for candidate in ranked where picked.count < 2 {
            guard candidate.coverage > 0 else { continue }
            var duplicate = false
            for chosen in picked {
                if chosen.chunk == candidate.chunk { duplicate = true }
                let union = chosen.words.union(candidate.words).count
                let shared = chosen.words.intersection(candidate.words).count
                if union > 0, chosen.words.count >= 8,
                   Double(shared) / Double(union) > 0.75 {
                    duplicate = true
                }
            }
            if !duplicate {
                picked.append((candidate.index, candidate.chunk,
                               candidate.words))
            }
        }
        let ordered = picked.sorted { $0.index < $1.index }
        return String(ordered.map { $0.chunk }
            .joined(separator: " … ").prefix(1400))
    }
}

// MARK: - YouTube بحدوده الصريحة
//
// بحث المقطع عبر نتائج الويب العامة (Tavily مقيداً بنطاق
// YouTube) أو رابط يعطيه المستخدم، وقراءة العنوان والوصف العام
// المتاح في نتائج البحث فقط، والتشغيل بالمشغل الرسمي المضمن
// ظاهراً داخل التطبيق. لا نافذة مخفية تشغّل وتكشط الصوت أو
// الترجمة أو التعليقات، ولا تنزيل فيديو/صوت/ترجمة، ولا تجاوز
// تسجيل دخول أو حظر أو شروط. التعليق الكامل على كلام مقطع من
// نص يرفقه المستخدم أو ملف محلي يملكه، وإن لم يتوفر صرّح شيخ
// أن المتاح عنوان ووصف فقط ولم يسمع المقطع.

enum SheikhYouTube {
    /// معرف فيديو من رابط أو نص يحوي رابطاً، وإلا nil.
    static func videoID(from text: String) -> String? {
        let patterns = [
            #"youtube\.com/watch\?[^ \s]*v=([A-Za-z0-9_-]{6,20})"#,
            #"youtu\.be/([A-Za-z0-9_-]{6,20})"#,
            #"youtube\.com/(?:shorts|embed|live)/([A-Za-z0-9_-]{6,20})"#,
        ]
        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern),
                  let match = regex.firstMatch(
                    in: text, range: NSRange(text.startIndex..., in: text)),
                  match.numberOfRanges > 1,
                  let range = Range(match.range(at: 1), in: text)
            else { continue }
            return String(text[range])
        }
        return nil
    }

    static func embedURL(videoID: String) -> URL? {
        var components = URLComponents()
        components.scheme = "https"
        components.host = "www.youtube-nocookie.com"
        components.path = "/embed/\(videoID)"
        components.queryItems = [
            URLQueryItem(name: "playsinline", value: "1"),
            URLQueryItem(name: "rel", value: "0"),
        ]
        return components.url
    }

    /// طلب مقطع: «شغل مقطع كذا» / «ابحث في يوتيوب عن كذا» /
    /// «علق على هذا المقطع» مع رابط أو بدونه.
    struct Request {
        let topic: String?
        let play: Bool
        let comment: Bool
    }

    static func request(normalized: String,
                        original: String) -> Request? {
        let value = normalized
        let hasLink = videoID(from: original) != nil
        let mentions = value.contains("يوتيوب") || value.contains("youtube")
            || value.contains("مقطع") || value.contains("فيديو")
        let playVerb = ["شغل", "شغّل", "افتح مقطع", "اعرض مقطع",
                        "اريد اشاهد", "خليني اشاهد", "شاهد"]
            .contains { value.contains(LibraryStore.normalized($0)) }
        let commentVerb = ["علق علي", "علق على", "تعليقك علي",
                           "رد علي المقطع", "رد على المقطع",
                           "شنو رايك بالمقطع", "ما رايك بالمقطع",
                           "افهم المقطع", "افهم هذا", "تعلم من",
                           "اشرح المقطع", "لخص المقطع", "من المتكلم",
                           "منو المتكلم", "شنو قال", "ماذا قال",
                           "رايك فيه", "رأيك فيه", "شاهده", "شاهد هذا"]
            .contains { value.contains(LibraryStore.normalized($0)) }
        guard hasLink || (mentions && (playVerb || commentVerb
            || value.contains("ابحث") || value.contains("دور")))
        else { return nil }
        // «مقطع في كتبي» بحث كتب لا YouTube.
        if !hasLink, value.contains("كتبي") || value.contains("في الكتب") {
            return nil
        }
        // الموضوع: ما بعد «مقطع/فيديو/عن» بلا رابط وبلا أفعال الطلب.
        var topic = original
        if let range = topic.range(of: "https://") ?? topic.range(of: "http://") {
            topic = String(topic[..<range.lowerBound])
        }
        for marker in ["شغل مقطع", "شغّل مقطع", "شغل فيديو", "افتح مقطع",
                       "ابحث في يوتيوب عن", "ابحث في اليوتيوب عن",
                       "دور في يوتيوب عن", "مقطع عن", "فيديو عن",
                       "شغل", "شغّل", "علق على هذا المقطع",
                       "علق على المقطع", "في يوتيوب", "على يوتيوب",
                       "يوتيوب", "مقطع", "فيديو"] {
            if let range = topic.range(of: marker) {
                topic = String(topic[range.upperBound...])
                break
            }
        }
        topic = topic.trimmingCharacters(
            in: CharacterSet.whitespaces.union(
                CharacterSet(charactersIn: "؟?،.:\"«»")))
        return Request(topic: topic.isEmpty ? nil : topic,
                       play: playVerb || (hasLink && !commentVerb),
                       comment: commentVerb)
    }
}

/// المشغل الرسمي المضمن ظاهراً داخل التطبيق، لا مخفياً ولا
/// مفصول الصوت عنه. بعض المقاطع يمنع صاحبها التضمين فيظهر
/// منعه في المشغل نفسه، والتشغيل قد يحتاج نقرة المستخدم.
struct YouTubePlayerView: View {
    let videoID: String
    var title: String? = nil
    var onClose: (() -> Void)? = nil

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Label("مشغل YouTube الرسمي — ظاهر داخل التطبيق",
                      systemImage: "play.rectangle.fill")
                    .font(.headline)
                Spacer(minLength: 0)
                if let onClose {
                    Button("أغلق المشغل", role: .destructive) { onClose() }
                        .font(.callout)
                }
            }
            if let title, !title.isEmpty {
                Text(title).font(.callout).lineLimit(2)
            }
            if let url = SheikhYouTube.embedURL(videoID: videoID) {
                WebBrowserView(url: url)
                    .frame(height: 270)
                    .clipShape(RoundedRectangle(cornerRadius: 14))
            }
            Text("أشغّل بالمشغل الرسمي فقط: لا أنزّل الفيديو ولا صوته ولا ترجمته، ولا أكشط تعليقاته، ولم أسمع كلامه من الرابط وحده. أبحث عن تفريغ أو نص رسمي للمحاضرة خارج YouTube؛ إن لم يوجد فالمتاح عنوانه ووصفه، وللفهم الكامل الصق نصه أو ارفع ملفاً محلياً من +.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}

// MARK: - متصفح ظاهر يفتح مصادر Tavily ويستخرج نصها
//
// البحث يبقى Tavily الرسمي القائم وحده؛ هذه النافذة الظاهرة
// أمام المستخدم تفتح روابط نتائجه العامة صفحةً صفحة (حتى
// ثلاث)، وتستخرج بعد اكتمال التحميل نص DOM الظاهر وروابطه
// وتاريخ نشره إن ظهر في meta، وOCR بلقطة الشاشة عند قلة نص
// DOM وحده. المستخرج يدخل المخزن الخارجي المعزول ونتائج
// الجلسة بمصدره ورابطه وتاريخه، لا الكتب الدينية ولا دليلاً.
// حدود صارمة في الكود لا في الكلام: http/https عام فقط، لا
// ويكيبيديا ولا ويكي بيانات، لا استخراج YouTube، لا دخول ولا
// حساب ولا شراء، لا محرك بحث مكشوط، لا حذف كوكيز، ولا تجاوز
// CAPTCHA أو paywall أو حظر أو سقف؛ صفحة التحقق أو الدخول أو
// رد 403/429 تُترك ويُصرَّح بها، ونتائج Tavily تبقى كما هي.

/// نتيجة DOM خام كما يعيدها سكربت الصفحة JSON، بأنواع بسيطة.
struct BrowserDOMPage: Decodable, Equatable {
    var title: String?
    var text: String?
    var links: [String]?
    var published: String?
    var hasPassword: Bool?
    var hasCaptcha: Bool?
}

/// صفحة استُخرجت في جلسة المتصفح الظاهرة، بمصدرها وطريقتها.
struct BrowserExtractedPage: Identifiable {
    let id = UUID()
    let title: String
    let urlString: String
    let text: String
    let links: [String]
    let published: String?
    let usedOCR: Bool
    let fetchedAt: Date
}

/// منطق نقي بلا WebKit: تصفية روابط وسقوف وكشف صفحات الدخول
/// والتحقق وتحويل نتيجة DOM، حتى يُختبر وحده خارج الجهاز.
enum SheikhBrowserPolicy {
    static let maxPages = 3
    static let maxTextCharacters = 30_000
    static let maxLinks = 40
    /// أقل من هذا نص DOM شحيح (صفحة صور أو رسم)، فيُجرَّب OCR.
    static let minDOMCharacters = 280
    static let pageTimeoutSeconds = 25

    private static func hostMatches(_ host: String, _ domain: String) -> Bool {
        host == domain || host.hasSuffix("." + domain)
    }

    /// نطاقات لا تُفتح في أي إطار: ويكي، وYouTube الذي مكانه
    /// مشغله الرسمي وحده لا استخراج متصفح.
    static func isExcludedHost(_ host: String) -> Bool {
        let excluded = ["wikipedia.org", "wikidata.org", "youtube.com",
                        "youtu.be", "youtube-nocookie.com"]
        return excluded.contains { hostMatches(host, $0) }
    }

    /// سبب رفض رابط صفحة، أو nil إن كان صفحة عامة مسموحة.
    static func rejectionReason(_ urlString: String) -> String? {
        let trimmed = urlString.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let parts = URLComponents(string: trimmed),
              let scheme = parts.scheme?.lowercased(),
              let host = parts.host?.lowercased(), !host.isEmpty else {
            return "رابط غير صالح"
        }
        guard scheme == "http" || scheme == "https" else {
            return "ليس صفحة ويب عامة http/https"
        }
        if parts.user != nil || parts.password != nil {
            return "رابط فيه بيانات دخول"
        }
        if hostMatches(host, "wikipedia.org") || hostMatches(host, "wikidata.org") {
            return "ويكيبيديا/ويكي بيانات مستبعدة عندنا"
        }
        if hostMatches(host, "youtube.com") || hostMatches(host, "youtu.be")
            || hostMatches(host, "youtube-nocookie.com") {
            return "YouTube لا يُستخرج؛ مكانه مشغله الرسمي فقط"
        }
        let path = parts.path.lowercased()
        // لا محرك بحث مكشوط: البحث Tavily الرسمي، والنافذة لمصادره.
        let searchHosts = ["duckduckgo.com", "search.brave.com",
                           "search.yahoo.com", "startpage.com"]
        if searchHosts.contains(where: { hostMatches(host, $0) })
            || (host.contains("google.") && path.hasPrefix("/search"))
            || (hostMatches(host, "bing.com") && path.hasPrefix("/search"))
            || (host.contains("yandex.") && path.hasPrefix("/search"))
            || (hostMatches(host, "baidu.com") && path.hasPrefix("/s")) {
            return "محرك بحث لا يُكشط؛ البحث عبر Tavily الرسمي"
        }
        let segments = path.split(separator: "/").map(String.init)
        let accountSegments: Set<String> = [
            "login", "signin", "sign-in", "log-in", "signup", "sign-up",
            "checkout", "oauth", "sso", "auth", "register",
            "password-reset", "reset-password", "wp-login.php"]
        if segments.contains(where: { accountSegments.contains($0) }) {
            return "صفحة دخول أو حساب أو شراء، لا أفتحها"
        }
        return nil
    }

    /// سياسة تنقّل فعلي: الإطار الرئيسي بالرفض الكامل، والإطار
    /// الفرعي (إعلان/تضمين) http/https أو فارغ داخلي، بلا ويكي
    /// ولا YouTube مضمّن يُستخرج من وراء الصفحة.
    static func navigationRejection(_ urlString: String,
                                    isMainFrame: Bool) -> String? {
        if isMainFrame { return rejectionReason(urlString) }
        let lower = urlString.lowercased()
        if lower.hasPrefix("about:") || lower.hasPrefix("data:")
            || lower.hasPrefix("blob:") {
            return nil
        }
        guard let parts = URLComponents(string: urlString),
              let scheme = parts.scheme?.lowercased(),
              scheme == "http" || scheme == "https",
              let host = parts.host?.lowercased() else {
            return "إطار فرعي غير ويب عام"
        }
        return isExcludedHost(host) ? "إطار ويكي أو YouTube مستبعد" : nil
    }

    /// صفحة تحقق أو دخول أو paywall ظهرت بعد التحميل: تُترك
    /// ويُصرَّح، لا تُتجاوز. كلمة «captcha» في مقال أو صندوق
    /// دخول جانبي في صفحة ممتلئة لا يعدّان صفحة تحقق؛ الحسم
    /// بعبارة صريحة، أو عنصر تحقق/كلمة سر ظاهرة في نص شحيح.
    static func blockReason(title: String, text: String,
                            hasPassword: Bool, hasCaptcha: Bool) -> String? {
        let titleLower = title.lowercased()
        let all = (title + "\n" + text).lowercased()
        let titleBlocks = ["just a moment", "attention required",
                           "access denied", "403 forbidden",
                           "are you a robot"]
        if titleBlocks.contains(where: { titleLower.contains($0) }) {
            return "صفحة حظر أو تحقق من الموقع"
        }
        let captchaPhrases = [
            "verify you are human", "verify that you are human",
            "are you a robot", "i'm not a robot", "i am not a robot",
            "checking your browser", "complete the captcha",
            "solve the captcha",
            "enable javascript and cookies to continue",
            "أثبت أنك لست روبوت", "التحقق من أنك إنسان",
            "تحقق من أنك إنسان"]
        if captchaPhrases.contains(where: { all.contains($0) }) {
            return "صفحة تحقق CAPTCHA، لا أتجاوزها"
        }
        let sparse = text.count < 2_500
        if hasCaptcha && sparse {
            return "ظهر عنصر تحقق CAPTCHA، لا أتجاوزه"
        }
        let loginTitle = ["login", "sign in", "تسجيل الدخول", "دخول الحساب"]
            .contains { titleLower.contains($0) }
        if hasPassword && (sparse || loginTitle) {
            return "صفحة تسجيل دخول، لا أدخل حساباً"
        }
        let paywall = ["subscribe to continue reading", "subscribe to read",
                       "for subscribers only",
                       "this article is for subscribers",
                       "اشترك لمتابعة القراءة", "للمشتركين فقط",
                       "محتوى خاص بالمشتركين"]
        if sparse && paywall.contains(where: { all.contains($0) }) {
            return "محتوى خلف اشتراك مدفوع، لا أتجاوزه"
        }
        return nil
    }

    /// روابط DOM: عامة مسموحة فقط، بلا جزء بعد #، بلا تكرار، بسقف.
    static func cleanLinks(_ raw: [String]) -> [String] {
        var seen = Set<String>()
        var links: [String] = []
        for item in raw {
            if links.count >= maxLinks { break }
            let trimmed = item.trimmingCharacters(in: .whitespacesAndNewlines)
            guard rejectionReason(trimmed) == nil,
                  var parts = URLComponents(string: trimmed) else { continue }
            parts.fragment = nil
            guard let cleaned = parts.string,
                  seen.insert(cleaned).inserted else { continue }
            links.append(cleaned)
        }
        return links
    }

    /// فك JSON الصفحة وتطبيق السقوف كلها هنا، لا ثقة بسكربت وحده.
    static func parseDOM(_ json: String) -> BrowserDOMPage? {
        guard let data = json.data(using: .utf8),
              let raw = try? JSONDecoder().decode(BrowserDOMPage.self, from: data)
        else { return nil }
        var page = BrowserDOMPage()
        page.title = String((raw.title ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines).prefix(300))
        page.text = String((raw.text ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .prefix(maxTextCharacters))
        page.links = cleanLinks(raw.links ?? [])
        let published = (raw.published ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        page.published = published.isEmpty ? nil : String(published.prefix(60))
        page.hasPassword = raw.hasPassword ?? false
        page.hasCaptcha = raw.hasCaptcha ?? false
        return page
    }

    /// نتائج Tavily الصالحة للفتح الظاهر: عامة، بلا تكرار، بسقف صفحات.
    static func eligibleRecords(_ records: [ExternalRecord],
                                limit: Int) -> [ExternalRecord] {
        let cap = min(max(limit, 0), maxPages)
        var seen = Set<String>()
        var picked: [ExternalRecord] = []
        for record in records {
            if picked.count >= cap { break }
            guard rejectionReason(record.urlString) == nil,
                  seen.insert(record.urlString).inserted else { continue }
            picked.append(record)
        }
        return picked
    }

    /// تحويل صفحة مستخرجة إلى سجل خارجي معزول بمصدره وطريقته.
    static func externalRecord(page: BrowserDOMPage, urlString: String,
                               query: String, usedOCR: Bool, snippet: String,
                               fetchedAt: Date) -> ExternalRecord {
        let title = (page.title ?? "")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let host = URL(string: urlString)?.host ?? urlString
        return ExternalRecord(
            id: UUID(), query: query,
            title: title.isEmpty ? host : title,
            snippet: snippet, urlString: urlString,
            sourceLabel: usedOCR
                ? "متصفح ظاهر — OCR من لقطة الصفحة"
                : "متصفح ظاهر — نص الصفحة DOM",
            fetchedAt: fetchedAt, publishedDate: page.published,
            extracted: true,
            fullText: String((page.text ?? "").prefix(maxTextCharacters)))
    }
}

/// جلسة متصفح ظاهرة واحدة تملك WKWebView واحداً: عنوان ورابط
/// وحالة وتقدم وإلغاء، وفتح متسلسل بسقف صفحات ومهلة لكل صفحة.
/// بلا continuations أصلاً؛ مفوّض التنقّل وإكمالات WebKit
/// ورقم جيل يلغي كل رد متأخر، فلا استئناف مرتين ولا تعليق.
@MainActor
final class SheikhBrowserSession: NSObject, ObservableObject,
                                  WKNavigationDelegate {
    @Published private(set) var isVisible = false
    @Published private(set) var isWorking = false
    @Published private(set) var status: String?
    @Published private(set) var currentTitle = ""
    @Published private(set) var currentURLString = ""
    @Published private(set) var loadProgress: Double = 0
    @Published private(set) var pageNumber = 0
    @Published private(set) var pageTotal = 0
    @Published private(set) var extractedPages: [BrowserExtractedPage] = []
    @Published private(set) var notes: [String] = []

    let webView: WKWebView
    private weak var store: ExternalStore?
    private var query = ""
    private var queue: [Item] = []
    private var current: Item?
    private var currentNavigation: WKNavigation?
    private var generation = 0
    private var runExtracted = 0
    private var timeoutTask: Task<Void, Never>?
    private var progressObservation: NSKeyValueObservation?

    private struct Item {
        let urlString: String
        let title: String
    }

    override init() {
        let configuration = WKWebViewConfiguration()
        configuration.allowsInlineMediaPlayback = true
        configuration.mediaTypesRequiringUserActionForPlayback = .all
        webView = WKWebView(
            frame: CGRect(x: 0, y: 0, width: 900, height: 620),
            configuration: configuration)
        super.init()
        webView.allowsBackForwardNavigationGestures = true
        webView.navigationDelegate = self
        progressObservation = webView.observe(\.estimatedProgress,
                                              options: [.new]) { [weak self] _, change in
            let value = change.newValue ?? 0
            Task { @MainActor in self?.loadProgress = value }
        }
    }

    /// فتح روابط نتائج Tavily العامة تلقائياً أمام المستخدم.
    func openResults(_ records: [ExternalRecord], query: String,
                     into store: ExternalStore,
                     limit: Int = SheikhBrowserPolicy.maxPages) {
        let picked = SheikhBrowserPolicy.eligibleRecords(records, limit: limit)
        guard !picked.isEmpty else {
            isVisible = true
            status = "لا رابط صفحة عامة صالح للفتح في النتائج (ويكي وYouTube والدخول مستبعدة). نتائج Tavily باقية كما هي."
            return
        }
        start(items: picked.map { Item(urlString: $0.urlString, title: $0.title) },
              query: query, store: store)
    }

    /// فتح صفحة عامة واحدة واستخراجها؛ المرفوض يُصرَّح به ولا يُفتح.
    func open(urlString: String, title: String = "", query: String,
              into store: ExternalStore) {
        if let reason = SheikhBrowserPolicy.rejectionReason(urlString) {
            isVisible = true
            status = "لم أفتح الرابط: \(reason). نتائج Tavily باقية كما هي."
            return
        }
        start(items: [Item(urlString: urlString, title: title)],
              query: query, store: store)
    }

    /// رابط من روابط صفحة مستخرجة نقره المستخدم بنفسه.
    func openLink(_ urlString: String) {
        guard let store else { return }
        open(urlString: urlString, query: query, into: store)
    }

    func stop() {
        generation += 1
        timeoutTask?.cancel()
        timeoutTask = nil
        queue = []
        current = nil
        currentNavigation = nil
        isWorking = false
        webView.stopLoading()
        status = "أوقفت المتصفح بأمرك. ما استُخرج ونتائج Tavily باقية."
    }

    func close() {
        stop()
        isVisible = false
    }

    private func start(items: [Item], query: String, store: ExternalStore) {
        generation += 1
        timeoutTask?.cancel()
        webView.stopLoading()
        self.store = store
        self.query = query
        queue = items
        current = nil
        currentNavigation = nil
        extractedPages = []
        notes = []
        runExtracted = 0
        pageNumber = 0
        pageTotal = items.count
        isVisible = true
        isWorking = true
        advance()
    }

    private func advance() {
        timeoutTask?.cancel()
        timeoutTask = nil
        generation += 1
        currentNavigation = nil
        guard !queue.isEmpty else {
            current = nil
            isWorking = false
            loadProgress = 0
            status = "انتهى المتصفح الظاهر: استخرجت \(runExtracted) من \(pageTotal) صفحة إلى المخزن الخارجي المعزول، ونتائج Tavily باقية. الدين من كتبك وحدها."
            return
        }
        let item = queue.removeFirst()
        current = item
        pageNumber = pageTotal - queue.count
        currentTitle = item.title
        currentURLString = item.urlString
        loadProgress = 0
        status = "أفتح أمامك الصفحة \(pageNumber) من \(pageTotal): \(item.title.isEmpty ? item.urlString : item.title)"
        guard let url = URL(string: item.urlString) else {
            notes.append("رابط غير صالح تُرك: \(item.urlString)")
            advance()
            return
        }
        currentNavigation = webView.load(URLRequest(
            url: url,
            timeoutInterval: TimeInterval(SheikhBrowserPolicy.pageTimeoutSeconds)))
        scheduleTimeout()
    }

    private func scheduleTimeout() {
        let expected = generation
        timeoutTask = Task { @MainActor in
            try? await Task.sleep(
                for: .seconds(SheikhBrowserPolicy.pageTimeoutSeconds))
            guard !Task.isCancelled, self.generation == expected,
                  let item = self.current else { return }
            self.notes.append("انتهت مهلة الصفحة فتُركت بلا إعادة طرق: \(item.urlString)")
            self.webView.stopLoading()
            self.advance()
        }
    }

    private func isCurrent(_ navigation: WKNavigation!) -> Bool {
        currentNavigation == nil || currentNavigation === navigation
    }

    /// صفحة حُجبت أثناء العمل (تحويل لدخول مثلاً): تُترك وتليها
    /// غيرها؛ ونقرة مستخدم على ممنوع وهو خامل تُصرَّح فقط.
    private func blockedNavigation(_ reason: String, urlString: String) {
        if current == nil {
            status = "لم أفتح الرابط: \(reason)."
            return
        }
        notes.append("تُركت صفحة: \(reason) — \(urlString)")
        let expected = generation
        Task { @MainActor in
            guard self.generation == expected, self.current != nil else { return }
            self.advance()
        }
    }

    /// نقر المستخدم رابطاً مسموحاً في النافذة الخاملة: تصير
    /// صفحته الواحدة وتُستخرج بعد اكتمالها بالحدود نفسها.
    private func beginUserNavigation(urlString: String) {
        generation += 1
        queue = []
        current = Item(urlString: urlString, title: "")
        currentNavigation = nil
        pageNumber = 1
        pageTotal = 1
        runExtracted = 0
        currentTitle = ""
        currentURLString = urlString
        isWorking = true
        status = "أفتح الرابط الذي نقرته وأستخرج نصه العام."
        scheduleTimeout()
    }

    // MARK: WKNavigationDelegate

    func webView(_ webView: WKWebView,
                 decidePolicyFor navigationAction: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        guard let url = navigationAction.request.url else {
            decisionHandler(.cancel)
            return
        }
        let isMain = navigationAction.targetFrame?.isMainFrame ?? true
        if let reason = SheikhBrowserPolicy.navigationRejection(
            url.absoluteString, isMainFrame: isMain) {
            decisionHandler(.cancel)
            if isMain { blockedNavigation(reason, urlString: url.absoluteString) }
            return
        }
        // لا إرسال نماذج أصلاً: لا دخول ولا شراء ولا بحث موقع.
        if isMain, navigationAction.navigationType == .formSubmitted
            || navigationAction.navigationType == .formResubmitted {
            decisionHandler(.cancel)
            blockedNavigation("إرسال نموذج لا أفعله",
                              urlString: url.absoluteString)
            return
        }
        if isMain, current == nil, store != nil,
           navigationAction.navigationType == .linkActivated
            || navigationAction.navigationType == .backForward {
            beginUserNavigation(urlString: url.absoluteString)
        }
        decisionHandler(.allow)
    }

    func webView(_ webView: WKWebView,
                 decidePolicyFor navigationResponse: WKNavigationResponse,
                 decisionHandler: @escaping (WKNavigationResponsePolicy) -> Void) {
        if navigationResponse.isForMainFrame,
           let http = navigationResponse.response as? HTTPURLResponse,
           http.statusCode >= 400 {
            decisionHandler(.cancel)
            // حظر أو سقف أو خطأ موقع: صراحة وترك، لا إعادة ولا تجاوز.
            blockedNavigation(
                "رد الموقع \(http.statusCode) ولن أتجاوز حظره أو سقفه",
                urlString: http.url?.absoluteString ?? currentURLString)
            return
        }
        decisionHandler(.allow)
    }

    func webView(_ webView: WKWebView,
                 didStartProvisionalNavigation navigation: WKNavigation!) {
        if currentNavigation == nil { currentNavigation = navigation }
    }

    func webView(_ webView: WKWebView, didCommit navigation: WKNavigation!) {
        guard isCurrent(navigation) else { return }
        if let url = webView.url { currentURLString = url.absoluteString }
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        guard isCurrent(navigation), current != nil else { return }
        if let url = webView.url { currentURLString = url.absoluteString }
        if let title = webView.title, !title.isEmpty { currentTitle = title }
        status = "اكتمل تحميل الصفحة \(pageNumber) من \(pageTotal)؛ أستخرج نصها الظاهر وروابطها."
        let expected = generation
        // مهلة قصيرة ليرسم الموقع محتواه، داخل مهلة الصفحة نفسها.
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(700))
            guard self.generation == expected, self.current != nil else { return }
            self.extractDOM(generation: expected)
        }
    }

    func webView(_ webView: WKWebView, didFail navigation: WKNavigation!,
                 withError error: Error) {
        navigationFailed(navigation, error: error)
    }

    func webView(_ webView: WKWebView,
                 didFailProvisionalNavigation navigation: WKNavigation!,
                 withError error: Error) {
        navigationFailed(navigation, error: error)
    }

    private func navigationFailed(_ navigation: WKNavigation!, error: Error) {
        guard isCurrent(navigation), let item = current else { return }
        // إلغاء مقصود (إيقاف/مهلة/سياسة) تولّاه صاحبه أصلاً.
        if (error as NSError).code == NSURLErrorCancelled { return }
        notes.append("تعذّر فتح صفحة: \(error.localizedDescription) — \(item.urlString)")
        advance()
    }

    // MARK: استخراج DOM ثم OCR عند الشحّ وحده

    /// نص ظاهر فقط (innerText) لا HTML خفي ولا نصوص سكربت،
    /// وروابط مطلقة، وتاريخ meta إن ظهر، وعلامتا دخول/تحقق
    /// ظاهرتان فعلاً في الشاشة لا مخفيتان في القوالب.
    private static let domScript = """
    (function() {
      function visible(el) {
        return !!el && el.getClientRects().length > 0;
      }
      var meta = document.querySelector(
        'meta[property="article:published_time"],' +
        'meta[name="date"],meta[name="pubdate"],' +
        'meta[itemprop="datePublished"]');
      var time = document.querySelector('time[datetime]');
      var published = '';
      if (meta && meta.content) { published = meta.content; }
      else if (time) { published = time.getAttribute('datetime') || ''; }
      var captcha = document.querySelectorAll(
        'iframe[src*="recaptcha"],iframe[src*="hcaptcha"],' +
        'iframe[src*="challenges.cloudflare"],.g-recaptcha,' +
        '.h-captcha,.cf-turnstile');
      var hasCaptcha = false;
      for (var i = 0; i < captcha.length; i++) {
        if (visible(captcha[i])) { hasCaptcha = true; }
      }
      var passwords = document.querySelectorAll('input[type="password"]');
      var hasPassword = false;
      for (var j = 0; j < passwords.length; j++) {
        if (visible(passwords[j])) { hasPassword = true; }
      }
      var links = [];
      for (var k = 0; k < document.links.length && links.length < 160; k++) {
        var href = document.links[k].href || '';
        if (href.indexOf('http://') === 0 || href.indexOf('https://') === 0) {
          links.push(href);
        }
      }
      return JSON.stringify({
        title: document.title || '',
        text: document.body ? (document.body.innerText || '').slice(0, 30000) : '',
        links: links,
        published: published,
        hasPassword: hasPassword,
        hasCaptcha: hasCaptcha
      });
    })()
    """

    private func extractDOM(generation expected: Int) {
        webView.evaluateJavaScript(Self.domScript) { [weak self] value, error in
            let json = value as? String
            let message = error?.localizedDescription
            Task { @MainActor in
                self?.handleDOM(json: json, errorMessage: message,
                                generation: expected)
            }
        }
    }

    private func handleDOM(json: String?, errorMessage: String?,
                           generation expected: Int) {
        guard generation == expected, let item = current else { return }
        let finalURL = webView.url?.absoluteString ?? item.urlString
        if let reason = SheikhBrowserPolicy.rejectionReason(finalURL) {
            notes.append("تُركت صفحة بعد تحويلها: \(reason) — \(finalURL)")
            advance()
            return
        }
        guard let json, let page = SheikhBrowserPolicy.parseDOM(json) else {
            notes.append("تعذّر استخراج نص الصفحة\(errorMessage.map { ": \($0)" } ?? "") — \(finalURL)")
            advance()
            return
        }
        if let reason = SheikhBrowserPolicy.blockReason(
            title: page.title ?? "", text: page.text ?? "",
            hasPassword: page.hasPassword ?? false,
            hasCaptcha: page.hasCaptcha ?? false) {
            notes.append("تُركت صفحة: \(reason) — \(finalURL)")
            advance()
            return
        }
        if (page.text ?? "").count >= SheikhBrowserPolicy.minDOMCharacters {
            finish(page: page, urlString: finalURL, usedOCR: false)
            return
        }
        // DOM شحيح وحده يستدعي OCR لقطة ظاهرة؛ بلا إطار حقيقي لا لقطة.
        guard webView.bounds.width > 50, webView.bounds.height > 50 else {
            finishOrNote(page: page, urlString: finalURL)
            return
        }
        status = "نص الصفحة في DOM شحيح؛ أقرأ لقطتها الظاهرة بـOCR على الجهاز."
        webView.takeSnapshot(with: nil) { [weak self] image, _ in
            Task { @MainActor in
                self?.handleSnapshot(image, page: page, urlString: finalURL,
                                     generation: expected)
            }
        }
    }

    private func handleSnapshot(_ image: UIImage?, page: BrowserDOMPage,
                                urlString: String, generation expected: Int) {
        guard generation == expected, current != nil else { return }
        var ocr = ""
        if let cgImage = image?.cgImage {
            ocr = Self.recognizeText(cgImage)
        }
        if ocr.count > (page.text ?? "").count, !ocr.isEmpty {
            var filled = page
            filled.text = ocr
            finish(page: filled, urlString: urlString, usedOCR: true)
        } else {
            finishOrNote(page: page, urlString: urlString)
        }
    }

    /// Vision على الجهاز كما في الفيديو: عربي/إنجليزي، أسطر
    /// ظاهرة واثقة فقط. OCR قد يخطئ، فيوسم مصدره OCR صراحة
    /// ولا يصير نصاً موثقاً ولا دليلاً.
    private static func recognizeText(_ image: CGImage) -> String {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.recognitionLanguages = ["ar-SA", "en-US"]
        request.usesLanguageCorrection = true
        let handler = VNImageRequestHandler(cgImage: image, options: [:])
        try? handler.perform([request])
        var lines: [String] = []
        for observation in request.results ?? [] {
            guard let best = observation.topCandidates(1).first,
                  best.confidence > 0.35 else { continue }
            let line = best.string.trimmingCharacters(in: .whitespaces)
            if line.count >= 3, !lines.contains(line) {
                lines.append(line)
            }
            if lines.count >= 160 { break }
        }
        return String(lines.joined(separator: "\n")
            .prefix(SheikhBrowserPolicy.maxTextCharacters))
    }

    private func finishOrNote(page: BrowserDOMPage, urlString: String) {
        if (page.text ?? "").isEmpty {
            notes.append("لا نص ظاهر كافٍ في الصفحة ولا في لقطتها — \(urlString)")
            advance()
        } else {
            finish(page: page, urlString: urlString, usedOCR: false)
        }
    }

    private func finish(page: BrowserDOMPage, urlString: String, usedOCR: Bool) {
        store?.absorbBrowserPage(page, urlString: urlString,
                                 query: query, usedOCR: usedOCR)
        let title = (page.title ?? "").isEmpty ? currentTitle : (page.title ?? "")
        extractedPages.append(BrowserExtractedPage(
            title: title.isEmpty ? urlString : title,
            urlString: urlString, text: page.text ?? "",
            links: page.links ?? [], published: page.published,
            usedOCR: usedOCR, fetchedAt: Date()))
        runExtracted += 1
        advance()
    }
}

/// نافذة الجلسة نفسها في SwiftUI، WKWebView واحد لا يتجدد.
struct SheikhBrowserView: UIViewRepresentable {
    let session: SheikhBrowserSession

    func makeUIView(context: Context) -> WKWebView { session.webView }
    func updateUIView(_ view: WKWebView, context: Context) {}
}

struct SheikhBrowserSection: View {
    @ObservedObject var session: SheikhBrowserSession

    var body: some View {
        if session.isVisible {
            Section("نافذة متصفح ظاهرة — مصادر Tavily العامة") {
                if let status = session.status {
                    Text(status).font(.caption)
                }
                if session.isWorking {
                    ProgressView(value: min(max(session.loadProgress, 0), 1))
                    Text("صفحة \(session.pageNumber) من \(session.pageTotal)")
                        .font(.caption2).foregroundStyle(.secondary)
                }
                if !session.currentTitle.isEmpty {
                    Text(session.currentTitle).font(.callout).lineLimit(2)
                }
                if !session.currentURLString.isEmpty {
                    Text(session.currentURLString)
                        .font(.caption2).foregroundStyle(.secondary)
                        .lineLimit(2)
                }
                SheikhBrowserView(session: session)
                    .frame(height: 480)
                HStack {
                    if session.isWorking {
                        Button("أوقف المتصفح", role: .destructive) {
                            session.stop()
                        }
                    }
                    Button("أغلق النافذة") { session.close() }
                    if let url = URL(string: session.currentURLString),
                       !session.currentURLString.isEmpty {
                        Link("افتح خارج التطبيق", destination: url)
                    }
                }
                .font(.caption)
                Text("أبحث بـTavily الرسمي ثم أفتح مصادره العامة أمامك حتى ثلاث صفحات وأستخرج نصها الظاهر، وOCR عند شحّ النص وحده. لا ويكيبيديا ولا YouTube استخراجاً ولا دخول حساب ولا شراء، ولا أتجاوز CAPTCHA أو اشتراكاً مدفوعاً أو حظراً أو سقفاً ولا أحذف كوكيز؛ صفحة التحقق أو الدخول أتركها وأقولها. المستخرج وقائع معزولة بمصدرها، لا دليل دين.")
                    .font(.caption).foregroundStyle(.secondary)
                ForEach(session.notes, id: \.self) { note in
                    Text(note).font(.caption).foregroundStyle(.secondary)
                }
                ForEach(session.extractedPages) { page in
                    BrowserExtractedRow(page: page, session: session)
                }
            }
        }
    }
}

private struct BrowserExtractedRow: View {
    let page: BrowserExtractedPage
    let session: SheikhBrowserSession

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(page.title).bold().lineLimit(2)
            Text("\(page.usedOCR ? "OCR من لقطة ظاهرة، قد يخطئ" : "نص DOM ظاهر") — \(page.text.count) حرفاً — \(page.fetchedAt.formatted(date: .abbreviated, time: .shortened))\(page.published.map { " — نشر المصدر: \($0)" } ?? "")")
                .font(.caption2).foregroundStyle(.secondary)
            Text(page.urlString)
                .font(.caption2).foregroundStyle(.secondary).lineLimit(1)
            Text(String(page.text.prefix(600))).font(.caption)
            if !page.links.isEmpty {
                Text("روابط عامة في الصفحة: \(page.links.count)، انقر ما شئت فتحه:")
                    .font(.caption2).foregroundStyle(.secondary)
                ForEach(Array(page.links.prefix(5)), id: \.self) { link in
                    Button(link) { session.openLink(link) }
                        .font(.caption2).lineLimit(1)
                }
            }
        }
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
                Text("هذا الويب للوقائع والأشخاص والقوانين والأخبار فقط، بمصادر ظاهرة وروابط وتاريخ. لا يدخل فهرس كتبك ولا يُقتبس دليلاً، والحلال والحرام من القرآن وكتبك وحدها؛ فإن غاب النص قال شيخ: لم أجده في مكتبتك. عن الأشخاص: كلام المصادر منسوب إليها، لا مدح ولا ذم من عند شيخ، وفرّق في المصدر بين كلام الشخص نفسه وكلام غيره عنه.")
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
            SheikhBrowserSection(session: external.browser)
            if !external.lastRecords.isEmpty {
                Section("نتائج خارجية — وقائع فقط، ليست دليلاً دينياً") {
                    ForEach(external.lastRecords) { record in
                        recordRow(record)
                    }
                }
            }
            if let videoID = model.playingVideoID {
                Section("YouTube") {
                    YouTubePlayerView(videoID: videoID,
                                      title: model.playingVideoTitle) {
                        model.playingVideoID = nil
                        model.playingVideoTitle = nil
                    }
                }
            }
            // المصدر يفتح في نافذة المتصفح الظاهرة أعلاه
            // ويُستخرج، لا في عارض صامت ثانٍ.
            Section("المخزن الخارجي") {
                Text("عناوين مصادر محفوظة: \(external.records.count) (بلا نصوص صفحات). حذفها لا يغيّر كتبك ولا أي جواب ديني.")
                    .font(.caption)
                Button("احذف المخزن الخارجي وذاكرته المعزولة كلها", role: .destructive) {
                    external.clearExternal()
                    SheikhExternalMemory.shared.clear()
                }
            }
        }
        .navigationTitle("الويب للوقائع")
    }

    private func searchWeb() {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, !external.isSearching else { return }
        query = ""
        Task {
            let outcome = await model.searchExternal(text)
            // بحث Tavily الرسمي أولاً، ثم نافذة ظاهرة تفتح
            // مصادره العامة وتستخرجها؛ فشلها لا يلغي نتائجه.
            if !outcome.records.isEmpty {
                external.openResultsInBrowser(outcome.records, query: text)
            }
        }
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
                if let videoID = SheikhYouTube.videoID(from: record.urlString) {
                    Button("شغّل بالمشغل الرسمي") {
                        model.playingVideoID = videoID
                        model.playingVideoTitle = record.title
                    }
                }
                if let url = record.url {
                    Button("افتح واستخرج هنا") { external.openBrowser(url) }
                    Link("افتح المصدر", destination: url)
                }
            }
            .font(.caption)
        }
    }
}
