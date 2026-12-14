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
        // مطابقة كلمة كاملة بلواصقها لا جزئية: «مدرسة/يدرس» كانتا
        // درساً و«الاختبارات/يعلمني» اختباراً ودرساً، فسؤال حكم
        // «العمل في مدرسة» أو «الغش في الاختبارات» يخرج درساً أو
        // اختباراً بدل جواب حكم. واسم الدرس/الاختبار موضوعاً في
        // سؤال حكم («حكم درس التوحيد/حكم الاختبار») سؤال لا طلب،
        // إلا بفعل طلب قبله («اعطني درساً عن حكم الخمر»). والنفي
        // القريب («بدون اختبار/لا أريد درساً/مو درس») يلغي العلامة.
        let words = normalized
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
        func canonical(_ word: String) -> String {
            var value = word
            for prefix in ["وال", "بال", "فال", "لل", "ال"]
            where value.hasPrefix(prefix)
                && value.count > prefix.count + 2 {
                value = String(value.dropFirst(prefix.count)); break
            }
            if value.count > 3, let first = value.first,
               first == "و" || first == "ف" {
                value = String(value.dropFirst())
            }
            return value
        }
        let canon = words.map(canonical)
        // إطار سؤال الحكم وحده، لا ألفاظ الحكم والموضوع: «درس في
        // الشرك/عن الحرام» درس يبقى درساً.
        let ruling: Set<String> = ["حكم", "احكام", "هل", "يجوز", "ام"]
        let hasRuling = canon.contains { ruling.contains($0) }
        let negators: Set<String> = ["لا", "ما", "مو", "بدون", "بلا",
                                     "ليس", "موش"]
        let requestVerbs: Set<String> = [
            "اريد", "اعطني", "عطني", "ابدا", "سوي", "اعمل",
            "هات", "جيب", "خذني",
        ]
        // أول علامة صالحة بترتيب الكلام تحسم: «علمني ثم اختبرني»
        // درس أولاً كما قال.
        for (index, word) in canon.enumerated() {
            let explicit: Intent?
            let noun: Intent?
            switch word {
            case "اختبرني", "اسالني": explicit = .quiz; noun = nil
            case "علمني": explicit = .lesson; noun = nil
            case "اختبار", "اختبارا": explicit = nil; noun = .quiz
            case "درس", "درسا", "دروس": explicit = nil; noun = .lesson
            default: explicit = nil; noun = nil
            }
            guard let intent = explicit ?? noun else { continue }
            let before = canon[max(0, index - 3)..<index]
            if before.suffix(2).contains(where: { negators.contains($0) }) {
                continue
            }
            if noun != nil, hasRuling,
               !before.contains(where: { requestVerbs.contains($0) }) {
                continue
            }
            return intent
        }
        return .question
    }

    /// جذور معروفة معلنة (مفاتيح المرادفات واللهجة وقيمها):
    /// بها نفرق حرفاً لاصقاً من أول الكلمة الأصلي.
    static let knownRoots: Set<String> = {
        var roots = Set(synonyms.keys)
        for values in synonyms.values { roots.formUnion(values) }
        roots.formUnion(dialect.keys)
        for values in dialect.values { roots.formUnion(values) }
        return roots
    }()

    /// جذع خفيف معلن: نزع سوابق ولواحق شائعة، لا ادعاء صرف كامل.
    static func stem(_ word: String) -> String {
        var value = word
        for prefix in ["وال", "بال", "كال", "فال", "لل", "ال"] where value.hasPrefix(prefix) && value.count > prefix.count + 2 {
            value = String(value.dropFirst(prefix.count)); break
        }
        func suffixStripped(_ candidate: String) -> String {
            for suffix in ["هما", "كما", "ها", "هم", "هن", "كم", "نا", "ين", "ون", "ان", "ات", "ه", "ي"]
            where candidate.hasSuffix(suffix) && candidate.count > suffix.count + 2 {
                return String(candidate.dropLast(suffix.count))
            }
            return candidate
        }
        if value.count > 3, let first = value.first, "وبلكف".contains(first) {
            // الحرف الواحد قد يكون لاصقاً («وخمر/لزكاة») وقد يكون
            // أول الكلمة الأصلي («الكتاب/البدعة/الولاء/الكلام»):
            // نزعه بلا قيد ولّد صيغاً كاذبة («تاب/دعه/لاء/لام»)
            // تقبل مقاطع لا علاقة لها بالسؤال. لا يُنزع إلا إن
            // بقي جذر معروف معلن، بصيغته أو بعد نزع لاحقته
            // («وخمره» ← «خمر»)؛ والصيغة الأصلية تبقى في المجموعة.
            let rest = String(value.dropFirst())
            if knownRoots.contains(rest)
                || knownRoots.contains(suffixStripped(rest)) {
                value = rest
            }
        }
        // جذر معروف لا تُنزع لاحقته: «زكاه/صلاه» مفتاحا مرادفات،
        // ونزع «ه» منهما يقطع التوسيع إلى «صدقه/صلوات».
        return knownRoots.contains(value) ? value : suffixStripped(value)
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
            // صيغة نزع «ال» قبل الجذع: «السرقة» ← «سرقه» مفتاح
            // المرادفات، ولو جذعنا أولاً لصارت «سرق» وضاع
            // مفتاحها فلا تصل إلى «سارق» في الآية أبداً.
            func articleStripped(_ word: String) -> String {
                // بقية حرفين تكفي («الحج» ← «حج»، «الدم» ← «دم»،
                // «الجن» ← «جن») وإلا لم يصل السؤال إلى «حجه/دمه»
                // أبداً؛ والمطابقة المرساة تحمي الصيغة القصيرة من
                // الوقوع داخل كلمة أخرى. «الله/اللهم/الآن» مستثناة
                // حتى لا تصير «له/ان» صيغة بحث.
                guard !["الله", "اللهم", "الان"].contains(word)
                else { return word }
                for prefix in ["وال", "بال", "كال", "فال", "لل", "ال"]
                where word.hasPrefix(prefix)
                    && word.count > prefix.count + 1 {
                    return String(word.dropFirst(prefix.count))
                }
                return word
            }
            let bases = [token, plain, articleStripped(token),
                         articleStripped(plain)]
            var forms: Set<String> = Set(bases)
            for base in bases { forms.insert(stem(base)) }
            for key in Array(forms) {
                if let mapped = dialect[key] { forms.formUnion(mapped) }
                if let fixed = SheikhMind.typoFixes[key] {
                    forms.insert(fixed)
                }
            }
            for (key, values) in synonyms
            where forms.contains(key) || values.contains(where: { forms.contains($0) }) {
                forms.insert(key); forms.formUnion(values)
            }
            // كتابة المستخدم بلا مقعد همزة («المومنون/رويا/جايز/
            // عايشه») لا تطابق نص الكتب والقرآن («المؤمنون/رؤيا/
            // جائز/عائشة»)، والعكس في طبعات بلا همزة. التوسيع في
            // صيغ الاستعلام وحدها: لا يمس التطبيع العام (أنماط
            // القصد مكتوبة بمقاعدها) ولا الفهرس المخزّن ولا النص
            // المعروض. بديل مقعد واحد في كل مرة لأسس الكلمة فقط
            // («مومنون» ← «مؤمنون» لا «مؤمنؤن») حتى لا تتضخم
            // الصيغ على بحث الفهرس، وتجريد المقعد لكل صيغة.
            func seatless(_ word: String) -> String {
                word.replacingOccurrences(of: "ؤ", with: "و")
                    .replacingOccurrences(of: "ئ", with: "ي")
            }
            // أرقام مشرقية وفارسية وحروف لوحة فارسية إلى صيغة
            // الكتب والفهرس: «٦٠١٨» ← «6018»، «کتاب» ← «كتاب».
            func bookScript(_ word: String) -> String {
                var value = ""
                for scalar in word.unicodeScalars {
                    switch scalar.value {
                    case 0x0660...0x0669:
                        value += String(scalar.value - 0x0660)
                    case 0x06F0...0x06F9:
                        value += String(scalar.value - 0x06F0)
                    case 0x06CC: value += "ي"
                    case 0x06A9: value += "ك"
                    default: value.unicodeScalars.append(scalar)
                    }
                }
                return value
            }
            var expanded = forms
            for form in forms {
                expanded.insert(seatless(form))
                expanded.insert(bookScript(form))
                expanded.insert(seatless(bookScript(form)))
            }
            for base in bases + bases.map({ stem($0) }) {
                let script = bookScript(base)
                for candidate in [base, script] {
                    let characters = Array(candidate)
                    for index in characters.indices {
                        // و/ي إلى مقعدها، والمقعد إلى المقعد الآخر
                        // («مسئول» في سؤال و«مسؤول» في النص).
                        let swapped: Character?
                        switch characters[index] {
                        case "و": swapped = "ؤ"
                        case "ي": swapped = "ئ"
                        case "ؤ": swapped = "ئ"
                        case "ئ": swapped = "ؤ"
                        default: swapped = nil
                        }
                        guard let swapped else { continue }
                        var variant = characters
                        variant[index] = swapped
                        expanded.insert(String(variant))
                    }
                }
            }
            return Array(expanded.filter { $0.count > 1 })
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

    /// مطابقة صيغة داخل كلمة واحدة من الفهرس أو النص. الصيغة
    /// الطويلة (4+) تبقى جزئية لتصل إلى مشتقاتها كما كانت.
    /// القصيرة (2-3: ربا/عين/جن/بر/دم/حج/حد/زنا) كانت تطابق
    /// داخل كلمات لا علاقة لها (قربان/تعيين/جناح/خبر/قدم/حجر/
    /// خزنا) فتمر مقاطع غلط بشرط المجموعات؛ فتُرسى: سوابق
    /// لاصقة معلنة ثم الصيغة ثم لاحقة ضمير/جمع معلنة فقط.
    /// بلا أداة تعريف إن بقي جذر قصير، وإلا الصيغة كما هي.
    static func shortRoot(_ form: String) -> String {
        for prefix in ["وال", "بال", "كال", "فال", "لل", "ال"]
        where form.hasPrefix(prefix) {
            let rest = String(form.dropFirst(prefix.count))
            if (2...3).contains(rest.count) { return rest }
            break
        }
        return form
    }

    static func wordMatches(_ word: String, form: String) -> Bool {
        // «الحج/الربا/العلم» صيغ قصيرة بأداة تعريف: تُرسى
        // ببقيتها وإلا طابقت «الحجر/قربان» جزئياً.
        let root = shortRoot(form)
        guard root.count <= 3 else { return word.contains(form) }
        // «وحدة/موحدة» ليست واو عطف + «حد» وإن اشتبه الرسم.
        if root == "حد", word.hasSuffix("وحده") { return false }
        let suffixes: Set<String> = [
            "ه", "ها", "هم", "هن", "هما", "ي", "نا", "ك", "كم",
            "كن", "كما", "ون", "ين", "ان", "ات", "ت", "تي",
            "تم", "تن", "وا", "ن", "اء", "ا",
        ]
        func anchored(_ candidate: String) -> Bool {
            if candidate == root { return true }
            guard candidate.hasPrefix(root) else { return false }
            return suffixes.contains(
                String(candidate.dropFirst(root.count)))
        }
        // سوابق لاصقة وفعل مضارع (ي/ت) حتى طبقتين: «سيقتل»
        // و«والقتل» يصلان «قتل»، و«تعيين/خبر/قربان» لا تصل
        // «عين/بر/ربا» لأن أولها ليس سابقة معلنة أو بقيتها
        // لا ترسى.
        var variants: Set<String> = [word]
        var frontier = [word]
        for _ in 0..<2 {
            var next: [String] = []
            for candidate in frontier {
                for prefix in ["وال", "بال", "كال", "فال", "لل", "ال"]
                where candidate.hasPrefix(prefix)
                    && candidate.count > prefix.count + 1 {
                    next.append(String(
                        candidate.dropFirst(prefix.count)))
                }
                if candidate.count > root.count,
                   let first = candidate.first,
                   "وبلفكسيت".contains(first) {
                    next.append(String(candidate.dropFirst()))
                }
            }
            frontier = next.filter { variants.insert($0).inserted }
            if frontier.isEmpty { break }
        }
        return variants.contains(where: anchored)
    }

    /// مرشّح صيغ لمسح مفردات الفهرس: كلمة لا تطابق صيغة إلا إذا
    /// احتوتها (الطويلة) أو احتوت جذرها المرسى (القصيرة)، فأول
    /// حرفين من النمط شرط لازم يظهران متجاورين في الكلمة.
    /// التجميع بهما يختصر فحوص wordMatches من كل الصيغ لكل كلمة
    /// في فهرس كل كتاب إلى مرشحين قلائل، والتحقق الأخير هو
    /// wordMatches نفسه فلا تتغير الدلالة ولا النتائج ولا الترتيب.
    struct FormMatcher {
        let forms: [String]
        private let byOpeningPair: [String: [Int]]
        private let alwaysCandidates: [Int]

        init(forms: [String]) {
            self.forms = forms
            var grouped: [String: [Int]] = [:]
            var always: [Int] = []
            for (index, form) in forms.enumerated() {
                let root = shortRoot(form)
                let pattern = root.count <= 3 ? root : form
                // نمط من حرف واحد لا زوج له: مرشح دائم يتحقق
                // منه wordMatches، فلا يسقط صامتاً.
                guard pattern.count >= 2 else {
                    always.append(index)
                    continue
                }
                grouped[String(pattern.prefix(2)), default: []]
                    .append(index)
            }
            byOpeningPair = grouped
            alwaysCandidates = always
        }

        func matchingForms(in word: String) -> [String] {
            let characters = Array(word)
            var seen: Set<String> = []
            var candidates = alwaysCandidates
            guard characters.count >= 2 else {
                return candidates.sorted().compactMap { index in
                    wordMatches(word, form: forms[index])
                        ? forms[index] : nil
                }
            }
            for index in 0..<(characters.count - 1) {
                let pair = String(characters[index...(index + 1)])
                guard seen.insert(pair).inserted else { continue }
                candidates.append(
                    contentsOf: byOpeningPair[pair] ?? [])
            }
            return candidates.sorted().compactMap { index in
                wordMatches(word, form: forms[index]) ? forms[index] : nil
            }
        }
    }

    /// مطابقة صيغة في نص كامل: الطويلة جزئية كما كانت،
    /// والقصيرة على كلمات النص المفصولة سلفاً بالمطابقة المرساة.
    static func formMatches(_ form: String, in haystack: String,
                            words: [String]) -> Bool {
        guard shortRoot(form).count <= 3
        else { return haystack.contains(form) }
        return words.contains { wordMatches($0, form: form) }
    }

    /// كلمات نص مطبّع للمطابقة المرساة، تُبنى مرة لكل مقطع
    /// عند وجود صيغة قصيرة فقط حتى لا تزيد كلفة المسح.
    static func haystackWords(_ haystack: String,
                              groups: [[String]]) -> [String] {
        guard groups.contains(where: { group in
            group.contains { shortRoot($0).count <= 3 }
        }) else { return [] }
        return haystack.components(
            separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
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
        case farewell, socialWithQuestion(String, String)
        case identity(String), capabilities, coverage(String?)
        case call, apology, praise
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

    /// طلب محادثة مثبت فعلاً (استرجاع ذاكرة أو مراجعة منهج):
    /// مطابقة عبارات كلمات كاملة لا احتواء جزئي، فلا يخطف
    /// المنفي («لا تلخص محادثتنا/لا أريد مراجعة اليوم») ولا
    /// المذكور بمعنى («شنو معنى لخص محادثتنا») ولا المنقول عن
    /// غيره («صديقي سألني شنو موضوعنا») سؤالاً آخر، بينما
    /// «يا شيخ شنو موضوعنا هسه» و«لخصلي كلامنا» طلبان حقيقيان.
    /// لاحقة ضمير على كلمة العبارة مقبولة («لخصلي/قلته/سألتك»)
    /// لأن المطابقة بادئة الكلمة لا جزءاً من وسطها.
    static func affirmedAsk(normalized: String,
                            phrases: [[String]]) -> Bool {
        let ws = words(normalized)
        let negators: Set<String> = ["لا", "ما", "مو", "موش",
                                     "ليس", "ليست", "ولا"]
        let reported: Set<String> = ["قال", "يقول", "قالوا", "قلت",
                                     "سالني", "يسالني", "سالوني"]
        for phrase in phrases
        where !phrase.isEmpty && phrase.count <= ws.count {
            for start in 0...(ws.count - phrase.count) {
                var matches = true
                for offset in phrase.indices {
                    var word = ws[start + offset]
                    if offset == 0, word.count > 2,
                       word.hasPrefix("و") || word.hasPrefix("ف") {
                        let bare = String(word.dropFirst())
                        if bare.hasPrefix(phrase[offset]) {
                            word = bare
                        }
                    }
                    if !word.hasPrefix(phrase[offset]) {
                        matches = false; break
                    }
                }
                guard matches else { continue }
                let before = Array(ws[..<start])
                // ذكر بمعنى أو نقل عن غيره قبل الطلب نفسه.
                if before.suffix(3).contains(where: {
                    $0 == "معني" || $0 == "يعني"
                }) { continue }
                if before.suffix(4).contains(where: {
                    reported.contains($0)
                }) { continue }
                if before.suffix(2).contains(where: {
                    $0 == "ليش" || $0 == "لماذا"
                }) { continue }
                // نفي ملاصق، أو بفاصل فعل طلب («لا أريد مراجعة
                // اليوم»)؛ «مو بس» حصر لا نفي.
                var negated = false
                for index in max(0, start - 2)..<start
                where negators.contains(ws[index]) {
                    if index + 1 < ws.count,
                       ["بس", "فقط"].contains(ws[index + 1]) {
                        continue
                    }
                    if index + 1 == start {
                        negated = true
                    } else {
                        let between = ws[index + 1]
                        if ["اريد", "اريدك", "احتاج", "لازم"]
                            .contains(between)
                            || (between.hasPrefix("ت")
                                && between.count > 2) {
                            negated = true
                        }
                    }
                }
                if !negated { return true }
            }
        }
        return false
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

        // متابعات السياق أولاً، لكن العارية منها فقط: معالجها
        // يستعمل آخر موضوع وحده، فمطابقتها جزئياً كانت تبتلع
        // موضوعاً صريحاً جديداً («اشرح اكثر عن الزكاة/هات
        // الدليل على تحريم الربا/ليش يعني الربا حرام») وتعيد
        // الموضوع السابق، وتطلق المنفي والمذكور («لا جيب
        // الدليل/شنو معنى هات الدليل»). العبارة متابعة إن فرغ
        // ما بقي بعدها وبعد حشو المخاطبة؛ فإن بقي محتوى مرّ
        // بصياغته إلى مساره العادي والكتب.
        func bareFollowUp(_ phrases: [String]) -> Bool {
            let fillers: Set<String> = [
                "يا", "شيخ", "هسه", "طيب", "زين", "اي", "عاد",
                "فدوه", "لو", "سمحت", "رجاء", "بليز",
            ]
            for phrase in phrases {
                let needle = words(phrase)
                guard !needle.isEmpty, needle.count <= ws.count else {
                    continue
                }
                for start in 0...(ws.count - needle.count)
                where Array(ws[start..<(start + needle.count)])
                    == needle {
                    let rest = Array(ws[..<start])
                        + Array(ws[(start + needle.count)...])
                    if rest.allSatisfy({ fillers.contains($0) }) {
                        return true
                    }
                }
            }
            return false
        }
        if short, bareFollowUp(["هات الدليل", "وين الدليل",
                                "اعطني الدليل", "جيب الدليل",
                                "جيبلي الدليل", "دليلك شنو",
                                "مصدرك شنو", "من وين جبت",
                                "مصدرك", "الدليل"]) {
            return Result(kind: .followUpEvidence)
        }
        if short, bareFollowUp(["شنو قصدك", "ماذا تقصد", "يعني شنو",
                                "ما فهمت", "مفهمت", "اشرح قصدك",
                                "وضح قصدك", "شنو تقصد", "شلون يعني",
                                "يعني شلون", "وضحلي"]) {
            return Result(kind: .followUpMeaning)
        }
        if short, bareFollowUp(["اشرح اكثر", "زدني", "تفصيل اكثر",
                                "وضح اكثر", "كمل كلامك", "كمل",
                                "واصل", "وبعدين", "ثم شنو",
                                "شنو بعدين", "وبعد"]) {
            return Result(kind: .followUpMore)
        }
        if short, bareFollowUp(["ليش يعني", "ليش", "لماذا",
                                "ليش هيك", "ليش هيج", "شنو السبب",
                                "ما السبب"]) {
            return Result(kind: .followUpWhy)
        }
        if has(["وماذا عن", "ماذا عن", "وشنو عن", "وش عن", "طيب وشنو عن"]),
           let topic = topicAfter(["عن"], normalized: value, original: original) {
            return Result(kind: .followUpAbout(topic))
        }

        // اعتراف ديني صريح: الحكم من الكتب بجرأة، لا مواساة فارغة.
        // لكن نطاقه كما قاله: «ما أصلي الفجر جماعة» و«لا أصلي
        // خلف إمام» و«ما أصوم يوم عرفة» ليست تركاً للصلاة أو
        // صيام رمضان كله، وكلام أخيه أو نقلٌ أو سؤال معنى أو نفي
        // للعبارة ليس اعترافه. ما خرج عن الاعتراف العام يمر
        // بصياغته الأصلية إلى الكتب، فلا يُنسب إليه ما لم يقله.
        func confessionTopic() -> String? {
            let prayerSpecific: Set<String> = [
                "الفجر", "فجر", "الظهر", "ظهر", "العصر", "عصر",
                "المغرب", "مغرب", "العشاء", "عشاء", "التراويح",
                "تراويح", "الجماعه", "جماعه", "خلف", "ورا", "وراء",
                "بالمسجد", "بالبيت", "في", "الا", "غير", "سوي",
                "النافله", "نافله", "السنه", "الوتر", "وتر",
                "الضحي", "الاستخاره", "الجنازه", "الجمعه", "جمعه",
            ]
            let fastSpecific: Set<String> = [
                "يوم", "الاثنين", "الخميس", "عرفه", "عاشوراء",
                "الا", "غير", "سوي", "النافله", "نافله", "تطوع",
                "الايام", "البيض", "شعبان", "المحرم",
            ]
            func blocked(before index: Int, verb: String) -> Bool {
                if index > 0, ws[index - 1] == "مو" { return true }
                if index > 1,
                   ["مو", "ليس", "مش"].contains(ws[index - 2]),
                   ["انا", "اني"].contains(ws[index - 1]) {
                    return true
                }
                let start = max(0, index - 5)
                let before = Array(ws[start..<index])
                if before.contains("معني") { return true }
                if let report = before.lastIndex(where: {
                    ["قال", "قالت", "يقول", "تقول", "يقولون",
                     "قالوا"].contains($0)
                }) {
                    let afterReport = before[(report + 1)...]
                    if !afterReport.contains("بس"),
                       !afterReport.contains("لكن") {
                        return true
                    }
                }
                // صدى ثم تصحيح: «أنا ما أصلي؟ لا أنا أصلي».
                if index + 3 < ws.count {
                    for position in (index + 1)..<(ws.count - 2)
                    where ["لا", "مو"].contains(ws[position])
                        && ["انا", "اني"].contains(ws[position + 1])
                        && ws[position + 2] == verb {
                        return true
                    }
                }
                return false
            }
            func prayerGeneral(after verbIndex: Int) -> Bool {
                guard verbIndex + 1 < ws.count else { return true }
                let next = ws[verbIndex + 1]
                if prayerSpecific.contains(next) { return false }
                if ["الصلاه", "صلاه"].contains(next),
                   verbIndex + 2 < ws.count,
                   prayerSpecific.contains(ws[verbIndex + 2]) {
                    return false
                }
                return true
            }
            func fastGeneral(after verbIndex: Int) -> Bool {
                guard verbIndex + 1 < ws.count else { return true }
                let next = ws[verbIndex + 1]
                if next == "رمضان" { return true }
                if next == "شهر" || next == "في" {
                    guard verbIndex + 2 < ws.count else {
                        return next == "شهر"
                    }
                    return ws[verbIndex + 2] == "رمضان"
                        || (next == "شهر"
                            && ws[verbIndex + 2] == "كامل")
                }
                return !fastSpecific.contains(next)
            }
            func objectGeneral(after objectIndex: Int,
                               prayer: Bool) -> Bool {
                guard objectIndex + 1 < ws.count else { return true }
                let next = ws[objectIndex + 1]
                if prayer { return !prayerSpecific.contains(next) }
                if next == "في" {
                    return objectIndex + 2 < ws.count
                        && ws[objectIndex + 2] == "رمضان"
                }
                return !fastSpecific.contains(next)
            }
            var candidates: [(Int, String)] = []
            for index in ws.indices {
                // «تركت الصلاة/الصيام» و«أنا تارك الصلاة/الصيام».
                if ws[index] == "تركت", index + 1 < ws.count {
                    let object = ws[index + 1]
                    if ["الصلاه", "صلاتي"].contains(object),
                       !blocked(before: index, verb: "اصلي"),
                       objectGeneral(after: index + 1, prayer: true) {
                        candidates.append((index, "حكم تارك الصلاة"))
                    }
                    if ["الصيام", "الصوم", "صيامي"].contains(object),
                       !blocked(before: index, verb: "اصوم"),
                       objectGeneral(after: index + 1, prayer: false) {
                        candidates.append((index, "حكم ترك صيام رمضان"))
                    }
                }
                if ["انا", "اني"].contains(ws[index]),
                   index + 2 < ws.count,
                   ["تارك", "تاركه"].contains(ws[index + 1]) {
                    let object = ws[index + 2]
                    let objectIndex = index + 2
                    if ["الصلاه", "للصلاه"].contains(object),
                       !blocked(before: index, verb: "اصلي"),
                       objectGeneral(after: objectIndex, prayer: true) {
                        candidates.append((index, "حكم تارك الصلاة"))
                    }
                    if ["الصيام", "الصوم", "للصيام"].contains(object),
                       !blocked(before: index, verb: "اصوم"),
                       objectGeneral(after: objectIndex, prayer: false) {
                        candidates.append((index, "حكم ترك صيام رمضان"))
                    }
                }
                // «ما/لا أصلي أو أصوم»، وملتصقاً «ماصلي/ماصوم»،
                // و«بطلت أصلي» و«ما عدت أصوم».
                let verbIndex: Int?
                if ["ما", "لا"].contains(ws[index]),
                   index + 1 < ws.count,
                   ["اصلي", "اصوم"].contains(ws[index + 1]) {
                    // «لا، أصلي كل يوم» جواب نفي ثم إثبات، لا اعتراف.
                    verbIndex = ws[index] == "لا"
                        && (original.contains("لا،")
                            || original.contains("لا,"))
                        ? nil : index + 1
                } else if ["ماصلي", "ماصوم", "مااصلي", "مااصوم"]
                    .contains(ws[index]) {
                    verbIndex = index
                } else if ws[index] == "بطلت",
                          index + 1 < ws.count,
                          ["اصلي", "اصوم"].contains(ws[index + 1]) {
                    verbIndex = index + 1
                } else if ws[index] == "ما",
                          index + 2 < ws.count,
                          ws[index + 1] == "عدت",
                          ["اصلي", "اصوم"].contains(ws[index + 2]) {
                    verbIndex = index + 2
                } else {
                    verbIndex = nil
                }
                guard let verbIndex else { continue }
                let verb = ["ماصلي", "مااصلي"].contains(ws[verbIndex])
                    ? "اصلي"
                    : ["ماصوم", "مااصوم"].contains(ws[verbIndex])
                        ? "اصوم" : ws[verbIndex]
                guard !blocked(before: index, verb: verb) else {
                    continue
                }
                if verb == "اصلي", prayerGeneral(after: verbIndex) {
                    candidates.append((index, "حكم تارك الصلاة"))
                }
                if verb == "اصوم", fastGeneral(after: verbIndex) {
                    candidates.append((index, "حكم ترك صيام رمضان"))
                }
            }
            return candidates.min { $0.0 < $1.0 }?.1
        }
        if let confession = confessionTopic() {
            return Result(kind: .confession(confession))
        }

        // مجاملة لا تبتلع ما معها: العبارة بمطابقة كلمات كاملة،
        // فإن فرغ الباقي أو كان متممها («شكراً على شرحك») رُدت
        // وحدها، وإن بقي سؤال أو طلب («شكراً، وشنو حكم الربا؟»)
        // رُدت ثم مر الباقي لمساره بلا عبارة المجاملة، وإن ذُكرت
        // العبارة موضوعاً («ما معنى السلام عليكم/حكم قول بارك
        // الله فيك») فليست مجاملة وتمر بصياغتها. كلمة ملتبسة
        // وحدها («سلام/عظيم») لا تحسم إلا في أول الكلام.
        func socialHit(_ phrases: [String])
            -> (rest: String, cue: Bool, complement: Bool)? {
            guard ws.count <= 14 else { return nil }
            let fillers: Set<String> = [
                "يا", "شيخ", "هسه", "طيب", "زين", "اي", "عاد",
                "فدوه", "لو", "سمحت", "رجاء", "بليز", "و", "بس",
                "خيرا", "جزيلا", "هوايه", "انا", "اني", "احنا",
            ]
            let cues: Set<String> = [
                "شنو", "ما", "ماذا", "هل", "كيف", "شلون", "ليش",
                "لماذا", "منو", "من", "متي", "وين", "شكد", "اريد",
                "عندي", "سؤال", "علمني", "اشرح", "وضح", "هات",
                "جيب", "افتح", "ابحث", "درس", "اختبرني", "ناقشني",
                "رايك", "حكم", "يجوز", "دليل", "معني", "اعرف",
                "تكدر", "قبل", "لو",
            ]
            let anchored: Set<String> = [
                "سلام", "هلا", "عظيم", "رائع", "ممتاز", "باي", "اسف",
            ]
            let ordered = phrases.sorted {
                words($0).count > words($1).count
            }
            for phrase in ordered {
                let needle = words(phrase)
                guard !needle.isEmpty, needle.count <= ws.count else {
                    continue
                }
                for start in 0...(ws.count - needle.count)
                where Array(ws[start..<(start + needle.count)])
                    == needle {
                    let before = Array(ws[..<start])
                    if needle.count == 1,
                       anchored.contains(needle[0]),
                       !before.allSatisfy({ fillers.contains($0) }) {
                        continue
                    }
                    // ذكر لا مجاملة: معنى العبارة أو نقل قولها.
                    if before.contains("معني")
                        || before.contains("يعني")
                        || before.contains(where: {
                            ["قول", "اقول", "قال", "يقول", "قالت",
                             "يقولون"].contains($0)
                        }) {
                        return nil
                    }
                    let restIndex = ws.indices.filter {
                        !((start..<(start + needle.count)).contains($0))
                            && !fillers.contains(ws[$0])
                    }
                    let restWords = restIndex.map { ws[$0] }
                    let oWords = original.components(
                        separatedBy: CharacterSet
                            .whitespacesAndNewlines.union(
                                CharacterSet(charactersIn: "؟?،.")))
                        .filter { !$0.isEmpty }
                    let rest = oWords.count == ws.count
                        ? restIndex.map { oWords[$0] }
                            .joined(separator: " ")
                        : restWords.joined(separator: " ")
                    func bare(_ word: String) -> String {
                        word.hasPrefix("و") && word.count > 2
                            ? String(word.dropFirst()) : word
                    }
                    let cue = restWords.contains {
                        cues.contains(bare($0))
                    } || (!restWords.isEmpty
                        && (original.contains("؟")
                            || original.contains("?"))
                        && start == 0)
                    let complement = restWords.first.map {
                        ["علي", "لله", "لك", "منك", "ايدك", "يدك",
                         "اليوم", "من", "في"].contains($0)
                    } ?? false
                    return (rest, cue, complement)
                }
            }
            return nil
        }
        // تحية افتتاح: وحدها تُردّ، ومعها أي محتوى تُردّ ثم
        // يُعالج المحتوى، فلا يبتلع «السلام عليكم، أريد أعرف
        // عن الزكاة» طلبه ولا يمر «يا شيخ» باقياً وحده.
        if let hit = socialHit([
            "السلام عليكم ورحمه الله وبركاته", "السلام عليكم",
            "سلام عليكم", "سلامات", "مرحبا", "اهلا وسهلا", "اهلا",
            "صباح الخير", "مساء الخير", "صبحك الله بالخير",
            "صبحك الله", "مساك الله بالخير", "مساك الله",
            "حياك الله", "حي الله", "هلا والله", "يا هلا", "نورت",
            "سلام", "هلا",
        ]) {
            return hit.rest.isEmpty
                ? Result(kind: .greeting)
                : Result(kind: .greetingWithQuestion(hit.rest))
        }
        if let hit = socialHit([
            "شلونك", "شخبارك", "كيف حالك", "كيفك", "اخبارك",
            "عامل ايه", "شو اخبارك", "شلون صحتك",
        ]) {
            if hit.rest.isEmpty || (hit.complement && !hit.cue) {
                return Result(kind: .howAreYou)
            }
            if hit.cue {
                return Result(kind: .socialWithQuestion(
                    "how", hit.rest))
            }
        }
        if let hit = socialHit([
            "بارك الله فيك", "بارك الله بيك", "جزاك الله خيرا",
            "جزاك الله", "شكرا جزيلا", "شكرا", "ممنون", "تسلم",
            "مشكور",
        ]) {
            if hit.rest.isEmpty || (hit.complement && !hit.cue) {
                return Result(kind: .thanks)
            }
            if hit.cue {
                return Result(kind: .socialWithQuestion(
                    "thanks", hit.rest))
            }
        }
        if let hit = socialHit([
            "مع السلامه", "الي اللقاء", "تصبح علي خير",
            "في امان الله", "باي",
        ]) {
            if hit.rest.isEmpty || (hit.complement && !hit.cue) {
                return Result(kind: .farewell)
            }
            if hit.cue {
                return Result(kind: .socialWithQuestion(
                    "farewell", hit.rest))
            }
        }
        // هوية شيخ فهماً لا عبارات محفوظة فقط: مخاطب بصيغة
        // المخاطب (أنت أو ضمير الكاف في دينك/عقيدتك/ربك) مع
        // خاصية هوية وسؤال، فيفهم «دينك شنو» و«انت سني لو
        // شيعي» و«منو تعبد» بصياغات جديدة. سؤال غيره أو معنى
        // الكلمة أو نقلٌ عنه ليس سؤالاً له، والمقدمة الموجهة
        // («انت مو سني؟») تُصحح مباشرة لا تُقبل.
        func identityFocus() -> String? {
            guard ws.count <= 9 else { return nil }
            let blocked: Set<String> = [
                "معني", "قال", "قالت", "يقول", "تقول", "اخوي",
                "اخوك", "فلان", "فلانه", "تعرف", "تعلم",
            ]
            if ws.contains(where: { blocked.contains($0) }) {
                return nil
            }
            let question = ws.contains {
                ["شنو", "ما", "ماذا", "هل", "من", "منو", "لو",
                 "ولا", "ام"].contains($0)
            } || original.contains("؟") || original.contains("?")
            let possessive: [String: String] = [
                "دينك": "religion", "ديانتك": "religion",
                "عقيدتك": "creed",
                "معتقدك": "creed", "منهجك": "creed",
                "مذهبك": "sect", "طائفتك": "sect",
                "فرقتك": "sect", "انتماءك": "sect",
                "انتمائك": "sect", "ربك": "lord",
                "الهك": "lord", "نبيك": "prophet",
                "رسولك": "prophet", "اسمك": "name",
            ]
            if question || ws.count <= 3 {
                for word in ws {
                    if let focus = possessive[word] { return focus }
                }
            }
            if ws.contains("بنفسك") || ws.contains("نفسك"),
               ws.contains(where: {
                   ["عرف", "عرفني", "تكلم", "احكي"].contains($0)
               }) {
                return "who"
            }
            // فعل الاعتقاد وحده سؤال هوية، أما «تؤمن بالقدر»
            // و«تعتقد بالشيعة» فموضوعهما للكتب أو النقاش.
            if question, ws.contains("بشنو") || ws.contains("بماذا"),
               ws.contains("تؤمن") || ws.contains("تومن")
                || ws.contains("تعتقد") {
                return "creed"
            }
            if question,
               let verb = ws.firstIndex(where: {
                   ["تعتقد", "تؤمن", "تومن"].contains($0)
               }), verb == ws.count - 1 {
                return "creed"
            }
            if question, ws.contains("تعبد") { return "lord" }
            guard let you = ws.firstIndex(where: {
                ["انت", "انته"].contains($0)
            }) else { return nil }
            // خاصية هوية قريبة من المخاطب: «انت على يا دين»
            // و«انت ويه يا فرقة»، لا موضوع بعيد في جملة أخرى.
            let attributes: [String: String] = [
                "دين": "religion", "عقيده": "creed",
                "معتقد": "creed", "منهج": "creed",
                "مذهب": "sect", "طائفه": "sect", "فرقه": "sect",
                "رب": "lord", "نبي": "prophet", "اسم": "name",
            ]
            if question {
                for (index, word) in ws.enumerated()
                where abs(index - you) <= 4 {
                    if let focus = attributes[word] { return focus }
                }
            }
            // وصف ملاصق للمخاطب ولو بنفي بينهما: «انت مو سني»
            // و«سني انت ولا شيعي»؛ وصف بعيد («انت متأكد أن
            // السني على حق») سؤال عن غيره لا عن هويته.
            let labels: [String: String] = [
                "مسلم": "religion", "سني": "sect",
                "شيعي": "sect", "سلفي": "sect", "صوفي": "sect",
                "اشعري": "sect", "انسان": "nature",
                "ادمي": "nature", "برنامج": "nature",
                "بشر": "nature", "تطبيق": "nature",
                "معصوم": "nature", "عالم": "nature",
            ]
            if question {
                for (index, word) in ws.enumerated()
                where abs(index - you) <= 2 {
                    if let focus = labels[word] { return focus }
                }
            }
            if ws.contains("شنو") || ws.contains("منو")
                || ws.first == "من" || ws.contains("عرف") {
                return "who"
            }
            return nil
        }
        if let focus = identityFocus() {
            return Result(kind: .identity(focus))
        }
        // خريطة تغطية المكتبة: سؤال عن كتبه ومجالاته ونقصه،
        // لا سؤال حكم في مجال («شنو حكم الصلاة بالفقه» للكتب)
        // ولا سؤال عن كتاب بعينه. آلية: قرينة تغطية (ناقصك/
        // تغطيتك/عندك كتب/شنو عندك) أو «تعرف» مع اسم مجال،
        // والمجال من كلماته لا عبارة محفوظة واحدة.
        let coverageDomains: [(String, [String])] = [
            ("quran", ["تفسير", "القران", "قران"]),
            ("hadith", ["حديث", "احاديث", "مصطلح"]),
            ("creed", ["عقيده", "توحيد"]),
            ("fiqh", ["فقه", "اصول الفقه"]),
            ("sira", ["سيره", "صحابه"]),
            ("purification", ["تزكيه", "اخلاق", "اداب"]),
            ("sects", ["فرق", "ردود"]),
            ("language", ["نحو", "لغه", "معجم"]),
            ("afterlife", ["قبر", "اخره", "قيامه"]),
        ]
        let coverageFocus = coverageDomains.first {
            $0.1.contains { value.contains($0) }
        }?.0
        let rulingCue = ["حكم", "يجوز", "حرام", "حلال", "قال", "يقول"]
            .contains { value.contains($0) }
        if !rulingCue, ws.count <= 10,
           has(["ناقصك", "شنو ناقص", "تغطيتك", "عندك كتب",
                "شنو عندك", "كتبك شنو", "مكتبتك شنو"])
            || (coverageFocus != nil
                && has(["تعرف", "عندك", "تغطيه", "كتب"])) {
            return Result(kind: .coverage(coverageFocus))
        }
        if short, has(["ماذا تستطيع", "شنو تكدر", "شو بتقدر", "ما قدراتك",
                       "شنو تسوي", "ماذا تفعل", "كيف تساعدني", "شنو تعرف تسوي"]) {
            return Result(kind: .capabilities)
        }
        if value == "يا شيخ" || value == "شيخ" { return Result(kind: .call) }
        if let hit = socialHit(["انا اسف", "اعتذر", "سامحني",
                                "اسف"]) {
            if hit.rest.isEmpty || (hit.complement && !hit.cue) {
                return Result(kind: .apology)
            }
            if hit.cue {
                return Result(kind: .socialWithQuestion(
                    "apology", hit.rest))
            }
        }
        if let hit = socialHit(["احسنت", "رائع", "عظيم",
                                "ممتاز"]) {
            if hit.rest.isEmpty || (hit.complement && !hit.cue) {
                return Result(kind: .praise)
            }
            if hit.cue {
                return Result(kind: .socialWithQuestion(
                    "praise", hit.rest))
            }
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
        if let hit = socialHit([
            "مبسوط هوايه", "تعبان اليوم", "ضايج هوايه", "انا تعبان",
            "انا زعلان", "انا حزين", "انا فرحان", "انا مبسوط",
            "انا ملان", "انا ضايج", "انا مقهور", "انا خايف",
            "انا قلقان", "احس بملل", "ضايج اليوم", "انا متضايق",
            "متضايق", "انا مخنوق", "تعبان نفسيا", "ما مرتاح",
        ]) {
            if hit.cue {
                return Result(kind: .socialWithQuestion(
                    "feelings", hit.rest))
            }
            if hit.rest.isEmpty || hit.complement {
                return Result(kind: .feelings(original))
            }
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
        "جكاره", "دخان",
        // عبادة وحال بلا لفظ حكم: «رمضان قرب» و«كفارة يمينه».
        // «العمره» معرفة فقط حتى لا تلتقط «عمره ثلاثين» عمراً،
        // ولا «مسجد» فمكانه واقعة ويب، ولا «جنب» فهو جانب أيضاً.
        "رمضان", "تراويح", "سحور", "كفاره", "نذر", "جنابه",
        "حيض", "نفاس", "تيمم", "اعتكاف", "اضحيه", "عقيقه",
        "صدقه", "العمره", "خفين"]
    /// جذوع عبادة تقبل ضمير ملكية: «صلاته/صيامي/زكاتها» سؤال
    /// دين ولو بلا «حكم/يجوز». الملتبس خارجها عمداً: «دينه»
    /// دين مال، و«حجي» تحية، و«غيبته» غياب عن الدوام،
    /// و«قدرته» قدرة؛ و«حجه» لا تحسم إلا بلفظ صحة معها.
    static let worshipStems = ["صلات", "صيام", "زكات", "وضوء",
        "وضوئ", "عمرت", "كفارت", "توبت", "دعاء", "دعائ",
        "لحيت", "حجاب", "سحور", "حيض", "نفاس", "جنابت",
        "صدقت"]
    /// أفعال عبادة بصيغها: «يصلي وهو جنب» و«نسيت أصلي» دين
    /// بلا اسم عبادة ولا لفظ حكم. «صمت/صامت» خارجها فهي
    /// سكوت، و«غسلت» غسل شيء لا اغتسال، و«دعوت» دعوة ضيف.
    static let worshipVerbs: Set<String> = [
        "يصلي", "تصلي", "اصلي", "نصلي", "صليت", "صلينا", "صلي",
        "يصوم", "تصوم", "اصوم", "نصوم", "صام",
        "يزكي", "تزكي", "ازكي", "يحج", "تحج", "احج", "حججت",
        "يتوضا", "تتوضا", "اتوضا", "نتوضا", "توضات", "توضيت",
        "يغتسل", "تغتسل", "اغتسل", "اغتسلت",
        "يفطر", "تفطر", "افطر", "افطرت",
        "ينذر", "نذرت", "يعتمر", "اعتمر", "يعتكف", "اعتكف",
        "يستغفر", "استغفر", "استغفرت", "يتوب", "اتوب",
        "يدعو", "تدعو", "ادعو", "يتيمم", "تيمم"]
    static func isReligious(_ normalized: String) -> Bool {
        if WebIntent.hasReligiousGuard(normalized) { return true }
        // مطابقة كلمة كاملة حتى لا تلتقط «دين» في «مدينة»،
        // بعد نزع لواصق حرفية (والصلاة/للصلاة/وصلاته) لا أجزاء
        // كلمات. «والدين» والدون لا دين فلا تنزع واوها.
        let terms = Set(religiousTerms)
        let suffixes: Set<String> = ["ه", "ها", "هم", "هن", "ي",
                                     "نا", "ك", "كم", "كن"]
        let list = words(normalized)
        func variants(_ word: String) -> [String] {
            var out = [word]
            if word != "والدين", word.count > 3,
               word.hasPrefix("و") || word.hasPrefix("ف") {
                out.append(String(word.dropFirst()))
            }
            for base in out {
                for clitic in ["بال", "كال", "لال"] where base.hasPrefix(clitic) {
                    out.append(String(base.dropFirst(clitic.count)))
                }
                if base.hasPrefix("لل"), base.count > 3 {
                    out.append(String(base.dropFirst(2)))
                }
            }
            return out
        }
        for (index, raw) in list.enumerated() {
            for word in variants(raw) {
                let core = word.hasPrefix("ال") && word.count > 3
                    ? String(word.dropFirst(2)) : word
                // «سنة» عام إن جاورها عدد أو إشارة زمن، وسنة
                // نبوية غير ذلك: «هاي السنة» لا تحبس الويب.
                if core == "سنه" {
                    let neighbours = [index > 0 ? list[index - 1] : "",
                                      index + 1 < list.count
                                        ? list[index + 1] : ""]
                    let yearContext = neighbours.contains {
                        $0.contains(where: \.isNumber)
                            || ["هاي", "هذه", "هذا", "كل", "كم",
                                "الماضيه", "الجايه", "الحاليه",
                                "القادمه", "المقبل",
                                // «ثلاثين سنة» مدة وعمر لا سنة نبوية.
                                "عشر", "عشرين", "ثلاثين", "اربعين",
                                "خمسين", "ستين", "سبعين", "ثمانين",
                                "تسعين", "ميه", "مئه", "الف"].contains($0)
                    }
                    if yearContext { continue }
                }
                if terms.contains(word) || terms.contains(core)
                    || worshipVerbs.contains(word)
                    || worshipVerbs.contains(core) {
                    return true
                }
                for stem in worshipStems where word.hasPrefix(stem) {
                    if suffixes.contains(String(word.dropFirst(stem.count))) {
                        return true
                    }
                }
            }
        }
        // «حجه» حجة كلام أو حجّه: لا دين إلا بلفظ صحة وقبول.
        let ws = Set(list)
        let hajjPossessive = !ws.isDisjoint(with: ["حجه", "حجها",
                                                   "حجهم", "حجنا"])
        let validity = !ws.isDisjoint(with: ["صحيح", "صحيحه", "تصح",
            "يصح", "مقبول", "مقبوله", "باطل", "باطله", "يجزي",
            "تجزي", "ينقبل"])
        return hajjPossessive && validity
    }
}

// MARK: - عقل متعدد الأدوار (ترقية 23:14)
//
// ذاكرة محادثة دائمة على الجهاز + تحليل قصد أعمق + تخطيط بحث +
// ترتيب أدلة وتحقق ذاتي + حوار عام متنوع + اختبار تكيفي.
// قواعد معلنة في الكود الخاص فوق النواة العصبية الخاصة،
// لا شرح ديني من خارج نصوص الكتب. فهمه الحر أضيق من نموذج
// لغوي بصراحة، لكنه لا يرمي مقطعاً عشوائياً على كل كلام.

/// تقدم موضوع واحد في منهج «شيخ»: دروس واختبارات وسلسلة
/// صواب وفاصل مراجعة متباعدة. أرقام حقيقية من أفعال المستخدم
/// وحده، تُحفظ على جهازه، ولا تولّد حكماً ولا نصاً دينياً.
struct SheikhTopicProgress: Codable {
    var topic: String
    var lessons = 0
    var quizzes = 0
    var correct = 0
    var streak = 0
    var intervalDays = 0.0
    var lastAt = 0.0
    var dueAt = 0.0
}

/// منهج درساً درساً: موضوع لكل درس/اختبار، ومراجعة تستحق
/// بفاصل يتسع مع الصواب المتتابع (يوم، 3، 7، 14، 30) ويعود
/// قريباً عند الخطأ، فلا يضيع ما تعلمه ولا يُراجع ما أتقنه
/// كل يوم. منطق نقي قابل للاختبار بلا واجهة ولا شبكة.
enum SheikhCurriculum {
    static let cap = 60
    static let intervals: [Double] = [1, 3, 7, 14, 30]

    /// مفتاح الموضوع: تجريد ألفاظ الطلب حتى يجتمع «درس
    /// التوحيد» و«اختبرني في التوحيد» في سجل واحد.
    static func key(_ topic: String) -> String {
        let triggers: Set<String> = ["درس", "اختبرني", "اختبار",
            "علمني", "امتحني", "في", "عن", "باب", "يا", "شيخ",
            "اريد", "أريد", "كمل", "اكمل", "التالي"]
        let words = SheikhDialogue.words(LibraryStore.normalized(topic))
            .filter { !triggers.contains($0) }
        let joined = words.joined(separator: " ")
        return joined.isEmpty
            ? LibraryStore.normalized(topic) : joined
    }

    private static func upsert(_ list: [SheikhTopicProgress],
                               topic: String, now: Double,
                               _ change: (inout SheikhTopicProgress) -> Void)
        -> [SheikhTopicProgress] {
        var list = list
        let key = key(topic)
        if let index = list.firstIndex(where: { $0.topic == key }) {
            change(&list[index])
            list[index].lastAt = now
        } else {
            var fresh = SheikhTopicProgress(topic: key, lastAt: now,
                                            dueAt: now)
            change(&fresh)
            list.append(fresh)
        }
        if list.count > cap {
            list.sort { $0.lastAt > $1.lastAt }
            list = Array(list.prefix(cap))
        }
        return list
    }

    static func recordLesson(_ list: [SheikhTopicProgress],
                             topic: String, now: Double)
        -> [SheikhTopicProgress] {
        upsert(list, topic: topic, now: now) { progress in
            progress.lessons += 1
            // درس جديد يستحق اختباراً قريباً إن لم يكن مجدولاً.
            if progress.quizzes == 0 { progress.dueAt = now }
        }
    }

    static func recordQuiz(_ list: [SheikhTopicProgress],
                           topic: String, correct: Bool, now: Double)
        -> [SheikhTopicProgress] {
        upsert(list, topic: topic, now: now) { progress in
            progress.quizzes += 1
            if correct {
                progress.correct += 1
                progress.streak += 1
                let step = min(progress.streak - 1, intervals.count - 1)
                progress.intervalDays = intervals[max(0, step)]
            } else {
                progress.streak = 0
                progress.intervalDays = 0.25
            }
            progress.dueAt = now + progress.intervalDays * 86400
        }
    }

    /// المستحق للمراجعة الآن، الأقدم استحقاقاً أولاً.
    static func dueTopics(_ list: [SheikhTopicProgress], now: Double)
        -> [SheikhTopicProgress] {
        list.filter { $0.dueAt <= now }
            .sorted { $0.dueAt < $1.dueAt }
    }

    static func reviewIntent(normalized: String) -> Bool {
        // من سجل تقدمه وحده، وبطلب مثبت لا احتواء عبارة:
        // «شنو الدروس المستحقة عليّ/عندي مراجعة مستحقة/وين
        // وصلت بدروسي» تعمل، و«لا أريد مراجعة اليوم» و«ما
        // معنى مراجعة اليوم» و«قال لي شنو أراجع» لا تخطف.
        SheikhDialogue.affirmedAsk(normalized: normalized, phrases: [
            ["شنو", "اراجع"], ["ماذا", "اراجع"],
            ["شنو", "علي", "اراجع"], ["مراجعه", "اليوم"],
            ["وين", "وصلت", "بالدروس"], ["وين", "وصلت", "بالمنهج"],
            ["وين", "وصلت", "بدروسي"], ["تقدمي", "بالدروس"],
            ["تقدمي", "في", "الدروس"], ["شنو", "تقدمي"],
            ["شنو", "دروسي"], ["دروس", "مستحقه"],
            ["الدروس", "المستحقه"], ["مراجعه", "مستحقه"],
            ["شنو", "المستحق"],
        ])
    }

    static func reviewReply(_ list: [SheikhTopicProgress],
                            now: Double) -> String {
        guard !list.isEmpty else {
            return "لا درس مسجل بعد يا شيخ، فلا مراجعة مستحقة. قل «درس التوحيد» نبدأ من كتبك، وبعدها أختبرك وأجدول مراجعتك بحسب جوابك."
        }
        let due = dueTopics(list, now: now)
        let lessons = list.reduce(0) { $0 + $1.lessons }
        let quizzes = list.reduce(0) { $0 + $1.quizzes }
        let correct = list.reduce(0) { $0 + $1.correct }
        var lines = ["منهجك على جهازك يا شيخ: \(SheikhEntityPolicy.counted(list.count, one: "موضوع واحد", two: "موضوعان", few: "موضوعات", many: "موضوعاً", hundred: "موضوع"))، \(SheikhEntityPolicy.counted(lessons, one: "درس واحد", two: "درسان", few: "دروس", many: "درساً", hundred: "درس"))، أجبت \(correct) من \(SheikhEntityPolicy.counted(quizzes, one: "اختبار واحد", two: "اختبارين", few: "اختبارات", many: "اختباراً", hundred: "اختبار"))."]
        if due.isEmpty {
            let next = list.min { $0.dueAt < $1.dueAt }
            let days = next.map {
                max(1, Int((($0.dueAt - now) / 86400).rounded(.up)))
            } ?? 1
            lines.append("لا مراجعة مستحقة الآن؛ أقربها «\(next?.topic ?? "")» بعد نحو \(SheikhEntityPolicy.counted(days, one: "يوم واحد", two: "يومين", few: "أيام", many: "يوماً", hundred: "يوم")). قل «درس» بموضوع جديد أو «اختبرني في \(next?.topic ?? "")» إن أردت التقديم.")
        } else {
            lines.append("مستحق للمراجعة الآن (\(due.count)):")
            for progress in due.prefix(5) {
                lines.append("• «\(progress.topic)»: دروس \(progress.lessons)، صواب \(progress.correct) من \(progress.quizzes). قل «اختبرني في \(progress.topic)».")
            }
        }
        return lines.joined(separator: "\n")
    }

    /// سطر تقدم موضوع واحد بعد درس أو اختبار.
    static func progressLine(_ list: [SheikhTopicProgress],
                             topic: String) -> String? {
        guard let progress = list.first(where: { $0.topic == key(topic) })
        else { return nil }
        return "تقدمك في «\(progress.topic)»: دروس \(progress.lessons)، صواب \(progress.correct) من \(SheikhEntityPolicy.counted(progress.quizzes, one: "اختبار واحد", two: "اختبارين", few: "اختبارات", many: "اختباراً", hundred: "اختبار")). اسألني «شنو أراجع اليوم» لجدول مراجعتك."
    }
}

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
    /// تقدم المنهج لكل موضوع وجدولة مراجعته؛ اختياري حتى لا
    /// تنكسر ذاكرة محفوظة من نسخة أقدم عند فك ترميزها.
    var curriculum: [SheikhTopicProgress]? = nil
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

    /// يصحح المعلن في `typoFixes` فقط ويعلنه. القرب العام
    /// بمسافة تحرير واحدة من مفردات صغيرة كان يعيد كتابة
    /// كلمات صحيحة («الشرح/الشرط» شركاً، «الرضا» ربا،
    /// «الوضوح» وضوءاً) ويمحو اللواصق والضمائر («بالصلاة»،
    /// «دليله»، «وبعدين») ثم يعلنها خطأً إملائياً، فيكسر
    /// السياق ويقلب المعنى. لا قاموس كلمات صحيحة عندنا،
    /// فالقرب وحده ليس دليل خطأ أبداً.
    static func corrected(_ normalized: String) -> (text: String, fixes: [String]) {
        var fixes: [String] = []
        // اللواصق لا تخفي الخطأ المعلن: «اللحيت/والزكات» خطأ
        // «لحيت/زكات» نفسه بأداة تعريف أو واو، فيصحح الجذع
        // المعلن وحده وتبقى اللاصقة، ويعلن كما كتبه.
        // بلا واو/فاء عارية: «وصلات» كلمة صحيحة لا واو و«صلات».
        let prefixes = ["وال", "فال", "بال", "لال", "ال"]
        let out = SheikhDialogue.words(normalized).map { word -> String in
            if let fixed = typoFixes[word] {
                fixes.append("\(word)←\(fixed)"); return fixed
            }
            for prefix in prefixes where word.hasPrefix(prefix) {
                let stem = String(word.dropFirst(prefix.count))
                if let fixed = typoFixes[stem] {
                    let whole = prefix + fixed
                    fixes.append("\(word)←\(whole)"); return whole
                }
            }
            return word
        }
        return (out.joined(separator: " "), fixes)
    }

    // MARK: كيانات وموضوع

    /// إطار السؤال والمجاملة وأفعال الطلب والنقل والزمن: ليست
    /// كيانات. الكيانات تغذي استعلامات البحث وذاكرة الكلمات،
    /// فدخول «قال صديقي أمس/أريد أعرف/شكراً» فيها يلوث البحث
    /// ويطرد الموضوع الحقيقي من سقف الستة وذاكرة الأربعة
    /// والعشرين. المحتوى (اسم وشرط حكم كالمريض والمضطر) يبقى.
    static let entityStop: Set<String> = [
        "شنو", "ليش", "شلون", "كيف", "ماذا", "ما", "هل", "من", "هو",
        "هي", "في", "عن", "علي", "الي", "حكم", "يجوز", "حلال", "حرام",
        "ناقشني", "هات", "الدليل", "دليل", "اشرح", "اكثر", "يعني",
        "اريد", "ابحث", "قل", "يا", "شيخ", "السلام", "عليكم",
        "واذا", "اذا", "بس", "لا", "مو", "هذا", "هذه", "ذلك",
        "الفرق", "بين", "وين", "متي", "شكد", "كم", "منو", "لماذا",
        "معني", "كلمه", "كلمات", "عباره", "جمله", "لفظ", "موضوع",
        "شرح", "شرحك", "جواب", "اجابه", "سوال", "قصدي", "اقصد",
        "اعرف", "اريدك", "تشرحلي", "اشرحلي", "كلمني", "تكلمني",
        "تتكلم", "تكلم", "تحكي", "احكي", "قال", "يقول", "قالوا",
        "قلت", "سالني", "يسالني", "سالتك", "قريت", "قرات", "سمعت",
        "شفت", "تذكر", "تتذكر", "اني", "انا", "انت", "احنا",
        "اخوي", "اخي", "صديقي", "صاحبي", "واحد", "وحده", "عند",
        "كنت", "كان", "كانت", "يكون", "صار", "هم", "همين",
        "اليوم", "امس", "ليل", "هسه", "بعدين", "شكرا", "جزيلا",
        "سمحت", "ممكن", "لو", "فضلا", "تعبان", "زعلان", "حزين",
        "فرحان", "مبسوط", "ضايج", "خايف", "قلقان", "شلونك",
        "شخبارك", "اخبارك", "احب", "اكره", "احتاج", "لازم",
        "كتاب", "تفصيل", "طويل", "قصير", "مختصر", "مفصل",
        "رضي", "عنهما", "عنه", "عنها", "عنهم", "عليه", "عليها",
        "وسلم", "غير", "ليس", "ليست", "موش", "ولا", "ابدا",
        "جدا", "هوايه", "كثير", "قليل", "لكن", "بل", "زين",
        "طيب", "عاد", "چا", "جا", "اي", "نعم", "تمام", "صحيح",
        "غلط", "ثابت", "ثابته", "هيج", "هيك", "صدك", "عود",
        "راح", "تصير", "يصير", "الكاه", "القاه", "امر", "سالفه",
        "شغله", "حاجه", "شي", "شيء", "كذا", "رايك", "رايي", "كلام",
    ]

    /// كيانات المحتوى بترتيب ورودها: المنفي والمصحح عنه
    /// («مو قصدي الخمر، قصدي الموسيقى» و«أقصد الزكاة مو
    /// الصدقة» و«غير الخمر» و«لا تتكلم عن الربا») لا يدخل
    /// البحث ولا الذاكرة، و«مو بس» حصر مثبت يدخل. ضمير
    /// الإطار المتصل («حكمها/دليله/سيرتها») مرجع لا كيان،
    /// وصيغة الترضي والصلاة على النبي ﷺ ليست موضوعاً،
    /// والمكرر بلواصقه («الخمر والخمر/الذهب بالذهب») واحد.
    static func entities(from text: String) -> [String] {
        let words = SheikhDialogue.words(LibraryStore.normalized(text))
        func forms(_ word: String) -> [String] {
            var out = [word]
            for prefix in ["وال", "فال", "بال", "لل"]
            where word.hasPrefix(prefix)
                && word.count - prefix.count >= 2 {
                out.append(String(word.dropFirst(prefix.count)))
            }
            if word.hasPrefix("ال"), word.count > 4 {
                out.append(String(word.dropFirst(2)))
            }
            if word.count > 2, let first = word.first,
               first == "و" || first == "ف" {
                out.append(String(word.dropFirst()))
            }
            return out
        }
        func isStop(_ word: String) -> Bool {
            forms(word).contains { entityStop.contains($0) }
                || pronouns.contains(word)
                || hasPronounReference([word])
        }
        func stemKey(_ word: String) -> String {
            var value = word
            for prefix in ["وال", "فال", "بال", "لل", "ال"]
            where value.hasPrefix(prefix)
                && value.count - prefix.count >= 2 {
                value = String(value.dropFirst(prefix.count))
                break
            }
            return value
        }
        let negators: Set<String> = ["مو", "موش", "لا", "ما",
                                     "ليس", "ليست"]
        var seen: [String] = []
        var seenKeys: Set<String> = []
        var skipSegment = false   // بعد «مو قصدي» حتى المثبت
        var skipNextContent = 0   // «مو الصدقة/غير الخمر»
        var negatedTalk = false   // «لا تتكلم عن الربا»
        var index = 0
        while index < words.count {
            let word = words[index]
            let previous = index > 0 ? words[index - 1] : ""
            let next = index + 1 < words.count ? words[index + 1] : ""
            // صيغة ترضٍّ أو صلاة: تخطَّ الصيغة كلها لا الاسم
            // وحده، و«الله» خارجها كيان يبقى («الحلف بالله»).
            if (word == "رضي" || word == "صلي"), next == "الله" {
                index += 2
                while index < words.count,
                      ["عنه", "عنها", "عنهما", "عنهم", "عليه",
                       "عليها", "وسلم"].contains(words[index]) {
                    index += 1
                }
                continue
            }
            if word == "قصدي" || word == "اقصد" {
                skipSegment = negators.contains(previous)
                index += 1
                continue
            }
            if skipSegment {
                if ["بس", "لكن", "بل"].contains(word) {
                    skipSegment = false
                }
                index += 1
                continue
            }
            if ["تتكلم", "تحكي", "تكلم", "تكلمني"].contains(word),
               negators.contains(previous) {
                negatedTalk = true
                index += 1
                continue
            }
            if word == "عن" {
                // «لا أريد كلام عن الربا» ك«لا تتكلم عن الربا»:
                // نفي قريب قبل «عن» وبينهما طلب أو كلام.
                let back = words[max(0, index - 3)..<index]
                if negatedTalk
                    || ["مو", "موش", "ليس", "غير"].contains(previous)
                    || (back.contains(where: {
                            ["لا", "مو", "موش"].contains($0)
                        }) && back.contains(where: {
                            ["اريد", "تتكلم", "تحكي", "كلام",
                             "موضوع"].contains($0)
                        })) {
                    negatedTalk = false
                    skipNextContent = 1
                    index += 1
                    continue
                }
            }
            // نفي الاسم نفسه: ما بعده مباشرة منفي، إلا حصر
            // «مو بس» أو ضمير أو حرف («غير أن») فلا نفي لاسم.
            if ["مو", "موش", "ليس", "ليست", "غير"].contains(word),
               next.count > 2, !isStop(next),
               !["بس", "فقط"].contains(next) {
                skipNextContent = 1
                index += 1
                continue
            }
            if word.count > 2, !isStop(word) {
                if skipNextContent > 0 {
                    skipNextContent -= 1
                    index += 1
                    continue
                }
                let key = stemKey(word)
                if !seenKeys.contains(key) {
                    seenKeys.insert(key)
                    seen.append(word)
                    if seen.count >= 6 { break }
                }
            }
            index += 1
        }
        return seen
    }

    // MARK: تصحيح قصد وتفضيل صريح

    /// «لا أقصد هذا، أقصد كذا» / «مو قصدي كذا، قصدي كذا»:
    /// يرجع المقصود المثبت فعلاً ليُعالج، ويسجل التصحيح في
    /// الذاكرة. المنفي وحده («مو قصدي الخمر») ليس مقصوداً أبداً:
    /// يُسأل عن المقصود ولا يُعالج المنفي. والذكر لا تصحيح:
    /// سؤال معنى («شنو معنى قصدي»)، أو منقول («قال الشيخ
    /// قصدي»)، أو كلمة تحملها جزئياً («مقصدي/أقصدك»)، أو
    /// تمهيد اعتذار قبل سؤال («ما أقصد أزعجك بس شنو حكم…»)
    /// يمر بالتوجيه العادي. بلا هذا كان التصحيح يسبق كل شيء
    /// فيقلب المنفي مقصوداً ويخطف سؤال المعنى والاعتذار.
    static func correctionIntent(normalized: String,
                                 original: String) -> String?? {
        _ = normalized
        let words: [String] = original.components(
            separatedBy: CharacterSet.whitespacesAndNewlines.union(
                CharacterSet(charactersIn: "،,.؟?؛:«»\"()")))
            .filter { !$0.isEmpty }
        let plain: [String] = words.map { LibraryStore.normalized($0) }
        // علامة كلمة كاملة، بواو/فاء لاصقة فقط («وقصدي»)؛
        // «مقصدي/بقصدي/أقصدك» ليست علامة.
        var markers: [Int] = []
        for index in plain.indices {
            var word = plain[index]
            if word.count > 4, word.hasPrefix("و") || word.hasPrefix("ف") {
                word = String(word.dropFirst())
            }
            if word == "قصدي" || word == "اقصد" {
                markers.append(index)
            }
        }
        guard let first = markers.first else { return nil }
        let negators: Set<String> = ["لا", "ما", "مو", "موش", "ليس"]
        func isNegated(_ index: Int) -> Bool {
            index > 0 && negators.contains(plain[index - 1])
        }
        var affirmed: [Int] = []
        var negated: [Int] = []
        for index in markers {
            if isNegated(index) { negated.append(index) }
            else { affirmed.append(index) }
        }
        // ذكر لا تصحيح، ما لم توجد بنية تصحيح صريحة (منفي ثم
        // مثبت) فهي تحسم ولو سبقها سؤال معنى أو نقل.
        if negated.isEmpty {
            let before: [String] = Array(plain[..<first])
            if before.contains("معني") { return nil }
            if first > 0, ["شنو", "ماذا", "هل", "كيف", "ليش",
                           "لماذا"].contains(plain[first - 1]) {
                return nil
            }
            let reportWords: Set<String> = ["قال", "يقول", "قالوا",
                                            "قلت", "يقولون"]
            for index in before.indices
            where reportWords.contains(before[index])
                && first - index <= 3 {
                return nil
            }
        }
        // مقطع ما بعد علامة، حتى العلامة التالية إن وجدت.
        func segment(after index: Int) -> [String] {
            var end = words.count
            for marker in markers where marker > index {
                end = marker
                break
            }
            return Array(words[(index + 1)..<end])
        }
        func plainSegment(after index: Int) -> [String] {
            segment(after: index).map { LibraryStore.normalized($0) }
        }
        func finish(_ intended: [String]) -> String?? {
            let joined = intended.joined(separator: " ")
                .trimmingCharacters(in: .whitespaces)
            if joined.isEmpty || ["هذا", "هذه", "ذلك"].contains(
                LibraryStore.normalized(joined)) {
                return .some(nil) // تصحيح بلا مقصود: اسأل ولا تخمن
            }
            return .some(joined)
        }
        // «بس/لكن/بل» داخل مقطع: ما بعدها إما سؤال رئيس بعد
        // تمهيد، أو بديل مثبت عن منفي («لا أقصد الخمر بس
        // الموسيقى»). يرجع موضعها إن وجدت.
        func pivot(in segmentPlain: [String]) -> Int? {
            for index in segmentPlain.indices
            where ["بس", "لكن", "بل"].contains(segmentPlain[index]) {
                return index
            }
            return nil
        }
        if let last = affirmed.last {
            var intended = segment(after: last)
            var intendedPlain = plainSegment(after: last)
            // «قصدي يعني كذا»: يعني شرح لا موضوع.
            if intendedPlain.first == "يعني" {
                intended = Array(intended.dropFirst())
                intendedPlain = Array(intendedPlain.dropFirst())
            }
            // «قصدي مو الخمر»: موضوع منفي وحده، فاسأل؛ وإن
            // جاء بديل بعد «بس» فهو المقصود.
            if let head = intendedPlain.first,
               ["مو", "موش", "ليس"].contains(head) {
                if let at = pivot(in: intendedPlain) {
                    return finish(Array(intended[(at + 1)...]))
                }
                return .some(nil)
            }
            return finish(intended)
        }
        // منفي فقط: استثناء مثبت («ما أقصد إلا الموسيقى») أو
        // بديل بعد «بس»، أو تمهيد اعتذار قبل سؤال فيمر عادياً،
        // وإلا سؤال عن المقصود ولا معالجة للمنفي.
        guard let last = negated.last else { return nil }
        let intended = segment(after: last)
        let intendedPlain = plainSegment(after: last)
        if let head = intendedPlain.first,
           head == "الا" || head == "غير" {
            return finish(Array(intended.dropFirst()))
        }
        if let at = pivot(in: intendedPlain), at + 1 < intended.count {
            let afterPlain = Array(intendedPlain[(at + 1)...])
            if let head = afterPlain.first,
               ["شنو", "ماذا", "هل", "كيف", "ليش", "لماذا"]
                   .contains(head) {
                return nil
            }
            return finish(Array(intended[(at + 1)...]))
        }
        return .some(nil)
    }

    /// مواضع عبارات أمر مُثبتة فعلاً: مطابقة كلمات لا جزئية داخل
    /// كلمة، ونفي في الكلمتين قبلها («لا أريد جواب قصير/مو
    /// باللهجة») يلغيها، وسؤال معنى قبلها («شنو يعني امسح
    /// ذاكرتك/ما معنى اختصر/كيف اختصر») ذكرٌ لا أمر فلا يُنفذ.
    /// بلا هذا كان النفي يحفظ التفضيل المعاكس، وسؤال المعنى
    /// يمسح الذاكرة أو يحفظ حقيقة لم يطلبها.
    static func affirmedCommands(
        normalized: String, phrases: [[String]]
    ) -> [(index: Int, phrase: Int)] {
        let words = SheikhDialogue.words(normalized)
        let negators: Set<String> = ["لا", "ما", "مو", "موش", "ليس",
                                     "بدون", "بلا", "ابدا", "ولا"]
        let mention: Set<String> = ["شنو", "هل", "كيف", "ليش",
                                    "لماذا", "ماذا", "معني"]
        var found: [(index: Int, phrase: Int)] = []
        for (phraseIndex, phrase) in phrases.enumerated()
        where !phrase.isEmpty && phrase.count <= words.count {
            for start in 0...(words.count - phrase.count) {
                var matches = true
                for offset in phrase.indices {
                    let word = words[start + offset]
                    // اللاصقة احتمال لا حتم: نزع الواو دائماً
                    // كان يجعل «وقف» قفاً فلا يعرف «وقف الصوت».
                    var forms = [word]
                    if offset == 0, word.count > 2,
                       word.hasPrefix("و") || word.hasPrefix("ف") {
                        forms.append(String(word.dropFirst()))
                    }
                    if !forms.contains(where: {
                        $0.hasPrefix(phrase[offset])
                    }) {
                        matches = false; break
                    }
                }
                guard matches else { continue }
                if words[..<start].contains(where: {
                    mention.contains($0)
                }) { continue }
                // إطار الكلام قبل الأمر: المنقول عن غيره
                // («صديقي قال لي امسح ذاكرتك») والافتراضي
                // («لو قلت امسح ذاكرتك/فرضاً قلت لك اختصر»)
                // حكاية لا أمر، ومسح الذاكرة وحفظ الحقيقة
                // وتثبيت التفضيل لا تنفذ من حكاية. «قلت لك»
                // و«لو سمحت/لو تكدر» و«أنا أقولك» بعد الحكاية
                // أمره هو فيعمل، و«قلت لأخوي» حكاية عنه.
                let before = Array(words[..<start])
                var frame = -1, own = -1
                for index in before.indices {
                    let word = before[index]
                    let next = index + 1 < before.count
                        ? before[index + 1] : ""
                    if ["قال", "يقول", "قالوا", "يقولون",
                        "سالني", "يسالني", "سالوني"].contains(word)
                        || (word == "طلب" && next == "مني")
                        || (["قلت", "اقول"].contains(word)
                            && next.hasPrefix("ل")
                            && next != "لك") {
                        frame = index
                    }
                    if ["فرضا", "افترض"].contains(word)
                        || (["لو", "اذا"].contains(word)
                            && !["سمحت", "تكدر", "تقدر", "ممكن"]
                                .contains(next)) {
                        frame = index
                    }
                    // صوته هو بعد الحكاية يعيد الأمر له، إلا
                    // إن كان داخل الافتراض نفسه («لو قلت/لو
                    // أطلب منك امسح») فلا يخرج منه.
                    let prev = index > 0 ? before[index - 1] : ""
                    if !["لو", "اذا", "فرضا", "افترض"].contains(prev),
                       ["اقولك", "امرك"].contains(word)
                        || (word == "اقول"
                            && (next == "لك"
                                || !next.hasPrefix("ل")))
                        || (word == "قلت" && next == "لك")
                        || (word == "اطلب" && next == "منك") {
                        own = index
                    }
                }
                if frame > own { continue }
                // سؤال اختيار بعد الأمر («امسح ذاكرتك لو لا؟»)
                // استشارة لا تنفيذ.
                let end = start + phrase.count
                if end + 1 < words.count,
                   ["لو", "او"].contains(words[end]),
                   words[end + 1] == "لا" { continue }
                var negated = false
                let beforeStart = max(0, start - 2)
                for index in beforeStart..<start
                where negators.contains(words[index]) {
                    if index + 1 == start {
                        negated = true
                    } else {
                        // نفي بفاصل كلمة لا يلغي إلا إن كان الفاصل
                        // فعل طلب («لا أريد جواب قصير/لا تكلمني
                        // بالفصحى»)؛ أما «مو باللهجة، بالفصحى»
                        // فالفاصل هو البديل المنفي نفسه، والمثبت
                        // بعده يبقى مثبتاً، و«لا بأس» إباحة.
                        let between = words[index + 1]
                        let requestWords: Set<String> = [
                            "اريد", "اريدك", "لازم", "يحتاج",
                            "احتاج", "يكون", "يصير", "تصير",
                        ]
                        if requestWords.contains(between)
                            || (between.hasPrefix("ت")
                                && between.count > 2) {
                            negated = true
                        }
                    }
                }
                if !negated {
                    found.append((index: start, phrase: phraseIndex))
                }
            }
        }
        return found
    }

    /// قرار أمر تطبيق نقي: آخر أمر مثبت بترتيب الكلام، لا أول
    /// قاعدة جزئية. «مو افتح المكتبة، افتح الويب» كان يفتح
    /// المكتبة، و«مو اسكت/شنو يعني اسكت» يوقفان النطق،
    /// و«قاطع الطريق/تراجع العلماء/الإعدادات شنو بيها» أوامر.
    static func appCommand(normalized: String) -> String? {
        let words = SheikhDialogue.words(normalized)
        if words == ["تراجع"] { return "undoHide" }
        // «رجعني» وحدها رجوع، أما «رجعني فلوسي» فليست تنقلاً.
        if words == ["رجعني"] || words == ["رجعني", "هسه"] {
            return "back"
        }
        // تنقل عراقي عام: فعل حركة + وجهة شاشة، بحرف جر ملتصق
        // («للمكتبة») أو منفصل («الى/على/لي»)، لا عبارات محفوظة
        // لكل شاشة. وجهة غير شاشة («وديني للسوق») لا أمر تطبيق.
        let screens: [(String, String)] = [
            ("المكتبه", "openLibrary"), ("الرئيسيه", "home"),
            ("الاعدادات", "openSettings"),
            ("الاعداد", "openSettings"),
            ("المحادثه", "openConversation"), ("الويب", "openWeb"),
        ]
        let navVerbs = ["وديني", "ودني", "خذني", "رجعني", "رجعنا",
                        "انقلني", "حولني", "روح", "ادخل", "افتح",
                        "اعرض"]
        var navRules: [([String], String)] = []
        for verb in navVerbs {
            for (screen, command) in screens {
                let clitic = "لل" + String(screen.dropFirst(2))
                navRules.append(([verb, screen], command))
                navRules.append(([verb, clitic], command))
                for prep in ["الي", "على", "علي", "لي"] {
                    navRules.append(([verb, prep, screen], command))
                    navRules.append(([verb, prep, clitic], command))
                }
            }
        }
        let rules: [([String], String)] = navRules + [
            (["تراجع", "عن", "الحذف"], "undoHide"),
            (["تراجع", "عن", "الاخفاء"], "undoHide"),
            (["رجع", "المحذوف"], "undoHide"),
            (["احذف", "هذه", "الصفحه"], "hidePage"),
            (["احذف", "الصفحه"], "hidePage"),
            (["احذف", "هذا", "المقطع"], "hidePage"),
            (["احذفها"], "hidePage"),
            (["اوقف", "الصوت"], "stopSpeaking"),
            (["وقف", "الصوت"], "stopSpeaking"),
            (["قاطع", "الصوت"], "stopSpeaking"),
            (["قاطع", "الكلام"], "stopSpeaking"),
            (["اسكت"], "stopSpeaking"),
            (["ارجع"], "back"), (["اغلق"], "back"),
            (["اغلاق"], "back"),
            (["افتح", "الرئيسيه"], "home"),
            (["الرئيسيه"], "home"),
            (["افتح", "المكتبه"], "openLibrary"),
            (["المكتبه"], "openLibrary"),
            (["افتح", "الاعدادات"], "openSettings"),
            (["افتح", "الاعداد"], "openSettings"),
            (["الاعدادات"], "openSettings"),
            (["افتح", "المحادثه"], "openConversation"),
            (["كلمني"], "openConversation"),
            (["افتح", "الويب"], "openWeb"),
            (["الويب"], "openWeb"),
        ]
        let question = words.contains {
            ["شنو", "هل", "كيف", "ليش", "لماذا", "ماذا",
             "معني", "وين"].contains($0)
        }
        let affirmed = affirmedCommands(
            normalized: normalized, phrases: rules.map { $0.0 })
            .filter { candidate in
                // اسم شاشة وحده في سؤال ذكر لا أمر.
                if question && rules[candidate.phrase].0.count == 1
                    && ["الرئيسيه", "المكتبه", "الاعدادات",
                        "الويب"].contains(rules[candidate.phrase].0[0]) {
                    return false
                }
                // «لا افتح المكتبة»: نفي الفعل الأطول لا يعيده
                // اسم الشاشة المفرد بعده. البديل المثبت بعد منفي
                // («مو الويب، المكتبة») يبقى لأن الفاصل اسم لا فعل.
                if rules[candidate.phrase].0.count == 1,
                   candidate.index >= 2,
                   ["لا", "ما", "مو", "موش", "ولا"]
                       .contains(words[candidate.index - 2]),
                   ["افتح", "تفتح", "اعرض", "اريد", "ادخل",
                    "روح", "تروح", "وديني", "ودني", "خذني",
                    "رجعني", "رجعنا", "انقلني", "حولني"]
                       .contains(words[candidate.index - 1]) {
                    return false
                }
                return true
            }
        guard let best = affirmed.max(by: {
            $0.index != $1.index ? $0.index < $1.index
                : rules[$0.phrase].0.count
                    < rules[$1.phrase].0.count
        }) else { return nil }
        return rules[best.phrase].1
    }

    static func affirmedVerb(normalized: String,
                             verbs: [String]) -> Bool {
        !affirmedCommands(normalized: normalized,
                          phrases: verbs.map { [$0] }).isEmpty
    }

    static func preferenceIntent(normalized: String) -> String? {
        let rules: [([String], String)] = [
            (["جواب", "قصير"], "جواب مختصر قصير"),
            (["جواب", "مختصر"], "جواب مختصر قصير"),
            (["اختصر"], "جواب مختصر قصير"),
            (["باختصار"], "جواب مختصر قصير"),
            (["بدون", "تطويل"], "جواب مختصر قصير"),
            (["جواب", "طويل"], "جواب مفصل طويل"),
            (["جواب", "مفصل"], "جواب مفصل طويل"),
            (["فصل", "اكثر"], "جواب مفصل طويل"),
            (["طول", "جوابك"], "جواب مفصل طويل"),
            (["طول", "الرد"], "جواب مفصل طويل"),
            (["باللهجه"], "الكلام باللهجة العراقية"),
            (["بالعراقي"], "الكلام باللهجة العراقية"),
            (["احكي", "عراقي"], "الكلام باللهجة العراقية"),
            (["تكلم", "عراقي"], "الكلام باللهجة العراقية"),
            (["بالفصحي"], "الكلام بالفصحى"),
            (["احكي", "فصحي"], "الكلام بالفصحى"),
            (["تكلم", "فصحي"], "الكلام بالفصحى"),
            (["اذكر", "المصدر", "دائما"], "ذكر المصدر دائماً"),
            (["دائما", "اذكر", "المصدر"], "ذكر المصدر دائماً"),
        ]
        // آخر تفضيل مثبت بترتيب الكلام يحسم التصحيح: «مو
        // باللهجة، بالفصحى» فصحى، و«بالفصحى مو باللهجة» فصحى
        // أيضاً لأن المنفي لا يدخل أصلاً.
        let affirmed = affirmedCommands(
            normalized: normalized, phrases: rules.map { $0.0 })
        var best: (index: Int, phrase: Int)? = nil
        for candidate in affirmed {
            if let current = best {
                if candidate.index > current.index
                    || (candidate.index == current.index
                        && rules[candidate.phrase].0.count
                            > rules[current.phrase].0.count) {
                    best = candidate
                }
            } else {
                best = candidate
            }
        }
        guard let best else { return nil }
        return rules[best.phrase].1
    }

    // MARK: تفكيك مركّب ومقارنة وشرط ونفي

    /// سؤال مركّب → أجزاء مستقلة تُعالج واحداً واحداً بخطة معلنة.
    /// محلّل حدود بمواضع الكلمات لا بترتيب قائمة فواصل: الأول
    /// كان يختار أول قاعدة تطابق في أي موضع فلا يعيد فحص الرأس
    /// («هل… وهل… وشنو…» جزآن لا ثلاثة)، ويتخلى عن أكثر من
    /// أربعة كلها، ويرمي «والخمر؟»، ويمزق شرطاً واحداً عند
    /// «ثم/وبعدين/وما» السردية، ويقطع الرابط عند علامة استفهامه.
    /// الحد هنا رأس جزء جديد فعلاً: علامة أو سطر، أو استفهام أو
    /// أمر بعد واو أو «ثم»، و«وما» الاستفهامية الاسمية لا النافية.
    static func splitCompound(original: String) -> [String] {
        // الروابط محجوزة قبل أي تقطيع وتعود حرفياً بعده.
        var urls: [String] = []
        let protected = original.components(
            separatedBy: CharacterSet.whitespaces)
            .map { token -> String in
                guard token.contains("://")
                    || token.hasPrefix("www.") else { return token }
                urls.append(token)
                return "\u{E000}\(urls.count - 1)\u{E001}"
            }.joined(separator: " ")
        var segments: [String] = []
        var current = ""
        for character in protected {
            if "؟?؛;\n".contains(character) {
                segments.append(current); current = ""
            } else {
                current.append(character)
            }
        }
        segments.append(current)

        let questions: Set<String> = [
            "شنو", "هل", "كيف", "شلون", "ليش", "لماذا", "متي",
            "متى", "وين", "اين", "منو", "ماذا", "كم", "شكد",
        ]
        let commands: Set<String> = [
            "اعطني", "عطني", "هات", "جيب", "اختبرني", "علمني",
            "افتح", "ابحث", "اسالني", "تذكر",
        ]
        let maHeads: Set<String> = [
            "حكم", "احكام", "دليل", "معني", "هو", "هي", "الفرق",
            "عقوبه", "سبب", "شروط", "رايك", "الاصل",
        ]
        func norm(_ word: String) -> String {
            LibraryStore.normalized(word).trimmingCharacters(
                in: CharacterSet.alphanumerics.inverted)
        }
        var parts: [String] = []
        for segment in segments {
            let words = segment.components(
                separatedBy: CharacterSet.whitespaces)
                .filter { !$0.isEmpty }
            guard !words.isEmpty else { continue }
            let norms = words.map(norm)
            var start = 0
            var index = 1
            func emit(upTo end: Int) {
                guard end > start else { return }
                parts.append(words[start..<end]
                    .joined(separator: " "))
            }
            while index < words.count {
                let word = norms[index]
                let next = index + 1 < norms.count
                    ? norms[index + 1] : ""
                var boundary: Int? = nil
                var dropConnector = false
                if ["ثم", "وبعدين", "بعدين"].contains(word),
                   questions.contains(next)
                    || commands.contains(next) {
                    boundary = index + 1
                    dropConnector = true
                } else if word.hasPrefix("و"), word.count > 1 {
                    let rest = String(word.dropFirst())
                    if questions.contains(rest)
                        || commands.contains(rest)
                        || (rest == "ما" && maHeads.contains(next))
                        || (rest == "من" && next == "هو") {
                        boundary = index
                    }
                } else if questions.contains(word),
                          index - start >= 3,
                          words.count - index >= 2,
                          questions.contains(norms[start])
                            || commands.contains(norms[start])
                            || norms[start] == "ما" {
                    // إملاء صوتي بلا واو ولا علامة، بشروط صارمة:
                    // شطر قبل كامل برأس سؤال، فلا ينقطع «إذا نسيت
                    // صلاة شنو أسوي» ولا «ما أعرف شنو حكم الربا».
                    boundary = index
                }
                if let boundary, boundary - start >= 2,
                   words.count - boundary >= 1 {
                    emit(upTo: dropConnector ? index : boundary)
                    start = boundary
                    index = boundary + 1
                } else {
                    index += 1
                }
            }
            emit(upTo: words.count)
        }
        var cleaned: [String] = []
        for part in parts {
            var value = part.trimmingCharacters(
                in: .whitespacesAndNewlines)
            let words = value.components(
                separatedBy: CharacterSet.whitespaces)
                .filter { !$0.isEmpty }
            if let first = words.first {
                let firstNorm = norm(first)
                if firstNorm.hasPrefix("و"), firstNorm.count > 1 {
                    let rest = String(firstNorm.dropFirst())
                    if questions.contains(rest)
                        || commands.contains(rest)
                        || ["ما", "من"].contains(rest) {
                        value = ([String(first.dropFirst())]
                            + Array(words.dropFirst()))
                            .joined(separator: " ")
                    }
                }
            }
            // جزء محذوف موجز بعد علامة («ما دليل تحريم الخمر؟
            // والربا؟») يرث إطار السؤال السابق كاملاً بدل رميه
            // صامتاً أو تحويله حكماً: الإطار يستخرج من بنية
            // السابق (ما/شنو + رأس، من هو، هل يجوز، هل…مسند،
            // متى/لماذا + فعل، رأس عراقي مؤخر)، لا من احتواء
            // «حكم» حرفياً فتصير «حكمة» حكماً. الكلام التام
            // والختامي («والله أعلم/وشكراً/وضح لي») لا يرث.
            let valueWords = value.components(
                separatedBy: CharacterSet.whitespaces)
                .filter { !$0.isEmpty }
            let valueNorms = valueWords.map(norm)
            if let previous = cleaned.last, !valueWords.isEmpty,
               valueWords.count <= 4 {
                let prevWords = previous.components(
                    separatedBy: CharacterSet.whitespaces)
                    .filter { !$0.isEmpty }
                let prevNorms = prevWords.map(norm)
                let heads: Set<String> = [
                    "حكم", "حكمه", "دليل", "معني", "عقوبه",
                    "شروط", "سبب", "اصل", "فضل", "اركان",
                    "انواع", "واجبات",
                ]
                var framePrefix: [String] = []
                var frameSuffix: [String] = []
                var frameHead: String? = nil
                if prevNorms.count >= 3,
                   ["ما", "شنو", "ماذا"].contains(prevNorms[0]),
                   heads.contains(prevNorms[1]) {
                    framePrefix = Array(prevWords.prefix(2))
                    frameHead = prevNorms[1]
                } else if prevNorms.count >= 3,
                          prevNorms[0] == "من",
                          ["هو", "هي"].contains(prevNorms[1]) {
                    framePrefix = Array(prevWords.prefix(2))
                } else if prevNorms.count >= 3,
                          prevNorms[0] == "هل",
                          ["يجوز", "يحل", "يصح", "تصح", "يجب"]
                            .contains(prevNorms[1]) {
                    framePrefix = Array(prevWords.prefix(2))
                } else if prevNorms.count >= 3,
                          prevNorms[0] == "هل",
                          let last = prevNorms.last,
                          ["حرام", "حلال", "جائز", "واجب", "فرض",
                           "مكروه", "مستحب", "بدعه", "شرك", "كفر",
                           "صحيح", "باطل"].contains(last) {
                    framePrefix = [prevWords[0]]
                    frameSuffix = [prevWords[prevWords.count - 1]]
                } else if prevNorms.count >= 3,
                          ["متي", "اين", "وين", "لماذا", "ليش"]
                            .contains(prevNorms[0]) {
                    framePrefix = Array(prevWords.prefix(2))
                } else if prevNorms.count >= 3,
                          heads.contains(prevNorms[0]),
                          prevNorms.last == "شنو" {
                    framePrefix = ["ما", prevWords[0]]
                    frameHead = prevNorms[0]
                }
                let firstNorm = valueNorms.first ?? ""
                let startsWaw = firstNorm.hasPrefix("و")
                    && firstNorm.count > 1
                let strippedFirst = startsWaw
                    ? String(firstNorm.dropFirst()) : firstNorm
                let discourse: Set<String> = [
                    "الله", "شكرا", "وضح", "اشرح", "فصل",
                    "جزاك", "بارك", "تمام", "طيب", "حاضر",
                ]
                let pronouns: Set<String> = [
                    "انا", "انت", "هو", "هي", "نحن", "هم", "احنا",
                ]
                let hasQuestion = valueNorms.contains { word in
                    questions.contains(word)
                        || questions.contains(
                            word.hasPrefix("و") && word.count > 1
                                ? String(word.dropFirst()) : word)
                }
                let hasChoice = valueNorms.contains {
                    ["لو", "او", "ام"].contains($0)
                }
                let elliptical = !framePrefix.isEmpty
                    && !hasQuestion && !hasChoice
                    && !discourse.contains(firstNorm)
                    && !discourse.contains(strippedFirst)
                    && !pronouns.contains(firstNorm)
                    && (startsWaw || valueWords.count <= 2)
                if elliptical {
                    var topicWords = valueWords
                    if startsWaw {
                        topicWords[0] = String(
                            topicWords[0].dropFirst())
                    }
                    var prefix = framePrefix
                    if let frameHead, strippedFirst == frameHead {
                        // رأس الإطار في المحذوف نفسه («وشروط
                        // الصوم») فلا يكرر: أداة السؤال وحدها.
                        prefix = Array(framePrefix.prefix(1))
                    }
                    value = (prefix + topicWords + frameSuffix)
                        .joined(separator: " ")
                } else if firstNorm.hasPrefix("وال"),
                          firstNorm.count > 3,
                          firstNorm != "والله" {
                    // واو عطف على جزء تام («والخمر حرام لو
                    // حلال») لا تبقى ملتصقة بموضوعه.
                    var words = valueWords
                    words[0] = String(words[0].dropFirst())
                    value = words.joined(separator: " ")
                }
            }
            if !value.isEmpty { cleaned.append(value) }
        }
        guard cleaned.count >= 2 else { return [] }
        // سقف معلن للكلفة بلا إسقاط محتوى: ما زاد على ثمانية
        // يبقى في الجزء الأخير، لا يُبتلع المركّب كله كما كان.
        if cleaned.count > 8 {
            cleaned = Array(cleaned.prefix(7))
                + [cleaned.dropFirst(7).joined(separator: "؟ ")]
        }
        return cleaned.map { part in
            var value = part
            for (offset, url) in urls.enumerated() {
                value = value.replacingOccurrences(
                    of: "\u{E000}\(offset)\u{E001}", with: url)
            }
            return value
        }
    }

    /// «شنو الفرق بين X وY» → طرفا المقارنة كما كتبهما المستخدم.
    /// تحليل كلمات لا بحث حرفي: «بين» سابقة غريبة («جلست بين
    /// الناس… الفرق بين») لا تسرق البداية، وذيل «يا شيخ/بالدليل/
    /// من حيث/في الحكم» وسؤال ثانٍ لا يلوث الطرف الثاني فيبحث
    /// عنه بألفاظ ليست منه. صيغ «فرق/اختلاف/قارن لي بين» و
    /// «يفرق X عن Y» تعمل، والنفي («لا تقارن/ما أريد مقارنة»)
    /// لا يقارن. واو العطف: «وبين» صريحة أولاً، ثم واو يطابق
    /// رأسها رأس الطرف الأول («أهل السنة والجماعة وأهل البدع»
    /// فالقطع عند وأهل لا والجماعة)، وإلا آخر واو كما كان.
    static func comparison(normalized: String,
                           original: String) -> (String, String)? {
        let nWords = SheikhDialogue.words(normalized)
        var oWords = original.components(
            separatedBy: CharacterSet.whitespacesAndNewlines.union(
                CharacterSet(charactersIn: "؟?،.؛;:«»()[]\"'")))
            .filter { !$0.isEmpty }
        if oWords.count != nWords.count { oWords = nWords }
        let markers: Set<String> = [
            "الفرق", "فرق", "فارق", "الاختلاف", "اختلاف",
            "المقارنه", "مقارنه", "قارن", "قارني", "تقارن",
            "يفرق", "تفرق",
        ]
        var start: Int? = nil
        var anSplit = false
        for index in nWords.indices where markers.contains(nWords[index]) {
            let before = Array(nWords[max(0, index - 3)..<index])
            // نفي صريح للمقارنة لا سؤال «ما الفرق».
            if before.contains("بدون")
                || (before.contains("لا")
                    && ["قارن", "قارني", "تقارن"]
                        .contains(nWords[index]))
                || (!before.filter { ["اريد", "تريد", "ابغي"]
                        .contains($0) }.isEmpty
                    && !before.filter { ["ما", "لا", "مو"]
                        .contains($0) }.isEmpty) {
                return nil
            }
            if ["يفرق", "تفرق"].contains(nWords[index]) {
                start = index + 1
                anSplit = true
                break
            }
            // «بين» بعد العلامة مباشرة أو بعد حشو قصير («قارن لي بين»).
            var found: Int? = nil
            var probe = index + 1
            while probe < nWords.count, probe <= index + 3 {
                if nWords[probe] == "بين" { found = probe + 1; break }
                if !["لي", "لنا", "يا", "شيخ"].contains(nWords[probe]) {
                    break
                }
                probe += 1
            }
            if let found {
                start = found
                break
            }
            // «الفرق X عن Y» بلا بين: عن هي الفاصل.
            if nWords[(index + 1)...].contains("عن") {
                start = index + 1
                anSplit = true
                break
            }
        }
        guard let start, start < nWords.count else { return nil }
        var restN = Array(nWords[start...])
        var restO = Array(oWords[start...])
        // قطع الذيول: وجه مقارنة أو طلب دليل أو مخاطبة أو سؤال
        // ثانٍ بعد الطرفين، لا جزء من اسم الطرف الثاني.
        let tails: [[String]] = [
            ["يا", "شيخ"], ["من", "حيث"], ["في", "الحكم"],
            ["في", "المعني"], ["في", "اللغه"], ["في", "الشرع"],
            ["مع", "الدليل"], ["بالدليل"], ["بدليل"],
            ["لو", "سمحت"], ["من", "فضلك"], ["وشنو"], ["وهل"],
            ["وما", "حكم"], ["رجاء"],
        ]
        var cut = restN.count
        for tail in tails where restN.count > tail.count {
            var at = 2
            while at + tail.count <= restN.count {
                if Array(restN[at..<(at + tail.count)]) == tail {
                    cut = min(cut, at)
                    break
                }
                at += 1
            }
        }
        restN = Array(restN[..<cut])
        restO = Array(restO[..<cut])
        while let last = restN.last,
              ["شنو", "ما", "يا", "شيخ"].contains(last),
              restN.count > 2 {
            restN.removeLast()
            restO.removeLast()
        }
        guard restN.count >= 2 else { return nil }
        func bare(_ word: String) -> String {
            var value = word
            if value.hasPrefix("و"), value.count > 2 {
                value = String(value.dropFirst())
            }
            if value.hasPrefix("ال"), value.count > 3 {
                value = String(value.dropFirst(2))
            }
            return value
        }
        // موضع القطع وبداية الطرف الثاني في الكلمات الأصلية.
        var splitAt: Int? = nil
        var secondAt: Int? = nil
        if anSplit {
            if let at = restN.firstIndex(of: "عن"),
               at > 0, at + 1 < restN.count {
                splitAt = at
                secondAt = at + 1
            }
        } else if let at = restN.firstIndex(of: "وبين"),
                  at > 0, at + 1 < restN.count {
            splitAt = at
            secondAt = at + 1
        } else {
            var candidates: [Int] = []
            for at in restN.indices where at > 0 {
                if restN[at] == "و", at + 1 < restN.count {
                    candidates.append(at)
                } else if restN[at].hasPrefix("و"),
                          restN[at].count >= 3 {
                    candidates.append(at)
                }
            }
            // رأس مكرر يحسم («أهل… وأهل»، «من… ومن»)، وإلا آخر واو.
            let chosen = candidates.first {
                bare(restN[$0] == "و" ? restN[$0 + 1] : restN[$0])
                    == bare(restN[0])
            } ?? candidates.last
            if let chosen {
                splitAt = chosen
                secondAt = restN[chosen] == "و" ? chosen + 1 : chosen
            }
        }
        guard let splitAt, let secondAt,
              splitAt > 0, secondAt < restN.count else { return nil }
        let first = restO[..<splitAt].joined(separator: " ")
        var secondWords = Array(restO[secondAt...])
        if restN[secondAt].hasPrefix("و"), restN[secondAt].count >= 3,
           secondWords[0].hasPrefix("و") {
            secondWords[0] = String(secondWords[0].dropFirst())
        }
        let second = secondWords.joined(separator: " ")
        guard !first.isEmpty, !second.isEmpty else { return nil }
        return (first, second)
    }

    /// أعلام السؤال بمواضع الكلمات لا باحتوائها: «ما حكم
    /// الخمر؟» ما استفهامية لا نفي، و«بس شنو حكم الربا؟»
    /// بس حشو صدري لا استثناء، و«لو تكدر تجاوبني» تلطيف لا
    /// شرط على الحكم. العلم الكاذب ليس تجميلاً: سطر الشرط/
    /// الاستثناء يحل محل سطر الخلاف/الإجماع الصريح في الجواب
    /// المباشر، وتحذير النفي الكاذب يربك سؤالاً لا نفي فيه.
    /// وبالمقابل «إن صمت/كلما/ما لم/لولا/سوى/باستثناء/موش/
    /// مش/ليست» كانت تفوت كلها فيسقط شرط المستخدم واستثناؤه.
    static func isConditional(_ normalized: String) -> Bool {
        let words = SheikhDialogue.words(normalized)
        func next(_ index: Int) -> String? {
            index + 1 < words.count ? words[index + 1] : nil
        }
        for (index, word) in words.enumerated() {
            switch word {
            case "اذا", "واذا", "فاذا", "كلما", "لولا", "مهما",
                 "عندما", "حينما":
                return true
            case "لو", "ولو", "فلو":
                // تلطيف الطلب وسؤال الاختيار «لو لا» ليسا
                // شرطاً على الحكم.
                if let after = next(index),
                   ["سمحت", "تكرمت", "ممكن", "تكدر", "تقدر",
                    "يسمح", "لا"].contains(after) {
                    continue
                }
                return true
            case "ان", "وان", "فان":
                // «إن» الشرطية صدر جملة وبعدها فعل؛ «إن
                // الخمر حرام» توكيد و«أعرف أن...» مصدرية،
                // فلا يكفي احتواء «ان كان» الذي كان يطابق
                // «بيان كان» أيضاً.
                let head = index == 0
                    || ["و", "ثم", "شيخ"].contains(words[index - 1])
                    || word != "ان"
                guard head, let after = next(index),
                      !after.hasPrefix("ال") else { continue }
                if ["كان", "يكون", "كنت", "كانوا", "لم", "لا",
                    "ما"].contains(after)
                    || (after.count >= 3 && after.hasSuffix("ت"))
                    || (after.count >= 4
                        && ["ي", "ت", "ا", "ن"].contains(
                            String(after.prefix(1)))) {
                    return true
                }
            case "متي":
                if next(index) == "ما" { return true }
            case "ما":
                if next(index) == "لم" { return true }
            case "حين":
                if let after = next(index),
                   !after.hasPrefix("ال") {
                    return true
                }
            default:
                continue
            }
        }
        return false
    }

    static func hasNegation(_ normalized: String) -> Bool {
        let words = SheikhDialogue.words(normalized)
        func next(_ index: Int) -> String? {
            index + 1 < words.count ? words[index + 1] : nil
        }
        // نفي عراقي ملتصق أيضاً: «مايصلي/مايجوز» كلمة واحدة،
        // و«أبداً/بلا/بدون/ولا» نفي لا يلتقطه «لا/ما» وحدهما.
        let strong: Set<String> = [
            "مو", "موش", "مش", "ليس", "ليست", "ليسوا", "لم",
            "لن", "ولا", "ميصير", "ماكو", "مايصير", "مايجوز",
            "لايجوز", "مايصلي", "ماصلي", "مايصوم", "ابدا",
            "بلا", "بدون", "محد", "ماحد", "محدش",
        ]
        for (index, word) in words.enumerated() {
            if strong.contains(word) { return true }
            switch word {
            case "لا":
                // «لا بأس/لا شك/لا بد» إثبات، و«لا إله إلا
                // الله» ذكر الشهادة لا نفي في سؤال المستخدم.
                if let after = next(index),
                   ["باس", "شك", "بد", "اله"].contains(after) {
                    continue
                }
                return true
            case "ما":
                guard let after = next(index) else { continue }
                // «ما لم» شرط، و«ما شاء الله» دعاء، والحصر
                // «ما ترك الصلاة إلا الشرك» إثبات المستثنى.
                if after == "لم" || after == "شاء" { continue }
                if words[(index + 1)...].prefix(6)
                    .contains("الا") {
                    continue
                }
                // الاستفهامية والموصولة: «ما حكم/ما هو/ما
                // معنى/ما الشرك» لا نفي فيها، و«ما أصلي/ما
                // صليت/ما عندي» نفي بفعل أو ظرف بعده.
                if ["حكم", "هو", "هي", "معني", "اسم", "سبب",
                    "دليل", "الفرق", "انواع", "نوع"].contains(after)
                    || after.hasPrefix("ال") {
                    continue
                }
                return true
            case "غير":
                // «غير مسلم/غير الخمر» نفي، و«غير أن»
                // استثناء و«من غير شك» توكيد.
                guard let after = next(index), after != "ان",
                      index == 0 || words[index - 1] != "من"
                else { continue }
                return true
            default:
                continue
            }
        }
        return false
    }

    /// استثناء أو تضييق حقيقي: «بس إذا…» وبس/لكن في وسط
    /// الكلام و«إلا» باسم بعدها و«غير أن» و«سوى» و«ما عدا»
    /// و«باستثناء». بس/لكن في الصدر حشو انتقال («بس شنو
    /// حكم الربا؟») و«ألا تعلم» تنبيه بفعل بعدها، فلا
    /// يقدمان تحذير استثناء على سؤال لا استثناء فيه.
    static func hasException(_ normalized: String) -> Bool {
        let words = SheikhDialogue.words(normalized)
        func next(_ index: Int) -> String? {
            index + 1 < words.count ? words[index + 1] : nil
        }
        for (index, word) in words.enumerated() {
            switch word {
            case "الا":
                guard let after = next(index) else { continue }
                // الشهادة المذكورة ليست استثناء المستخدم.
                if index >= 2, words[index - 1] == "اله",
                   words[index - 2] == "لا" {
                    continue
                }
                if after == "ان" || after == "اذا"
                    || after.hasPrefix("ال") {
                    return true
                }
                // «ألا تعلم» فعل مضارع بعدها تنبيه لا
                // استثناء؛ «إلا الدواء/إلا واحداً» اسم.
                if after.count >= 4,
                   ["ي", "ت", "ا", "ن"].contains(
                       String(after.prefix(1))) {
                    continue
                }
                return true
            case "لكن", "لكنه", "لكنها", "لكني", "لكنهم":
                if index > 0 { return true }
            case "بس":
                if index > 0 { return true }
                if let after = next(index),
                   ["اذا", "لو"].contains(after) {
                    return true
                }
            case "غير":
                if next(index) == "ان" { return true }
            case "سوي":
                // «سوي» العراقية فعل أمر أيضاً؛ الاستثناء
                // بعد كلام وباسم معرف بعدها («عندي سوى
                // الذهب»).
                if index > 0, let after = next(index),
                   after.hasPrefix("ال") {
                    return true
                }
            case "عدا":
                // «عدا الرجل» فعل في الصدر؛ «كلهم عدا
                // واحداً/ما عدا» استثناء.
                if index > 0 { return true }
            case "باستثناء":
                return true
            default:
                continue
            }
        }
        return false
    }

    // MARK: ذاكرة تُستعمل: تذكّر صريح واسترجاع ونسيان بأمره

    /// «تذكر أني…» / «احفظ أن…» / «سجل أن…»: حقيقة صريحة تُحفظ
    /// كما قالها، لا استنتاج مني عن حياته.
    static func rememberFact(normalized: String,
                             original: String) -> String? {
        let markers: [[String]] = [["تذكر", "ان"], ["تذكر", "اني"],
                                   ["احفظ", "ان"], ["سجل", "ان"],
                                   ["خلي", "ببالك", "ان"],
                                   ["تذكر", "هذا"]]
        // أمر مثبت فقط: «شنو يعني تذكر أني…» سؤال معنى لا حفظ،
        // و«لا تتذكر أني…» نفي لا أمر.
        guard !affirmedCommands(normalized: normalized,
                                phrases: markers).isEmpty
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
        // الحقيقة تقف عند أول حد جملة: «تذكر أني ساكن
        // بالرمادي؟ شنو حكم الربا؟» كانت تحفظ السؤال الثاني
        // حقيقةً ولا يصل إلى الكتب.
        let whole = fact.joined(separator: " ")
        let joined = String(whole.prefix(while: {
            !"؟?؛;\n".contains($0)
        })).trimmingCharacters(in: .whitespaces)
        return joined.split(separator: " ").count >= 2 ? joined : nil
    }

    /// نسيان صريح بأمره وحده: تفضيلاته أو ذاكرة المحادثة كلها.
    static func forgetIntent(normalized: String) -> String? {
        // أمر مثبت فقط: «شنو يعني امسح ذاكرتك» سؤال معنى لا
        // مسح، و«مو انس تفضيلاتي، امسح ذاكرتك» المنفي لا يقدم
        // على المثبت. التفضيلات وحدها أضيق فتتقدم عند إثباتها.
        // الأضيق (تفضيلاته وحقائقه) يتقدم على الكل عند إثباته،
        // و«انس الموضوع» وحده ليس مسح ذاكرة فلا يدخل.
        let narrow: [[String]] = [["انس", "تفضيلاتي"],
                                   ["امسح", "تفضيلاتي"],
                                   ["انس", "حقائقي"],
                                   ["امسح", "حقائقي"]]
        let whole: [[String]] = [["امسح", "ذاكرتك"],
                                  ["انس", "ذاكرتك"],
                                  ["انس", "كل", "شي"],
                                  ["امسح", "كل", "شي"],
                                  ["انس", "محادثتنا"],
                                  ["امسح", "المحادثه"],
                                  ["انس", "المحادثه"],
                                  ["انس", "كلامنا"],
                                  ["امسح", "كلامنا"]]
        if !affirmedCommands(normalized: normalized,
                             phrases: narrow).isEmpty {
            return "preferences"
        }
        if !affirmedCommands(normalized: normalized,
                             phrases: whole).isEmpty {
            return "all"
        }
        return nil
    }

    /// استرجاع الذاكرة عند سؤاله عنها: موضوعنا، ما قاله،
    /// تفضيلاته وحقائقه ومصادره وتلخيص محادثتنا — من السجل
    /// المحفوظ وحده، بلا بحث كتب أو ويب وبلا اختراع.
    static func recallReply(normalized: String,
                            memory: SheikhMemory) -> String? {
        // طلب مثبت ببنيته لا احتواء عبارة: صياغات عراقية
        // («شنو تذكر عني/شنو آخر شي قلته لك/لخصلي كلامنا»)
        // تعمل، والمنفي والمذكور بمعنى والمنقول عن غيره
        // («لا تلخص محادثتنا، شنو حكم الربا؟») يمر لمساره.
        let asks: [[String]] = [
            ["شنو", "موضوعنا"], ["ما", "موضوعنا"],
            ["عن", "شنو", "كنا", "نتكلم"], ["شنو", "كنا", "نتكلم"],
            ["شنو", "قلت", "لك"], ["ماذا", "قلت", "لك"],
            ["شنو", "تفضيلاتي"], ["ما", "تفضيلاتي"],
            ["شنو", "تتذكر", "عني"], ["شنو", "تذكر", "عني"],
            ["تتذكر", "شنو", "قلت"], ["تذكر", "شنو", "قلت"],
            ["ماذا", "تتذكر"], ["لخص", "محادثتنا"],
            ["لخص", "كلامنا"], ["لخص", "حوارنا"],
            ["شنو", "اخر", "سؤال"], ["ما", "اخر", "سؤال"],
            ["شنو", "اخر", "شي", "قلت"], ["شنو", "اخر", "شي", "سال"],
            ["شنو", "مصادرك"], ["من", "وين", "جبت"],
            ["شنو", "سجلت", "عني"], ["شنو", "حفظت", "عني"],
        ]
        guard SheikhDialogue.affirmedAsk(normalized: normalized,
                                         phrases: asks)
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
        if let curriculum = memory.curriculum, !curriculum.isEmpty {
            lines.append("• " + SheikhCurriculum.reviewReply(
                curriculum, now: Date().timeIntervalSince1970)
                .replacingOccurrences(of: "\n", with: " "))
        }
        return lines.joined(separator: "\n")
    }

    // MARK: ضمائر ومتابعات وغموض

    static let pronouns: Set<String> = [
        "هو", "هي", "هذا", "هذه", "ذلك", "فيه", "فيها", "عنه", "عنها",
        "منه", "منها", "له", "لها", "عليه", "عليها", "به", "بها", "هالشي",
        // عراقي: «هاي/ذاك/ذيج/هذوله/بيه/وياه/إياه/وهو» ضمائر
        // متابعة، وبلاها يضيع سؤال «هاي شنو» و«ذاك منو».
        "هاي", "ذاك", "ذيج", "هذول", "هذوله", "ذوله", "همه",
        "بيه", "بيها", "وياه", "وياها", "اياه", "اياها",
        "وهو", "وهي", "فهو", "فهي", "اله", "الها",
    ]

    /// جذوع تحمل ضميراً متصلاً: «عقوبته/منهجه/رأيه/سيرته/عقيدته»
    /// متابعة لموضوع سابق ولو غاب ضمير منفصل. قائمة جذوع معلنة
    /// حتى لا تُقرأ «الصلاة/الله» ضميراً لمجرد انتهائها بهاء.
    static let pronounStems: Set<String> = [
        "حكم", "دليل", "معنا", "معني", "سبب", "عقوبت", "منهج",
        "راي", "كلام", "قول", "مذهب", "عقيدت", "سيرت", "حال",
        "شان", "اسم", "عمر", "موت", "عند", "اصل", "شروط",
        "حدود", "اثر", "فضل", "منزلت", "مكانت", "حجت", "فتوي",
    ]

    static func hasPronounReference(_ words: [String]) -> Bool {
        // لاصقة و/ف للكشف فقط («وحكمه/فحكمه/وهذا/وعليه» كانت
        // تضيع كلها)، ولواحق الجمع والمثنى على الجذوع المعلنة
        // نفسها («حكمهم/حكمهما»)، فلا كيان جديد يصير ضميراً.
        func bare(_ word: String) -> String {
            if word.count > 2, let first = word.first,
               first == "و" || first == "ف" {
                return String(word.dropFirst())
            }
            return word
        }
        return words.contains { original in
            for word in [original, bare(original)] {
                if pronouns.contains(word) { return true }
                for suffix in ["هما", "ها", "هم", "هن", "ه"]
                where word.hasSuffix(suffix)
                    && word.count > suffix.count + 1 {
                    if pronounStems.contains(String(
                        word.dropLast(suffix.count))) {
                        return true
                    }
                }
            }
            return false
        }
    }

    /// كلمات لا تصلح مرجعاً داخل الجملة: سؤال وحشو وحكم عام.
    /// ما عداها كيان محدد («الكتاب/الربا/الصلاة/الرجل») يعني أن
    /// الضمير يعود عليه داخل كلامه، فلا يُربط بموضوع سابق
    /// يلوّث البحث ولا يُسأل عنه توضيحاً.
    static let nonAntecedent: Set<String> = [
        "شنو", "ما", "ماذا", "منو", "من", "شلون", "كيف", "ليش",
        "لماذا", "وين", "اين", "متي", "متى", "شكد", "كم", "هل",
        "يعني", "هسه", "بعدين", "اليوم", "يا", "شيخ", "زين",
        "طيب", "اي", "لا", "مو", "بس", "هم", "اكو", "ماكو",
        "حكم", "يجوز", "حلال", "حرام", "دليل", "شرع", "الشرع",
        "بالشرع", "شرعا", "اسلام", "الاسلام", "بالاسلام",
        "دين", "الدين", "بالدين", "قال", "يقول", "كلام",
        "اللي", "الذي", "التي", "في", "عن", "علي", "الي",
        "مع", "عند", "بعد", "قبل", "كان", "يكون", "صار",
        "اريد", "ابحث", "اشرح", "اكثر", "هات", "جيب",
        // أدوات ومسندات عراقية كانت تُقرأ كياناً مرجعياً فتقطع
        // الربط: «هو حرام لو حلال/هذا صحيح/هاي ثابتة/عود شنو
        // حكمه/ذاك وين راح».
        "لو", "صدك", "چا", "جا", "عود", "همين", "صحيح", "غلط",
        "ثابت", "ثابته", "هيج", "هيك", "بالضبط", "راح", "تصير",
        "صارت", "يصير", "ممنوع", "مسموح", "واجب", "مكروه",
        "مباح", "منتشر",
    ]

    static func hasOwnAntecedent(_ words: [String]) -> Bool {
        func isSpecific(_ word: String) -> Bool {
            !pronouns.contains(word)
                && !nonAntecedent.contains(word)
                && !hasPronounReference([word])
        }
        // ضمير منفصل مع كيان محدد في الجملة («هذا الكتاب»،
        // «هو شنو قال عن الربا»): المرجع داخل كلامه.
        if words.contains(where: { pronouns.contains($0) }) {
            return words.contains(where: isSpecific)
        }
        // ضمير متصل وحده: كيان قبله مرجعه («الكتاب شنو اسمه»)،
        // وكيان بعده قيد لا مرجع («شنو حكمه عند الحنفية»).
        guard let suffixIndex = words.firstIndex(where: {
            hasPronounReference([$0])
        }) else { return false }
        return words[..<suffixIndex].contains(where: isSpecific)
    }

    /// متابعة ظرفية مختصرة: علامة خطاب اختيارية ثم ضمير فاعل
    /// أو أداة شرط، وبعدهما ظرف أو حال فقط («زين وهو بالطيارة؟»،
    /// «طيب إذا تأخر؟»، «چا لو كان مريض؟»). الظرف هنا قيد على
    /// الموضوع السابق لا مرجع داخل الجملة، فلا يقطع الربط كما
    /// كان يفعل عدّه كياناً محدداً. موضوع صريح أو فعل مع ظرف
    /// («والصلاة بالطيارة»، «وهو يصلي بالطيارة») ليس متابعة
    /// مختصرة: يبحث بصياغته ولا يلوثه الموضوع السابق.
    static func isCircumstanceFollowUp(_ words: [String]) -> Bool {
        guard (2...7).contains(words.count) else { return false }
        let discourse: Set<String> = [
            "زين", "طيب", "چا", "جا", "اي", "يعني", "بس", "عاد",
            "هسه", "يا", "شيخ",
        ]
        let subjects: Set<String> = ["وهو", "وهي", "فهو", "فهي", "هو", "هي"]
        let conditionals: Set<String> = [
            "اذا", "واذا", "فاذا", "لو", "ولو", "فلو", "ان", "وان",
        ]
        var index = 0
        while index < words.count, discourse.contains(words[index]) {
            index += 1
        }
        guard index < words.count,
              subjects.contains(words[index])
                || conditionals.contains(words[index]) else { return false }
        let conditional = conditionals.contains(words[index])
        index += 1
        let filler: Set<String> = [
            "شنو", "حكم", "يجوز", "يصير", "تصح", "هل", "يعني",
            "زين", "طيب", "يا", "شيخ", "هسه",
        ]
        var rest: [String] = []
        for word in words[index...] {
            if filler.contains(word) { continue }
            if conditional, word == "كان" || word == "كانت" { continue }
            rest.append(word)
        }
        guard !rest.isEmpty else { return false }
        let prepositions: Set<String> = [
            "في", "علي", "على", "الي", "إلى", "عن", "مع", "عند",
            "بدون", "قبل", "بعد", "من",
        ]
        func isPrefixedPlace(_ word: String) -> Bool {
            ["بال", "لل", "عال"].contains {
                word.hasPrefix($0) && word.count > $0.count + 1
            }
        }
        // وحدات الظرف: حرف جر واسم بعده، أو ظرف ملتصق الحرف.
        // كلمة عارية واحدة وحدها حال أو فعل شرط («ناسي/مريض/
        // نسي»)، أما عارية مع ظرف ففعل وموضوع جديدان لا متابعة.
        var units = 0
        var bareUnits = 0
        var cursor = 0
        while cursor < rest.count {
            let word = rest[cursor]
            if prepositions.contains(word) {
                guard cursor + 1 < rest.count else { return false }
                cursor += 2
            } else if isPrefixedPlace(word) {
                cursor += 1
            } else {
                // اسم معرف عارٍ موضوع صريح لا حال («وهو الكتاب»).
                guard !word.hasPrefix("ال"),
                      !pronouns.contains(word),
                      !nonAntecedent.contains(word) else { return false }
                bareUnits += 1
                cursor += 1
            }
            units += 1
        }
        return bareUnits == 0 || (units == 1 && bareUnits == 1)
    }

    /// متابعة بضمير تُربط بآخر موضوع وكياناته بدل بحث أعمى،
    /// بشرط ألا يكون للضمير مرجع محدد داخل الجملة نفسها.
    static func resolvedFollowUp(normalized: String, original: String,
                                 memory: SheikhMemory) -> String? {
        let words = SheikhDialogue.words(normalized)
        if isCircumstanceFollowUp(words),
           let topic = memory.topic, !topic.isEmpty {
            return topic + " " + original
        }
        guard words.count <= 9,
              hasPronounReference(words),
              !hasOwnAntecedent(words),
              let topic = memory.topic, !topic.isEmpty else { return nil }
        return topic + " " + original
    }

    /// غموض حقيقي: ضمير بلا مرجع في الجملة ولا موضوع سابق.
    static func ambiguity(normalized: String,
                          memory: SheikhMemory) -> String? {
        let words = SheikhDialogue.words(normalized)
        if isCircumstanceFollowUp(words), memory.topic == nil {
            return "تقصد منو أو شنو يا شيخ؟ ما عندنا موضوع سابق أرجع له. سمِّ الشيء باسمه وأجاوبك من مصدره."
        }
        if hasPronounReference(words),
           !hasOwnAntecedent(words),
           memory.topic == nil, words.count <= 6 {
            return "تقصد منو أو شنو يا شيخ؟ ما عندنا موضوع سابق أرجع له. سمِّ الشيء باسمه وأجاوبك من مصدره."
        }
        return nil
    }

    /// فتوى واقعة ناقصة: سؤال حكم أو حال شخص (خرج من الملة/
    /// كافر/مرتد) عن فعل مبهم لا يسميه («فعلت كذا/سويت شي/
    /// قال كلام») أو بلا فعل أصلاً. البحث الأعمى هنا قد يرمي
    /// نص كفر على واقعة لا يعرفها، فيسأل عن الواقعة الحاسمة
    /// أولاً. الآلية: بعد نزع كلمات السؤال والحال والفعل
    /// المبهم والظروف، إن بقيت كلمة محتوى فالفعل مسمى
    /// («سجدت لغير الله/شربت الخمر») ويمر إلى الكتب كما هو،
    /// وإن فرغت الجملة فلا واقعة يبحث عنها. سؤال معنى أو نص
    /// («ما معنى الخروج من الملة») ليس واقعة فيمر أيضاً.
    static func incidentClarification(normalized: String,
                                      original: String) -> String? {
        let words = SheikhDialogue.words(normalized)
        guard !words.isEmpty, words.count <= 18 else { return nil }
        let wordSet = Set(words)
        // معنى أو نص أو شرح: طلب علم لا حكم على واقعة.
        if !wordSet.isDisjoint(with: ["معني", "حديث", "ايه", "شرح",
                                      "شرحه", "تفسير", "تعريف"]) {
            return nil
        }
        let statusWords: Set<String> = [
            "كافر", "كافره", "كفرت", "يكفر", "تكفر", "اكفر", "نكفر",
            "مرتد", "مرتده", "ارتددت", "المله", "مله",
        ]
        let statusAsk = !wordSet.isDisjoint(with: statusWords)
            || (wordSet.contains("الاسلام")
                && !wordSet.isDisjoint(with: ["خرجت", "خرج", "خارج",
                                              "طلعت", "طلع"]))
            || (!wordSet.isDisjoint(with: ["مسلم", "مسلما", "مسلمه"])
                && !wordSet.isDisjoint(with: ["زال", "زلت", "يزال",
                                              "بعده", "باقي",
                                              "لسه", "لسا"]))
        let rulingAsk = !wordSet.isDisjoint(
            with: ["حكم", "حكمه", "حكمها", "حكمهم", "يجوز"])
        guard statusAsk || rulingAsk else { return nil }
        let question = original.contains("؟") || original.contains("?")
            || !wordSet.isDisjoint(with: ["هل", "شنو", "ما", "ليش",
                                          "لماذا", "ام"])
        guard question else { return nil }
        // كل ما لا يسمي فعلاً: سؤال وحال وشخص وفعل مبهم وظرف.
        let nonAct: Set<String> = [
            "هل", "شنو", "ما", "ماذا", "ليش", "لماذا", "ام", "او",
            "لو", "اذا", "و", "يا", "شيخ", "من", "في", "علي", "عن",
            "انا", "اني", "انت", "هو", "هي", "هم", "احنا", "واحد",
            "وحده", "اخوي", "اخي", "صديقي", "صاحبي", "عني", "عنه",
            "عنها", "لي", "له", "لها", "عندي", "عنده",
            "كافر", "كافره", "كفرت", "يكفر", "تكفر", "مرتد", "مرتده",
            "المله", "مله", "الاسلام", "مسلم", "مسلما", "مسلمه",
            "خرجت", "خرج", "خارج", "طلعت", "طلع", "صرت", "صار",
            "زال", "بعده", "باقي", "لسه", "لسا",
            "حكم", "حكمه", "حكمها", "حكمهم", "يجوز",
            "فعلت", "فعل", "فعلته", "سويت", "سوي", "سوى", "عملت",
            "ارتكبت", "غلطت", "قلت", "قال", "قالت", "قالوا",
            "كذا", "وكذا", "شي", "شيء", "شيئا", "شغله", "حاجه",
            "كلام", "غلطه", "غلط", "ذنب", "معصيه", "كبيره", "كبير",
            "معصب", "نسيت", "ناسي", "مكره", "جاهل", "قاصد", "امس",
            "اليوم", "قبل", "بعد", "هسه", "لا", "مو", "ما زال",
            // ظرف الواقعة لا يسميها: «فعلت كذا بالليل ويا صديقي
            // مرتين وأنا زعلان» ما زالت مبهمة، فالوقت والمكان
            // والرفقة والتكرار والحال والمبهم العام (أمر/سالفة/
            // كلمة/هيج/نفس الشي) لا تصنع فعلاً مسمى. الفعل
            // المسمى يبقى محتوى وحده («شربت الخمر بالليل»).
            "هذا", "هذه", "هاي", "ذاك", "ذلك", "هيج", "هيك", "اللي",
            "الي", "نفس", "ذات", "امر", "سالفه", "قصه", "موضوع",
            "حركه", "تصرف", "سلوك", "كلمه", "كلمات", "لفظ", "عباره",
            "جمله", "عظيم", "خطير", "فظيع", "شنيع", "بسيط", "صغير",
            "يسوي", "تسوي", "اسوي", "نسوي", "سويتها", "فعلتها",
            "قلتها", "كررت", "اكرر", "يكرر", "صارت", "حدث", "وقع",
            "اكفر", "نكفر", "ارتددت", "زلت", "يزال",
            "البارحه", "ليل", "صبح", "سنه", "شهر", "اسبوع", "يوم",
            "ايام", "مره", "مرتين", "مرات", "ثلاث", "اربع", "خمس",
            "هوايه", "كثير", "قليل", "دائما", "احيانا", "اول",
            "بيت", "جامع", "مسجد", "شارع", "سياره", "شغل", "مدرسه",
            "جامعه", "سوق", "غرفه", "حمام", "مطبخ", "حديقه",
            "ويا", "مع", "وحدي", "وحدك", "قدام", "امام", "ورا",
            "خلف", "جنب", "يم", "الناس", "ناس", "العالم", "الكل",
            "زعلان", "فرحان", "تعبان", "خايف", "ضايج", "مبسوط",
            "سكران", "نعسان", "جوعان", "عطشان", "مريض",
        ]
        // لواصق و/ال/بال لا تصنع محتوى: «الحكم/وأنا/وسويت/
        // بالبيت» كلماتها نفسها في المجموعة بعد نزع اللاصقة،
        // وتنوين النصب («أمراً عظيماً») ألف أخيرة على المبهم.
        func isNonAct(_ word: String) -> Bool {
            var forms = [word]
            for prefix in ["وال", "بال", "لل", "و", "ال", "ب"]
            where word.hasPrefix(prefix) {
                forms.append(String(word.dropFirst(prefix.count)))
            }
            return forms.contains { form in
                nonAct.contains(form)
                    || (form.hasSuffix("ا") && form.count > 2
                        && nonAct.contains(String(form.dropLast())))
            }
        }
        let content = words.filter { !isNonAct($0) }
        guard content.isEmpty else { return nil }
        return "يا شيخ، ما أحكم على شخص من جملة ناقصة، ولا أبحث أعمى عن واقعة ما سميتها. قل لي بالضبط: شنو فعلت أو قلت بلفظه كما صار، وهل كان قصداً أو خطأ أو جهلاً أو إكراهاً أو مزاحاً؟ من جوابك أبحث حكم الفعل نفسه في القرآن وكتبك، وأفرق بين حكم الفعل وتطبيقه على شخص معين بقيود النصوص، فلا أكفر أحداً بلا واقعة ثابتة ونص يطابقها."
    }

    // MARK: ترتيب أدلة الكتب وإزالة تكرار وتجميع وثقة

    struct RankedEvidence {
        let passage: DisplayPassage
        let coverage: Double
        let matched: [String]
        /// درجة إعادة الترتيب العصبية: تغطية + تشابه تضمين.
        var neuralScore: Double = 0
        /// مخطط كلاود، مرحلة 1: إشارات مسارات مستقلة تدمج
        /// بترتيب متبادل RRF، لا درجة خام واحدة تخفي سبب الفوز.
        var retrievalOrder: Int = 0
        var headingCoverage: Double = 0
        var exactPhrase: Bool = false
        var rrfScore: Double = 0
        var lanes: [String] = []
        /// تفاصيل كلاود، قسم 4: مرتّب ميزات خطي فوق RRF.
        /// قرب ألفاظ السؤال في نافذة واحدة، وصيغة حكم قريبة
        /// منها، فيتقدم الحاسم على المشابه المتناثر لفظاً.
        var proximity: Double = 0
        var rulingFormula: Bool = false
        var featureScore: Double = 0
        var confidence: String {
            coverage >= 0.8 ? "عالية" : coverage >= 0.5 ? "متوسطة" : "ضعيفة"
        }
    }

    enum SufficiencyDecision: String, Codable, Sendable {
        case answer, searchMore, abstain
    }

    struct Sufficiency: Codable, Sendable, Equatable {
        let score: Double
        let decision: SufficiencyDecision
        let topCoverage: Double
        let sourceCount: Int
        let exactPhrase: Bool
    }

    /// أثر تشغيل استرجاع محلي للقياس والتشخيص: معرفات ومسارات
    /// وقرار، بلا نص كتاب وبلا إرسال خارج الجهاز.
    struct RetrievalTrace: Codable, Sendable, Equatable {
        let query: String
        let candidateCount: Int
        let selectedIDs: [String]
        let laneCounts: [String: Int]
        let sufficiency: Sufficiency
    }

    @MainActor static var lastRetrievalTrace: RetrievalTrace?

    /// دمج ترتيب متبادل موزون. كل مسار قائمة معرفات مرتبة؛
    /// غياب مقطع من مسار لا يعاقبه بدرجة خام مخترعة.
    static func reciprocalRankFusion(
        _ lanes: [(name: String, weight: Double, ids: [String])],
        constant: Double = 60
    ) -> [String: (score: Double, lanes: [String])] {
        // ثابت أو وزن غير منتهٍ أو ثابت غير موجب كان يصنع
        // قسمة صفر وNaN يسممان كل ترتيب بعده، والمكرر داخل
        // مسار كان يزيح رتبة من بعده ولو لم يحسب له شيء:
        // [أ، أ، ب] رتبة ب فيها اثنان لا ثلاثة.
        let safeConstant = constant.isFinite && constant > 0
            ? constant : 60.0
        var result: [String: (score: Double, lanes: [String])] = [:]
        for lane in lanes where lane.weight.isFinite {
            var seen: Set<String> = []
            var rank = 0
            for id in lane.ids where seen.insert(id).inserted {
                rank += 1
                var item = result[id] ?? (score: 0.0, lanes: [String]())
                item.score += lane.weight / (safeConstant + Double(rank))
                item.lanes.append(lane.name)
                result[id] = item
            }
        }
        return result
    }

    /// نسبة آمنة في [0، 1]: غير المنتهي صفر، لا درجة تتجاوز
    /// سقفها المعلن ولا NaN يعبر إلى قرار أو ترتيب.
    static func unitInterval(_ value: Double) -> Double {
        value.isFinite ? max(0.0, min(1.0, value)) : 0.0
    }

    static func sufficiency(_ ranked: [RankedEvidence]) -> Sufficiency {
        guard !ranked.isEmpty else {
            return Sufficiency(score: 0, decision: .abstain,
                               topCoverage: 0, sourceCount: 0,
                               exactPhrase: false)
        }
        // max على تغطية NaN غير معرف النتيجة عملياً، وتغطية
        // فوق واحد كانت تتجاوز سقف الدرجة قبل قصها وحدها.
        var topCoverage: Double = 0
        for item in ranked {
            topCoverage = max(topCoverage, unitInterval(item.coverage))
        }
        let sources = Set(ranked.map { $0.passage.bookID }).count
        let exact = ranked.contains { $0.exactPhrase }
        let diversity = min(1.0, Double(sources) / 3.0)
        // السقف بالضبط 0.72 + 0.13 + 0.15 = 1.0.
        let score = unitInterval(0.72 * topCoverage
                                 + 0.13 * diversity
                                 + (exact ? 0.15 : 0.0))
        let decision: SufficiencyDecision
        if topCoverage < 0.34 && !exact {
            decision = .abstain
        } else if topCoverage < 0.67 || score < 0.62 {
            decision = .searchMore
        } else {
            decision = .answer
        }
        return Sufficiency(score: score, decision: decision,
                           topCoverage: topCoverage,
                           sourceCount: sources, exactPhrase: exact)
    }

    /// قرب مجموعات السؤال من أصغر نافذة حقيقية تجمع موضعاً
    /// من كل مجموعة، بنافذة منزلقة. أقرب موضع لمرساة وحده
    /// ليس الأصغر: مرساة 10 ومجموعة عند 1 و20 وأخرى عند 20
    /// أقربها 1 فنافذة 20، والأصغر 10...20 أي 11. النتيجة
    /// 1 / (1 + الزائد عن عدد المجموعات / 8)، في (0، 1].
    static func proximityScore(_ groupPositions: [[Int]]) -> Double {
        let groups = groupPositions.filter { !$0.isEmpty }
        if groups.isEmpty { return 0 }
        if groups.count == 1 { return 1.0 }
        var events: [(position: Int, group: Int)] = []
        for (group, positions) in groups.enumerated() {
            for position in positions {
                events.append((position: position, group: group))
            }
        }
        events.sort { $0.position < $1.position }
        var counts = [Int](repeating: 0, count: groups.count)
        var covered = 0
        var left = 0
        var bestSpan: Int?
        for right in events.indices {
            let group = events[right].group
            if counts[group] == 0 { covered += 1 }
            counts[group] += 1
            while covered == groups.count {
                let span = events[right].position
                    - events[left].position + 1
                if bestSpan == nil || span < (bestSpan ?? span) {
                    bestSpan = span
                }
                let leaving = events[left].group
                counts[leaving] -= 1
                if counts[leaving] == 0 { covered -= 1 }
                left += 1
            }
        }
        guard let span = bestSpan else { return 0 }
        let extra = max(0, span - groups.count)
        return 1.0 / (1.0 + Double(extra) / 8.0)
    }

    /// مرتّب الميزات الخطي وحده، بأوزانه المعلنة ومدخلات
    /// مقصوصة إلى [0، 1]؛ سقفه 6.6 وأرضيته صفر.
    static func featureScore(coverage: Double, proximity: Double,
                             headingCoverage: Double,
                             exactPhrase: Bool,
                             rulingFormula: Bool,
                             normalizedRRF: Double) -> Double {
        var score = 1.5 * unitInterval(coverage)
        score += 0.8 * unitInterval(proximity)
        score += 1.2 * unitInterval(headingCoverage)
        if exactPhrase { score += 1.5 }
        if rulingFormula { score += 0.6 }
        score += unitInterval(normalizedRRF)
        return score
    }

    /// مدقق اقتباس ومصدر: ديني موثوق فقط، معرفات ومرجع كاملة،
    /// والمقتطف المعروض جزء حرفي من النص الكامل إن وجد. علامة
    /// الحذف الطرفية وحدها ليست من الاقتباس.
    static func verifiedQuote(_ passage: DisplayPassage) -> Bool {
        guard passage.category == .trusted,
              !passage.id.isEmpty, !passage.bookID.isEmpty,
              !passage.bookTitle.isEmpty, !passage.locator.isEmpty,
              !passage.text.isEmpty,
              passage.bookID != "web", passage.bookID != "tavily"
        else { return false }
        guard let full = passage.fullText, !full.isEmpty else {
            return true
        }
        var shown = passage.text
        while shown.hasPrefix("…") { shown.removeFirst() }
        while shown.hasSuffix("…") { shown.removeLast() }
        shown = shown.trimmingCharacters(in: .whitespacesAndNewlines)
        return !shown.isEmpty && full.contains(shown)
    }

    @MainActor
    static func rank(_ passages: [DisplayPassage], query: String,
                     cap: Int) -> (ranked: [RankedEvidence], omitted: Int) {
        let tokens = LibraryStore.tokens(query)
        let groups = PrivateBrain.queryGroups(tokens)
        let neural = SheikhNeural.shared
        let queryEmbedding = neural.embedding(of: query)
        var scored: [RankedEvidence] = []
        for (retrievalOrder, passage) in passages.enumerated() {
            // تجريد بحثي ينزع حركات القرآن أيضاً، فتطابق الآية
            // كلمات السؤال؛ المعروض حرفي لا يمس.
            // التغطية من النص وحده وبمطابقة مرساة: العنوان
            // وحده كان «ثقة عالية» يتقدم نصاً فعلياً، و«برق»
            // داخل «برقوق» تغطية كاملة. العنوان يبقى في تضمين
            // إعادة الترتيب إشارة ضعيفة، لا في التغطية والثقة.
            let haystack = QuranText.searchNormalized(passage.text)
            let haystackWords = PrivateBrain.haystackWords(
                haystack, groups: groups)
            var matched: [String] = []
            for (index, group) in groups.enumerated()
            where group.contains(where: {
                PrivateBrain.formMatches($0, in: haystack,
                                         words: haystackWords)
            }) {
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
            let heading = QuranText.searchNormalized(passage.heading)
            let headingWords = PrivateBrain.haystackWords(
                heading, groups: groups)
            let headingHits = groups.filter { group in
                group.contains {
                    PrivateBrain.formMatches($0, in: heading,
                                             words: headingWords)
                }
            }.count
            let headingCoverage = groups.isEmpty ? 0.0
                : Double(headingHits) / Double(groups.count)
            let textWords = LibraryStore.normalized(passage.text)
                .components(separatedBy: CharacterSet.alphanumerics.inverted)
                .filter { !$0.isEmpty }
            var exact = false
            if tokens.count >= 2 && textWords.count >= tokens.count {
                for start in 0...(textWords.count - tokens.count) {
                    if Array(textWords[start..<(start + tokens.count)])
                        == tokens {
                        exact = true
                        break
                    }
                }
            }
            // مواضع كل مجموعة سؤال بصيغة كلمة كاملة، لأصغر
            // نافذة تجمع المجموعات الواقعة؛ صيغة حكم بعيدة عن
            // الموضوع بأكثر من اثنتي عشرة كلمة لا تحسمه.
            var groupPositions: [[Int]] = []
            for group in groups {
                let forms: Set<String> = Set(group)
                var positions: [Int] = []
                for (position, word) in textWords.enumerated()
                where forms.contains(word) {
                    positions.append(position)
                }
                if !positions.isEmpty { groupPositions.append(positions) }
            }
            let proximity = proximityScore(groupPositions)
            let rulingWords: Set<String> = [
                "يجوز", "يحرم", "حرام", "حلال", "يجب", "واجب",
                "يبطل", "باطل", "مكروه", "مباح", "فرض", "ممنوع",
            ]
            var ruling: Bool = false
            let matchedPositions: [Int] = groupPositions.flatMap { $0 }
            for (position, word) in textWords.enumerated()
            where rulingWords.contains(word) {
                for matchedPosition in matchedPositions
                where abs(position - matchedPosition) <= 12 {
                    ruling = true
                }
            }
            var evidence = RankedEvidence(
                passage: passage, coverage: coverage, matched: matched,
                neuralScore: neuralScore, retrievalOrder: retrievalOrder,
                headingCoverage: headingCoverage, exactPhrase: exact)
            evidence.proximity = proximity
            evidence.rulingFormula = ruling
            scored.append(evidence)
        }
        // مسارات هجينة مستقلة: تغطية لفظية، تضمين خاص، ترتيب
        // الاسترجاع الأصلي، عنوان، وعبارة متتابعة دقيقة.
        let lexical = scored.sorted {
            $0.coverage != $1.coverage
                ? $0.coverage > $1.coverage
                : $0.retrievalOrder < $1.retrievalOrder
        }.map { $0.passage.id }
        let embedded = scored.sorted {
            $0.neuralScore != $1.neuralScore
                ? $0.neuralScore > $1.neuralScore
                : $0.retrievalOrder < $1.retrievalOrder
        }.map { $0.passage.id }
        let retrieved = scored.sorted {
            $0.retrievalOrder < $1.retrievalOrder
        }.map { $0.passage.id }
        let headings = scored.filter { $0.headingCoverage > 0 }.sorted {
            $0.headingCoverage != $1.headingCoverage
                ? $0.headingCoverage > $1.headingCoverage
                : $0.retrievalOrder < $1.retrievalOrder
        }.map { $0.passage.id }
        let exactIDs = scored.filter { $0.exactPhrase }
            .map { $0.passage.id }
        let laneList: [(name: String, weight: Double, ids: [String])] = [
            (name: "lexical", weight: 2.0, ids: lexical),
            (name: "embedding", weight: 1.0, ids: embedded),
            (name: "retrieval", weight: 1.0, ids: retrieved),
            (name: "heading", weight: 0.7, ids: headings),
            (name: "exact", weight: 1.5, ids: exactIDs),
        ]
        let fused = reciprocalRankFusion(laneList)
        for index in scored.indices {
            if let item = fused[scored[index].passage.id] {
                scored[index].rrfScore = item.score
                scored[index].lanes = item.lanes
            }
        }
        // أوزان ابتدائية من تفاصيل قسم 4، تضبط لاحقاً على بنك
        // كتب فعلية لا على هذا المختبر: تغطية 1.5، قرب 0.8،
        // عنوان 1.2، عبارة دقيقة 1.5، صيغة حكم 0.6، وRRF
        // مطبع 1.0. الدرجة العصبية الخام داخلة في مسار RRF
        // أصلاً فلا تعاد بلا مقياس معلوم. صيغة الحكم لا ترفع
        // إلا سؤال حكم صريح اللفظ.
        let queryWords: Set<String> = Set(
            LibraryStore.normalized(query)
                .components(separatedBy: CharacterSet.alphanumerics.inverted)
                .filter { !$0.isEmpty })
        let rulingQueryWords: Set<String> = [
            "حكم", "يجوز", "حلال", "حرام", "يجب", "واجب",
            "يبطل", "مكروه", "مباح", "يصير", "مسموح", "ممنوع",
        ]
        let wantsRuling: Bool = !queryWords
            .intersection(rulingQueryWords).isEmpty
        var maxRRF: Double = 0
        for item in scored where item.rrfScore.isFinite {
            maxRRF = max(maxRRF, item.rrfScore)
        }
        for index in scored.indices {
            let item = scored[index]
            scored[index].featureScore = featureScore(
                coverage: item.coverage, proximity: item.proximity,
                headingCoverage: item.headingCoverage,
                exactPhrase: item.exactPhrase,
                rulingFormula: wantsRuling && item.rulingFormula,
                normalizedRRF: maxRRF > 0
                    ? item.rrfScore / maxRRF : 0)
        }
        scored.sort {
            // القرآن مصدر الدين الأول: آياته تتقدم الكتب، وبينها
            // وبين الكتب ترتيب التغطية نفسه.
            let firstQuran = $0.passage.bookID == "quran-tanzil"
            let secondQuran = $1.passage.bookID == "quran-tanzil"
            if firstQuran != secondQuran { return firstQuran }
            if $0.featureScore != $1.featureScore {
                return $0.featureScore > $1.featureScore
            }
            if $0.coverage != $1.coverage { return $0.coverage > $1.coverage }
            return $0.retrievalOrder < $1.retrievalOrder
        }
        // إزالة التكرار الحرفي فقط: معرف واحد أو نص مطبع كامل
        // واحد. التشابه أو وحدة البداية كانا يحذفان مقطعاً يختلف
        // بكلمة قيد أو استثناء في آخره، وهو فرق يغير الحكم؛
        // بقاء شبه مكرر أهون من حذف قيد. القصير جداً لا يكبت.
        var unique: [RankedEvidence] = []
        var seenIDs: Set<String> = []
        var seenTexts: Set<String> = []
        for item in scored {
            let words = QuranText.searchNormalized(item.passage.text)
                .components(separatedBy: CharacterSet.alphanumerics.inverted)
                .filter { !$0.isEmpty }
            let fingerprint = words.count >= 4
                ? words.joined(separator: " ") : ""
            let duplicate = seenIDs.contains(item.passage.id)
                || (!fingerprint.isEmpty
                    && seenTexts.contains(fingerprint))
            if duplicate { continue }
            seenIDs.insert(item.passage.id)
            if !fingerprint.isEmpty { seenTexts.insert(fingerprint) }
            unique.append(item)
        }
        // تنويع بلا قص الحاسم: أفضل مقطع من كل مصدر مضمون
        // أولاً، ثم المقاعد الباقية بأقوى درجة عالمية. الجولة
        // الكاملة السابقة كانت تجعل ثاني كتاب حاسماً بتغطية
        // 0.75 المحذوف الوحيد خلف أوائل ضعيفة بتغطية 0.5،
        // فيقال «لم أجد لفظ حسم» وهو في اليد.
        let limit = max(1, cap)
        var keptIDs: Set<String> = []
        var seenBooks: Set<String> = []
        for item in unique where keptIDs.count < limit {
            if seenBooks.insert(item.passage.bookTitle).inserted {
                keptIDs.insert(item.passage.id)
            }
        }
        // المقاعد الباقية بالتغطية ثم الدرجة، لا بأولوية عرض
        // القرآن: آية ثانية ضعيفة لا تطرد نصاً حاسماً أقوى.
        for item in unique.sorted(by: {
            if $0.coverage != $1.coverage {
                return $0.coverage > $1.coverage
            }
            if $0.featureScore != $1.featureScore {
                return $0.featureScore > $1.featureScore
            }
            return $0.retrievalOrder < $1.retrievalOrder
        }) where keptIDs.count < limit {
            keptIDs.insert(item.passage.id)
        }
        let kept = unique.filter { keptIDs.contains($0.passage.id) }
        var laneCounts: [String: Int] = [:]
        for lane in laneList { laneCounts[lane.name] = lane.ids.count }
        lastRetrievalTrace = RetrievalTrace(
            query: query, candidateCount: passages.count,
            selectedIDs: kept.map { $0.passage.id },
            laneCounts: laneCounts, sufficiency: sufficiency(kept))
        return (kept, max(0, unique.count - kept.count))
    }

    /// فحص ذاتي قبل الجواب: اقتباس معتمد وحده، بمعرف ونص وموضع،
    /// بلا تكرار؛ ما فشل يُحذف ولا يُعرض.
    static func selfCheck(_ ranked: [RankedEvidence]) -> [RankedEvidence] {
        var seen: Set<String> = []
        return ranked.filter { item in
            let passage = item.passage
            // أرضية صلة: صفر تغطية نص لا يصير جواباً ولا يمنع
            // قول «لم أجده» لمجرد دخوله من فهرس أو استعلام خطة.
            guard verifiedQuote(passage),
                  item.coverage > 0,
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
            lines.append("• \(book): \(SheikhEntityPolicy.counted(counts[book] ?? 0, one: "مقطع واحد", two: "مقطعان", few: "مقاطع", many: "مقطعاً", hundred: "مقطع")) (\(locators))، ثقة \(items.first?.confidence ?? "ضعيفة").")
        }
        if omitted > 0 {
            lines.append("وحذفت \(SheikhEntityPolicy.counted(omitted, one: "مقطعاً واحداً مكرراً أو أضعف صلة", two: "مقطعين مكررين أو أضعف صلة", few: "مقاطع مكررة أو أضعف صلة", many: "مقطعاً مكرراً أو أضعف صلة", hundred: "مقطع مكرر أو أضعف صلة")). قل «اشرح أكثر» لعرض التالي، أو «درس» أعلّمك من أقواها، أو «اختبرني» أختبرك.")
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
    /// النوع من كلامه الحالي بكلمات كاملة مثبتة لا احتواء جزئي
    /// فيه وفي موضوعه معاً: المنفي والمصحح عنه وشعور غيره وقراره
    /// وسؤال المعنى ومشروع القانون وقرار المحكمة و«أبداً» بمعنى
    /// قط لا تخطف النوع، والموضوع السابق لا يصوت إلا إن كان
    /// كلامه إقراراً بلا إشارة («تمام كمل») فيكمل نوعه. شعور
    /// سلبي مثبت يتقدم، وبعده موقف ما بعد «بس/هسه» ثم أول إشارة.
    static func discussionReply(topic: String, userText: String,
                                memory: SheikhMemory) -> String {
        let turn = memory.discussionTurn
        let prior = memory.topic.map {
            $0 == topic ? "" : " وموضوعنا قبل كان «\($0)»؛ إن له صلة بهذا قل لي."
        } ?? ""
        // 0 خطة، 1 قرار، 2 شعور.
        func kind(in text: String) -> Int? {
            let ws = SheikhDialogue.words(
                LibraryStore.normalized(text))
            func bare(_ word: String) -> String {
                var out = word
                // واو/فاء لاصقة تنزع، إلا إن كانت من أصل كلمة
                // الإشارة نفسها («فرحان» لا تصير «رحان»).
                let forms = ["خطه", "خطت", "خطوه", "دراسه",
                    "دراست", "هدف", "اهداف", "مشروع", "شغل",
                    "ابدا", "ابدي", "اسوي", "محتار", "حاير",
                    "ايهما", "قرار", "افضل", "اختار", "تعبان",
                    "زعلان", "حزين", "ضايج", "خايف", "قلقان",
                    "ملان", "مقهور", "فرحان", "مبسوط"]
                if out.count > 3,
                   out.hasPrefix("و") || out.hasPrefix("ف"),
                   !forms.contains(where: {
                       out.hasPrefix($0)
                   }) {
                    out = String(out.dropFirst())
                }
                for clitic in ["بال", "كال", "لال"]
                where out.hasPrefix(clitic)
                    && out.count > clitic.count + 2 {
                    out = String(out.dropFirst(clitic.count))
                    break
                }
                if out.hasPrefix("لل"), out.count > 4 {
                    out = String(out.dropFirst(2))
                }
                if out.hasPrefix("ال"), out.count > 4 {
                    out = String(out.dropFirst(2))
                }
                return out
            }
            let bareWords = ws.map(bare)
            func affirmed(_ index: Int) -> Bool {
                let before = Array(bareWords[..<index])
                if before.suffix(3).contains(where: {
                    $0 == "معني" || $0 == "يعني"
                }) { return false }
                let others: Set<String> = ["صديقي", "صديقتي",
                    "اخوي", "اخي", "اختي", "ابوي", "امي", "ابني",
                    "بنتي", "زوجتي", "زوجي", "جاري", "استاذي",
                    "صاحبي", "هو", "هي"]
                if let other = before.lastIndex(where: {
                    others.contains($0)
                }), index - other <= 3,
                   !before[other...].contains(where: {
                       $0 == "انا" || $0 == "اني"
                   }) { return false }
                let negators: Set<String> = ["مو", "ما", "لا",
                    "موش", "مش", "ليس", "ليست", "ولا"]
                if index >= 1,
                   negators.contains(bareWords[index - 1]) {
                    return false
                }
                if index >= 2,
                   negators.contains(bareWords[index - 2]),
                   ["انا", "اني", "احنا", "كلش", "هوايه",
                    "جدا", "اريد"].contains(bareWords[index - 1]) {
                    return false
                }
                return true
            }
            var signals: [(index: Int, kind: Int, sad: Bool)] = []
            for index in bareWords.indices {
                let word = bareWords[index]
                let prev = index > 0 ? bareWords[index - 1] : ""
                let next = index + 1 < bareWords.count
                    ? bareWords[index + 1] : ""
                var signal: (kind: Int, sad: Bool)? = nil
                if ["خطه", "خطت", "خطوه", "خطوات", "دراسه",
                    "دراست", "هدف", "اهداف"].contains(where: {
                        word.hasPrefix($0)
                    })
                    || (word.hasPrefix("مشروع")
                        && !["قانون", "قرار", "دستور", "نظام",
                             "لائحه"].contains(next))
                    || ["شغل", "شغلي", "شغلنا", "شغلك"]
                        .contains(word)
                    || (["ابدا", "ابدي"].contains(word)
                        && (["اريد", "نريد", "شلون", "كيف",
                             "خلينا", "راح", "تكدر", "اكدر"]
                            .contains(prev)
                            || ["منين", "شلون"].contains(next)))
                    || (word == "اسوي" && prev == "اريد") {
                    signal = (0, false)
                } else if ["محتار", "حاير", "ايهما"].contains(
                            where: { word.hasPrefix($0) })
                    || (word.hasPrefix("قرار")
                        && !["محكمه", "حكومه", "وزير", "قاضي",
                             "برلمان", "دوله", "شركه", "مجلس"]
                            .contains(next))
                    || (word == "افضل"
                        && (bareWords[max(0, index - 2)..<index]
                                .contains(where: {
                                    $0 == "شنو" || $0 == "ايهما"
                                })
                            || bareWords[(index + 1)..<min(
                                bareWords.count, index + 5)]
                                .contains("لو")))
                    || (word == "اختار"
                        && (["ايهما", "شنو", "شلون", "اريد",
                             "احتاج"].contains(prev)
                            || next == "بين"))
                    || (word == "اسوي" && prev == "لو") {
                    signal = (1, false)
                } else if ["تعبان", "زعلان", "حزين", "ضايج",
                           "خايف", "قلقان", "ملان", "مقهور"]
                            .contains(where: {
                                word.hasPrefix($0)
                            }) {
                    signal = (2, true)
                } else if ["فرحان", "مبسوط"].contains(where: {
                    word.hasPrefix($0)
                }) {
                    signal = (2, false)
                }
                if let signal, affirmed(index) {
                    signals.append((index, signal.kind,
                                    signal.sad))
                }
            }
            if signals.contains(where: { $0.sad }) { return 2 }
            if let pivot = bareWords.lastIndex(where: {
                ["بس", "لكن", "هسه", "الان"].contains($0)
            }), let last = signals.last(where: {
                $0.index > pivot
            }) { return last.kind }
            return signals.first?.kind
        }
        // الموضوع يكمل إقراراً قصيراً فقط؛ كلام موضوعي بلا
        // إشارة نقاش عام، لا يبعث نوعاً حجبه نفي أو غيره.
        let ackWords = SheikhDialogue.words(
            LibraryStore.normalized(userText))
        let isAck = ackWords.count <= 4 && ackWords.contains(
            where: {
                ["تمام", "كمل", "اي", "نعم", "زين", "طيب",
                 "وبعدين", "بعدين", "ها", "اوكي"].contains($0)
            })
        let kind = kind(in: userText)
            ?? (isAck ? kind(in: topic) : nil)
        if kind == 0 {
            let variants = [
                "تمام يا شيخ، نخطط في «\(topic)» خطوة خطوة.\(prior) شنو النتيجة اللي تريد توصلها بالضبط، وشنو عندك الآن من وقت وإمكانات؟ وشنو أول عقبة تتوقعها؟ جاوبني وأرتب لك الخطوات بأولوياتها.",
                "نكمل خطتك يا شيخ. شنو الخطوة الأصغر اللي تكدر تسويها اليوم في «\(topic)» بلا ما تنتظر الظروف الكاملة؟ وشنو اللي إذا صار تعرف أنك تقدمت فعلاً؟",
                "خلينا نراجع «\(topic)» بصراحة: شنو سويت لحد الآن، وشنو توقف، وليش؟ من جوابك نحدد الخطوة الجاية وموعدها.",
            ]
            return variants[turn % variants.count]
        }
        if kind == 1 {
            let variants = [
                "قرارك في «\(topic)» ما أخذه عنك يا شيخ، لكن نوزنه سوا: شنو الخيارات قدامك بالضبط، وشنو مكسب وخسارة كل واحد، وشنو الشيء اللي ما تتنازل عنه؟ وإذا احتجنا واقعة بحثت وقرأت المصادر.",
                "شنو اللي يميل بيك لجهة في «\(topic)» وشنو اللي يخوفك منها؟ قل الاثنين بصراحة ونفكك القرار جزءاً جزءاً.",
            ]
            return variants[turn % variants.count]
        }
        if kind == 2 {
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

    /// كلمات مفتاحية بمحتواها لا بصيغها: «الخمر/خمر/والخمر/
    /// بالخمر» كلمة واحدة تعد معاً وترجع بصيغتها المجردة،
    /// والموضوع القصير («ربا/زنا/حج/صوم/شرك») محتوى لا يرمى
    /// لطوله. إطار السؤال وأدوات الربط والضمائر وكلمات الإسناد
    /// («حدثنا/قال رسول الله صلى الله عليه وسلم») ليست كلمات
    /// مفتاحية ولو تكررت أو حملت لاصقة («وقال/والذين/فكان»)،
    /// والأرقام وحدها ليست كلمة. التساوي بترتيب أول ظهور لا
    /// بالأبجدية، فموضوع النص الأول لا يطرده حرف متأخر. تغذي
    /// كلمات اختبار المقطع واستعلام بحث نص المستخدم وتلخيصه،
    /// فدخول الإسناد فيها كان يطرد الموضوع من سقفها ويبحث
    /// بكلمات كل حديث.
    static func keywords(from text: String, limit: Int = 10) -> [String] {
        guard limit > 0 else { return [] }
        let frame: Set<String> = [
            // أدوات وضمائر وروابط
            "الذي", "التي", "الذين", "اللذان", "اللتان", "اللواتي",
            "اللائي", "هذا", "هذه", "هولاء", "ذلك", "تلك", "اوليك",
            "هنا", "هناك", "حيث", "اذا", "اذ", "لو", "لولا", "لما",
            "كلما", "عندما", "حين", "حينما", "متي", "كيف", "لماذا",
            "ماذا", "من", "ما", "لا", "لم", "لن", "ليس", "ليست",
            "كان", "كانت", "يكون", "تكون", "يكونون", "اصبح", "ظل",
            "بات", "قد", "لقد", "سوف", "ان", "انه", "انها", "لكن",
            "بل", "ثم", "او", "اي", "ايضا", "كذلك", "هكذا", "كل",
            "جميع", "بعض", "غير", "سوي", "عدا", "الا", "انما",
            "اما", "علي", "الي", "في", "عن", "مع", "عند", "لدي",
            "بين", "بعد", "قبل", "فوق", "تحت", "امام", "خلف", "وراء",
            "دون", "نحو", "هو", "هي", "هم", "هن", "هما", "نحن",
            "انا", "انت", "انتم", "انتن", "اياك", "اياه", "اياها",
            "عليه", "عليها", "عليهم", "فيه", "فيها", "منه", "منها",
            "منهم", "به", "بها", "بهم", "له", "لها", "لهم", "اليه",
            "اليها", "اليهم", "عنهم", "ذو",
            // إسناد وصيغ لا تميز مقطعاً من مقطع
            "حدثنا", "حدثني", "اخبرنا", "اخبرني", "انبانا", "انباني",
            "سمعت", "قال", "يقول", "قالت", "قالوا", "رسول", "الله",
            "النبي", "صلي", "وسلم", "رضي", "عنه", "عنها", "عنهم",
            "تعالي", "سبحانه",
        ]
        func bare(_ word: String) -> String {
            var value = word
            for prefix in ["وال", "فال", "بال", "كال", "لل", "ال"]
            where value.hasPrefix(prefix)
                && value.count - prefix.count >= 2 {
                value = String(value.dropFirst(prefix.count))
                break
            }
            if value.count >= 4, let first = value.first,
               first == "و" || first == "ف" {
                value = String(value.dropFirst())
            }
            return value
        }
        var frequency: [String: Int] = [:]
        var firstSeen: [String: Int] = [:]
        for (index, word) in SheikhDialogue.words(
            LibraryStore.normalized(text)).enumerated() {
            let key = bare(word)
            guard key.count >= 2,
                  !entityStop.contains(word),
                  !entityStop.contains(key),
                  !frame.contains(word),
                  !frame.contains(key),
                  key.unicodeScalars.contains(where: {
                      !CharacterSet.decimalDigits.contains($0)
                  }) else { continue }
            frequency[key, default: 0] += 1
            if firstSeen[key] == nil { firstSeen[key] = index }
        }
        return Array(frequency.sorted {
            if $0.value != $1.value { return $0.value > $1.value }
            return (firstSeen[$0.key] ?? 0) < (firstSeen[$1.key] ?? 0)
        }.prefix(limit).map { $0.key })
    }

    /// تصحيح الاختبار بمطابقة كلمات كاملة لا أجزاء كلمات، مع
    /// تجريد لواصق (ال/وال/بال/لل) حتى يطابق «بالصلاة» كلمة
    /// «الصلاه». النفي بنطاق جملته لا نافذة كلمتين: «ليس
    /// المقصود من الحديث أن ترك الصلاة هو الشرك» نفي كامل وإن
    /// بعدت الكلمات، و«الشرك مو هو ترك الصلاة» ينفي ما قبل مو
    /// وما بعدها. آخر موقف من الكلمة يحسم: تصحيح لاحق («مو
    /// قصدي الشرك، قصدي ترك الصلاة هو الشرك») يلغي نفياً سابقاً،
    /// وتراجع لاحق يلغي إثباتاً. الحصر («ما ترك الصلاة إلا
    /// الشرك») و«لا إله إلا الله» و«مو بس» و«من غير شك» وما
    /// الموصولة («أعرف ما الشرك») إثبات لا نفي.
    static func evaluateQuiz(answer: String, keywords: [String])
        -> (matched: [String], negated: [String], ratio: Double) {
        func bare(_ word: String) -> String {
            var value = word
            for prefix in ["وال", "بال", "فال", "كال", "لل", "ال",
                           "و", "ب", "ل", "ف"] where value.hasPrefix(prefix)
                && value.count - prefix.count >= 3 {
                value = String(value.dropFirst(prefix.count))
                break
            }
            return value
        }
        // جمل بعلامات الترقيم، و«لكن/بل» بداية جملة جديدة ولو
        // بلا فاصلة، حتى لا يعبر نفي جملة إلى إثبات التي بعدها.
        var clauses: [[String]] = []
        for part in LibraryStore.normalized(answer).components(
            separatedBy: CharacterSet(charactersIn: "،.؛:؟?!…\n")) {
            var current: [String] = []
            for word in SheikhDialogue.words(part) {
                if ["لكن", "بل"].contains(word), !current.isEmpty {
                    clauses.append(current)
                    current = []
                }
                current.append(word)
            }
            if !current.isEmpty { clauses.append(current) }
        }
        // مواضع نفي فعّالة في الجملة: بعد آخر «إلا» فقط، فما قبلها
        // حصر مثبت. «مو بس/ليس فقط» و«غير أن/من غير» وما الموصولة
        // (ليست أول الجملة أو بعدها اسم معرف) ليست نفياً.
        // (موضع، نفي خبر ينفي ما قبله أيضاً كمو/ليس؛ غير وبلا
        // تنفيان ما بعدهما فقط)
        func negationPositions(_ tokens: [String]) -> [(Int, Bool)] {
            let lastIlla = tokens.lastIndex(of: "الا") ?? -1
            var positions: [(Int, Bool)] = []
            for (index, token) in tokens.enumerated()
            where index > lastIlla {
                let next = index + 1 < tokens.count
                    ? tokens[index + 1] : ""
                if ["بس", "فقط"].contains(next),
                   ["مو", "ليس", "ليست", "ما"].contains(token) {
                    continue
                }
                switch token {
                case "ليس", "ليست", "مو", "ماكو":
                    positions.append((index, true))
                case "لم", "لن", "ميصير", "مايصير", "ولا",
                     "بلا", "بدون":
                    positions.append((index, false))
                case "لا":
                    if ["اله", "شريك", "ند", "يا"].contains(next) {
                        continue
                    }
                    positions.append((index, false))
                case "ما", "وما", "فما":
                    let clauseStart = index == 0
                        || ["ان", "انه", "لان", "لانه"].contains(
                            tokens[index - 1])
                    if clauseStart, !next.hasPrefix("ال") {
                        positions.append((index, false))
                    }
                case "غير":
                    let previous = index > 0 ? tokens[index - 1] : ""
                    if previous != "من",
                       !["ان", "انه"].contains(next) {
                        positions.append((index, false))
                    }
                default:
                    break
                }
            }
            return positions
        }
        var matched: [String] = []
        var negated: [String] = []
        for keyword in keywords {
            let target = bare(LibraryStore.normalized(keyword))
            // موقف كل ورود بالترتيب؛ الأخير وحده يحسم.
            var lastDenied: Bool? = nil
            for tokens in clauses {
                let negations = negationPositions(tokens)
                for (index, token) in tokens.enumerated()
                where bare(token) == target {
                    // منفي إن سبقه نفي في جملته، أو لحقه نفي
                    // خبره مباشرة («الشرك والكفر مو هو…»).
                    lastDenied = negations.contains {
                        $0.0 < index
                            || ($0.1 && index < $0.0 && $0.0 - index <= 2)
                    }
                }
            }
            guard let denied = lastDenied else { continue }
            if denied { negated.append(keyword) }
            else { matched.append(keyword) }
        }
        let ratio = keywords.isEmpty ? 0
            : Double(matched.count) / Double(keywords.count)
        return (matched, negated, ratio)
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
        var queries = [query]
        // الموضوع كلمة كاملة مثبتة لا احتواء جزئياً: «الشركة»
        // لا تجر الشرك و«الحجاب» لا يجر الحج، والمنفي أو
        // المصحح عنه («مو قصدي الخمر») لا يجر دليله.
        func topic(_ keywords: [String]) -> Bool {
            SheikhDoctrineGuard.affirmedTopic(
                in: query, keywords: keywords)
        }
        if SheikhDoctrineGuard.leavingPrayer(in: query) {
            queries.append("بين الرجل وبين الشرك والكفر ترك الصلاة")
            queries.append("فإن تابوا وأقاموا الصلاة فإخوانكم في الدين")
            queries.append("أضاعوا الصلاة واتبعوا الشهوات")
        }
        if topic(["غناء", "اغاني", "معازف", "موسيقي"]) {
            queries.append("يستحلون الحر والحرير والخمر والمعازف")
        }
        if topic(["لحيه", "لحي"]) {
            queries.append("أعفوا اللحى وقصوا الشوارب خالفوا المشركين")
        }
        if topic(["سرقه", "سارق", "سارقه"]) {
            queries.append("والسارق والسارقة فاقطعوا أيديهما جزاء بما كسبا")
            queries.append("لا تقطع يد السارق إلا في ربع دينار فصاعدا")
        }
        if topic(["زنا", "زاني", "زانيه"]) {
            queries.append("الزانية والزاني فاجلدوا كل واحد منهما مائة جلدة")
            queries.append("ولا تقربوا الزنى إنه كان فاحشة وساء سبيلا")
        }
        if topic(["ربا", "ربوي", "ربويه"]) {
            queries.append("أحل الله البيع وحرم الربا")
            queries.append("يمحق الله الربا ويربي الصدقات")
            queries.append("لعن الله آكل الربا وموكله")
        }
        if topic(["خمر", "خمور", "مسكر"]) {
            queries.append("إنما الخمر والميسر والأنصاب والأزلام رجس فاجتنبوه")
            queries.append("كل مسكر خمر وكل خمر حرام")
        }
        if topic(["توحيد"]) {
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
        /// لفظ مقيد بشرط أو استثناء في سياقه، يُحمل مع الحكم.
        var conditioned: Bool = false
        /// نص القيد حرفياً من المقطع، يظهر مع العنوان فلا
        /// يخرج الحكم مطلقاً وقيده مخفي في المرفق.
        var qualifier: String? = nil
    }

    /// أصناف الحسم بلفظ النصوص نفسها، بصيغة ما بعد التجريد.
    private static let verdictPhrases: [(String, [String])] = [
        ("hadd", ["فاقطعوا ايديهما", "قطع يد السارق",
                  "تقطع يد السارق", "فاجلدوا",
                  "مائه جلده", "مئه جلده", "حد الزنا"]),
        ("kufr", ["فقد كفر", "بين الشرك والكفر", "اسم الكفر",
                  "يكفر", "كفر", "شرك", "كافر", "كافره",
                  "مشرك", "مشركه"]),
        ("haram", ["حرم الربا", "لا تقربوا الزني", "كل خمر حرام",
                   "لا يجوز", "لا يحل", "حرام", "محرم", "محرمه",
                   "يحرم", "تحريم", "ممنوع", "محظور",
                   "حرم الله", "نهي عن",
                   "فاجتنبوه", "اجتنبوه", "رجس"]),
        ("wajib", ["واجب", "واجبه", "فرض", "يجب", "اوجب",
                   "افترض", "كتب عليكم"]),
        ("bidah", ["كل بدعه ضلاله", "بدعه", "محدثه"]),
        ("makruh", ["مكروه", "يكره"]),
        ("halal", ["حلال", "مباح", "يجوز", "جائز", "يحل",
                   "احل", "اباح", "لا باس"]),
        ("sunnah", ["سنه مؤكده", "سنه", "مستحب", "يستحب"]),
    ]

    private static let verdictWords: Set<String> = [
        "كافر", "كفر", "شرك", "حلال", "حرام", "يجوز", "حكم", "مسلم",
        "واجب", "فرض", "مكروه", "مباح", "سنه", "بدعه", "يصير",
        "ممنوع", "مسموح",
    ]

    /// هل في الأدلة المرتبة لفظ حسم صريح قرب موضوع السؤال؟
    /// يستعمله المدبر ليقرر مراجعة ثانية قبل أن يقول «لم أجد
    /// لفظ حسم» أو «لم أجده في مكتبتك».
    static func hasVerdict(
        query: String, ranked: [SheikhMind.RankedEvidence]) -> Bool {
        let subjectTokens = LibraryStore.tokens(query)
            .filter { !verdictWords.contains($0) }
        let subjectForms = PrivateBrain.queryGroups(subjectTokens)
            .flatMap { $0 }
        return bestVerdict(
            ranked: ranked, subjectForms: subjectForms,
            queryValue: LibraryStore.normalized(query)) != nil
    }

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

    // MARK: سياق لفظ الحسم: نفي واستثناء وشرط ونسبة وسؤال
    //
    // لفظ «حرام» وحده لا يحسم: «ليس حراماً» عكسه، و«زعموا أنه
    // حرام» نسبة لغيره، و«هل هو حرام؟» سؤال، و«لا دليل على أنه
    // حرام» غياب دليل لا حكم، و«إن استحله فقد كفر» مقيد بشرطه،
    // و«الشركة» ليست «شركاً». لذلك مطابقة كلمات كاملة لكل موضع
    // لا أول موضع جزئي، وفحص سياق الجملة قبل قبول اللفظ.

    private struct VerdictToken {
        let text: String
        let range: Range<String.Index>
        let sentence: Int
        /// شطر الجملة بين فواصل: نفي شطر لا يعبر إلى حكم شطر
        /// آخر («العصير ليس حراماً، والخمر حرام»).
        let clause: Int
    }

    private static func verdictTokens(
        in haystack: String
    ) -> (tokens: [VerdictToken], questionSentences: Set<Int>) {
        var tokens: [VerdictToken] = []
        var questionSentences: Set<Int> = []
        var sentence = 0
        var clause = 0
        var current = ""
        var currentStart: String.Index?
        func flush(end: String.Index) {
            guard let start = currentStart, !current.isEmpty else {
                current = ""; currentStart = nil; return
            }
            tokens.append(VerdictToken(
                text: current, range: start..<end,
                sentence: sentence, clause: clause))
            current = ""; currentStart = nil
        }
        var index = haystack.startIndex
        while index < haystack.endIndex {
            let character = haystack[index]
            if character.isLetter || character.isNumber {
                if currentStart == nil { currentStart = index }
                current.append(character)
            } else {
                flush(end: index)
                if character == "؟" || character == "?" {
                    questionSentences.insert(sentence)
                    sentence += 1
                    clause += 1
                } else if ".!؛\n".contains(character) {
                    sentence += 1
                    clause += 1
                } else if "،,:".contains(character) {
                    clause += 1
                }
            }
            index = haystack.index(after: index)
        }
        flush(end: haystack.endIndex)
        return (tokens, questionSentences)
    }

    /// صيغ كلمة بمطابقة كاملة: سوابق «وال/بال/لل/و/ف/ب/ل» ولاحقة
    /// التنوين وجمع المذكر، بلا نزع «ة» حتى لا تصير «الشركة» شركاً.
    private static func tokenVariants(_ token: String) -> Set<String> {
        var variants: Set<String> = [token]
        var bases: Set<String> = [token]
        for prefix in ["وال", "بال", "كال", "فال", "لل", "ال"]
        where token.hasPrefix(prefix)
            && token.count > prefix.count + 2 {
            bases.insert(String(token.dropFirst(prefix.count)))
        }
        for base in Array(bases) {
            variants.insert(base)
            if let first = base.first, "وفبلك".contains(first),
               base.count > 3 {
                variants.insert(String(base.dropFirst()))
            }
            for suffix in ["ون", "ين", "ا"]
            where base.hasSuffix(suffix)
                && base.count > suffix.count + 2 {
                variants.insert(String(base.dropLast(suffix.count)))
            }
        }
        return variants
    }

    private static func tokenMatches(_ token: String,
                                     _ phraseToken: String) -> Bool {
        !tokenVariants(token).isDisjoint(
            with: tokenVariants(phraseToken))
    }

    private static func tokenIs(_ token: VerdictToken,
                                _ markers: Set<String>) -> Bool {
        !tokenVariants(token.text).isDisjoint(with: markers)
    }

    private static func negatedKind(_ kind: String) -> String? {
        switch kind {
        case "haram": return "notHaram"
        case "kufr": return "notKufr"
        case "wajib": return "notWajib"
        case "bidah": return "notBidah"
        case "makruh": return "notMakruh"
        case "halal": return "notHalal"
        case "sunnah": return "notSunnah"
        default: return nil
        }
    }

    /// أقوى لفظ حسم قريب من موضوع السؤال في نص راجع فعلاً،
    /// بسياقه: المنفي ينقلب نفياً صريحاً أو يُرفض، والمنسوب
    /// لزاعم أو الواقع في سؤال أو غياب الدليل لا يحسم، والمقيد
    /// بشرط أو استثناء يُحمل قيده معه. القرب شرط أيضاً: لفظ
    /// «حرام» في آخر الكتاب لا يحسم سؤالاً عنه، ولفظ العنوان
    /// وحده لا يحسم بلا نص.
    private static func bestVerdict(
        ranked: [SheikhMind.RankedEvidence],
        subjectForms: [String], queryValue: String) -> Verdict? {
        var best: Verdict?
        let subjectSet = Set(subjectForms)
        for item in ranked {
            let heading = QuranText.searchNormalized(item.passage.heading)
            let haystack = heading + " "
                + QuranText.searchNormalized(item.passage.text)
            let headingEnd = haystack.index(
                haystack.startIndex, offsetBy: heading.count)
            let parsed = verdictTokens(in: haystack)
            let tokens = parsed.tokens
            guard !tokens.isEmpty else { continue }
            // صيغ كل كلمة مرة واحدة، لا عند كل عبارة حسم.
            let variantSets = tokens.map { tokenVariants($0.text) }
            // مواضع الموضوع بكلمات كاملة أو صيغها، لا داخل كلمة
            // أخرى («شرك» داخل «الشركة» ليس موضوعاً ولا حكماً).
            var subjectAt: [(at: String.Index, clause: Int,
                             sentence: Int)] = []
            for (index, token) in tokens.enumerated()
            where !variantSets[index].isDisjoint(with: subjectSet)
                || subjectForms.contains(where: {
                    $0.count >= 3 && token.text.hasPrefix($0)
                }) {
                subjectAt.append((token.range.lowerBound, token.clause,
                                  token.sentence))
            }
            guard !subjectAt.isEmpty else { continue }
            for (kind, phrases) in verdictPhrases {
                for phrase in phrases {
                    let phraseTokens = phrase.split(separator: " ")
                        .map(String.init)
                    let phraseVariants = phraseTokens.map {
                        tokenVariants($0)
                    }
                    guard !phraseTokens.isEmpty,
                          tokens.count >= phraseTokens.count
                    else { continue }
                    var occurrences = 0
                    for start in 0...(tokens.count - phraseTokens.count) {
                        var matched = true
                        for offset in phraseTokens.indices
                        where variantSets[start + offset].isDisjoint(
                            with: phraseVariants[offset]) {
                            matched = false
                            break
                        }
                        guard matched else { continue }
                        occurrences += 1
                        if occurrences > 24 { break }
                        let end = start + phraseTokens.count
                        let first = tokens[start]
                        // لفظ العنوان وحده لا يحسم بلا نص بعده.
                        guard first.range.lowerBound >= headingEnd
                        else { continue }
                        // موضوع في شطر آخر أبعد حكماً ولو قرب
                        // حرفياً عبر الفاصلة.
                        let distance = subjectAt.map { subject in
                            abs(haystack.distance(
                                from: subject.at,
                                to: first.range.lowerBound))
                                + (subject.clause == first.clause
                                    ? 0 : 90)
                        }.min() ?? Int.max
                        guard distance <= 260 else { continue }
                        // موضوع لا يظهر إلا في جملة لاحقة للحكم:
                        // الحكم لموضوع جملته («البلور حرام. أما
                        // الزركش فمذكور…») فلا ينقل للمسؤول عنه.
                        // الموضوع في الجملة نفسها أو قبلها أو في
                        // العنوان مقبول بقرب المسافة أعلاه.
                        guard subjectAt.contains(where: {
                            $0.sentence <= first.sentence
                        }) else { continue }
                        // حدود جملة اللفظ وسياقه قبلها وبعدها.
                        var sentenceStart = start
                        while sentenceStart > 0,
                              tokens[sentenceStart - 1].sentence
                                == first.sentence {
                            sentenceStart -= 1
                        }
                        var sentenceEnd = end
                        while sentenceEnd < tokens.count,
                              tokens[sentenceEnd].sentence
                                == first.sentence {
                            sentenceEnd += 1
                        }
                        var clauseStart = start
                        while clauseStart > sentenceStart,
                              tokens[clauseStart - 1].clause
                                == first.clause {
                            clauseStart -= 1
                        }
                        let beforeStart = max(clauseStart, start - 9)
                        let before = Array(tokens[beforeStart..<start])
                        // النسبة والتصحيح والشرط بحدود الجملة،
                        // والنفي وحده بحدود الشطر.
                        let sentenceBeforeStart = max(
                            sentenceStart, start - 12)
                        let beforeSentence = Array(
                            tokens[sentenceBeforeStart..<start])
                        let afterEnd = min(sentenceEnd, end + 9)
                        let after = Array(tokens[end..<afterEnd])
                        // تصحيح صريح يقطع نسبة ما قبله: «قال
                        // بعضهم حرام، والصحيح أنه ليس حراماً».
                        var scopeStart = 0
                        for (offset, token) in beforeSentence.enumerated()
                        where tokenIs(token, ["الصحيح", "الصواب",
                                              "الحق", "بل"]) {
                            scopeStart = offset
                        }
                        let scoped = beforeSentence.isEmpty
                            ? beforeSentence
                            : Array(beforeSentence[scopeStart...])
                        let scopedTexts = scoped.map(\.text)
                        func scopedHas(_ markers: Set<String>) -> Bool {
                            scoped.contains { tokenIs($0, markers) }
                        }
                        func scopedPair(_ a: String, _ b: String) -> Bool {
                            guard scopedTexts.count >= 2 else {
                                return false
                            }
                            for index in 0..<(scopedTexts.count - 1)
                            where tokenMatches(scopedTexts[index], a)
                                && tokenMatches(scopedTexts[index + 1], b) {
                                return true
                            }
                            return false
                        }
                        // سؤال في النص لا حكم، ونسبة لزاعم أو
                        // بعضهم بلا تصحيح لا حسم، وغياب الدليل
                        // أو الثبوت ليس حكماً بالعكس ولا بالأصل.
                        if parsed.questionSentences.contains(first.sentence),
                           scopedHas(["هل", "اليس", "اليست"]) {
                            continue
                        }
                        if scopedHas(["زعم", "زعموا", "ادعي", "ادعوا",
                                      "قيل", "يقال", "ظن", "ظنوا"])
                            || scopedPair("قال", "بعضهم")
                            || scopedPair("ذهب", "بعضهم")
                            || scopedPair("لم", "يثبت")
                            || scopedPair("لا", "يثبت")
                            || scopedPair("لم", "يقل")
                            || scopedPair("لا", "دليل")
                            || scopedPair("لا", "نعلم")
                            || scopedPair("غير", "ثابت") {
                            continue
                        }
                        // «سنة» عام وتاريخ لا سنة شرعية.
                        if phrase == "سنه" {
                            let next = after.first?.text ?? ""
                            let previous = before.last?.text ?? ""
                            if next.first?.isNumber == true
                                || ["هجريه", "ميلاديه"].contains(next)
                                || (["في", "عام"].contains(previous)
                                    && next.first?.isNumber == true) {
                                continue
                            }
                        }
                        // نفي قريب قبل اللفظ، بلا «لا شك/لا بد/
                        // غير أن» وبلا «ليس إلا» حصراً مثبتاً.
                        var negator: String?
                        if phraseTokens.first != "لا" {
                            let window = Array(before.suffix(4))
                            for (offset, token) in window.enumerated() {
                                guard tokenIs(token, [
                                    "ليس", "ليست", "ليسوا", "ما", "لا",
                                    "لم", "لن", "غير", "مو", "مش",
                                ]) else { continue }
                                let following = offset + 1 < window.count
                                    ? window[offset + 1].text : ""
                                let afterNegator = Array(
                                    window.dropFirst(offset + 1))
                                if ["شك", "ريب", "بد"].contains(following)
                                    || (token.text == "غير"
                                        && following == "ان")
                                    || afterNegator.contains(where: {
                                        tokenIs($0, ["الا"])
                                    }) {
                                    continue
                                }
                                negator = token.text
                            }
                        }
                        let exceptionAfter = after.prefix(6).contains {
                            tokenIs($0, ["الا"])
                        }
                        var conditioned = exceptionAfter
                            || scopedHas(["اذا", "لو", "بشرط", "كلما"])
                            || after.contains {
                                tokenIs($0, ["اذا", "بشرط"])
                            }
                        // «إن» أول الجملة شرط، و«من استحل/جحد»
                        // قيد تكفير لا إطلاق.
                        if sentenceStart < start,
                           tokenIs(tokens[sentenceStart],
                                   ["ان", "وان", "فان"]) {
                            conditioned = true
                        }
                        if kind == "kufr",
                           scopedHas(["استحل", "استحله", "جحد",
                                      "انكر", "مستحلا"]) {
                            conditioned = true
                        }
                        var effectiveKind = kind
                        if let negator {
                            if exceptionAfter,
                               ["لا", "لم", "لن"].contains(negator) {
                                // «لا تقطع يد السارق إلا في ربع
                                // دينار»: حد مقيد بعتبة، لا نفي حد.
                                conditioned = true
                            } else if let flipped = negatedKind(kind) {
                                effectiveKind = flipped
                            } else {
                                continue
                            }
                        }
                        // نص القيد حرفياً من الأصل بمحاذاة
                        // الكلمات: استثناء بعد الحكم حتى آخر
                        // جملته، أو شرط قبله حتى الحكم. بلا
                        // محاذاة سليمة يبقى القيد عاماً في العنوان
                        // ولا يُخترع اقتباس.
                        var qualifier: String?
                        if conditioned {
                            let headingTokens = verdictTokens(
                                in: heading).tokens.count
                            var original: [(String,
                                            Range<String.Index>)] = []
                            var wordStart: String.Index?
                            var cursor = item.passage.text.startIndex
                            while cursor < item.passage.text.endIndex {
                                let character = item.passage.text[cursor]
                                if character.isLetter
                                    || character.isNumber {
                                    if wordStart == nil {
                                        wordStart = cursor
                                    }
                                } else if let begin = wordStart {
                                    original.append((
                                        QuranText.searchNormalized(String(
                                            item.passage.text[begin..<cursor])),
                                        begin..<cursor))
                                    wordStart = nil
                                }
                                cursor = item.passage.text.index(
                                    after: cursor)
                            }
                            if let begin = wordStart {
                                original.append((
                                    QuranText.searchNormalized(String(
                                        item.passage.text[begin...])),
                                    begin..<item.passage.text.endIndex))
                            }
                            func segment(_ from: Int,
                                         _ to: Int) -> String? {
                                let low = from - headingTokens
                                let high = to - headingTokens
                                guard low >= 0, high > low,
                                      high <= original.count
                                else { return nil }
                                let bounds = original[low].1.lowerBound
                                    ..< original[high - 1].1.upperBound
                                let text = String(
                                    item.passage.text[bounds])
                                    .trimmingCharacters(
                                        in: .whitespacesAndNewlines)
                                return text.isEmpty || text.count > 180
                                    ? nil : text
                            }
                            var parts: [String] = []
                            if let at = (end..<sentenceEnd).first(
                                where: {
                                    tokenIs(tokens[$0], ["الا"])
                                }),
                               let part = segment(at, sentenceEnd) {
                                parts.append(part)
                            }
                            if let at = (sentenceStart..<start).first(
                                where: {
                                    tokenIs(tokens[$0],
                                            ["اذا", "لو", "بشرط"])
                                        || ($0 == sentenceStart
                                            && tokenIs(tokens[$0],
                                                       ["ان", "وان",
                                                        "فان"]))
                                }),
                               let part = segment(at, start) {
                                parts.append(part)
                            }
                            if !parts.isEmpty {
                                qualifier = parts.joined(
                                    separator: "؛ ")
                            }
                        }
                        var score = item.coverage * 10
                            + Double(max(0, 260 - distance)) / 26
                            + Double(phrase.count) / 4
                            + Double(phraseTokens.count)
                        if scopedHas(["الصحيح", "الصواب"]) {
                            score += 4
                        }
                        // صنف الحسم الموافق لصيغة السؤال يتقدم
                        // لفظاً عابراً من صنف آخر في المقطع نفسه،
                        // ونفيه الموافق كذلك.
                        if effectiveKind == "kufr"
                            || effectiveKind == "notKufr",
                           queryValue.contains("كافر")
                            || queryValue.contains("كفر") {
                            score += 6
                        }
                        if ["haram", "halal", "notHaram", "notHalal"]
                            .contains(effectiveKind),
                           queryValue.contains("حلال")
                            || queryValue.contains("حرام")
                            || queryValue.contains("يجوز")
                            || queryValue.contains("يصير") {
                            score += 6
                        }
                        if effectiveKind == "wajib"
                            || effectiveKind == "notWajib",
                           queryValue.contains("واجب")
                            || queryValue.contains("فرض") {
                            score += 6
                        }
                        if item.passage.bookID == "quran-tanzil" {
                            score += 2
                        }
                        if ["bukhari", "muslim"].contains(
                            item.passage.bookID) {
                            score += 2
                        }
                        if best == nil || score > (best?.score ?? 0) {
                            best = Verdict(
                                kind: effectiveKind, phrase: phrase,
                                passage: item.passage, score: score,
                                conditioned: conditioned,
                                qualifier: qualifier)
                        }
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
        // مقعد الحسم محجوز أولاً: ترتيب الإضافة السابق (آية ثم
        // حديث ثم حسم بسقف اثنين) كان يطرد نص الحسم من الوجه
        // إن كان في كتاب ثالث، فيستشهد الجواب بكتاب لا يعرضه.
        // ترتيب العرض يعود قرآناً أولاً بعد الحجز.
        add(verdict?.passage)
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
        for item in ranked where chosen.count < cap {
            if chosen.contains(where: {
                $0.bookTitle == item.passage.bookTitle
            }), ranked.count > cap { continue }
            add(item.passage)
        }
        if chosen.isEmpty { add(ranked.first?.passage) }
        if let at = chosen.firstIndex(where: {
            $0.bookID == "quran-tanzil"
        }), at > 0 {
            chosen.insert(chosen.remove(at: at), at: 0)
        }
        return chosen
    }

    /// اقتباس قصير حرفي: نافذة حول لفظ الحسم أو الموضوع من النص
    /// الأصلي كما هو، والنص الكامل يبقى خلف فتح المقطع.
    static func excerpted(_ passage: DisplayPassage,
                          subjectForms: [String],
                          verdictPhrase: String?) -> DisplayPassage {
        if passage.bookID == "quran-tanzil"
            || passage.text.count <= 460 { return passage }
        // مسح كلمات الأصل بمدياتها وإزاحاتها وتطبيع كل كلمة:
        // صيغ الموضوع مطبعة («الزكاه/الموسيقي») ونص الكتاب
        // لا («الزكاة/الموسيقى/الزَّكَاةَ»)، فالبحث الحرفي عن
        // الصيغة في الأصل كان يفشل ويرجع أول المقطع بلا موضوع،
        // ومراسي محفوظة («الصلاة») في أول المقطع كانت تخطف
        // النافذة من موضوع السؤال في آخره، والنافذة بإزاحة
        // حروف كانت تبدأ وتنتهي في وسط كلمة.
        var words: [(String, Range<String.Index>, Int)] = []
        var wordStart: String.Index? = nil
        var wordOffset = 0
        var offset = 0
        var index = passage.text.startIndex
        while index < passage.text.endIndex {
            let character = passage.text[index]
            if character.isLetter || character.isNumber {
                if wordStart == nil {
                    wordStart = index
                    wordOffset = offset
                }
            } else if let begin = wordStart {
                words.append((QuranText.searchNormalized(
                    String(passage.text[begin..<index])),
                    begin..<index, wordOffset))
                wordStart = nil
            }
            offset += 1
            index = passage.text.index(after: index)
        }
        if let begin = wordStart {
            words.append((QuranText.searchNormalized(
                String(passage.text[begin...])),
                begin..<passage.text.endIndex, wordOffset))
        }
        guard !words.isEmpty else {
            return copy(passage,
                        text: String(passage.text.prefix(440)) + "…")
        }
        let subjects = Set(subjectForms.filter { $0.count >= 2 })
        let matchedForms: [Set<String>] = words.map {
            tokenVariants($0.0).intersection(subjects)
        }
        var verdictStarts: Set<Int> = []
        if let verdictPhrase, !verdictPhrase.isEmpty {
            let needle = SheikhDialogue.words(
                QuranText.searchNormalized(verdictPhrase))
            if !needle.isEmpty, needle.count <= words.count {
                for at in 0...(words.count - needle.count)
                where needle.indices.allSatisfy({
                    tokenMatches(words[at + $0].0, needle[$0])
                }) { verdictStarts.insert(at) }
            }
        }
        // مراسي الموضوعات الكبرى إشارة أخيرة فقط حين لا صيغ
        // موضوع ولا لفظ حسم (عرض الواجهة العام)، لا تخطف
        // نافذة سؤال له موضوعه المسمى.
        var anchorStarts: Set<Int> = []
        if subjects.isEmpty && verdictStarts.isEmpty {
            let anchors = ["فاقطعوا ايديهما", "السارق", "فاجلدوا",
                           "الزانيه", "ترك الصلاه", "الصلاه",
                           "المعازف", "اللحي", "الربا", "الخمر",
                           "التوحيد", "لا اله الا الله"]
            for anchor in anchors {
                let needle = SheikhDialogue.words(anchor)
                guard needle.count <= words.count else { continue }
                for at in 0...(words.count - needle.count)
                where needle.indices.allSatisfy({
                    tokenMatches(words[at + $0].0, needle[$0])
                }) { anchorStarts.insert(at) }
            }
        }
        let candidates = words.indices.filter {
            !matchedForms[$0].isEmpty || verdictStarts.contains($0)
                || anchorStarts.contains($0)
        }
        guard let first = candidates.first else {
            // لا موضوع ولا حسم ولا مرساة: أول المقطع بحد كلمة.
            var endWord = 0
            while endWord + 1 < words.count,
                  words[endWord + 1].2 <= 440 { endWord += 1 }
            var excerpt = String(
                passage.text[words[0].1.lowerBound..<words[endWord].1.upperBound])
            if words[endWord].1.upperBound < passage.text.endIndex {
                excerpt += "…"
            }
            return copy(passage, text: excerpt)
        }
        // المركز أكثف نافذة كلمات: صيغ موضوع متميزة أولاً،
        // ثم ورود الموضوع، ولفظ الحسم قريباً منه لا وحده في
        // باب آخر؛ فالذكر العابر الأول لا يغلب موضع الكلام
        // الفعلي في الموضوع، وعند التساوي الأسبق.
        var center = first
        var bestScore = -1
        for candidate in candidates {
            let low = max(0, candidate - 30)
            let high = min(words.count, candidate + 31)
            var distinct: Set<String> = []
            var subjectHits = 0
            var verdictHits = 0
            var anchorHits = 0
            for at in low..<high {
                distinct.formUnion(matchedForms[at])
                if !matchedForms[at].isEmpty { subjectHits += 1 }
                if verdictStarts.contains(at) { verdictHits += 1 }
                if anchorStarts.contains(at) { anchorHits += 1 }
            }
            let score = distinct.count * 4 + subjectHits
                + verdictHits * 3 + anchorHits
            if score > bestScore {
                bestScore = score
                center = candidate
            }
        }
        // نافذة نحو 460 حرفاً بحدود كلمات كاملة، وما نقص من
        // جهة لبلوغ طرف النص يزاد في الجهة الأخرى.
        let centerOffset = words[center].2
        var startWord = center
        while startWord > 0,
              centerOffset - words[startWord - 1].2 <= 200 {
            startWord -= 1
        }
        let leftUsed = centerOffset - words[startWord].2
        var endWord = center
        while endWord + 1 < words.count,
              words[endWord + 1].2 - centerOffset
                <= 260 + (200 - leftUsed) {
            endWord += 1
        }
        let rightUsed = words[endWord].2 - centerOffset
        while startWord > 0,
              centerOffset - words[startWord - 1].2
                <= 200 + (260 - rightUsed) {
            startWord -= 1
        }
        var excerpt = String(passage.text[
            words[startWord].1.lowerBound..<words[endWord].1.upperBound])
        if words[startWord].1.lowerBound > passage.text.startIndex {
            excerpt = "…" + excerpt
        }
        if words[endWord].1.upperBound < passage.text.endIndex {
            excerpt += "…"
        }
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
        // الموضوع المعروض من كلام المستخدم الأصلي لا طبقة
        // البحث المطبعة: «الزكاة/الموسيقى/الإسبال» لا تخرج
        // «الزكاه/الموسيقي/الاسبال». وعند جهل جنس الموضوع
        // وعدده تصاغ الجملة حول «حكم» المذكر بدل تخمين
        // «هذا/هذه» وضمير قد يخالفانه.
        var originalWords: [String: String] = [:]
        for word in query.components(
            separatedBy: CharacterSet.alphanumerics.inverted)
        where !word.isEmpty {
            let key = LibraryStore.normalized(word)
            if originalWords[key] == nil { originalWords[key] = word }
        }
        // إطار الشرط والاستثناء ليس من اسم الموضوع المعروض.
        var displayTokens = subjectTokens
        if let cut = displayTokens.firstIndex(where: {
            ["الا", "بس", "لكن"].contains($0)
        }), cut > 0 {
            displayTokens = Array(displayTokens[..<cut])
        }
        displayTokens = displayTokens.filter {
            !["اذا", "لو", "ان", "كان", "يكون", "عندي", "فما",
              "حكمه", "حكمها"].contains($0)
        }
        if displayTokens.isEmpty { displayTokens = subjectTokens }
        let subject = displayTokens.isEmpty
            ? "ما سألت عنه"
            : displayTokens.prefix(3)
                .map { originalWords[$0] ?? $0 }
                .joined(separator: " ")
        let ruling = "حكم «\(subject)»"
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
                    ? "نعم يا شيخ، \(ruling) كفر بحسب نص كتبك بلفظه."
                    : "\(ruling) كفر يا شيخ بحسب نص كتبك بلفظه."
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
                    ? "لا يا شيخ، لا يجوز؛ \(ruling) حرام بحسب نص كتبك بلفظه."
                    : "\(ruling) حرام يا شيخ بحسب نص كتبك بلفظه."
            }
        case "wajib":
            if value.contains("توحيد") {
                headline = "التوحيد واجب يا شيخ، وهو أن تعبد الله وحده ولا تشرك به شيئاً؛ هذا أصل دينك في نص كتبك."
            } else {
                headline = yesNo
                    ? "نعم يا شيخ، \(ruling) واجب بحسب نص كتبك بلفظه."
                    : "\(ruling) واجب يا شيخ بحسب نص كتبك بلفظه."
            }
        case "bidah":
            headline = "\(ruling) أنه بدعة يا شيخ بحسب نص كتبك بلفظه."
        case "makruh":
            headline = "\(ruling) مكروه يا شيخ بحسب نص كتبك بلفظه."
        case "halal":
            headline = yesNo
                ? "نعم يا شيخ، يجوز؛ نص كتبك يقرنه بلفظ «\(verdict.phrase)»."
                : "\(ruling) مباح يا شيخ بحسب نص كتبك بلفظه."
        // نفي صريح في النص: يُقال بنفيه كما هو، لا يُقلب
        // إثباتاً ولا يُزاد عليه حكم آخر لم يقله النص.
        case "notHaram":
            headline = "لا يا شيخ، \(ruling) ليس حراماً بحسب نص كتبك بلفظه؛ فلا أحرّم ما نفى النص تحريمه."
        case "notKufr":
            headline = "لا يا شيخ، \(ruling) ليس كفراً، ولا يكفر بهذا وحده بحسب نص كتبك بلفظه؛ فلا أكفّر بلا نص."
        case "notWajib":
            headline = "لا يا شيخ، \(ruling) ليس واجباً بحسب نص كتبك بلفظه؛ فلا أفرضه عليك بلا نص."
        case "notHalal":
            headline = "لا يا شيخ، \(ruling) ليس حلالاً بحسب نص كتبك بلفظه؛ ولا أزيد على نفي النص حكماً لم يقله."
        case "notBidah":
            headline = "لا يا شيخ، \(ruling) ليس بدعة بحسب نص كتبك بلفظه؛ فلا أبدّع ما نفى النص عنه البدعة."
        case "notMakruh":
            headline = "لا يا شيخ، \(ruling) ليس مكروهاً بحسب نص كتبك بلفظه."
        case "notSunnah":
            headline = "لا يا شيخ، \(ruling) ليس سنة بحسب نص كتبك بلفظه؛ فلا أنسبه إلى السنة بلا نص."
        case "sunnah":
            headline = "\(ruling) سنة يا شيخ بحسب نص كتبك بلفظه."
        default:
            headline = "يا شيخ، لم أجد في كتبك لفظ حسم صريحاً، فلن أخترع حكماً."
        }
        var finalHeadline = headline
        if verdict.conditioned {
            // القيد في العنوان نفسه لكل صنف، لا تحذيراً عاماً
            // في السطر الثاني وحده: «حرام إلا عند الضرورة»
            // لا يخرج «هذا حرام فلا تقربه» مطلقاً.
            if finalHeadline.hasSuffix(".") {
                finalHeadline.removeLast()
            }
            if let qualifier = verdict.qualifier {
                finalHeadline += " بقيده في النص: «\(qualifier)»"
                    + "، لا إطلاقاً بلا قيده."
            } else {
                finalHeadline += " بشرط النص وقيده كما في المرفق،"
                    + " لا إطلاقاً بلا قيده."
            }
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
        // شرط السؤال أو استثناؤه يلحق بسجل الخلاف أو
        // الإجماع الصريح ولا يستبدله، وقيد النص الذي ظهر في
        // العنوان لا يعاد تحذيراً مطولاً ثانياً.
        if SheikhMind.isConditional(value) {
            line2 += " وانتبه لشرطك في السؤال وطبّقه على لفظ النص كما هو؛ ما لم يذكره النص لا أثبته له."
        } else if SheikhMind.hasException(value) {
            line2 += " واستثناءك بـ«بس/لكن/إلا» يحتاج نصاً يذكر حالك المستثناة بلفظها؛ إن لم تجده في المرفق فحدّدها وأبحث بكلماتها."
        }
        if verdict.conditioned {
            line2 += " وطبّق قيد النص المرفق بمرجعه قبل تنزيله."
        }
        return (finalHeadline, line1 + "\n" + line2)
    }

    // MARK: حكم فلان بوصف المستخدم
    //
    // وصف المستخدم واقعة مفروضة منه لا ثبوت خارجي، والحكم
    // من سجل مسترجع من كتبه وحده عبر bestVerdict القائم:
    // لا قائمة أفعال وأحكام هنا، ألفاظ تصنيف النص المسترجع
    // في verdictPhrases وحدها. الاستخراج نحوٌ خفيف: شخص
    // وفعل كما قالهما، وظرف مذكور (نقل/فرض/إكراه/خطأ/جهل/
    // مزاح) لا يخترع ظرفاً لم يذكره.

    enum DescribedCircumstance: String, Sendable {
        case quoting, hypothetical, coercion
        case mistake, ignorance, joking

        var label: String {
            switch self {
            case .quoting: return "نقلاً عن غيره"
            case .hypothetical: return "فرضاً"
            case .coercion: return "إكراهاً"
            case .mistake: return "خطأً"
            case .ignorance: return "جهلاً"
            case .joking: return "مزاحاً"
            }
        }
    }

    struct DescribedIncident {
        /// الشخص كما سماه المستخدم بلفظه الأصلي.
        let person: String
        /// الفعل أو المعتقد كما وصفه، بلا ذيل سؤال الحكم.
        let act: String
        /// استعلام بحث الكتب: ألفاظ الفعل وحدها، فارغ إن كان
        /// الوصف مبهماً («سوه شي») فلا بحث أعمى.
        let searchQuery: String
        let circumstances: [DescribedCircumstance]
    }

    /// صيغ معقولة: «فلان يفعل كذا ما حكمه»، «شخص يقول...
    /// هل هو كافر»، «زيد يشرب... شنو حكمه»، «شنو حكم واحد
    /// يسوي...»، «من فعل... هل يكفر». سؤال فعل بلا شخص
    /// («ما حكم الخمر») ليس منها ويرجع nil لمساره القائم.
    static func describedIncident(
        _ original: String) -> DescribedIncident? {
        let originalWords = original.components(
            separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
        let words = originalWords.map { LibraryStore.normalized($0) }
        guard words.count >= 2 else { return nil }
        // معنى أو نص أو شرح طلب علم لا حكم على شخص موصوف.
        let wordSet = Set(words)
        if !wordSet.isDisjoint(with: ["معني", "تفسير", "تعريف"]) {
            return nil
        }
        var start = 0
        var rulingFrame = false
        let leading: Set<String> = [
            "يا", "شيخ", "ما", "شنو", "ماذا", "هل", "حكم",
            "فما", "شلون", "قلي", "كلي",
        ]
        while start < words.count, leading.contains(words[start]) {
            if words[start] == "حكم" { rulingFrame = true }
            start += 1
        }
        guard start < words.count else { return nil }
        // ذيل سؤال الحكم على الشخص، يرجع فوق كلمات إطاره
        // («شنو حكمه/هل هو كافر/هل فاعله كافر»).
        let tailWords: Set<String> = [
            "حكمه", "حكمها", "حكمهم", "كافر", "كافره", "يكفر",
            "تكفر", "مرتد", "مرتده", "عاصي", "عاصيه", "فاسق",
            "المله", "مسلم", "مسلمه",
        ]
        var tail: Int?
        var doerTail = false
        var index = start + 1
        while index < words.count {
            if tailWords.contains(words[index])
                && (index >= words.count - 4
                    || ["حكمه", "حكمها", "حكمهم"]
                        .contains(words[index])) {
                var cut = index
                let frame: Set<String> = [
                    "شنو", "ما", "هل", "فما", "هو", "هي", "يكون",
                    "يصير", "لو", "او", "ام", "فاعله", "فاعلها",
                    "صاحبه", "هذا", "بعده", "باقي",
                ]
                while cut > start + 1, frame.contains(words[cut - 1]) {
                    if ["فاعله", "فاعلها", "صاحبه"]
                        .contains(words[cut - 1]) {
                        doerTail = true
                    }
                    cut -= 1
                }
                tail = cut
                break
            }
            index += 1
        }
        let end = tail ?? words.count
        guard end > start else { return nil }
        let markers: Set<String> = [
            "فلان", "فلانه", "شخص", "واحد", "وحده", "رجل",
            "امراه", "شاب", "بنت", "اخوي", "اخي", "صديقي",
            "صاحبي", "جاري", "ابوي", "امي", "ابني", "زوجتي",
            "انسان", "رجال", "ناس", "قريبي", "زميلي",
        ]
        var personAt: Int?
        for at in start..<min(end, start + 3) {
            if markers.contains(words[at])
                || (at == start && words[at] == "من") {
                personAt = at
                break
            }
        }
        let person: String
        let actStart: Int
        if doerTail, personAt == nil {
            person = "فاعل هذا الفعل"
            actStart = start
        } else if let personAt {
            person = words[personAt] == "من"
                ? "من فعل هذا" : originalWords[personAt]
            actStart = personAt + 1
        } else if tail != nil, end - start >= 2,
                  !["اذا", "لو", "شرب", "ترك", "فعل", "قال"]
                    .contains(words[start]) {
            // اسم + فعل: ذيل حكم على شخص يجعل أول كلمة الاسم
            // المذكور؛ بلا ذيل لا نخمن اسماً من جملة فعل.
            person = originalWords[start]
            actStart = start + 1
        } else {
            return nil
        }
        if tail == nil, !rulingFrame { return nil }
        guard actStart < end else { return nil }
        let act = originalWords[actStart..<end]
            .joined(separator: " ")
        var circumstances: [DescribedCircumstance] = []
        func has(_ set: Set<String>) -> Bool {
            !wordSet.isDisjoint(with: set)
        }
        func pair(_ a: String, _ b: String) -> Bool {
            guard words.count >= 2 else { return false }
            for at in 0..<(words.count - 1)
            where words[at] == a && words[at + 1] == b {
                return true
            }
            return false
        }
        if has(["ينقل", "نقل", "ناقل", "يروي", "نقلا", "روايه"])
            || pair("يحجي", "عن") || pair("يحكي", "عن") {
            circumstances.append(.quoting)
        }
        if has(["لو", "افرض", "فرضا", "تخيل", "اذا", "مثلا"]) {
            circumstances.append(.hypothetical)
        }
        if has(["مكره", "اكراه", "اجبروه", "اجبره", "بالقوه",
                "هددوه", "مهدد", "غصب", "مجبور"]) {
            circumstances.append(.coercion)
        }
        if has(["خطا", "بالغلط", "غلطان", "ناسي", "نسي",
                "نسيان", "سهوا"]) || pair("بدون", "قصد")
            || pair("مو", "قاصد") {
            circumstances.append(.mistake)
        }
        if has(["جاهل", "جهل", "بجهل", "ميدري", "ميعرف"])
            || pair("ما", "يعرف") || pair("ما", "يدري") {
            circumstances.append(.ignorance)
        }
        if has(["مزاح", "يمزح", "مازح", "مزح", "شقه", "يشاقي"]) {
            circumstances.append(.joking)
        }
        // استعلام الفعل وحده: أفعال عامة ومبهم وظرف وإطار لا
        // تسمي واقعة، فلا تستهلك مجموعات مطابقة في الكتب.
        let dropped: Set<String> = [
            "يفعل", "فعل", "يسوي", "سوي", "سوه", "سوى", "يعمل",
            "عمل", "يقول", "قال", "تقول", "قالت", "يعتقد",
            "يرتكب", "ارتكب", "يسويها", "يفعلها", "كذا", "وكذا",
            "شي", "شيء", "شيئا", "شغله", "حاجه", "سالفه",
            "امر", "هيج", "هيك", "غلطه", "ذنب", "معصيه",
            "كلام", "حركه", "تصرف", "اذا", "لو", "مكره",
            "اكراه", "اجبروه", "بالقوه", "هددوه", "مجبور",
            "خطا", "بالغلط", "غلط", "ناسي", "جاهل", "جهل",
            "بجهل", "مزاح", "يمزح", "مازح", "شقه", "ينقل",
            "نقل", "يروي", "هو", "هي", "وهو", "وهي", "كان",
            "ان", "انه", "انها", "عن", "غيره", "بدون", "قصد",
        ]
        let queryTokens = LibraryStore.tokens(act)
            .filter { !dropped.contains($0) }
        return DescribedIncident(
            person: person, act: act,
            searchQuery: queryTokens.joined(separator: " "),
            circumstances: circumstances)
    }

    /// جواب مباشر حازم من أدلة مرتبة بحثت باستعلام الوصف:
    /// حكم الفعل كما سماه السجل المسترجع، ثم سطر تنزيل شرطي
    /// واحد على المعين بقيود السجل ومانع مذكور في الوصف.
    /// لا هروب بـ«لا نكفر أحداً» حيث السجل صريح، ولا كفر أو
    /// فسق بلفظ لم يقله السجل، ولا تحريض أو تهديد.
    static func describedVerdict(
        _ incident: DescribedIncident,
        ranked: [SheikhMind.RankedEvidence]) -> Result {
        func plain(_ headline: String, _ explanation: String)
            -> Result {
            Result(headline: headline, explanation: explanation,
                   primary: [], more: [], evidenceIDs: [])
        }
        if incident.searchQuery.isEmpty {
            return plain(
                "يا شيخ، وصفك ما سمى الفعل، فلا حكم عندي على «\(incident.person)» من جملة مبهمة.",
                "قل لي بالضبط شنو فعل أو قال بلفظه كما صار، وهل كان قصداً أو خطأ أو جهلاً أو إكراهاً أو مزاحاً أو نقلاً عن غيره؟ من جوابك أبحث الفعل نفسه في كتبك وأحكم بلفظ سجله.")
        }
        let subjectTokens = LibraryStore.tokens(incident.searchQuery)
            .filter { !verdictWords.contains($0) }
        let subjectForms = PrivateBrain.queryGroups(subjectTokens)
            .flatMap { $0 }
        let queryValue = LibraryStore.normalized(
            incident.searchQuery + " حكمه كافر")
        guard let verdict = bestVerdict(
            ranked: ranked, subjectForms: subjectForms,
            queryValue: queryValue) else {
            return plain(
                "يا شيخ، لم أجد في مكتبتك سجلاً حاسماً بلفظ صريح في «\(incident.act)»، فلن أخترع حكماً على «\(incident.person)».",
                "إن كان للفعل لفظ آخر في الكتب أو تفصيل حاسم في الواقعة لم تذكره فاذكره، وأبحث به نفسه؛ وصفك وحده ليس دليلاً دينياً ولا ثبوتاً خارجياً.")
        }
        let shown = excerpted(verdict.passage,
                              subjectForms: subjectForms,
                              verdictPhrase: verdict.phrase)
        let recordWords = Set(SheikhDialogue.words(
            QuranText.searchNormalized(verdict.passage.text)))
        let actLabel: String
        let doerLabel: String
        switch verdict.kind {
        case "kufr":
            actLabel = "كفر"
            doerLabel = "كافر بهذا الوصف"
        case "haram", "hadd":
            actLabel = verdict.kind == "hadd"
                ? "محرم فيه حد ثابت بلفظ السجل" : "معصية حرام"
            doerLabel = recordWords.contains("فاسق")
                ? "عاصٍ، والسجل سماه فاسقاً بلفظه"
                : "عاصٍ بهذا الفعل، ولا أسميه كافراً ولا فاسقاً بلفظ لم يقله هذا السجل"
        case "notKufr":
            actLabel = "ليس كفراً"
            doerLabel = "لا يكفر بهذا وحده"
        case "wajib":
            actLabel = "واجب"
            doerLabel = "مطالب به بحسب السجل"
        case "halal", "notHaram":
            actLabel = "ليس حراماً"
            doerLabel = "لا يؤاخذ بهذا وحده بحسب السجل"
        case "bidah":
            actLabel = "بدعة"
            doerLabel = "فاعل بدعة بهذا الوصف بحسب السجل"
        case "makruh":
            actLabel = "مكروه"
            doerLabel = "فاعل مكروه لا كافر بهذا السجل"
        default:
            actLabel = "محسوم بلفظ «\(verdict.phrase)»"
            doerLabel = "حكمه حكم هذا اللفظ في السجل"
        }
        var headline = "يا شيخ، «\(incident.act)» \(actLabel) بحسب سجل كتبك بلفظه «\(verdict.phrase)»"
        if verdict.conditioned {
            if let qualifier = verdict.qualifier {
                headline += " بقيده في النص: «\(qualifier)»"
            } else {
                headline += " بشرط النص وقيده كما في المرفق"
            }
            headline += "، لا إطلاقاً بلا قيده"
        }
        headline += "."
        let barriers = incident.circumstances.filter {
            $0 != .hypothetical && $0 != .quoting
        }
        let application: String
        if incident.circumstances.contains(.quoting) {
            application = "ووصفك أنه ينقل عن غيره، فهذا حكم المنقول لا حكم على «\(incident.person)» الناقل؛ لا ينسب إليه قول غيره."
        } else if !barriers.isEmpty {
            let labels = barriers.map { $0.label }
                .joined(separator: " و")
            application = "وذكرت في وصفك \(labels)، وهو ظرف حاسم: لا أنزل الحكم على «\(incident.person)» من هذا السجل وحده حتى يثبت الوصف ويقاس ظرفه إلى قيود السجل ونص يذكره، فقل لي تفصيله إن أردت التنزيل."
        } else if verdict.conditioned {
            application = "وإن ثبت أن «\(incident.person)» فعل ذلك كما وصفت وتوفر قيد السجل نفسه ولم يوجد مانع، فهو \(doerLabel)؛ وإن لم يتوفر القيد لم يدخل في هذا الحكم بهذا السجل."
        } else {
            application = "وإن ثبت أن «\(incident.person)» فعل ذلك كما وصفت واستوفى قيود السجل ولم يوجد مانع مذكور، فهو \(doerLabel). وصفك فرضٌ منك لا ثبوت خارجي عندي."
        }
        let reference = "الدليل: «\(shown.text)» — \(verdict.passage.bookTitle)، \(verdict.passage.locator)"
            + (verdict.passage.provisional
                ? " (نص رقمي مؤقت غير مدقق)." : ".")
        let more = ranked.map { $0.passage }
            .filter { $0.id != shown.id }
            .prefix(6)
            .map { excerpted($0, subjectForms: subjectForms,
                             verdictPhrase: verdict.phrase) }
        return Result(headline: headline,
                      explanation: reference + "\n" + application,
                      primary: [shown], more: Array(more),
                      evidenceIDs: [shown.id])
    }

}
