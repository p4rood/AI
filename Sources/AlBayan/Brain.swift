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

/// عقل «البيان» الخاص، مكتوب في هذا الكود وحده: لا نموذج لغوي
/// خارجي ولا أوزان جاهزة من غيرنا. محلل عربي خفيف + مرادفات
/// معلنة + مخطط بحث متعدد الصيغ + TF-IDF داخل المكتبة + قواعد
/// نية وحالة وتحقق معرفات، وفوقها نواة عصبية خاصة مدرّبة
/// (Neural.swift، 1,213,377 معاملاً) للقصد والموضوع والتوجيه
/// وإعادة ترتيب الأدلة فقط، لا لتوليد آية أو حديث أو حكم.
/// فهمه للغة الحرة أضيق من نموذج لغوي ضخم بصراحة؛ قوته في
/// الكتب والتحقق والتحكم.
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
                if let fixed = SheikhMind.typoFixes[key] {
                    forms.insert(fixed)
                }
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
        درس استخراجي في «\(topic)» من القرآن وكتبك فقط.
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
        let greeting = has(["السلام عليكم", "سلام عليكم", "سلامات",
                            "مرحبا", "اهلا وسهلا", "صباح الخير",
                            "مساء الخير", "صبحك الله", "مساك الله",
                            "حياك الله", "حي الله", "هلا والله",
                            "يا هلا", "نورت"]) || value == "سلام"
            || value == "هلا"
        if greeting {
            let questionWords = ["حكم", "يجوز", "حلال", "حرام", "من هو",
                                 "من هي", "منو", "تعرف", "ما هو", "كيف",
                                 "لماذا", "ليش", "شنو", "وين", "متى", "كم",
                                 "افتح", "ابحث", "ناقشني", "علمني"]
            // تحية معها سؤال ولو قصيرة: تُرد التحية ثم يُعالج
            // السؤال، فلا يبتلع «السلام عليكم من هو فلان» سؤاله.
            if !has(questionWords) { return Result(kind: .greeting) }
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
        if ws.count <= 9, has(["مبسوط هوايه", "تعبان اليوم",
                               "ضايج هوايه", "انا تعبان", "انا زعلان", "انا حزين",
                               "انا فرحان", "انا مبسوط", "انا ملان",
                               "انا ضايج", "انا مقهور", "انا خايف",
                               "انا قلقان", "احس بملل", "ضايج اليوم",
                               "انا متضايق", "متضايق", "انا مخنوق",
                               "تعبان نفسيا", "ما مرتاح"]) {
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

// MARK: - عقل متعدد الأدوار (ترقية 23:14)
//
// ذاكرة محادثة دائمة على الجهاز + تحليل قصد أعمق + تخطيط بحث +
// ترتيب أدلة وتحقق ذاتي + حوار عام متنوع + اختبار تكيفي.
// قواعد معلنة في الكود الخاص فوق النواة العصبية الخاصة،
// لا شرح ديني من خارج نصوص الكتب. فهمه الحر أضيق من نموذج
// لغوي بصراحة، لكنه لا يرمي مقطعاً عشوائياً على كل كلام.

/// ذاكرة المحادثة: موضوع وكيانات وآخر سؤال وجواب ومصادر
/// وتصحيحات المستخدم وتفضيلاته الصريحة ومستوى الاختبار.
/// تُحفظ على الجهاز وحده بسقوف صريحة، ولا تدخل مكتبة الدين.
struct SheikhMemory: Codable {
    var turns: [String] = []
    var topic: String?
    var entities: [String] = []
    var lastQuestion: String?
    var lastAnswer: String?
    var lastSources: [String] = []
    var corrections: [String] = []
    var preferences: [String] = []
    /// حقائق صريحة قال «تذكر أن…»؛ اختيارية حتى لا تنكسر ذاكرة
    /// محفوظة من نسخة أقدم عند فك ترميزها.
    var facts: [String]? = nil
    var quizLevel = 1
    var quizScore = 0
    var quizAsked = 0
    var discussionTurn = 0

    mutating func recordUser(_ text: String) {
        turns.append("المستخدم: " + String(text.prefix(300)))
        if turns.count > 40 { turns.removeFirst(turns.count - 40) }
        lastQuestion = text
        let found = SheikhMind.entities(from: text)
        for entity in found where !entities.contains(entity) {
            entities.append(entity)
        }
        if entities.count > 24 { entities.removeFirst(entities.count - 24) }
    }
    mutating func recordAssistant(_ text: String) {
        // الحارس قبل الحفظ أيضاً، فلا يعود لفظ معادٍ من الذاكرة.
        let text = SheikhGuard.sanitizeGenerated(text)
        turns.append("شيخ: " + String(text.prefix(300)))
        if turns.count > 40 { turns.removeFirst(turns.count - 40) }
        lastAnswer = String(text.prefix(600))
    }
    mutating func remember(topic newTopic: String, sources: [String]) {
        topic = newTopic
        if !sources.isEmpty { lastSources = Array(sources.prefix(10)) }
    }
    var prefersShort: Bool {
        preferences.contains { $0.contains("مختصر") || $0.contains("قصير") }
    }
    var prefersLong: Bool {
        preferences.contains { $0.contains("مفصل") || $0.contains("طويل") }
    }
}

enum SheikhMind {

    // MARK: تصحيح إملائي قريب معلن

    static let typoFixes: [String: String] = [
        "صلات": "صلاه", "الصلات": "الصلاه", "زكات": "زكاه",
        "توحيذ": "توحيد", "حديثث": "حديث", "قرانن": "قران",
        "حلاال": "حلال", "حرامم": "حرام", "يجوزز": "يجوز",
        "اغانيي": "اغاني", "موسيقا": "موسيقي", "لحيت": "لحيه",
        "حجااب": "حجاب", "رباا": "ربا", "شركك": "شرك",
        "بدعت": "بدعه", "سنت": "سنه", "وضوءء": "وضوء",
        "شلونج": "شلونك", "ناقشنيي": "ناقشني", "الدلييل": "الدليل",
    ]

    static var vocabulary: Set<String> {
        var words = Set(SheikhDialogue.religiousTerms)
        words.formUnion(PrivateBrain.synonyms.keys)
        words.formUnion(PrivateBrain.dialect.keys)
        words.formUnion(["حلال", "حرام", "يجوز", "حكم", "دليل", "ناقشني",
                         "شلونك", "السلام", "عليكم", "الصلاه", "الزكاه",
                         "التوحيد", "الحديث", "القران", "اللحيه", "الحجاب",
                         "الغناء", "الاغاني", "الربا", "الشرك", "البدعه",
                         "السنه", "الوضوء", "الصيام", "رمضان", "الطلاق",
                         "النكاح", "الميراث", "الغيبه", "النميمه"])
        return words
    }

    /// مسافة تحرير محدودة: 0 أو 1 أو أكثر (نرجع 2 سقفاً).
    static func editDistanceAtMostOne(_ a: String, _ b: String) -> Bool {
        let x = Array(a), y = Array(b)
        if abs(x.count - y.count) > 1 { return false }
        var i = 0, j = 0, edits = 0
        while i < x.count && j < y.count {
            if x[i] == y[j] { i += 1; j += 1; continue }
            edits += 1
            if edits > 1 { return false }
            if x.count == y.count { i += 1; j += 1 }
            else if x.count > y.count { i += 1 }
            else { j += 1 }
        }
        if i < x.count || j < y.count { edits += 1 }
        return edits <= 1
    }

    /// يصحح كلمة قريبة واحدة إن كان التصحيح وحيداً لا لبس فيه،
    /// ويعلن ما صححه؛ الأسماء والكلمات القصيرة لا تُمَس.
    static func corrected(_ normalized: String) -> (text: String, fixes: [String]) {
        let vocab = vocabulary
        var fixes: [String] = []
        let out = SheikhDialogue.words(normalized).map { word -> String in
            if let fixed = typoFixes[word] {
                fixes.append("\(word)←\(fixed)"); return fixed
            }
            guard word.count >= 5, !vocab.contains(word) else { return word }
            let near = vocab.filter {
                abs($0.count - word.count) <= 1
                    && editDistanceAtMostOne(word, $0)
            }
            if near.count == 1, let fixed = near.first {
                fixes.append("\(word)←\(fixed)"); return fixed
            }
            return word
        }
        return (out.joined(separator: " "), fixes)
    }

    // MARK: كيانات وموضوع

    static let entityStop: Set<String> = [
        "شنو", "ليش", "شلون", "كيف", "ماذا", "ما", "هل", "من", "هو",
        "هي", "في", "عن", "علي", "الي", "حكم", "يجوز", "حلال", "حرام",
        "ناقشني", "هات", "الدليل", "اشرح", "اكثر", "يعني", "اريد",
        "ابحث", "قل", "يا", "شيخ", "السلام", "عليكم", "واذا", "اذا",
        "بس", "لا", "مو", "هذا", "هذه", "ذلك", "الفرق", "بين",
    ]

    static func entities(from text: String) -> [String] {
        var seen: [String] = []
        for word in SheikhDialogue.words(LibraryStore.normalized(text))
        where word.count > 2 && !entityStop.contains(word) {
            if !seen.contains(word) { seen.append(word) }
            if seen.count >= 6 { break }
        }
        return seen
    }

    // MARK: تصحيح قصد وتفضيل صريح

    /// «لا أقصد هذا، أقصد كذا» / «مو قصدي كذا، قصدي كذا»:
    /// يرجع المقصود فعلاً ليُعالج، ويسجل التصحيح في الذاكرة.
    static func correctionIntent(normalized: String,
                                 original: String) -> String?? {
        let markers = ["لا اقصد", "مو قصدي", "ما اقصد", "ليس قصدي",
                       "غلط قصدي", "اقصد", "قصدي"]
        guard markers.contains(where: { normalized.contains($0) }) else {
            return nil
        }
        // المقصود بعد آخر «قصدي/أقصد» في النص الأصلي.
        let words = original.components(
            separatedBy: CharacterSet.whitespacesAndNewlines.union(
                CharacterSet(charactersIn: "،,."))).filter { !$0.isEmpty }
        var intended: [String] = []
        for (index, word) in words.enumerated() {
            let plain = LibraryStore.normalized(word)
            if plain == "قصدي" || plain == "اقصد" {
                intended = Array(words.dropFirst(index + 1))
            }
        }
        let joined = intended.joined(separator: " ")
            .trimmingCharacters(in: .whitespaces)
        if joined.isEmpty || ["هذا", "هذه", "ذلك"].contains(
            LibraryStore.normalized(joined)) {
            return .some(nil) // تصحيح بلا مقصود: اسأل ولا تخمن
        }
        return .some(joined)
    }

    static func preferenceIntent(normalized: String) -> String? {
        let rules: [(String, String)] = [
            ("جواب قصير", "جواب مختصر قصير"),
            ("جواب مختصر", "جواب مختصر قصير"),
            ("اختصر", "جواب مختصر قصير"),
            ("جواب طويل", "جواب مفصل طويل"),
            ("فصل اكثر", "جواب مفصل طويل"),
            ("باللهجه", "الكلام باللهجة العراقية"),
            ("بالفصحي", "الكلام بالفصحى"),
            ("اذكر المصدر دائما", "ذكر المصدر دائماً"),
            ("دائما اذكر المصدر", "ذكر المصدر دائماً"),
        ]
        for (needle, value) in rules where normalized.contains(needle) {
            return value
        }
        return nil
    }

    // MARK: تفكيك مركّب ومقارنة وشرط ونفي

    /// سؤال مركّب → أجزاء مستقلة تُعالج واحداً واحداً بخطة معلنة.
    static func splitCompound(original: String) -> [String] {
        var pieces: [String] = []
        var current = ""
        for character in original {
            if "؟?؛;".contains(character) {
                pieces.append(current); current = ""
            } else {
                current.append(character)
            }
        }
        pieces.append(current)
        var parts: [String] = []
        let joiners = [" وشنو ", " وما ", " وكيف ", " وليش ", " وهل ",
                       " ومتى ", " ووين ", " ومن هو ", " وشنو حكم ",
                       " ثم ", " وبعدين "]
        for piece in pieces {
            var rest = piece
            var split = true
            while split {
                split = false
                for joiner in joiners {
                    if let range = rest.range(of: joiner) {
                        let head = String(rest[..<range.lowerBound])
                        let tail = String(rest[range.upperBound...])
                        if head.split(separator: " ").count >= 2,
                           tail.split(separator: " ").count >= 2 {
                            parts.append(head)
                            rest = (joiner == " ثم " || joiner == " وبعدين " ? "" : String(joiner.dropFirst(2))) + tail
                            split = true
                            break
                        }
                    }
                }
            }
            parts.append(rest)
        }
        let cleaned = parts.map { part -> String in
            var value = part.trimmingCharacters(
                in: .whitespacesAndNewlines)
            if value.hasPrefix("و") {
                let rest = String(value.dropFirst())
                if ["شنو", "ما ", "كيف", "ليش", "هل "]
                    .contains(where: { rest.hasPrefix($0) }) {
                    value = rest
                }
            }
            return value
        }.filter { $0.split(separator: " ").count >= 2 }
        return (2...4).contains(cleaned.count) ? cleaned : []
    }

    /// «شنو الفرق بين X وY» → طرفا المقارنة كما كتبهما المستخدم.
    static func comparison(normalized: String,
                           original: String) -> (String, String)? {
        guard normalized.contains("الفرق بين")
            || normalized.contains("قارن بين")
            || normalized.contains("مقارنه بين") else { return nil }
        guard let range = original.range(of: "بين") else { return nil }
        let rest = String(original[range.upperBound...])
            .trimmingCharacters(in: CharacterSet.whitespaces.union(
                CharacterSet(charactersIn: "؟?")))
        let sides: [String]
        if rest.contains(" وبين ") {
            sides = rest.components(separatedBy: " وبين ")
        } else if let last = rest.range(of: " و", options: .backwards) {
            sides = [String(rest[..<last.lowerBound]),
                     String(rest[last.upperBound...])]
        } else {
            return nil
        }
        let cleaned = sides.map {
            $0.trimmingCharacters(in: .whitespaces)
        }.filter { !$0.isEmpty }
        return cleaned.count == 2 ? (cleaned[0], cleaned[1]) : nil
    }

    static func isConditional(_ normalized: String) -> Bool {
        let words = SheikhDialogue.words(normalized)
        return words.contains("اذا") || words.contains("واذا")
            || normalized.contains("لو كان") || normalized.contains("ان كان")
    }

    static func hasNegation(_ normalized: String) -> Bool {
        let words = Set(SheikhDialogue.words(normalized))
        return !words.intersection(
            ["لا", "ما", "مو", "ليس", "لم", "لن", "ميصير", "ماكو"]).isEmpty
    }

    /// استثناء أو تضييق: «بس إذا…»، «لكن»، «إلا»، «غير أن».
    static func hasException(_ normalized: String) -> Bool {
        let words = Set(SheikhDialogue.words(normalized))
        return !words.intersection(["بس", "لكن", "الا", "عدا"]).isEmpty
            || normalized.contains("غير ان")
            || normalized.contains("الا اذا")
    }

    // MARK: ذاكرة تُستعمل: تذكّر صريح واسترجاع ونسيان بأمره

    /// «تذكر أني…» / «احفظ أن…» / «سجل أن…»: حقيقة صريحة تُحفظ
    /// كما قالها، لا استنتاج مني عن حياته.
    static func rememberFact(normalized: String,
                             original: String) -> String? {
        let markers = ["تذكر ان", "تذكر اني", "احفظ ان", "سجل ان",
                       "خلي ببالك ان", "تذكر هذا"]
        guard markers.contains(where: { normalized.contains($0) })
        else { return nil }
        let words = original.components(
            separatedBy: CharacterSet.whitespacesAndNewlines)
            .filter { !$0.isEmpty }
        var fact: [String] = []
        for (index, word) in words.enumerated() {
            let plain = LibraryStore.normalized(word)
            if ["ان", "اني", "هذا"].contains(plain),
               index > 0,
               ["تذكر", "احفظ", "سجل", "ببالك"].contains(
                   LibraryStore.normalized(words[index - 1])) {
                fact = Array(words.dropFirst(index + 1))
            }
        }
        let joined = fact.joined(separator: " ")
            .trimmingCharacters(in: .whitespaces)
        return joined.split(separator: " ").count >= 2 ? joined : nil
    }

    /// نسيان صريح بأمره وحده: تفضيلاته أو ذاكرة المحادثة كلها.
    static func forgetIntent(normalized: String) -> String? {
        if normalized.contains("انس تفضيلاتي")
            || normalized.contains("امسح تفضيلاتي") {
            return "preferences"
        }
        if normalized.contains("امسح ذاكرتك")
            || normalized.contains("انس كل شي")
            || normalized.contains("انس محادثتنا") {
            return "all"
        }
        return nil
    }

    /// استرجاع الذاكرة عند سؤاله عنها: موضوعنا، ما قاله،
    /// تفضيلاته وحقائقه ومصادره وتلخيص محادثتنا — من السجل
    /// المحفوظ وحده، بلا بحث كتب أو ويب وبلا اختراع.
    static func recallReply(normalized: String,
                            memory: SheikhMemory) -> String? {
        let asks = ["شنو موضوعنا", "ما موضوعنا", "عن شنو كنا نتكلم",
                    "شنو قلت لك", "ماذا قلت لك", "شنو تفضيلاتي",
                    "ما تفضيلاتي", "شنو تتذكر عني", "ماذا تتذكر",
                    "لخص محادثتنا", "لخص كلامنا", "لخص حوارنا",
                    "شنو اخر سؤال", "ما اخر سؤال", "شنو مصادرك",
                    "من وين جبت", "شنو سجلت عني"]
        guard asks.contains(where: { normalized.contains($0) })
        else { return nil }
        // آخر كلامه قبل سؤال الاسترجاع نفسه (سُجل قبل التوجيه).
        let userTurns = memory.turns.filter { $0.hasPrefix("المستخدم: ") }
        let previous = userTurns.dropLast().last.map {
            String($0.dropFirst("المستخدم: ".count))
        }
        var lines = ["من ذاكرتي على جهازك يا شيخ، لا من كتب ولا ويب:"]
        lines.append("• موضوعنا الأخير: \(memory.topic ?? "لا موضوع مسجل بعد").")
        if let previous {
            lines.append("• آخر ما قلته قبل هذا: «\(previous)».")
        }
        if !memory.entities.isEmpty {
            lines.append("• كلمات مفتاحية من كلامك: \(memory.entities.suffix(8).joined(separator: "، ")).")
        }
        lines.append("• تفضيلاتك المحفوظة: \(memory.preferences.isEmpty ? "لا شيء" : memory.preferences.joined(separator: "؛ ")).")
        if let facts = memory.facts, !facts.isEmpty {
            lines.append("• حقائق طلبت أن أتذكرها: \(facts.joined(separator: "؛ ")).")
        }
        if !memory.corrections.isEmpty {
            lines.append("• آخر تصحيح منك: \(memory.corrections.last ?? "").")
        }
        if !memory.lastSources.isEmpty {
            lines.append("• آخر مصادر عرضتها: \(memory.lastSources.prefix(4).joined(separator: "؛ ")).")
        }
        lines.append("• مستوى اختبارك \(memory.quizLevel)، أجبت \(memory.quizScore) من \(memory.quizAsked). قل «تذكر أن…» لأحفظ حقيقة، أو «امسح ذاكرتك» لأنسى بأمرك.")
        return lines.joined(separator: "\n")
    }

    // MARK: ضمائر ومتابعات وغموض

    static let pronouns: Set<String> = [
        "هو", "هي", "هذا", "هذه", "ذلك", "فيه", "فيها", "عنه", "عنها",
        "منه", "منها", "له", "لها", "عليه", "عليها", "به", "بها", "هالشي",
        "حكمه", "دليله", "معناه", "سببه", "حكمها", "دليلها",
    ]

    /// متابعة بضمير تُربط بآخر موضوع وكياناته بدل بحث أعمى.
    static func resolvedFollowUp(normalized: String, original: String,
                                 memory: SheikhMemory) -> String? {
        let words = SheikhDialogue.words(normalized)
        guard words.count <= 9,
              !Set(words).intersection(pronouns).isEmpty,
              let topic = memory.topic, !topic.isEmpty else { return nil }
        return topic + " " + original
    }

    /// غموض حقيقي: ضمير بلا مرجع، أو كلام لا موضوع له ولا سياق.
    static func ambiguity(normalized: String,
                          memory: SheikhMemory) -> String? {
        let words = SheikhDialogue.words(normalized)
        if !Set(words).intersection(pronouns).isEmpty,
           memory.topic == nil, words.count <= 6 {
            return "تقصد منو أو شنو يا شيخ؟ ما عندنا موضوع سابق أرجع له. سمِّ الشيء باسمه وأجاوبك من مصدره."
        }
        return nil
    }

    // MARK: ترتيب أدلة الكتب وإزالة تكرار وتجميع وثقة

    struct RankedEvidence {
        let passage: DisplayPassage
        let coverage: Double
        let matched: [String]
        /// درجة إعادة الترتيب العصبية: تغطية + تشابه تضمين.
        var neuralScore: Double = 0
        var confidence: String {
            coverage >= 0.8 ? "عالية" : coverage >= 0.5 ? "متوسطة" : "ضعيفة"
        }
    }

    @MainActor
    static func rank(_ passages: [DisplayPassage], query: String,
                     cap: Int) -> (ranked: [RankedEvidence], omitted: Int) {
        let tokens = LibraryStore.tokens(query)
        let groups = PrivateBrain.queryGroups(tokens)
        let neural = SheikhNeural.shared
        let queryEmbedding = neural.embedding(of: query)
        var scored: [RankedEvidence] = []
        for passage in passages {
            // تجريد بحثي ينزع حركات القرآن أيضاً، فتطابق الآية
            // كلمات السؤال؛ المعروض حرفي لا يمس.
            let haystack = QuranText.searchNormalized(
                passage.heading + " " + passage.text)
            var matched: [String] = []
            for (index, group) in groups.enumerated()
            where group.contains(where: { haystack.contains($0) }) {
                matched.append(tokens[index])
            }
            let coverage = groups.isEmpty ? 0
                : Double(matched.count) / Double(groups.count)
            let passageEmbedding = neural.embedding(
                of: passage.heading + " "
                    + String(passage.text.prefix(700)))
            let neuralScore = neural.rerankScore(
                coverage: coverage,
                cosine: SheikhNeural.cosine(queryEmbedding,
                                            passageEmbedding),
                isQuran: passage.bookID == "quran-tanzil",
                lengthNorm: Double(min(passage.text.count, 700)) / 700)
            scored.append(RankedEvidence(passage: passage,
                                         coverage: coverage,
                                         matched: matched,
                                         neuralScore: neuralScore))
        }
        scored.sort {
            // القرآن مصدر الدين الأول: آياته تتقدم الكتب، وبينها
            // وبين الكتب ترتيب التغطية نفسه.
            let firstQuran = $0.passage.bookID == "quran-tanzil"
            let secondQuran = $1.passage.bookID == "quran-tanzil"
            if firstQuran != secondQuran { return firstQuran }
            if $0.neuralScore != $1.neuralScore {
                return $0.neuralScore > $1.neuralScore
            }
            if $0.coverage != $1.coverage { return $0.coverage > $1.coverage }
            return $0.matched.count > $1.matched.count
        }
        // إزالة التكرار: معرف واحد، أو بداية نص واحدة، أو تشابه
        // مجموعات كلمات فوق 0.82 فهو المقطع نفسه تقريباً.
        var unique: [RankedEvidence] = []
        var seenIDs: Set<String> = []
        var seenPrefixes: Set<String> = []
        var tokenSets: [Set<String>] = []
        for item in scored {
            let normalizedText = QuranText.searchNormalized(item.passage.text)
            let prefix = String(normalizedText.prefix(140))
            let set = Set(SheikhDialogue.words(normalizedText)
                .filter { $0.count > 2 })
            let duplicate = seenIDs.contains(item.passage.id)
                || seenPrefixes.contains(prefix)
                || tokenSets.contains { other in
                    let union = set.union(other).count
                    return union > 0
                        && Double(set.intersection(other).count)
                            / Double(union) > 0.82
                }
            if duplicate { continue }
            seenIDs.insert(item.passage.id)
            seenPrefixes.insert(prefix)
            tokenSets.append(set)
            unique.append(item)
        }
        // تنويع الكتب: جولة من كل كتاب قبل الثاني من الكتاب نفسه،
        // فلا يحتكر كتاب واحد الجواب إن وُجدت أدلة في غيره.
        var byBook: [String: [RankedEvidence]] = [:]
        var bookOrder: [String] = []
        for item in unique {
            if byBook[item.passage.bookTitle] == nil {
                bookOrder.append(item.passage.bookTitle)
            }
            byBook[item.passage.bookTitle, default: []].append(item)
        }
        var diversified: [RankedEvidence] = []
        var round = 0
        while diversified.count < unique.count {
            var added = false
            for book in bookOrder {
                let items = byBook[book] ?? []
                if round < items.count {
                    diversified.append(items[round]); added = true
                }
            }
            if !added { break }
            round += 1
        }
        let kept = Array(diversified.prefix(max(1, cap)))
        return (kept, max(0, unique.count - kept.count))
    }

    /// فحص ذاتي قبل الجواب: اقتباس معتمد وحده، بمعرف ونص وموضع،
    /// بلا تكرار؛ ما فشل يُحذف ولا يُعرض.
    static func selfCheck(_ ranked: [RankedEvidence]) -> [RankedEvidence] {
        var seen: Set<String> = []
        return ranked.filter { item in
            let passage = item.passage
            guard passage.category == .trusted,
                  !passage.id.isEmpty, !passage.text.isEmpty,
                  !passage.locator.isEmpty,
                  !seen.contains(passage.id) else { return false }
            seen.insert(passage.id)
            return true
        }
    }

    /// ملخص تجميعي أمين: ما تثبته النصوص هو لفظها المرفق حرفياً،
    /// والملخص يصف التغطية والمرجع والثقة فقط، لا حكماً مخترعاً.
    static func evidenceSummary(_ ranked: [RankedEvidence],
                                omitted: Int,
                                conditional: Bool,
                                negated: Bool = false,
                                exception: Bool = false) -> String {
        guard let top = ranked.first else {
            return "يا شيخ، لم أجده في مكتبتك. لن أخترع جواباً من خارجها."
        }
        var lines: [String] = []
        if conditional {
            lines.append("سؤالك شرطي يا شيخ، فانتبه لشرطك وطبّقه على لفظ النص كما هو؛ أنا لا أزيد حكماً على النص.")
        }
        if negated {
            lines.append("في سؤالك نفي يا شيخ، فلا تقرأ النص بمعكوسه: ما يثبته لفظه وحده، وإن أردت عكسه اسأل عنه صراحة فأبحث عن لفظه.")
        }
        if exception {
            lines.append("واستثنيت أو ضيّقت بـ«بس/لكن/إلا»، فانتبه: النص العام لا يلغي استثناءك ولا يثبته؛ الحكم في حالك المستثناة يحتاج نصاً يذكرها بلفظها، فإن لم تجده في المرفق قل لي فأبحث بكلمات الاستثناء نفسها.")
        }
        lines.append("يا شيخ، رتبت الأدلة من القرآن أولاً ثم كتبك وأزلت المكرر، وثقة أقوى مقطع \(top.confidence) (غطى \(top.matched.count) من كلمات سؤالك: \(top.matched.joined(separator: "، "))). ما يثبته كل مقطع هو نصه الحرفي المرفق بمرجعه، بلا شرح ديني من عندي وبلا فتوى:")
        var counts: [String: Int] = [:]
        var order: [String] = []
        for item in ranked {
            if counts[item.passage.bookTitle] == nil {
                order.append(item.passage.bookTitle)
            }
            counts[item.passage.bookTitle, default: 0] += 1
        }
        for book in order {
            let items = ranked.filter { $0.passage.bookTitle == book }
            let locators = items.map { $0.passage.locator }
                .joined(separator: "؛ ")
            lines.append("• \(book): \(counts[book] ?? 0) مقطعاً (\(locators))، ثقة \(items.first?.confidence ?? "ضعيفة").")
        }
        if omitted > 0 {
            lines.append("وحذفت \(omitted) مقطعاً مكرراً أو أضعف صلة. قل «اشرح أكثر» لعرض التالي، أو «درس» أعلّمك من أقواها، أو «اختبرني» أختبرك.")
        } else {
            lines.append("قل «هات الدليل» إن أردت إعادة أقواها، أو «درس» أو «اختبرني» في الموضوع نفسه.")
        }
        lines.append("النصوص الموسومة مؤقتة غير مدققة وليست الطبعات المطبوعة المرشحة.")
        return lines.joined(separator: "\n")
    }

    // MARK: حوار عام متنوع

    /// نقاش عام: يعكس كلام المستخدم ويسأل أسئلة ذات معنى بحسب
    /// نوع الموضوع (خطة/قرار/شعور/فكرة)، ويتنوع مع الأدوار.
    /// الوقائع تُطلب من الويب بمصادر، والدين من الكتب، بلا اختراع.
    static func discussionReply(topic: String, userText: String,
                                memory: SheikhMemory) -> String {
        let value = LibraryStore.normalized(userText + " " + topic)
        let turn = memory.discussionTurn
        let prior = memory.topic.map {
            $0 == topic ? "" : " وموضوعنا قبل كان «\($0)»؛ إن له صلة بهذا قل لي."
        } ?? ""
        if ["خطه", "مشروع", "ابدا", "دراسه", "شغل", "هدف", "اريد اسوي",
            "شلون ابدي"].contains(where: { value.contains($0) }) {
            let variants = [
                "تمام يا شيخ، نخطط في «\(topic)» خطوة خطوة.\(prior) شنو النتيجة اللي تريد توصلها بالضبط، وشنو عندك الآن من وقت وإمكانات؟ وشنو أول عقبة تتوقعها؟ جاوبني وأرتب لك الخطوات بأولوياتها.",
                "نكمل خطتك يا شيخ. شنو الخطوة الأصغر اللي تكدر تسويها اليوم في «\(topic)» بلا ما تنتظر الظروف الكاملة؟ وشنو اللي إذا صار تعرف أنك تقدمت فعلاً؟",
                "خلينا نراجع «\(topic)» بصراحة: شنو سويت لحد الآن، وشنو توقف، وليش؟ من جوابك نحدد الخطوة الجاية وموعدها.",
            ]
            return variants[turn % variants.count]
        }
        if ["محتار", "اختار", "قرار", "لو اسوي", "ايهما", "افضل"]
            .contains(where: { value.contains($0) }) {
            let variants = [
                "قرارك في «\(topic)» ما أخذه عنك يا شيخ، لكن نوزنه سوا: شنو الخيارات قدامك بالضبط، وشنو مكسب وخسارة كل واحد، وشنو الشيء اللي ما تتنازل عنه؟ وإذا احتجنا واقعة بحثت وقرأت المصادر.",
                "شنو اللي يميل بيك لجهة في «\(topic)» وشنو اللي يخوفك منها؟ قل الاثنين بصراحة ونفكك القرار جزءاً جزءاً.",
            ]
            return variants[turn % variants.count]
        }
        if ["تعبان", "زعلان", "حزين", "فرحان", "مبسوط", "ضايج", "خايف",
            "قلقان", "ملان", "مقهور"].contains(where: { value.contains($0) }) {
            let variants = [
                "سمعتك يا شيخ، وكلامك عن «\(topic)» ما أمر عليه مروراً. شنو صار بالضبط، ومن متى، وشنو أكثر شيء مثقل عليك هسه؟ احجي وأنا أسمعك، وإذا تريد كلام كتبك في حالك قل «هات الدليل».",
                "أنا وياك يا شيخ. شنو اللي تحتاجه هسه أكثر: أحد يسمعك، لو نفكر بحل عملي، لو دليل من كتبك يثبتك؟ اختر وأمشي وياك.",
            ]
            return variants[turn % variants.count]
        }
        let variants = [
            "نتناقش في «\(topic)» يا شيخ.\(prior) شنو موقفك أنت أولاً وشنو أقوى سبب عندك؟ وبعدها أسألك عن أضعف نقطة في موقفك حتى نختبره، لا حتى أجاملك.",
            "نكمل في «\(topic)»: شنو المثال الواقعي اللي ببالك؟ المثال يكشف الفكرة أكثر من الكلام العام. وإذا دخلنا في حكم ديني فالدليل من القرآن وكتبك، وإذا واقعة فمن الويب بمصادر.",
            "طيب يا شيخ، شنو الذي لو ثبت غيّر رأيك في «\(topic)»؟ وشنو الذي لا يتغير عندك مهما صار؟ من هنا نعرف أصل الخلاف أو الاتفاق.",
            "خلينا نفكك «\(topic)» لأجزاء: شنو تعريفك له، وشنو دليلك، وشنو نتيجته العملية عليك؟ ابدأ بالتعريف.",
        ]
        return variants[turn % variants.count]
    }

    // MARK: درس واختبار تكيفي من النص وحده

    static func keywords(from text: String, limit: Int = 10) -> [String] {
        var frequency: [String: Int] = [:]
        for word in SheikhDialogue.words(LibraryStore.normalized(text))
        where word.count > 3 && !entityStop.contains(word) {
            frequency[word, default: 0] += 1
        }
        return Array(frequency.sorted {
            if $0.value != $1.value { return $0.value > $1.value }
            return $0.key < $1.key
        }.prefix(limit).map { $0.key })
    }

    static func evaluateQuiz(answer: String,
                             keywords: [String]) -> (matched: [String], ratio: Double) {
        let value = LibraryStore.normalized(answer)
        let matched = keywords.filter { value.contains($0) }
        let ratio = keywords.isEmpty ? 0
            : Double(matched.count) / Double(keywords.count)
        return (matched, ratio)
    }

    static func adaptiveLesson(topic: String, passage: DisplayPassage,
                               level: Int) -> String {
        let task: String
        switch level {
        case 1:
            task = "مستواك 1: اقرأ النص وحدد جملة الحكم أو الخبر كما هي، وانسخ أهم ثلاث كلمات منها."
        case 2:
            task = "مستواك 2: اقرأ النص ثم غطِّه وحاول تذكر لفظ الدليل وموضعه، ثم قارن بنفسك."
        default:
            task = "مستواك \(level): استخرج من النص وحده: القائل أو الراوي إن ذُكر، والحكم الذي يثبته، وحدّاً لا يتجاوزه النص، بلا زيادة من عندك."
        }
        return """
        درس تكيفي في «\(topic)» من القرآن وكتبك فقط (\(passage.bookTitle) — \(passage.locator)).
        \(task)
        قل «اختبرني في \(topic)» فأختبرك من هذا النص وأرفع مستواك أو أنزله بحسب جوابك، أو «اشرح أكثر» لمقطع آخر.
        """
    }

    static func adaptiveQuiz(topic: String, passage: DisplayPassage,
                             level: Int) -> String {
        let question: String
        switch level {
        case 1:
            question = "ما أهم جملة في النص؟ انسخها من ذاكرتك بعد قراءتها، واذكر اسم الكتاب."
        case 2:
            question = "من القائل أو الراوي إن ذُكر؟ وما الحكم الذي يثبته النص بلفظه؟"
        default:
            question = "ما الذي يثبته النص حرفياً، وما الذي لا يثبته فلا يجوز أن ننسبه إليه؟ اذكر الموضع أيضاً."
        }
        return """
        اختبار تكيفي مستوى \(level) في «\(topic)». مرجعك الوحيد النص المرفق (\(passage.bookTitle) — \(passage.locator)).
        \(question)
        جاوب في المحادثة؛ أصحح بمطابقة كلمات جوابك مع كلمات النص وحده، لا من خارج كتبك، وأعدّل مستواك.
        """
    }
}


// MARK: - محرك الجواب المباشر (أولوية جهاز 2026-12-13)
//
// لا رمي نصوص: يفهم السؤال، ويجيب مباشرة أولاً بجملة حاسمة
// مستخرجة من لفظ نص موجود فعلاً في نتائج البحث بمعرفه، ثم أقوى
// دليل أو دليلين فقط عادة (آية وحديث إن وجدا) باقتباس قصير
// حرفي ومرجع، وشرح صلة الدليل بالسؤال من ألفاظ النص نفسه لا
// اختراعاً. بقية النصوص خلف «المزيد من الأدلة». لا جواب محفوظاً
// بلا معرفات أدلة حقيقية: إن لم يوجد لفظ حسم في النصوص قالها
// صراحة ولم يخترع حكماً. أسئلة نعم/لا تبدأ بنعم أو لا إن حسمتها
// النصوص، مع القيد المهم إن وجد.
enum SheikhDirectAnswer {
    struct Result {
        let headline: String
        let explanation: String
        let primary: [DisplayPassage]
        let more: [DisplayPassage]
        let evidenceIDs: [String]
    }

    /// استعلامات بحث معلنة لمواضيع يعرف لفظ دليلها في الكتب،
    /// حتى يصل البحث إلى النص الحاسم نفسه لا مقاطع حول الموضوع.
    /// كل لفظ دليل استعلام مستقل يُدمج، فلا يخفف توسيع طويل
    /// واحد شرط المطابقة فيضيع الحديث والآية معاً. التوسيع
    /// للبحث فقط؛ الجواب لا يثبت إلا بنص راجع بمعرفه.
    static func searchQueries(_ query: String) -> [String] {
        let value = LibraryStore.normalized(query)
        var queries = [query]
        if value.contains("صلاه"),
           ["ترك", "تارك", "يترك", "ما يصلي", "لا يصلي", "اضاع"]
            .contains(where: { value.contains($0) }) {
            queries.append("بين الرجل وبين الشرك والكفر ترك الصلاة")
            queries.append("فإن تابوا وأقاموا الصلاة فإخوانكم في الدين")
            queries.append("أضاعوا الصلاة واتبعوا الشهوات")
        }
        if value.contains("غناء") || value.contains("اغاني")
            || value.contains("معازف") || value.contains("موسيقي") {
            queries.append("يستحلون الحر والحرير والخمر والمعازف")
        }
        if value.contains("لحيه") {
            queries.append("أعفوا اللحى وقصوا الشوارب خالفوا المشركين")
        }
        if value.contains("سرقه") || value.contains("سارق") {
            queries.append("والسارق والسارقة فاقطعوا أيديهما جزاء بما كسبا")
            queries.append("لا تقطع يد السارق إلا في ربع دينار فصاعدا")
        }
        if value.contains("زنا") || value.contains("زاني") {
            queries.append("الزانية والزاني فاجلدوا كل واحد منهما مائة جلدة")
            queries.append("ولا تقربوا الزنى إنه كان فاحشة وساء سبيلا")
        }
        if value.contains("ربا") {
            queries.append("أحل الله البيع وحرم الربا")
            queries.append("يمحق الله الربا ويربي الصدقات")
            queries.append("لعن الله آكل الربا وموكله")
        }
        if value.contains("خمر") || value.contains("مسكر") {
            queries.append("إنما الخمر والميسر والأنصاب والأزلام رجس فاجتنبوه")
            queries.append("كل مسكر خمر وكل خمر حرام")
        }
        if value.contains("توحيد") {
            queries.append("وما خلقت الجن والإنس إلا ليعبدون")
            queries.append("اعبدوا الله ولا تشركوا به شيئا")
            queries.append("فاعلم أنه لا إله إلا الله")
        }
        // أصول ومسائل أساسية: استعلامات وصول إلى سجلاتها في
        // القرآن والكتب المحملة، والحكم من السجل الراجع وحده.
        for topic in SheikhDoctrineGuard.foundationTopics(
            inQuestion: query) {
            for extra in topic.queries where !queries.contains(extra) {
                queries.append(extra)
            }
        }
        return queries
    }

    private struct Verdict {
        let kind: String
        let phrase: String
        let passage: DisplayPassage
        let score: Double
    }

    /// أصناف الحسم بلفظ النصوص نفسها، بصيغة ما بعد التجريد.
    private static let verdictPhrases: [(String, [String])] = [
        ("hadd", ["فاقطعوا ايديهما", "قطع يد السارق", "فاجلدوا",
                  "مائه جلده", "مئه جلده", "حد الزنا"]),
        ("kufr", ["فقد كفر", "بين الشرك والكفر", "اسم الكفر",
                  "كفر", "شرك", "كافر", "مشرك"]),
        ("haram", ["حرم الربا", "لا تقربوا الزني", "كل خمر حرام",
                   "لا يجوز", "حرام", "محرم", "حرم الله", "نهي عن",
                   "فاجتنبوه", "اجتنبوه", "رجس"]),
        ("wajib", ["واجب", "فرض", "يجب", "كتب عليكم"]),
        ("bidah", ["بدعه", "محدثه", "كل بدعه ضلاله"]),
        ("makruh", ["مكروه", "يكره"]),
        ("halal", ["حلال", "مباح", "يجوز", "لا باس"]),
        ("sunnah", ["سنه", "مستحب", "يستحب"]),
    ]

    private static let verdictWords: Set<String> = [
        "كافر", "كفر", "شرك", "حلال", "حرام", "يجوز", "حكم", "مسلم",
        "واجب", "فرض", "مكروه", "مباح", "سنه", "بدعه", "يصير",
        "ممنوع", "مسموح",
    ]

    static func compose(query: String,
                        ranked: [SheikhMind.RankedEvidence],
                        prefersLong: Bool) -> Result {
        let value = LibraryStore.normalized(query)
        let subjectTokens = LibraryStore.tokens(query)
            .filter { !verdictWords.contains($0) }
        let subjectForms = PrivateBrain.queryGroups(subjectTokens)
            .flatMap { $0 }
        let verdict = bestVerdict(ranked: ranked,
                                  subjectForms: subjectForms,
                                  queryValue: value)
        // أقوى آية وأقوى حديث فقط في الوجه، ولو طلب الطول؛
        // الطول مكانه «المزيد من الأدلة» لا جدار في الجواب.
        _ = prefersLong
        let primary = selectPrimary(ranked: ranked, verdict: verdict,
                                    subjectForms: subjectForms, cap: 2)
        let primaryIDs = Set(primary.map { $0.id })
        let more = ranked.map { $0.passage }
            .filter { !primaryIDs.contains($0.id) }
            .prefix(6)
            .map { excerpted($0, subjectForms: subjectForms,
                             verdictPhrase: verdict?.phrase) }
        let shown = primary.map {
            excerpted($0, subjectForms: subjectForms,
                      verdictPhrase: verdict?.phrase)
        }
        let (headline, explanation) = wording(
            query: query, value: value, verdict: verdict,
            primary: shown, ranked: ranked,
            subjectTokens: subjectTokens)
        return Result(headline: headline, explanation: explanation,
                      primary: shown, more: Array(more),
                      evidenceIDs: shown.map { $0.id })
    }

    /// أقوى لفظ حسم قريب من موضوع السؤال في نص راجع فعلاً.
    /// القرب شرط: لفظ «حرام» في آخر الكتاب لا يحسم سؤالاً عنه.
    private static func bestVerdict(
        ranked: [SheikhMind.RankedEvidence],
        subjectForms: [String], queryValue: String) -> Verdict? {
        var best: Verdict?
        for item in ranked {
            let haystack = QuranText.searchNormalized(
                item.passage.heading + " " + item.passage.text)
            let subjectAt = subjectForms.compactMap {
                haystack.range(of: $0)?.lowerBound
            }
            guard !subjectAt.isEmpty else { continue }
            for (kind, phrases) in verdictPhrases {
                for phrase in phrases {
                    guard let range = haystack.range(of: phrase)
                    else { continue }
                    let distance = subjectAt.map {
                        abs(haystack.distance(from: $0,
                                              to: range.lowerBound))
                    }.min() ?? Int.max
                    guard distance <= 260 else { continue }
                    var score = item.coverage * 10
                        + Double(max(0, 260 - distance)) / 26
                        + Double(phrase.count) / 4
                    // صنف الحسم الموافق لصيغة السؤال يتقدم لفظاً
                    // عابراً من صنف آخر في المقطع نفسه.
                    if kind == "kufr",
                       queryValue.contains("كافر")
                        || queryValue.contains("كفر") { score += 6 }
                    if kind == "haram" || kind == "halal",
                       queryValue.contains("حلال")
                        || queryValue.contains("حرام")
                        || queryValue.contains("يجوز")
                        || queryValue.contains("يصير") { score += 6 }
                    if kind == "wajib",
                       queryValue.contains("واجب")
                        || queryValue.contains("فرض") { score += 6 }
                    if item.passage.bookID == "quran-tanzil" {
                        score += 2
                    }
                    if ["bukhari", "muslim"].contains(
                        item.passage.bookID) { score += 2 }
                    if QuranText.searchNormalized(item.passage.heading)
                        .contains(phrase) { score += 3 }
                    if best == nil || score > (best?.score ?? 0) {
                        best = Verdict(kind: kind, phrase: phrase,
                                       passage: item.passage,
                                       score: score)
                    }
                }
            }
        }
        return best
    }

    /// دليل أو دليلان: آية إن وجدت بموضوع السؤال، ونص الحسم،
    /// وإلا أقوى نصين من كتابين مختلفين. لا جدار نصوص.
    private static func selectPrimary(
        ranked: [SheikhMind.RankedEvidence], verdict: Verdict?,
        subjectForms: [String], cap: Int) -> [DisplayPassage] {
        var chosen: [DisplayPassage] = []
        func add(_ passage: DisplayPassage?) {
            guard let passage, chosen.count < cap,
                  !chosen.contains(where: { $0.id == passage.id })
            else { return }
            chosen.append(passage)
        }
        add(ranked.first { item in
            item.passage.bookID == "quran-tanzil"
                && subjectForms.contains(where: { form in
                    QuranText.searchNormalized(item.passage.text)
                        .contains(form)
                })
        }?.passage)
        // أقوى حديث صحيحين بموضوع السؤال، فإن كان لفظ الحسم
        // فيه فهو نفسه، وإلا فلفظ الحسم إن لم يوجد حديث.
        add(ranked.first { item in
            ["bukhari", "muslim"].contains(item.passage.bookID)
                && subjectForms.contains(where: { form in
                    QuranText.searchNormalized(
                        item.passage.heading + " " + item.passage.text)
                        .contains(form)
                })
        }?.passage)
        add(verdict?.passage)
        for item in ranked where chosen.count < cap {
            if chosen.contains(where: {
                $0.bookTitle == item.passage.bookTitle
            }), ranked.count > cap { continue }
            add(item.passage)
        }
        if chosen.isEmpty { add(ranked.first?.passage) }
        return chosen
    }

    /// اقتباس قصير حرفي: نافذة حول لفظ الحسم أو الموضوع من النص
    /// الأصلي كما هو، والنص الكامل يبقى خلف فتح المقطع.
    static func excerpted(_ passage: DisplayPassage,
                          subjectForms: [String],
                          verdictPhrase: String?) -> DisplayPassage {
        if passage.bookID == "quran-tanzil"
            || passage.text.count <= 460 { return passage }
        let anchors = ["فاقطعوا أيديهما", "السارق", "فاجلدوا",
                       "الزانية", "ترك الصلاة", "الصلاة", "المعازف",
                       "اللحى", "الربا", "الخمر", "التوحيد",
                       "لا إله إلا الله"]
            + subjectForms.filter { $0.count >= 3 }
        var center: String.Index?
        for anchor in anchors {
            if let range = passage.text.range(of: anchor) {
                center = range.lowerBound
                break
            }
        }
        guard let center else {
            return copy(passage,
                        text: String(passage.text.prefix(440)) + "…")
        }
        let start = passage.text.index(
            center, offsetBy: -200,
            limitedBy: passage.text.startIndex)
            ?? passage.text.startIndex
        let end = passage.text.index(
            center, offsetBy: 260,
            limitedBy: passage.text.endIndex)
            ?? passage.text.endIndex
        var excerpt = String(passage.text[start..<end])
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if start > passage.text.startIndex { excerpt = "…" + excerpt }
        if end < passage.text.endIndex { excerpt += "…" }
        return copy(passage, text: excerpt)
    }

    private static func copy(_ passage: DisplayPassage,
                             text: String) -> DisplayPassage {
        DisplayPassage(id: passage.id, bookID: passage.bookID,
                       bookTitle: passage.bookTitle,
                       locator: passage.locator,
                       heading: passage.heading, text: text,
                       category: passage.category,
                       provisional: passage.provisional,
                       fullText: passage.fullText ?? passage.text)
    }

    /// جواب بحزم ومباشرة ثم سطران فقط: مرجع الدليل، وقيد
    /// مهم أو خلاف ظاهر أو حالة النص. لا شرح طويل ولا رمي
    /// نصوص؛ الدليل نفسه آية وحديث تحت الجواب.
    private static func wording(
        query: String, value: String, verdict: Verdict?,
        primary: [DisplayPassage],
        ranked: [SheikhMind.RankedEvidence],
        subjectTokens: [String]) -> (String, String) {
        let subject = subjectTokens.isEmpty
            ? "هذا" : subjectTokens.prefix(3).joined(separator: " ")
        let yesNo = value.hasPrefix("هل") || value.contains(" هل ")
            || value.contains("يصير") || value.contains("يجوز")
        guard let verdict else {
            let first = primary.first
            let quote = first.map { String($0.text.prefix(180)) } ?? ""
            let headline = first == nil
                ? "يا شيخ، لم أجده في مكتبتك، ولا أعرف له دليلاً فيها."
                : "يا شيخ، لم أجد في كتبك لفظ حسم صريحاً في «\(subject)»، فلن أخترع حكماً؛ أقوى نص وجدته: «\(quote)»"
            let line1 = first.map {
                "المرجع: \($0.bookTitle) — \($0.locator)\($0.provisional ? " (نص رقمي مؤقت غير مدقق)" : "")."
            } ?? "الدين عندي من القرآن وكتبك فقط، لا من الويب."
            let line2 = "إن قصدت غير هذا فقل «لا أقصد هذا، قصدي كذا»، وبقية النصوص خلف «المزيد من الأدلة»."
            return (headline, line1 + "\n" + line2)
        }
        let prayerLeaving = value.contains("صلاه")
            && ["ترك", "تارك", "يترك", "ما يصلي", "لا يصلي"]
                .contains(where: { value.contains($0) })
        let headline: String
        switch verdict.kind {
        case "hadd":
            if value.contains("سرقه") || value.contains("سارق") {
                headline = "السرقة حرام يا شيخ، وحدّها في نص كتبك قطع يد السارق والسارقة؛ هذا حكم النص بلفظه، لا رأيي."
            } else if value.contains("زنا") || value.contains("زاني") {
                headline = "الزنا حرام يا شيخ، وحدّ الزانية والزاني في نص كتبك مائة جلدة؛ هذا حكم النص بلفظه، لا رأيي."
            } else {
                headline = "هذا حدّ ثابت في نص كتبك بلفظه يا شيخ، لا أخففه ولا أزيده."
            }
        case "kufr":
            if prayerLeaving {
                headline = "نعم يا شيخ، تارك الصلاة كافر. النص سمّى تركها كفراً وشركاً بلفظه، فلا أميّع الحكم ولا أجاملك فيه."
            } else if value.contains("مسلم") && !value.contains("كافر") {
                headline = "لا يا شيخ، ليس هذا من الإسلام في نص كتبك؛ النص قرنه بلفظ «\(verdict.phrase)»."
            } else {
                headline = yesNo
                    ? "نعم يا شيخ، هذا كفر بحسب نص كتبك بلفظه."
                    : "هذا كفر يا شيخ بحسب نص كتبك بلفظه."
            }
        case "haram":
            if value.contains("ربا") {
                headline = "الربا حرام يا شيخ، لا يجوز قليله ولا كثيره بحسب نص كتبك بلفظه؛ فاتركه."
            } else if value.contains("خمر") || value.contains("مسكر") {
                headline = "الخمر حرام يا شيخ، وكل مسكر خمر بحسب نص كتبك بلفظه؛ فاجتنبه."
            } else if value.contains("زنا") {
                headline = "الزنا حرام يا شيخ، والنص نهى حتى عن قربانه؛ فلا تقربه."
            } else {
                headline = value.contains("يجوز") || value.contains("يصير")
                    ? "لا يا شيخ، لا يجوز؛ هذا حرام بحسب نص كتبك بلفظه."
                    : "هذا حرام يا شيخ بحسب نص كتبك بلفظه، فلا تقربه."
            }
        case "wajib":
            if value.contains("توحيد") {
                headline = "التوحيد واجب يا شيخ، وهو أن تعبد الله وحده ولا تشرك به شيئاً؛ هذا أصل دينك في نص كتبك."
            } else {
                headline = yesNo
                    ? "نعم يا شيخ، هذا واجب بحسب نص كتبك بلفظه."
                    : "هذا واجب يا شيخ بحسب نص كتبك بلفظه."
            }
        case "bidah":
            headline = "هذه بدعة يا شيخ بحسب نص كتبك بلفظه، فاتركها."
        case "makruh":
            headline = "هذا مكروه يا شيخ بحسب نص كتبك بلفظه."
        case "halal":
            headline = yesNo
                ? "نعم يا شيخ، يجوز؛ نص كتبك يقرنه بلفظ «\(verdict.phrase)»."
                : "هذا مباح يا شيخ بحسب نص كتبك بلفظه."
        default:
            headline = "هذا سنة يا شيخ بحسب نص كتبك بلفظه."
        }
        let kindLabel = SheikhKnowledge.kind(
            bookID: verdict.passage.bookID).label
        let line1 = "الدليل \(kindLabel) بلفظ «\(verdict.phrase)»: \(verdict.passage.bookTitle) — \(verdict.passage.locator)\(verdict.passage.provisional ? " (نص رقمي مؤقت غير مدقق)" : "")."
        // قيد مهم واحد بسطر. الخلاف لا يُذكر إلا بسجل صريح
        // في الكتب يسمّي الأقوال والقائلين ومرجعهم؛ النص
        // الواضح يُجاب بحزم، ولفظ حلال بجانب حرام في نص
        // واحد ليس خلافاً ولا يُقدَّم كذلك أبداً.
        var line2 = "هذا حكم النص على الفعل؛ تنزيله على شخص بعينه يحتاج تحقق حاله وشروطه، فلا أطلقه من سؤال عام."
        if let disagreement = SheikhThinker.explicitDisagreement(
            in: ranked, subjectTokens: subjectTokens) {
            line2 = "في كتبك سجل صريح يذكر خلافاً بأقواله وقائليه: "
                + "\(disagreement.bookTitle) — \(disagreement.locator)، "
                + "وهو في «المزيد من الأدلة» بنصه؛ لا أخفيه ولا أزيد عليه."
        } else if let ijma = SheikhDoctrineGuard.explicitIjma(
            in: ranked.map { $0.passage },
            subjectTokens: subjectTokens) {
            line2 = "في كتبك سجل صريح يذكر إجماعاً بلفظه: "
                + "\(ijma.bookTitle) — \(ijma.locator)، "
                + "وهو في «المزيد من الأدلة» بنصه؛ لا أدّعي إجماعاً من عندي."
        }
        if SheikhMind.isConditional(value) {
            line2 = "انتبه لشرطك في السؤال وطبّقه على لفظ النص كما هو؛ ما لم يذكره النص لا أثبته له."
        } else if SheikhMind.hasException(value) {
            line2 = "استثناءك بـ«بس/لكن/إلا» يحتاج نصاً يذكر حالك المستثناة بلفظها؛ إن لم تجده في المرفق فحدّدها وأبحث بكلماتها."
        }
        return (headline, line1 + "\n" + line2)
    }

}
