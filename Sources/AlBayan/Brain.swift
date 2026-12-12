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
        "نكاح": ["زواج", "متعه", "مهر"],
        "طلاق": ["خلع", "رجعه", "عده"],
        "ميراث": ["ارث", "فرائض", "وارث"],
        "حدود": ["جلد", "رجم", "قطع"],
        "قصاص": ["ديه", "قود"],
        "غيبه": ["اغتياب", "بهتان"],
        "نميمه": ["قتات"],
        "كذب": ["افتراء", "زور"],
        "سرقه": ["سارق", "اختلاس"],
        "زنا": ["فاحشه", "لواط"],
        "لحيه": ["اعفاء", "حلق"],
        "حجاب": ["نقاب", "جلباب", "تبرج", "خمار"],
        "غناء": ["معازف", "موسيقي", "مزمار"],
        "تدخين": ["دخان", "سيجاره", "تبغ"],
        "جهاد": ["قتال", "غزو", "شهيد"],
        "امامه": ["امام", "خليفه", "حاكم"],
        "طاعه": ["معصيه", "ولاه"],
        "ولاء": ["براء", "موالاه"],
        "حلف": ["يمين", "قسم"],
        "نذر": ["منذور"],
        "جن": ["شياطين", "ابليس"],
        "سحر": ["ساحر", "كاهن", "عراف"],
        "حسد": ["عين"],
        "ظلم": ["بغي", "عدوان"],
        "بر": ["والدين", "عقوق"],
        "جمعه": ["جماعه", "مسجد"],
        "اذان": ["اقامه", "مؤذن"],
        "قران": ["مصحف", "تلاوه", "حفظ"],
        "حديث": ["سنه", "روايه", "اسناد"],
    ]

    /// لهجة عراقية معلنة ← فصحى الكتب، بصيغة ما بعد التطبيع.
    /// الكلمة اللهجية وحدها لا توجد في الكتب، فبلا هذا التحويل يضيع
    /// السؤال أو يُبحث عن لفظ لا وجود له. التحويل يوسع مجموعة الصيغ
    /// فقط؛ لا يغير نص السؤال ولا الاقتباس.
    static let dialect: [String: [String]] = [
        "شنو": ["ما", "ماذا"], "ليش": ["لماذا", "سبب"],
        "شلون": ["كيف"], "وين": ["اين"], "منو": ["من"],
        "شكد": ["كم"], "هسه": ["الان"], "اكو": ["يوجد", "فيه"],
        "ماكو": ["لا يوجد", "معدوم"], "مو": ["ليس", "غير"],
        "احجي": ["تكلم", "قول"], "احكي": ["تكلم", "قول"],
        "كول": ["قل", "قال"], "سوي": ["افعل", "عمل"],
        "شوف": ["انظر", "راي"], "جيب": ["هات", "احضر"],
        "هوايه": ["كثير"], "كلش": ["كثير", "جدا"],
        "زين": ["حسن", "جيد"], "بعدين": ["بعد"],
        "كبل": ["قبل"], "هالشي": ["هذا"], "هاي": ["هذه"],
        "هذا": ["هذا"], "ذاك": ["ذلك"], "عندي": ["لي"],
        "اروح": ["اذهب"], "اجي": ["اتي", "اقدم"],
        "اكدر": ["استطيع", "اقدر"], "تكدر": ["تستطيع", "تقدر"],
        "يعني": ["معني", "قصد"], "بس": ["فقط", "لكن"],
        "هم": ["ايضا"], "لازم": ["يجب", "واجب"],
        "ممنوع": ["محرم", "نهي"], "مسموح": ["مباح", "جائز"],
        "حرام": ["محرم", "نهي"], "حلال": ["مباح", "جائز"],
        "يجوز": ["جائز", "مباح"], "يصير": ["يجوز", "جائز"],
        "ميصير": ["لا يجوز", "محرم"], "مايصير": ["لا يجوز", "محرم"],
        "فلوس": ["مال", "نقود"], "شغل": ["عمل", "وظيفه"],
        "بيت": ["منزل", "دار"], "مره": ["امراه", "زوجه"],
        "رجال": ["رجل"], "جهال": ["اطفال", "اولاد"],
        "دخان": ["تدخين", "تبغ"], "جكاره": ["سيجاره", "تدخين"],
        "اغاني": ["غناء", "معازف"], "موسيقى": ["غناء", "معازف"],
    ]

    /// حروف لهجية في كتابة المستخدم ← ما يقابلها في نصوص الكتب.
    static func dialectLetters(_ word: String) -> String {
        var value = word
        for (from, to) in [("چ", "ج"), ("گ", "ك"), ("پ", "ب"), ("ڤ", "ف")] {
            value = value.replacingOccurrences(of: from, with: to)
        }
        return value
    }

    /// مجموعة صيغ لكل كلمة سؤال: الأصل والجذع والمرادفات واللهجة.
    static func queryGroups(_ tokens: [String]) -> [[String]] {
        tokens.map { token in
            let plain = dialectLetters(token)
            var forms: Set<String> = [token, plain, stem(token), stem(plain)]
            for key in [token, plain, stem(token), stem(plain)] {
                if let mapped = dialect[key] { forms.formUnion(mapped) }
            }
            for (key, values) in synonyms
            where forms.contains(key) || values.contains(where: { forms.contains($0) }) {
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

/// طبقة قصد الحوار: تسبق الأوامر والكتب والويب، فالتحية تُردّ تحية
/// ولا تُبحث في الكتب عن كلمة «سلام». قواعد معلنة في الكود الخاص،
/// لا نموذج لغوي: حوارها الحر محدود بصراحة، لكنها ليست محرك بحث
/// يرمي مقاطع على كل كلام. التصنيف: حوار، متابعة لسياق، أو nil
/// فيتولى بعده أمر التطبيق أو سؤال الكتب أو واقعة الويب.
enum SheikhDialogue {
    enum Kind {
        case greeting, greetingWithQuestion(String), howAreYou, thanks
        case farewell, identity, capabilities, call, apology, praise
        case discuss(String?), opinion(String?), feelings(String)
        case confession(String), ack
        case followUpEvidence, followUpMore, followUpWhy, followUpMeaning
        case followUpAbout(String)
    }
    struct Result { let kind: Kind }

    static func words(_ normalized: String) -> [String] {
        normalized.components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
    }

    /// موضوع بعد «في/عن/بخصوص» من النص الأصلي كما كتبه المستخدم.
    static func topicAfter(_ markers: [String], normalized: String,
                           original: String) -> String? {
        let nWords = words(normalized)
        let oWords = original.components(
            separatedBy: CharacterSet.whitespacesAndNewlines.union(
                CharacterSet(charactersIn: "؟?،."))).filter { !$0.isEmpty }
        for (index, word) in nWords.enumerated() where markers.contains(word) {
            guard index + 1 < oWords.count else { return nil }
            var topicWords = Array(oWords[(index + 1)...])
            if let first = topicWords.first, first.hasPrefix("بال"),
               first.count > 4 {
                topicWords[0] = String(first.dropFirst())
            }
            let topic = topicWords.joined(separator: " ")
                .trimmingCharacters(in: .whitespaces)
            return topic.isEmpty ? nil : topic
        }
        return nil
    }

    static func classify(normalized value: String, original: String) -> Result? {
        let ws = words(value)
        let short = ws.count <= 7
        func has(_ phrases: [String]) -> Bool { phrases.contains { value.contains($0) } }

        // متابعات السياق أولاً: قصيرة وتعتمد على آخر موضوع.
        if short, has(["هات الدليل", "وين الدليل", "اعطني الدليل", "جيب الدليل",
                       "من وين جبت", "مصدرك"]) || value == "الدليل" {
            return Result(kind: .followUpEvidence)
        }
        if short, has(["شنو قصدك", "ماذا تقصد", "يعني شنو", "ما فهمت",
                       "مفهمت", "اشرح قصدك", "وضح قصدك"]) {
            return Result(kind: .followUpMeaning)
        }
        if short, has(["اشرح اكثر", "زدني", "تفصيل اكثر", "وضح اكثر",
                       "كمل كلامك"]) || value == "كمل" || value == "واصل" {
            return Result(kind: .followUpMore)
        }
        if short, ["ليش", "لماذا", "ليش هيك", "ليش هيج", "شنو السبب",
                   "ما السبب"].contains(value) || has(["ليش يعني"]) {
            return Result(kind: .followUpWhy)
        }
        if has(["وماذا عن", "ماذا عن", "وشنو عن", "وش عن", "طيب وشنو عن"]),
           let topic = topicAfter(["عن"], normalized: value, original: original) {
            return Result(kind: .followUpAbout(topic))
        }

        // اعتراف ديني صريح: الحكم من الكتب بجرأة، لا مواساة فارغة.
        if has(["ما اصلي", "لا اصلي", "تركت الصلاه", "ما يصلي"]) {
            return Result(kind: .confession("حكم تارك الصلاة"))
        }
        if has(["ما اصوم", "لا اصوم", "تركت الصيام"]) {
            return Result(kind: .confession("حكم ترك صيام رمضان"))
        }

        // تحية: وحدها تُردّ، ومعها سؤال تُردّ ثم يُعالج السؤال.
        let greeting = has(["السلام عليكم", "سلام عليكم", "مرحبا",
                            "اهلا وسهلا", "صباح الخير", "مساء الخير",
                            "حياك الله", "هلا والله"]) || value == "سلام"
            || value == "هلا"
        if greeting {
            let questionWords = ["حكم", "يجوز", "حلال", "حرام", "من هو",
                                 "ما هو", "كيف", "لماذا", "ليش", "شنو",
                                 "افتح", "ابحث", "ناقشني", "علمني"]
            if short || !has(questionWords) { return Result(kind: .greeting) }
            var rest = original
            for prefix in ["السلام عليكم ورحمة الله وبركاته", "السلام عليكم",
                           "سلام عليكم", "مرحبا", "أهلا وسهلا", "اهلا وسهلا",
                           "صباح الخير", "مساء الخير", "حياك الله"] {
                if let range = rest.range(of: prefix) {
                    rest.removeSubrange(range)
                    break
                }
            }
            let cleaned = rest.trimmingCharacters(
                in: CharacterSet.whitespacesAndNewlines.union(
                    CharacterSet(charactersIn: "،,.")))
            return cleaned.isEmpty ? Result(kind: .greeting)
                : Result(kind: .greetingWithQuestion(cleaned))
        }
        if short, has(["شلونك", "شخبارك", "كيف حالك", "كيفك", "اخبارك",
                       "عامل ايه", "شو اخبارك", "شلون صحتك"]) {
            return Result(kind: .howAreYou)
        }
        if short, has(["شكرا", "بارك الله فيك", "ممنون", "تسلم", "جزاك الله"]) {
            return Result(kind: .thanks)
        }
        if short, has(["مع السلامه", "الي اللقاء", "تصبح علي خير",
                       "في امان الله"]) || value == "باي" {
            return Result(kind: .farewell)
        }
        if short, has(["من انت", "شنو انت", "عرف بنفسك", "ما اسمك",
                       "اسمك شنو", "انت منو"]) {
            return Result(kind: .identity)
        }
        if short, has(["ماذا تستطيع", "شنو تكدر", "شو بتقدر", "ما قدراتك",
                       "شنو تسوي", "ماذا تفعل", "كيف تساعدني", "شنو تعرف تسوي"]) {
            return Result(kind: .capabilities)
        }
        if value == "يا شيخ" || value == "شيخ" { return Result(kind: .call) }
        if short, has(["اعتذر", "انا اسف", "سامحني"]) {
            return Result(kind: .apology)
        }
        if short, has(["احسنت", "رائع", "عظيم", "ممتاز"]) {
            return Result(kind: .praise)
        }
        if has(["شنو رايك", "ما رايك", "رايك في", "رايك عن", "شو رايك"]) {
            return Result(kind: .opinion(
                topicAfter(["في", "عن", "بخصوص", "رايك"], normalized: value,
                           original: original)))
        }
        if has(["ناقشني", "خلينا نتكلم", "خلينا نتناقش", "خلينا نحكي",
                "اريد اناقشك", "اناقشك", "اتكلم معك", "احكي معك",
                "نتكلم شوي", "نتناقش"]) {
            return Result(kind: .discuss(
                topicAfter(["في", "عن", "بخصوص", "ناقشني"], normalized: value,
                           original: original)))
        }
        if ws.count <= 9, has(["انا تعبان", "انا زعلان", "انا حزين",
                               "انا فرحان", "انا مبسوط", "انا ملان",
                               "انا ضايج", "انا مقهور", "انا خايف",
                               "انا قلقان", "احس بملل", "ضايج اليوم"]) {
            return Result(kind: .feelings(original))
        }
        if ws.count <= 2, ["اي", "ايه", "نعم", "تمام", "زين", "ماشي",
                           "اوكي", "لا", "صح", "اكيد", "طيب"].contains(value) {
            return Result(kind: .ack)
        }
        return nil
    }

    /// كلمات دينية توسع حارس الويب: وجودها يعني الكتب وحدها.
    static let religiousTerms = ["صلاه", "صيام", "زكاه", "حج", "وضوء",
        "توحيد", "عقيده", "شرك", "كفر", "ايمان", "سنه", "بدعه", "قران",
        "ايه", "صحابه", "دعاء", "قبر", "ربا", "خمر", "توبه", "نفاق",
        "الله", "النبي", "الرسول", "الاسلام", "مسلم", "دين", "شريعه",
        "فقه", "مذهب", "سلفي", "اشعري", "صوفي", "شيعي", "خوارج",
        "جهاد", "نكاح", "طلاق", "ميراث", "حدود", "قصاص", "اخره",
        "جنه", "نار", "قيامه", "ملائكه", "جن", "شيطان", "قدر",
        "لحيه", "حجاب", "نقاب", "غناء", "معازف", "تدخين", "زنا",
        "غيبه", "نميمه", "سرقه", "سحر", "حسد", "اذان", "جمعه",
        // صيغ عراقية لسؤال الحكم: «يصير أسمع أغاني؟» دين لا ويب.
        "يصير", "ميصير", "مايصير", "ممنوع", "مسموح", "اغاني",
        "جكاره", "دخان"]
    static func isReligious(_ normalized: String) -> Bool {
        if WebIntent.hasReligiousGuard(normalized) { return true }
        // مطابقة كلمة كاملة أو بـ«ال» حتى لا تلتقط «دين» في «مدينة».
        let ws = Set(words(normalized))
        return religiousTerms.contains { ws.contains($0) || ws.contains("ال" + $0) || ws.contains("بال" + $0) }
    }
}
