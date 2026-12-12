import Foundation

/// لقطة حالة التطبيق بمعرفات ثابتة لا تخمين.
struct AppSnapshot: Codable {
    let screenID: String
    let bookID: String?
    let passageID: String?
    let locator: String?
    let visibleElementIDs: [String]
    let lastResultIDs: [String]
    let conversation: [String]
}

struct ActionElement: Identifiable, Hashable {
    let id: String
    let label: String
}

/// فعل منظم واحد. الاقتباس لا يكتبه العقل؛ يختار معرفات من نتائج
/// البحث، والتطبيق يدرج النص من قاعدته بعد التحقق.
struct ProposedAction: Codable {
    let action: String
    let targetID: String?
    let query: String?
    let passageIDs: [String]?
    let explanation: String?
}

enum BrainValidator {
    static func isValid(_ proposal: ProposedAction, snapshot: AppSnapshot,
                        catalogIDs: Set<String>) -> Bool {
        let allowed: Set<String> = ["home", "library", "conversation", "openBook",
                                    "openPassage", "back", "search", "speak",
                                    "stop", "hideCurrentPassage", "lesson", "quiz", "none"]
        guard allowed.contains(proposal.action) else { return false }
        if proposal.action == "openBook" {
            guard let id = proposal.targetID, catalogIDs.contains(id) else { return false }
        }
        if proposal.action == "openPassage" || proposal.action == "speak" {
            guard let id = proposal.targetID,
                  snapshot.lastResultIDs.contains(id) || id == snapshot.passageID
            else { return false }
        }
        if proposal.action == "hideCurrentPassage", snapshot.passageID == nil { return false }
        if let ids = proposal.passageIDs {
            guard ids.allSatisfy({ snapshot.lastResultIDs.contains($0) }) else { return false }
        }
        return true
    }
}

/// عقل «البيان» الخاص، مكتوب في هذا الكود وحده: لا نموذج لغوي خارجي،
/// لا أوزان جاهزة، لا embeddings مدربة، لا معاملات ولا تدريب.
/// محلل عربي خفيف + مرادفات معلنة + مخطط بحث متعدد الصيغ + TF-IDF
/// داخل المكتبة + قواعد نية وحالة وتحقق معرفات. فهمه للغة الحرة
/// أضيق من نموذج لغوي بصراحة؛ قوته في الكتب والتحقق والتحكم.
enum PrivateBrain {
    enum Intent { case question, lesson, quiz }

    static func intent(_ normalized: String) -> Intent {
        if normalized.contains("اختبرني") || normalized.contains("اختبار") ||
            normalized.contains("اسالني") { return .quiz }
        if normalized.contains("درس") || normalized.contains("علمني") { return .lesson }
        return .question
    }

    /// جذع خفيف معلن: نزع سوابق ولواحق شائعة، لا ادعاء صرف كامل.
    static func stem(_ word: String) -> String {
        var value = word
        for prefix in ["وال", "بال", "كال", "فال", "لل", "ال"] where value.hasPrefix(prefix) && value.count > prefix.count + 2 {
            value = String(value.dropFirst(prefix.count)); break
        }
        if value.count > 3, let first = value.first, "وبلكف".contains(first) {
            // لا ننزع حرفاً واحداً إلا إن بقي جذع معقول؛ الصيغة الأصلية تبقى في المجموعة.
            value = String(value.dropFirst())
        }
        for suffix in ["هما", "كما", "ها", "هم", "هن", "كم", "نا", "ين", "ون", "ان", "ات", "ه", "ي"]
        where value.hasSuffix(suffix) && value.count > suffix.count + 2 {
            value = String(value.dropLast(suffix.count)); break
        }
        return value
    }

    /// مرادفات دينية معلنة في الكود، قابلة للمراجعة، لا معرفة خفية.
    static let synonyms: [String: [String]] = [
        "صلاه": ["صلوات", "يصلي", "مصلي", "فريضه"],
        "توحيد": ["موحد", "شرك", "عباده", "الوهيه"],
        "شرك": ["مشرك", "اصنام", "اوثان", "ند"],
        "ايمان": ["مؤمن", "تصديق", "يقين"],
        "كفر": ["كافر", "جحود", "رده"],
        "بدعه": ["مبتدع", "ابتداع", "محدثه"],
        "سنه": ["حديث", "اثر", "روايه"],
        "زكاه": ["صدقه", "نصاب"],
        "صوم": ["صيام", "رمضان"],
        "حج": ["مناسك", "عرفه", "احرام"],
        "وضوء": ["طهاره", "غسل", "تيمم"],
        "قدر": ["قضاء", "مشيئه", "جبر"],
        "صفات": ["اسماء", "استواء", "علو"],
        "صحابه": ["اصحاب", "خلفاء"],
        "دعاء": ["استغاثه", "توسل", "نداء"],
        "قبر": ["قبور", "زياره", "ميت"],
        "ربا": ["فائده", "بيع"],
        "خمر": ["مسكر", "شراب"],
        "توبه": ["استغفار", "ندم"],
        "نفاق": ["منافق"],
    ]

    /// مجموعة صيغ لكل كلمة سؤال: الأصل والجذع والمرادفات.
    static func queryGroups(_ tokens: [String]) -> [[String]] {
        tokens.map { token in
            var forms: Set<String> = [token, stem(token)]
            for (key, values) in synonyms where key == token || key == stem(token) || values.contains(token) {
                forms.insert(key); forms.formUnion(values)
            }
            return Array(forms.filter { $0.count > 1 })
        }
    }

    static func occurrences(of needle: String, in haystack: String) -> Int {
        guard !needle.isEmpty else { return 0 }
        var count = 0
        var range = haystack.startIndex..<haystack.endIndex
        while let found = haystack.range(of: needle, range: range) {
            count += 1
            if count >= 20 { break }
            range = found.upperBound..<haystack.endIndex
        }
        return count
    }

    /// قالب درس استخراجي صارم: النص من الكتاب، والأسئلة من القالب.
    static func lessonText(topic: String, passage: DisplayPassage) -> String {
        """
        درس استخراجي في «\(topic)» من كتبك فقط.
        أولاً اقرأ النص أدناه كما هو (\(passage.bookTitle) — \(passage.locator)).
        ثم أجب لنفسك: ما الحكم أو الخبر في النص؟ ما لفظ الدليل؟ وما الذي لم يقله النص فلا نزيده عليه؟
        قل «اختبرني في \(topic)» للاختبار، أو «درس آخر» بموضوع جديد.
        """
    }

    static func quizText(topic: String, passage: DisplayPassage) -> String {
        """
        اختبار استخراجي في «\(topic)». النص أدناه هو المرجع الوحيد (\(passage.bookTitle) — \(passage.locator)).
        1. ما أهم جملة في النص؟ انسخها من ذاكرتك بعد قراءتها.
        2. من القائل أو الراوي إن ذُكر؟
        3. ما الحكم الذي يثبته النص، وما الذي لا يثبته؟
        أجب في المحادثة، ولن أصحح من خارج كتبك.
        """
    }
}
