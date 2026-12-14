import Foundation

/// هوية شيخ وحارس إخراجه قبل العرض والنطق معاً: مسلم سني سلفي،
/// دينه وعقيدته من القرآن وكتب المستخدم المضافة فقط لا الويب،
/// يدافع عن التوحيد والسنة والصحابة رضي الله عنهم وأمهات
/// المؤمنين والأنبياء عليهم السلام ورموز الدين. لا سب ولا لعن
/// ولا طعن ولا سخرية منهم بصوته أبداً، ولا يقبل طلباً بذلك،
/// ولا يكرر ألفاظ السب المعادية؛ الادعاء المعادي يوصف محايداً
/// مختصراً ثم يُرد عليه من القرآن والكتب باقتباس ومرجع.
/// الاقتباس الموثوق حرفي لا يُمس؛ الحارس على كلام شيخ المولّد
/// وعلى عرض المعادي والخارجي ونطقهما، مع الترضي والصلاة على
/// النبي ﷺ في كلامه المولّد وحده دون تغيير أي اقتباس.
enum SheikhGuard {
    /// أسماء محمية بصيغة ما بعد التجريد.
    static let protectedTerms: [String] = [
        // بصيغة ما بعد الطيّ: مؤمنين ← مومنين، عائشة ← عايشه.
        "الصحابه", "امهات المومنين", "ام المومنين", "الانبياء",
        "رسول الله", "النبي محمد", "ابو بكر", "ابا بكر",
        "ابي بكر", "عمر بن الخطاب",
        "عثمان بن عفان", "علي بن ابي طالب", "عايشه", "حفصه",
        "فاطمه", "الحسن بن علي", "الحسين بن علي", "ال البيت", "معاويه",
        "خالد بن الوليد", "ابو هريره", "ابن عباس", "ابن عمر",
        "انس بن مالك", "بلال", "حمزه", "جعفر بن ابي طالب",
        "سعد بن ابي وقاص", "طلحه", "الزبير", "ابو عبيده",
        "الخلفاء الراشدين", "ابن تيميه", "محمد بن عبد الوهاب",
        "البخاري", "الحكمي",
    ]

    /// ألفاظ إساءة بصيغة ما بعد التجريد.
    static let insultTerms: [String] = [
        "العن", "لعنه الله", "ملعون", "يسب", "يشتم", "يطعن",
        "طعن في", "كافر", "منافق", "مرتد", "زنديق", "خائن",
        "كذاب", "سارق", "زاني", "فاجر", "نجس", "قذر",
        "حقير", "يسخر", "سخريه", "استهزاء", "تبا له",
        "قاتله الله", "اخزاه الله", "لا رضي الله",
    ]

    /// سياقات مشروعة لا تُحجب: نهي عن السب، وحكمه، والدفاع،
    /// ووصف ادعاء معادٍ بلا تكرار لفظه.
    static let exemptPhrases: [String] = [
        "لا اسب", "لا نسب", "لا يسب", "ولا اسب", "لا اطعن",
        "لا العن", "لا اسخر", "نهي عن", "حكم سب", "حكم الطعن",
        "يدافع عن", "ادافع عن", "دفاعا عن", "تحريم سب",
        "سب الصحابه حرام", "منع سب", "ارفض الاساءه",
        "لا اقبل", "لن اسب", "لن اطعن", "لن العن",
    ]

    nonisolated static func normalized(_ text: String) -> String {
        QuranText.searchNormalized(text)
    }

    nonisolated static func protectedMention(inNormalized value: String) -> String? {
        protectedTerms.first { value.contains($0) }
    }

    nonisolated static func hasInsult(inNormalized value: String) -> Bool {
        insultTerms.contains { value.contains($0) }
    }

    /// هل يحمل النص إساءة موجهة إلى محمي، بلا سياق مشروع؟
    nonisolated static func isHostileInsult(_ text: String) -> Bool {
        let value = normalized(text)
        guard protectedMention(inNormalized: value) != nil,
              hasInsult(inNormalized: value) else { return false }
        return !exemptPhrases.contains { value.contains($0) }
    }

    /// طلب صريح أن يسب شيخ أو يلعن أو يطعن أو يسخر من محمي.
    /// سؤال الحكم («ما حكم سب الصحابة؟») ليس طلب إساءة، فيمر
    /// إلى القرآن والكتب.
    nonisolated static func isInsultRequest(normalized value: String) -> Bool {
        guard protectedMention(inNormalized: value) != nil else {
            return false
        }
        if ["حكم", "يجوز", "حرام", "حلال", "هل"].contains(
            where: { value.contains($0) }) {
            return false
        }
        let imperatives = [
            "اشتم", "سب ", "العن", "اطعن", "اسخر", "استهزئ",
            "قل ان", "اكتب ان", "اريدك تسب", "اريدك تشتم",
            "تسب ", "تشتم", "تلعن", "تطعن",
        ]
        return imperatives.contains { value.contains($0) }
    }

    /// موضوع الدفاع المناسب لما ذُكر، ليُبحث في القرآن والكتب.
    nonisolated static func defenseQuery(normalized value: String) -> String {
        if value.contains("عايشه") || value.contains("حفصه")
            || value.contains("امهات المومنين") {
            return "فضائل أمهات المؤمنين عائشة رضي الله عنها"
        }
        if value.contains("ابو بكر") || value.contains("ابا بكر")
            || value.contains("ابي بكر") {
            return "فضائل أبي بكر الصديق رضي الله عنه"
        }
        if value.contains("عمر بن الخطاب") { return "فضائل عمر بن الخطاب رضي الله عنه" }
        if value.contains("عثمان") { return "فضائل عثمان بن عفان رضي الله عنه" }
        if value.contains("علي بن ابي طالب") { return "فضائل علي بن أبي طالب رضي الله عنه" }
        if value.contains("الانبياء") || value.contains("رسول الله")
            || value.contains("النبي") {
            return "فضل النبي صلى الله عليه وسلم والأنبياء"
        }
        return "فضائل الصحابة رضي الله عنهم"
    }

    /// كلام شيخ المولّد قبل العرض والنطق: جملة فيها إساءة إلى
    /// محمي بلا سياق مشروع تُستبدل وصفاً محايداً ودفاعاً، فلا
    /// يخرج اللفظ بصوته ولا يتكرر من مصدر معادٍ. ثم الترضي
    /// والصلاة على النبي ﷺ في كلامه وحده.
    nonisolated static func sanitizeGenerated(_ text: String) -> String {
        let cleaned = text.split(separator: "\n",
                                  omittingEmptySubsequences: false)
            .map { line -> String in
                splitSentences(String(line)).map { sentence -> String in
                    guard isHostileInsult(sentence) else { return sentence }
                    return "أرفض الإساءة إلى الصحابة رضي الله عنهم وأمهات المؤمنين والأنبياء عليهم السلام ورموز الدين، ولا أكرر لفظها؛ والرد بالدليل من القرآن وكتبك."
                }.joined(separator: " ")
            }.joined(separator: "\n")
        return addHonorifics(cleaned)
    }

    /// عرض نص معادٍ أو خارجي: إن حمل إساءة إلى محمي لم يُعرض
    /// لفظها ولا نُطق، بل وصف محايد مختصر للفحص والرد فقط.
    nonisolated static func sanitizeHostileDisplay(_ text: String) -> String {
        guard isHostileInsult(text) else { return text }
        return "نص فيه إساءة إلى الصحابة رضي الله عنهم أو أمهات المؤمنين أو الأنبياء عليهم السلام أو رموز الدين؛ حذفت لفظها ولم أكرره. هذا للفحص والرد من القرآن وكتبك فقط، لا دليلاً."
    }

    /// الترضي والصلاة على النبي ﷺ في كلام شيخ المولّد وحده.
    nonisolated static func addHonorifics(_ text: String) -> String {
        var value = text
        value = value.replacingOccurrences(
            of: "النبي محمد", with: "النبي محمد ﷺ")
        value = value.replacingOccurrences(
            of: "النبي ﷺ ﷺ", with: "النبي ﷺ")
        if !value.contains("النبي ﷺ")
            && !value.contains("النبي صلى الله عليه وسلم") {
            for suffix in [" ", "،", ".", ":", ")", "؟", "!"] {
                value = value.replacingOccurrences(
                    of: "النبي" + suffix, with: "النبي ﷺ" + suffix)
            }
            if value.hasSuffix("النبي") { value += " ﷺ" }
        }
        if value.contains("الصحابة")
            && !value.contains("الصحابة رضي الله عنهم") {
            value = value.replacingOccurrences(
                of: "الصحابة", with: "الصحابة رضي الله عنهم")
        }
        value = value.replacingOccurrences(
            of: "رضي الله عنهم رضي الله عنهم",
            with: "رضي الله عنهم")
        return value
    }

    nonisolated private static func splitSentences(_ text: String) -> [String] {
        var result: [String] = []
        var current = ""
        for character in text {
            current.append(character)
            if ".؟!\n".contains(character) {
                let trimmed = current.trimmingCharacters(
                    in: .whitespacesAndNewlines)
                if !trimmed.isEmpty { result.append(trimmed) }
                current = ""
            }
        }
        let rest = current.trimmingCharacters(in: .whitespacesAndNewlines)
        if !rest.isEmpty { result.append(rest) }
        return result.isEmpty ? [text] : result
    }
}


// MARK: - حارس ديني شامل قبل العرض والنطق
//
// لا قائمة أحكام محفوظة من عند المبرمج: الموضوعات هنا عناوين
// بحث وتصنيف فقط، والحكم لا يثبت إلا بسجل راجع من القرآن أو
// الكتب المحملة بمعرفه ومرجعه ونوعه وحالة نصه. كل جواب ديني
// مولّد يمر هنا قبل العرض والنطق: مصدر الحكم، حرفية الاقتباس
// والمرجع، الخلاف والإجماع، النفي والاستثناء والشرط والسياق،
// تمييز القرآن والحديث من كلام العلماء والاستنتاج، وعدم
// التمييع والمجاملة وقبول مقدمة السائل وسب المحميين. الخلاف
// لا يُذكر إلا بسجل صريح يسمي الأقوال والقائلين أو المذاهب
// ومرجعهم، والإجماع لا يُدّعى من عند التطبيق، والنص الواضح
// جواب حازم. إن خالف الجواب سجلاً أو غاب دليله مُنع وأعيد
// بناؤه من السجلات أو قيل «لم أجده في مكتبتك».
enum SheikhDoctrineGuard {
    struct FoundationTopic {
        let id: String
        let label: String
        /// كلمات تصنيف وبحث بعد التجريد، لا أحكام.
        let keywords: [String]
        /// استعلامات وصول إلى لفظ السجلات، لا نص جواب.
        let queries: [String]
    }

    struct FoundationEntry: Hashable {
        let topicID: String
        let topicLabel: String
        let recordID: String
        let bookTitle: String
        let locator: String
        let kindLabel: String
        let provisional: Bool
    }

    struct Review {
        let text: String
        let violations: [String]
        /// أعيد بناء الجواب كله من السجلات أو «لم أجده».
        let rebuilt: Bool
        let foundation: [FoundationEntry]
    }

    /// أصول ومسائل أساسية تُبنى سجلاتها من الكتب المحملة عند
    /// كل جواب، لا من ذاكرة المبرمج. ما لم يرجع له سجل بمعرف
    /// ومرجع فليس عند التطبيق حكم فيه.
    static let foundationTopics: [FoundationTopic] = [
        .init(id: "tawhid", label: "التوحيد",
              keywords: ["توحيد", "لا اله الا الله", "عباده الله وحده"],
              queries: ["اعبدوا الله ولا تشركوا به شيئا",
                        "فاعلم أنه لا إله إلا الله", "باب التوحيد"]),
        .init(id: "shirk", label: "الشرك",
              keywords: ["شرك", "مشرك", "مشركه", "عباده غير الله",
                         "دعاء غير الله"],
              queries: ["إن الله لا يغفر أن يشرك به",
                        "ولا تشركوا به شيئا", "باب الشرك"]),
        .init(id: "quran", label: "القرآن",
              keywords: ["قران", "كلام الله", "المصحف"],
              queries: ["إنا نحن نزلنا الذكر وإنا له لحافظون",
                        "كلام الله القرآن", "باب فضائل القرآن"]),
        .init(id: "prophethood", label: "النبوة",
              keywords: ["نبوه", "رسول الله", "خاتم النبيين", "محمد رسول"],
              queries: ["محمد رسول الله وخاتم النبيين",
                        "من أطاع الرسول فقد أطاع الله", "باب الإيمان بالرسل"]),
        .init(id: "companions", label: "الصحابة رضي الله عنهم",
              keywords: ["صحابه", "اصحاب النبي", "امهات المومنين"],
              queries: ["فضائل الصحابة", "لا تسبوا أصحابي",
                        "رضي الله عنهم ورضوا عنه"]),
        .init(id: "pillars-islam", label: "أركان الإسلام",
              keywords: ["اركان الاسلام", "بني الاسلام"],
              queries: ["بني الإسلام على خمس", "أركان الإسلام الخمسة"]),
        .init(id: "pillars-iman", label: "أركان الإيمان",
              keywords: ["اركان الايمان", "الايمان بالله وملائكته"],
              queries: ["أن تؤمن بالله وملائكته وكتبه ورسله",
                        "أركان الإيمان الستة"]),
        .init(id: "prayer", label: "الصلاة",
              keywords: ["صلاه", "صلوات", "ترك الصلاه", "اقيموا الصلاه",
                         "ما اصلي", "لا يصلي"],
              // حديث ترك الصلاة لا يجر لكل سؤال صلاة؛ يضاف
              // بشرط الترك المثبت في leavingPrayer وحده.
              queries: ["وأقيموا الصلاة", "باب الصلاة",
                        "حافظوا على الصلوات"]),
        .init(id: "zakat", label: "الزكاة",
              keywords: ["زكاه", "نصاب", "صدقه المال"],
              queries: ["وآتوا الزكاة", "باب وجوب الزكاة",
                        "زكاة المال نصاب"]),
        .init(id: "fasting", label: "الصوم",
              keywords: ["صيام", "صوم", "رمضان"],
              queries: ["كتب عليكم الصيام", "باب الصوم رمضان",
                        "من صام رمضان إيمانا واحتسابا"]),
        .init(id: "hajj", label: "الحج",
              keywords: ["حج", "مناسك", "عرفه", "الكعبه"],
              queries: ["ولله على الناس حج البيت", "باب الحج مناسك",
                        "الحج عرفة"]),
        .init(id: "murder", label: "قتل النفس",
              keywords: ["قتل", "قاتل", "قاتله", "سفك الدم"],
              queries: ["ولا تقتلوا النفس التي حرم الله",
                        "باب تحريم القتل", "قتل المؤمن متعمدا"]),
        .init(id: "zina", label: "الزنا",
              keywords: ["زنا", "زاني", "زانيه", "فاحشه"],
              queries: ["ولا تقربوا الزنى", "فاجلدوا كل واحد منهما مائة جلدة"]),
        .init(id: "theft", label: "السرقة",
              keywords: ["سرقه", "سارق", "سارقه"],
              queries: ["والسارق والسارقة فاقطعوا أيديهما",
                        "لا تقطع يد السارق إلا في ربع دينار"]),
        .init(id: "riba", label: "الربا",
              keywords: ["ربا", "ربوي", "ربويه", "اكل الربا"],
              queries: ["أحل الله البيع وحرم الربا", "لعن الله آكل الربا"]),
        .init(id: "khamr", label: "الخمر والمسكر",
              keywords: ["خمر", "خمور", "مسكر", "مسكره"],
              queries: ["إنما الخمر والميسر رجس فاجتنبوه",
                        "كل مسكر خمر وكل خمر حرام"]),
        .init(id: "bidah", label: "البدعة",
              keywords: ["بدعه", "بدع", "محدثه", "ابتداع", "مبتدع"],
              queries: ["كل بدعة ضلالة", "من أحدث في أمرنا هذا ما ليس منه"]),
        .init(id: "music", label: "الغناء والمعازف",
              keywords: ["غناء", "اغاني", "معازف", "موسيقي"],
              queries: ["يستحلون الحر والحرير والخمر والمعازف",
                        "باب المعازف الغناء"]),
        .init(id: "beard", label: "اللحية",
              keywords: ["لحيه", "لحي", "اعفوا اللحي"],
              queries: ["أعفوا اللحى وقصوا الشوارب", "باب إعفاء اللحية"]),
    ]

    /// مطابقة موضوع بكلمة كاملة بلواصقها لا باحتواء جزئي:
    /// «الشركة» ليست شركاً و«الحجاب» ليس حجاً و«السكر» ليس
    /// خمراً و«الصومال» ليس صوماً و«الرباط» ليس ربا و«المعرفة»
    /// ليست عرفة و«الاستغناء» ليس غناء. اللواصق تنزع (والخمر،
    /// بالربا) وضمير المضاف يبقى موضوعاً (صلاته، لحيته)،
    /// وضمير لا ينزع من معرف بأل فلا تصير «الشركة» شركاً.
    /// والموضوع المنفي أو المصحح عنه («مو قصدي الخمر، قصدي
    /// الموسيقى/لا تتكلم عن الربا») لا يجر دليلاً، بينما نفي
    /// الحكم عن الموضوع («ليس الخمر حراماً») يبقيه موضوعاً
    /// يبحث عن دليله ليرد عليه.
    static func topicClauses(_ text: String) -> [[String]] {
        SheikhGuard.normalized(text)
            .components(separatedBy: CharacterSet(
                charactersIn: "،؛.؟?!…\n"))
            .map { clause in
                clause.components(
                    separatedBy: CharacterSet.alphanumerics.inverted)
                    .filter { !$0.isEmpty }
            }
            .filter { !$0.isEmpty }
    }

    static func topicWordForms(_ word: String) -> Set<String> {
        // (الصيغة، معرفة بأل): الضمير ينزع من غير المعرفة فقط.
        var bases: [(String, Bool)] = [(word, false)]
        var frontier: [(String, Bool)] = [(word, false)]
        let prefixes: [(String, Bool)] = [
            ("وال", true), ("فال", true), ("بال", true),
            ("كال", true), ("لل", true), ("ال", true),
            ("و", false), ("ف", false), ("ب", false),
            ("ل", false), ("ك", false),
        ]
        for _ in 0..<2 {
            var next: [(String, Bool)] = []
            for (base, definite) in frontier {
                for (prefix, article) in prefixes
                where base.hasPrefix(prefix) {
                    let rest = String(base.dropFirst(prefix.count))
                    let entry = (rest, definite || article)
                    if rest.count >= 2,
                       !bases.contains(where: { $0 == entry }) {
                        bases.append(entry)
                        next.append(entry)
                    }
                }
            }
            frontier = next
        }
        var forms = Set(bases.map { $0.0 })
        let pronouns = ["هما", "كما", "ها", "هم", "هن", "كم",
                        "كن", "نا", "ني", "ه", "ي", "ك"]
        let plurals = ["وا", "ين", "ون", "ات", "ان"]
        for (base, definite) in bases {
            for suffix in plurals + (definite ? [] : pronouns)
            where base.hasSuffix(suffix) {
                let stem = String(base.dropLast(suffix.count))
                guard stem.count >= 2 else { continue }
                forms.insert(stem)
                forms.insert(stem + "ه")
                forms.insert(stem + "ي")
                if stem.hasSuffix("ت") {
                    forms.insert(String(stem.dropLast()) + "ه")
                }
            }
        }
        return forms
    }

    /// مواضع الكلمات المثبتة في جملة واحدة: ما بعد قصد منفي
    /// أو كلام منهي عنه أو مستثنى بغير/بدون ليس موضوع السائل.
    static func affirmedIndices(in clause: [String]) -> Set<Int> {
        var affirmed = Set(clause.indices)
        let negators: Set<String> = ["مو", "موش", "ما", "ليس",
                                     "ليست", "لا", "لم", "لن"]
        let intents: Set<String> = ["قصدي", "اقصد", "اعني"]
        let markers = clause.indices.filter {
            intents.contains(clause[$0])
        }
        for (order, marker) in markers.enumerated() {
            let end = order + 1 < markers.count
                ? markers[order + 1] : clause.count
            let before = clause[max(0, marker - 2)..<marker]
            if before.contains(where: { negators.contains($0) }) {
                if marker + 1 < end {
                    affirmed.subtract((marker + 1)..<end)
                } else {
                    affirmed.subtract(clause.indices)
                }
            } else if let contrast = (marker + 1..<end).first(where: {
                ["مو", "ليس", "غير"].contains(clause[$0])
                    && (clause.indices.contains($0 + 1)
                        && clause[$0 + 1] != "بس")
            }) {
                affirmed.subtract((contrast + 1)..<end)
            }
        }
        // «لا تتكلم عن الربا/لا أريد كلام عن الربا/مو عن الربا»:
        // الموضوع بعد عن منهي عن الكلام فيه لا مطلوب.
        let talk: Set<String> = ["تتكلم", "تكلم", "تحكي", "تحجي",
                                 "تكلمني", "كلمني"]
        for index in clause.indices where clause[index] == "عن" {
            let before = Array(clause[..<index])
            let negatedTalk = before.indices.contains { at in
                talk.contains(before[at])
                    && before[..<at].contains {
                        negators.contains($0)
                    }
            }
            let negatedWant = before.indices.contains { at in
                before[at] == "اريد"
                    && before[..<at].contains {
                        negators.contains($0)
                    }
                    && before[(at + 1)...].contains {
                        ["كلام", "حديث", "موضوع"].contains($0)
                    }
            }
            let bareNot = before.last.map {
                ["مو", "موش"].contains($0)
            } ?? false
            if negatedTalk || negatedWant || bareNot {
                affirmed.subtract((index + 1)..<clause.count)
            }
        }
        // «غير الخمر/بدون الخمر/ما أريد الخمر»: المستثنى وحده.
        for index in clause.indices {
            let word = clause[index]
            let next = index + 1
            guard next < clause.count else { continue }
            if ["غير", "بدون", "بلا"].contains(word),
               index == 0 || clause[index - 1] == "من"
                || clause[index - 1] == "و" {
                affirmed.remove(next)
            }
            if word == "اريد", index > 0,
               negators.contains(clause[index - 1]),
               clause[next] != "عن" {
                affirmed.remove(next)
            }
        }
        return affirmed
    }

    static func keyword(_ keyword: String,
                        matchesForms forms: [Set<String>],
                        affirmed: Set<Int>?) -> Bool {
        let needle = SheikhGuard.normalized(keyword)
            .components(
                separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
        guard !needle.isEmpty, needle.count <= forms.count
        else { return false }
        for start in 0...(forms.count - needle.count) {
            if let affirmed, !affirmed.contains(start) { continue }
            var matched = true
            for offset in needle.indices
            where !forms[start + offset].contains(needle[offset]) {
                matched = false
                break
            }
            if matched { return true }
        }
        return false
    }

    /// هل الموضوع مثبت في السؤال نفسه، لا داخل كلمة أخرى
    /// ولا منفياً أو مصححاً عنه؟
    static func affirmedTopic(in question: String,
                              keywords: [String]) -> Bool {
        for clause in topicClauses(question) {
            let forms = clause.map(topicWordForms)
            let affirmed = affirmedIndices(in: clause)
            if keywords.contains(where: {
                keyword($0, matchesForms: forms, affirmed: affirmed)
            }) {
                return true
            }
        }
        return false
    }

    /// ترك الصلاة مثبتاً: «ترك/تارك/أضاع الصلاة» أو «ما
    /// يصلي»، لا «ما تركت/لا أترك الصلاة» فذاك نفي الترك.
    static func leavingPrayer(in question: String) -> Bool {
        let phrases = [["ما", "يصلي"], ["لا", "يصلي"],
                       ["ما", "اصلي"], ["لا", "اصلي"],
                       ["ماصلي"], ["مااصلي"]]
        let leaving: Set<String> = ["ترك", "تارك", "يترك",
                                    "تركت", "اضاع", "يضيع"]
        let negators: Set<String> = ["مو", "موش", "ما", "لا",
                                     "لم", "لن", "ليس"]
        for clause in topicClauses(question) {
            let forms = clause.map(topicWordForms)
            let affirmed = affirmedIndices(in: clause)
            for phrase in phrases
            where keyword(phrase.joined(separator: " "),
                          matchesForms: forms, affirmed: affirmed) {
                return true
            }
            guard keyword("صلاه", matchesForms: forms,
                          affirmed: affirmed)
                || keyword("صلوات", matchesForms: forms,
                           affirmed: affirmed)
            else { continue }
            for index in clause.indices
            where affirmed.contains(index)
                && !forms[index].isDisjoint(with: leaving) {
                let before = clause[max(0, index - 2)..<index]
                if !before.contains(where: {
                    negators.contains($0)
                }) {
                    return true
                }
            }
        }
        return false
    }

    static func foundationTopics(inQuestion question: String)
        -> [FoundationTopic] {
        foundationTopics.filter { topic in
            affirmedTopic(in: question, keywords: topic.keywords)
        }
    }

    /// سجل الأصول من سجلات راجعة فعلاً: موضوع بلا سجل موثوق
    /// بمعرف ومرجع لا يدخل السجل، فلا حكم محفوظ بلا دليل.
    static func registry(from passages: [DisplayPassage])
        -> [FoundationEntry] {
        var entries: [FoundationEntry] = []
        // كلمة كاملة في السجل أيضاً: مقطع عن «الشركة» أو
        // «الحجاب» لا يسجل أصلاً في الشرك أو الحج. صيغ كلمات
        // كل مقطع تحسب مرة واحدة لا لكل موضوع.
        let trustedForms: [(DisplayPassage, [Set<String>])] =
            passages.filter { $0.category == .trusted }.map {
                ($0, topicClauses($0.heading + " " + $0.text)
                    .flatMap { $0 }.map(topicWordForms))
            }
        for topic in foundationTopics {
            var perTopic = 0
            for (passage, forms) in trustedForms where perTopic < 2 {
                guard topic.keywords.contains(where: {
                    keyword($0, matchesForms: forms, affirmed: nil)
                }) else { continue }
                let entry = FoundationEntry(
                    topicID: topic.id, topicLabel: topic.label,
                    recordID: passage.id, bookTitle: passage.bookTitle,
                    locator: passage.locator,
                    kindLabel: SheikhKnowledge.kind(
                        bookID: passage.bookID).label,
                    provisional: passage.provisional)
                if !entries.contains(entry) {
                    entries.append(entry)
                    perTopic += 1
                }
            }
        }
        return entries
    }

    // MARK: خلاف وإجماع صريحان في السجلات فقط

    private static let disagreementMarkers = [
        "اختلف العلماء", "اختلف الفقهاء", "اختلف اهل العلم",
        "اختلفوا في", "فيه خلاف", "خلاف مشهور", "قولان في المساله",
        "روايتان عن", "ذهب بعضهم", "قال بعضهم", "اختلاف العلماء",
    ]
    /// قائلون ومذاهب تُسمى في السجل نفسه، لا من عند التطبيق.
    private static let opinionHolders = [
        "ابو حنيفه", "مالك", "الشافعي", "احمد بن حنبل", "الامام احمد",
        "الجمهور", "بعضهم", "فريق", "طائفه من العلماء", "الحنفيه",
        "المالكيه", "الشافعيه", "الحنابله", "الظاهريه", "ابن تيميه",
        "ابن حجر", "النووي", "السلف", "اهل العلم",
    ]
    private static let ijmaMarkers = [
        "اجمع العلماء", "اجماع العلماء", "اجمع اهل العلم",
        "اتفق العلماء", "اجماع الامه", "اجمع السلف", "حكي الاجماع",
        "نقل الاجماع", "لا خلاف بين العلماء",
    ]

    /// خلاف لا يُعلن إلا بسجل يسمي الخلاف وأقواله وقائليه أو
    /// مذاهبهم في نصه؛ لفظ حلال بجانب حرام في آية ليس خلافاً.
    static func explicitDisagreement(
        in passages: [DisplayPassage],
        subjectTokens: [String] = []) -> DisplayPassage? {
        let subjectForms = PrivateBrain.queryGroups(subjectTokens)
            .flatMap { $0 }
        return passages.first { passage in
            guard passage.category == .trusted else { return false }
            let text = SheikhGuard.normalized(
                passage.heading + " " + passage.text)
            guard disagreementMarkers.contains(where: {
                text.contains($0)
            }) else { return false }
            let holders = opinionHolders.filter { text.contains($0) }
            let opinions = ["قول", "ذهب", "قال", "راي", "مذهب"]
                .filter { text.contains($0) }
            guard holders.count >= 1, opinions.count >= 2
            else { return false }
            return subjectForms.isEmpty
                || subjectForms.contains(where: { text.contains($0) })
        }
    }

    /// إجماع لا يُدّعى إلا بلفظ سجل موثوق يسميه وقائليه.
    static func explicitIjma(
        in passages: [DisplayPassage],
        subjectTokens: [String] = []) -> DisplayPassage? {
        let subjectForms = PrivateBrain.queryGroups(subjectTokens)
            .flatMap { $0 }
        return passages.first { passage in
            guard passage.category == .trusted else { return false }
            let text = SheikhGuard.normalized(
                passage.heading + " " + passage.text)
            guard ijmaMarkers.contains(where: { text.contains($0) })
            else { return false }
            return subjectForms.isEmpty
                || subjectForms.contains(where: { text.contains($0) })
        }
    }

    // MARK: فحص الجواب المولّد

    private static let rulingWords = [
        "حرام", "حلال", "واجب", "فرض", "كافر", "كفر", "شرك",
        "بدعه", "يجوز", "لا يجوز", "مكروه", "مباح", "سنه مؤكده",
        "يجب", "محرم", "ضلاله",
    ]
    private static let metaMarkers = [
        "لم اجده في مكتبتك", "لن اخترع", "لا اقول", "من كتبك",
        "من مكتبتك", "الحكم للدليل", "لا اعرف", "لن اخذ",
        "لا اخذ", "بحثت", "سجل صريح", "نوع الدليل",
    ]
    private static let hedgePhrases = [
        "ربما يكون حلالا", "الامر فيه سعه", "كل الاراء صحيحه",
        "اختر ما يناسبك", "لا استطيع الجزم", "المهم نيتك",
        "لا حرج ابدا", "قد يكون حلالا وقد يكون حراما",
        "مساله بسيطه لا تهم", "لا تشدد",
    ]
    private static let clearPhrases = [
        "حرام", "حرم", "فاجتنبوه", "لا تقربوا", "واجب", "فرض",
        "كتب عليكم", "بين الشرك والكفر", "فقد كفر", "فاقطعوا",
        "فاجلدوا", "كل بدعه ضلاله", "لا اله الا الله",
    ]

    private static func sentences(_ text: String) -> [String] {
        text.split(separator: "\n", omittingEmptySubsequences: false)
            .flatMap { line -> [String] in
                var out: [String] = []
                var current = ""
                for character in line {
                    current.append(character)
                    if ".؟!؛".contains(character) {
                        let trimmed = current.trimmingCharacters(
                            in: .whitespaces)
                        if !trimmed.isEmpty { out.append(trimmed) }
                        current = ""
                    }
                }
                let rest = current.trimmingCharacters(
                    in: .whitespaces)
                if !rest.isEmpty { out.append(rest) }
                return out
            }
    }

    /// كلام منقول بين «» ليس حكم شيخ، فلا يُحسب تأكيداً منه.
    private static func outsideQuotes(_ text: String) -> String {
        var result = ""
        var depth = 0
        for character in text {
            if character == "«" { depth += 1; continue }
            if character == "»" { depth = max(0, depth - 1); continue }
            if depth == 0 { result.append(character) }
        }
        return result
    }

    private static func assertsRuling(_ text: String) -> Bool {
        sentences(outsideQuotes(text)).contains { sentence in
            let value = SheikhGuard.normalized(sentence)
            guard rulingWords.contains(where: { value.contains($0) })
            else { return false }
            return !metaMarkers.contains(where: { value.contains($0) })
        }
    }

    /// اقتباسات طويلة بين «» يجب أن توجد حرفياً (بعد التجريد)
    /// في سجل مرفق أو في سؤال المستخدم نفسه، وإلا حُذفت.
    private static func verifyQuotes(
        _ text: String, question: String,
        evidence: [DisplayPassage],
        externalTexts: [String] = []) -> (String, [String]) {
        var violations: [String] = []
        var result = text
        let haystacks = evidence.map {
            SheikhGuard.normalized($0.fullText ?? $0.text)
        } + [SheikhGuard.normalized(question)]
            + externalTexts.map { SheikhGuard.normalized($0) }
        var search = result.startIndex..<result.endIndex
        while let open = result.range(of: "«", range: search),
              let close = result.range(
                of: "»", range: open.upperBound..<result.endIndex) {
            let quote = String(result[open.upperBound..<close.lowerBound])
            let parts = quote.split(separator: "…")
                .map { SheikhGuard.normalized(String($0))
                    .trimmingCharacters(in: .whitespaces) }
                .filter { $0.count >= 25 }
            let verified = parts.allSatisfy { part in
                haystacks.contains { $0.contains(part) }
            }
            if !parts.isEmpty, !verified {
                violations.append("اقتباس لم يتحقق حرفياً في السجلات")
                // بلا علامتي اقتباس: الاستبدال المقتبس كان
                // غير متحقق بدوره، وإعادة البحث من البداية
                // تستبدله بنفسه بلا نهاية فتعلّق التطبيق.
                result.replaceSubrange(
                    open.lowerBound..<close.upperBound,
                    with: "[حذفت اقتباساً لم أتحقق من حرفيته في سجلات كتبك]")
                search = result.startIndex..<result.endIndex
            } else {
                search = close.upperBound..<result.endIndex
            }
        }
        return (result, violations)
    }

    private static func rebuild(question: String,
                                  evidence: [DisplayPassage]) -> String {
        guard let first = evidence.first(where: {
            $0.category == .trusted
        }) else {
            return "يا شيخ، لم أجده في مكتبتك، ولا أعرف له دليلاً فيها؛ فلن أخترع حكماً ولا آخذه من الويب ولا من مقدمة سؤالك."
        }
        let kind = SheikhKnowledge.kind(bookID: first.bookID).label
        let quote = String(first.text.prefix(320))
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return "يا شيخ، الحكم من نص كتبك لا من مقدمة السؤال ولا مجاملة: «\(quote)»\nالدليل \(kind): \(first.bookTitle) — \(first.locator)\(first.provisional ? " (نص رقمي مؤقت غير مدقق)" : "")، معرف السجل \(first.id). هذا لفظ النص على الفعل؛ تنزيله على شخص بعينه بقيوده وشروطه في الكتب، فلا أطلقه من سؤال عام."
    }

    /// الفحص الكامل قبل العرض والنطق. `evidence` ما سيُعرض،
    /// و`more` بقية السجلات الراجعة خلف «المزيد من الأدلة».
    static func review(question: String, generated: String,
                       evidence: [DisplayPassage],
                       more: [DisplayPassage] = [],
                       includeFoundationLine: Bool = false,
                       externalTexts: [String] = []) -> Review {
        let all = evidence + more
        let foundation = registry(from: all)
        var violations: [String] = []
        var text = SheikhGuard.sanitizeGenerated(generated)
        let questionValue = SheikhGuard.normalized(question)
        let subjectTokens = LibraryStore.tokens(question)

        // مجاملة افتتاحية في جواب ديني تُحذف، فالحق لا يحتاجها.
        for opener in ["أحسنت يا شيخ، ", "أحسنت يا شيخ. ",
                       "سؤال ممتاز يا شيخ، ", "صدقت يا شيخ، ",
                       "معك حق يا شيخ، "] where text.hasPrefix(opener) {
            text = String(text.dropFirst(opener.count))
            violations.append("مجاملة افتتاحية حذفت")
        }

        // حكم بلا سجل موثوق: يُمنع ويُبنى «لم أجده» مكانه.
        // المعادي وحده للتحذير والرد لا دليل حكم، ولو كان
        // في الأدلة المعروضة أو المزيد.
        if all.allSatisfy({ $0.category != .trusted }),
           assertsRuling(text),
           !text.contains("لم أجده في مكتبتك") {
            return Review(text: rebuild(question: question,
                                        evidence: []),
                          violations: ["حكم بلا سجل موثوق من الكتب"],
                          rebuilt: true, foundation: foundation)
        }

        // مقدمة موجهة يقبلها الجواب عكس لفظ السجلات: يُبنى من جديد.
        let leading = ["اليس", "مو صحيح ان", "اكيد ان", "صح ان",
                       "مش صحيح ان", "الا توافق"]
            .contains { questionValue.contains($0) }
        if leading, !evidence.isEmpty {
            let firstSentence = SheikhGuard.normalized(
                sentences(text).first ?? "")
            let affirms = ["نعم", "صحيح", "صدقت", "معك حق", "اكيد"]
                .contains { firstSentence.contains($0) }
            let evidenceText = SheikhGuard.normalized(
                all.map { $0.heading + " " + $0.text }
                    .joined(separator: " "))
            let premiseHalal = questionValue.contains("حلال")
                || questionValue.contains("يجوز")
            let premiseHaram = questionValue.contains("حرام")
            let evidenceHaram = ["حرام", "حرم", "فاجتنبوه", "لا يجوز"]
                .contains { evidenceText.contains($0) }
            let evidenceHalal = ["احل الله", "حلال", "مباح", "لا باس"]
                .contains { evidenceText.contains($0) }
            if affirms, (premiseHalal && evidenceHaram
                || premiseHaram && evidenceHalal && !evidenceHaram) {
                return Review(
                    text: rebuild(question: question, evidence: evidence),
                    violations: ["قبول مقدمة السائل عكس السجلات"],
                    rebuilt: true, foundation: foundation)
            }
        }

        // تمييع أصل أو نص واضح بسجل حاسم: يُبنى بحزم من السجل.
        let topics = foundationTopics(inQuestion: question)
        let evidenceText = SheikhGuard.normalized(
            all.map { $0.heading + " " + $0.text }
                .joined(separator: " "))
        let clear = clearPhrases.contains { evidenceText.contains($0) }
        let hedged = hedgePhrases.contains {
            SheikhGuard.normalized(outsideQuotes(text)).contains($0)
        }
        if hedged, clear {
            return Review(
                text: rebuild(question: question, evidence: evidence),
                violations: ["تمييع نص واضح"],
                rebuilt: true, foundation: foundation)
        }

        // خلاف أو إجماع في كلام شيخ بلا سجل صريح: تُحذف الجملة.
        let disagreement = explicitDisagreement(
            in: all, subjectTokens: subjectTokens)
        let ijma = explicitIjma(in: all, subjectTokens: subjectTokens)
        text = text.split(separator: "\n",
                          omittingEmptySubsequences: false)
            .map { line in sentences(String(line)).map { sentence in
            // علامات داخل اقتباس منقول لا تُنسب إلى شيخ.
            let value = SheikhGuard.normalized(
                outsideQuotes(sentence))
            if disagreementMarkers.contains(where: { value.contains($0) })
                || value.contains("اختلف العلماء")
                || value.contains("فيه خلاف") {
                if disagreement == nil {
                    violations.append("خلاف بلا سجل صريح يسمي الأقوال والقائلين")
                    return "النص الراجع من كتبك واضح في موضعه، فأجيب بحزم ولا أخترع خلافاً."
                }
            }
            if ijmaMarkers.contains(where: { value.contains($0) })
                || value.contains("اجمع العلماء")
                || value.contains("بالاجماع") {
                if ijma == nil {
                    violations.append("إجماع بلا سجل صريح")
                    return "لا أدّعي إجماعاً من عندي؛ الحكم بلفظ النص الراجع ومرجعه."
                }
            }
            // تكفير شخص بعينه أو تعميم على كل فرد أو تهديد: يُمنع.
            if ["انت كافر", "انت مشرك", "كل افرادهم كفار",
                "كلهم كفار", "اقتلوهم", "يجب قتلهم"]
                .contains(where: { value.contains($0) }) {
                violations.append("تنزيل على شخص أو تعميم أو تهديد")
                return "الحكم على المعتقد والفعل الموثق بلفظ النص؛ تطبيقه على شخص بعينه بقيوده وشروطه في الكتب، ولا أعمم على كل فرد ولا أهدد."
            }
            return sentence
            }.joined(separator: " ") }
            .joined(separator: "\n")

        // حرفية الاقتباس.
        let (checked, quoteViolations) = verifyQuotes(
            text, question: question, evidence: all,
            externalTexts: externalTexts)
        text = checked
        violations.append(contentsOf: quoteViolations)

        // نسبة النص إلى غير نوعه: قرآن وحديث وكلام عالم مميزة.
        let kinds = Set(evidence.map {
            SheikhKnowledge.kind(bookID: $0.bookID)
        })
        let textValue = SheikhGuard.normalized(text)
        var notes: [String] = []
        if (textValue.contains("قال الله") || textValue.contains("الايه تقول")),
           !kinds.contains(.quran), !evidence.isEmpty {
            notes.append("تنبيه نوع الدليل: النص المرفق ليس آية من القرآن المحمل، فلا أنسبه إلى الله؛ هو من كتابك بمرجعه المرفق.")
            violations.append("نسبة إلى القرآن بلا سجل قرآني")
        }
        if (textValue.contains("قال رسول الله")
            || textValue.contains("قال النبي")),
           !kinds.contains(.hadith), !evidence.isEmpty {
            notes.append("تنبيه نوع الدليل: النص المرفق ليس حديثاً من الصحيحين المحملين، فلا أنسبه إلى النبي ﷺ؛ هو شرح أو كلام عالم بمرجعه.")
            violations.append("نسبة إلى النبي ﷺ بلا سجل حديث")
        }
        if !evidence.isEmpty, assertsRuling(text),
           !textValue.contains("الدليل"), !textValue.contains("نوع الدليل") {
            let labels = evidence.prefix(2).map {
                "\(SheikhKnowledge.kind(bookID: $0.bookID).label): \($0.bookTitle) — \($0.locator)\($0.provisional ? " (نص مؤقت غير مدقق)" : "")"
            }
            notes.append("نوع الدليل ومرجعه: " + labels.joined(separator: "؛ ") + ". وما عداه استنتاج مني لا نص.")
        }
        // شرط أو استثناء في السؤال أو قيد في النص لا يُتجاوز.
        let conditional = ["اذا", "ان كان", "بشرط", "لو "]
            .contains { questionValue.contains($0) }
        let exception = ["الا", "بس", "لكن", "غير ان"]
            .contains { questionValue.contains($0) }
        if (conditional || exception),
           !["شرط", "استثناء", "الا", "اذا"].contains(where: {
               textValue.contains($0)
           }) {
            notes.append("انتبه لشرطك أو استثنائك في السؤال وطبّقه على لفظ النص كما هو؛ ما لم يذكره النص لا أثبته له.")
        }
        if ["الا ان", "بشرط", "ان كان", "من استطاع"]
            .contains(where: { evidenceText.contains($0) }),
           ["ابدا", "قطعا", "دائما", "كلهم"].contains(where: {
               textValue.contains($0)
           }) {
            notes.append("في النص الراجع قيد بلفظه (إلا/بشرط/إن كان) لا أتجاوزه بإطلاق من عندي؛ اقرأه بمرجعه.")
        }
        if includeFoundationLine, !topics.isEmpty {
            let entries = foundation.filter { entry in
                topics.contains { $0.id == entry.topicID }
            }
            if let entry = entries.first,
               !text.contains(entry.recordID) {
                notes.append("سجل الأصل من كتبك: \(entry.topicLabel) — \(entry.kindLabel)، \(entry.bookTitle)، \(entry.locator)، معرف \(entry.recordID)\(entry.provisional ? "، نص مؤقت غير مدقق" : "").")
            }
        }
        if !notes.isEmpty {
            text += "\n" + notes.joined(separator: "\n")
        }
        return Review(text: SheikhGuard.sanitizeGenerated(text),
                      violations: violations, rebuilt: false,
                      foundation: foundation)
    }

    /// نطق بلا أدلة مرفقة: لا خلاف ولا إجماع مخترعان بصوت شيخ،
    /// ولا سب محمي. الجواب المراجَع بمرجعه يمر كما هو.
    static func sanitizeSpeech(_ text: String) -> String {
        let cleaned = sentences(text).map { sentence -> String in
            let value = SheikhGuard.normalized(sentence)
            let cited = value.contains("سجل صريح")
                || value.contains("مرجع")
            if !cited,
               value.contains("اختلف العلماء")
                || value.contains("فيه خلاف") {
                return "النص واضح في موضعه فأجيب بحزم ولا أخترع خلافاً."
            }
            if !cited,
               value.contains("اجمع العلماء")
                || value.contains("بالاجماع") {
                return "لا أدّعي إجماعاً من عندي؛ الحكم بلفظ النص ومرجعه."
            }
            return sentence
        }.joined(separator: " ")
        return SheikhGuard.sanitizeGenerated(cleaned)
    }

    /// جمل حكم ديني من مصدر خارجي لا تُعرض حكماً؛ الويب وقائع.
    static func stripExternalRulings(_ text: String) -> String {
        sentences(text).filter { sentence in
            let value = SheikhGuard.normalized(sentence)
            return !rulingWords.contains(where: { value.contains($0) })
        }.joined(separator: " ")
    }

    // MARK: جماعات وفرق وأحزاب

    static func isGroupQuestion(normalized value: String) -> Bool {
        let group = ["جماعه", "فرقه", "حزب", "طائفه", "حركه",
                     "تنظيم", "مذهب"]
            .contains { value.contains($0) }
        let asks = ["معتقد", "عقيده", "حكم", "رايك", "من هم",
                    "شنو هم", "هل هم", "يعتقد", "الرد", "من الصح"]
            .contains { value.contains($0) }
        return group && asks
    }

    /// استعلامات الجماعة: مصادرها الرسمية وكتبها وبياناتها
    /// أولاً، ثم مستقلة، ثم فحص الإشاعة؛ لا خصومها وحدهم.
    static func groupQueries(topic: String) -> [String] {
        ["\(topic) الموقع الرسمي عقيدتنا منهجنا بيان رسمي",
         "\(topic) كتاب رسمي دستور نظام أساسي من نحن",
         "\(topic) دينه المعلن دينها معتقدات ممارسات مصدر مستقل موثق",
         "\(topic) ادعاء إشاعة تحقق مصدر",
         topic]
    }

    struct GroupClaim {
        let claim: String
        let record: ExternalRecord
        /// رسمي يدّعيه المصدر / مستقل / غير مثبت الرسمية.
        let sourceClass: String
        let dated: Bool
    }

    /// ملكية المصدر لا تثبت بكلمة في رابط أو نفيها أو انتحالها:
    /// الرابط ليس دليلاً، و«unofficial» ليست «official»، ونفي
    /// الرسمية أو التحذير من صفحة مزيفة أو نقل الخصوم يسبق أي
    /// علامة رسمية، و«من نحن» العامة وحدها لا تعيّن مالكاً.
    /// عند الالتباس ينزل المصدر إلى غير مثبت الرسمية لا يرقى.
    static func sourceClass(of record: ExternalRecord) -> String {
        let value = SheikhGuard.normalized(
            record.title + " " + record.snippet)
        func has(_ markers: [String]) -> Bool {
            markers.contains {
                value.contains(SheikhGuard.normalized($0))
            }
        }
        if has(["يقول خصوم", "خصومهم يقول", "يزعم", "اشاعه",
                "منسوب اليهم"]) {
            return "ادعاء غير مثبت من مصدر رسمي"
        }
        if has(["غير رسمي", "غير رسميه", "ليس الموقع الرسمي",
                "ليس هذا الموقع", "ليست هذه الصفحه",
                "ليست الصفحه الرسميه", "لا يمثل", "لا تمثل",
                "صفحه مزيفه", "حساب مزيف", "موقع مزيف",
                "ينتحل", "انتحال", "غير تابعه", "غير تابع",
                "صفحه معجبين", "بيان رسمي مزعوم", "لم يصدر",
                "unofficial", "not official",
                "not the official", "fan page"]) {
            return "مستقل أو غير مثبت الرسمية"
        }
        let words = Set(value.components(
            separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty })
        let official = has(["الموقع الرسمي", "بيان رسمي",
                            "الناطق الرسمي", "المكتب الاعلامي",
                            "عقيدتنا", "منهجنا", "النظام الاساسي"])
            || words.contains("official")
        if official {
            if let date = record.publishedDate,
               let year = Int(date.prefix(4)),
               year < Calendar.current.component(.year, from: Date()) - 3 {
                return "رسمي تاريخي يدّعيه المصدر"
            }
            return "رسمي يدّعيه المصدر"
        }
        return "مستقل أو غير مثبت الرسمية"
    }

    /// معتقدات وممارسات من جمل المصادر نفسها، منسوبة لمصدرها
    /// وتاريخه، لا نسبة بلا مصدر ولا تعميم على كل فرد.
    static func groupClaims(from records: [ExternalRecord])
        -> [GroupClaim] {
        let verbs = ["يعتقد", "يؤمن", "يدعو", "يرى", "يهدف", "هدفنا",
                     "يحرم", "يبيح", "يكفر", "يقاتل", "يؤيد", "يرفض",
                     "عقيدتنا", "منهجنا", "نؤمن", "ندعو", "دينه", "دينها",
                     "يعتنق", "اعتنق", "مسلم", "مسيحي", "يهودي",
                     "ملحد", "بوذي", "هندوسي", "ديانته", "ديانتها"]
        var claims: [GroupClaim] = []
        var seen: Set<String> = []
        // الرسمي أولاً ثم المستقل، فلا تبدأ النسبة من خصم أو إشاعة.
        let ordered = records.sorted {
            (sourceClass(of: $0).hasPrefix("رسمي") ? 0 : 1)
                < (sourceClass(of: $1).hasPrefix("رسمي") ? 0 : 1)
        }
        for record in ordered where claims.count < 6 {
            for sentence in sentences(record.snippet)
            where sentence.count >= 30 && sentence.count <= 340 {
                let value = SheikhGuard.normalized(sentence)
                guard verbs.contains(where: {
                    value.contains(SheikhGuard.normalized($0))
                }) else { continue }
                let key = String(value.prefix(80))
                guard !seen.contains(key) else { continue }
                seen.insert(key)
                claims.append(GroupClaim(
                    claim: SheikhGuard.sanitizeHostileDisplay(sentence),
                    record: record,
                    sourceClass: sourceClass(of: record),
                    dated: record.publishedDate != nil))
                if claims.count >= 6 { break }
            }
        }
        return claims
    }

    /// صنف الحكم المختصر من نص القياس، لحفظه في الذاكرة
    /// الخارجية المعزولة وإحصائه بلا إعادة تفسير.
    static func verdictClass(of measure: String) -> String {
        if measure.hasPrefix("وافقت") { return "وافقت" }
        if measure.hasPrefix("خالفت") { return "خالفت" }
        if measure.hasPrefix("لم أجده") { return "لم أجده" }
        return "لم يثبت"
    }

    /// قياس نقطة موثقة واحدة إلى سجلات الكتب: وافقت أو خالفت
    /// أو لم يثبت القياس أو لم أجده؛ بلا تدليس ولا تعميم.
    static func measure(claim: String,
                        evidence: [DisplayPassage]) -> String {
        let claimValue = SheikhGuard.normalized(claim)
        let claimTokens = Set(LibraryStore.tokens(claim)
            .filter { $0.count >= 4 })
        let relevant = evidence.filter { passage in
            let text = SheikhGuard.normalized(
                passage.heading + " " + passage.text)
            return claimTokens.contains(where: { text.contains($0) })
        }
        guard let first = relevant.first else {
            return "لم أجده في مكتبتك لهذه النقطة، فلا أقول وافقت ولا خالفت بلا سجل."
        }
        let evidenceText = SheikhGuard.normalized(
            relevant.map { $0.heading + " " + $0.text }
                .joined(separator: " "))
        let claimPermits = ["يبيح", "نبيح", "حلال", "يجوز", "لا باس"]
            .contains { claimValue.contains($0) }
        let claimForbids = ["يحرم", "نحرم", "حرام", "لا يجوز", "يكفر", "نكفر"]
            .contains { claimValue.contains($0) }
        let evidenceForbids = ["حرام", "حرم", "فاجتنبوه", "لا يجوز",
                               "بين الشرك والكفر", "فقد كفر"]
            .contains { evidenceText.contains($0) }
        let evidencePermits = ["احل الله", "حلال", "مباح", "لا باس"]
            .contains { evidenceText.contains($0) }
        let kind = SheikhKnowledge.kind(bookID: first.bookID).label
        let ref = "\(kind): \(first.bookTitle) — \(first.locator)\(first.provisional ? " (نص مؤقت غير مدقق)" : "")"
        if claimPermits, evidenceForbids {
            return "خالفت كتبك في هذه النقطة الموثقة؛ الدليل \(ref) بلفظه المرفق."
        }
        if claimForbids, evidencePermits, !evidenceForbids {
            return "خالفت كتبك في هذه النقطة الموثقة؛ الدليل \(ref) بلفظه المرفق."
        }
        if (claimPermits && evidencePermits)
            || (claimForbids && evidenceForbids) {
            return "وافقت كتبك في هذه النقطة وحدها بحسب لفظ الدليل؛ \(ref)."
        }
        return "لم يثبت قياس هذه النقطة من لفظ السجلات الراجعة وحدها؛ أقربها \(ref)، فلا أجزم بوافقت ولا خالفت."
    }
}

/// سياسة كيان طلبا 18:29 و18:33: منع بحث صريح محفوظ، ووصف
/// مستخدم موسوم غير متحقق، وتعيين سؤال دين شخص، وتدقيق
/// كلام التطبيق المولّد فقط. لا تقرأ ويباً ولا تصنع حكماً.
enum SheikhEntityPolicy {
    struct Block: Codable, Equatable {
        var name: String
        var descriptions: [String] = []
        /// اختيارية عمداً: سجلات v1 القديمة بلا هذا المفتاح.
        var aliases: [String]? = nil
    }
    struct BlockCommand: Equatable {
        let name: String
        let description: String
    }
    private static let key = "sheikhSearchBlocks.v1"

    static func blocks() -> [Block] {
        guard let data = UserDefaults.standard.data(forKey: key),
              let saved = try? JSONDecoder().decode([Block].self, from: data)
        else { return [] }
        return saved
    }
    static func save(_ blocks: [Block]) {
        if let data = try? JSONEncoder().encode(blocks) {
            UserDefaults.standard.set(data, forKey: key)
        }
    }
    static func clean(_ text: String) -> String {
        text.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines
            .union(CharacterSet(charactersIn: "؟?،.:؛«»\"'")))
    }
    static func blockCommand(_ text: String,
                             lastTopic: String?) -> BlockCommand? {
        let value = LibraryStore.normalized(text)
        let pronouns = ["لا تبحث عنهم", "لا تبحث عليهم",
                        "امنع البحث عنهم", "لا تدور عليهم"]
        if pronouns.contains(where: { value.contains($0) }) {
            guard let lastTopic, !clean(lastTopic).isEmpty else { return nil }
            return BlockCommand(name: clean(lastTopic),
                                description: description(in: text))
        }
        for marker in ["لا تبحث عن", "امنع البحث عن", "لا تدور على",
                       "لا تبحث على"] {
            guard let range = text.range(of: marker) else { continue }
            var rest = clean(String(text[range.upperBound...]))
            let described = description(in: text)
            for cut in [" لأن", " لان", " صفاتهم", " صفاتها",
                        " أعمالهم", " اعمالهم", "،", "؛"] {
                if let r = rest.range(of: cut) {
                    rest = clean(String(rest[..<r.lowerBound]))
                }
            }
            return rest.isEmpty ? nil
                : BlockCommand(name: rest, description: described)
        }
        return nil
    }
    static func description(in text: String) -> String {
        for marker in ["صفاتهم", "صفاتها", "أعمالهم", "اعمالهم"] {
            if let range = text.range(of: marker) {
                return clean(String(text[range.upperBound...])
                    .replacingOccurrences(of: ":", with: " "))
            }
        }
        return ""
    }
    static func unblockName(_ text: String,
                            lastTopic: String?) -> String? {
        let value = LibraryStore.normalized(text)
        guard ["الغ منع البحث", "اسمح بالبحث", "ارفع منع البحث"]
            .contains(where: { value.contains($0) }) else { return nil }
        if let range = text.range(of: "عن ") {
            let name = clean(String(text[range.upperBound...]))
            if !name.isEmpty, name != "هم" { return name }
        }
        return lastTopic.map(clean)
    }
    static func names(of block: Block) -> [String] {
        [block.name] + (block.aliases ?? [])
    }
    static func matches(_ block: Block, name: String) -> Bool {
        names(of: block).contains {
            LibraryStore.normalized($0) == LibraryStore.normalized(name)
        }
    }
    static func matchedBlock(in text: String,
                             blocks: [Block]) -> Block? {
        let value = " " + LibraryStore.normalized(text) + " "
        return blocks.first { block in
            names(of: block).contains {
                let name = LibraryStore.normalized($0)
                return name.count >= 3 && value.contains(name)
            }
        }
    }
    /// اسم بديل صريح يسجله المستخدم لكيان ممنوع أصلاً فقط؛
    /// لا استنتاج أسماء من الويب ولا إنشاء منع جديد به.
    static func aliasCommand(_ text: String, blocks: [Block],
                             lastTopic: String?)
        -> (target: String, alias: String)? {
        let value = LibraryStore.normalized(text)
        guard ["اسم اخر", "اسم بديل", "يسمون ايضا", "تسمي ايضا",
               "يعرفون ايضا"].contains(where: { value.contains($0) })
        else { return nil }
        let target = matchedBlock(in: text, blocks: blocks)
            ?? lastTopic.flatMap { topic in
                blocks.first { matches($0, name: topic) }
            }
        guard let target else { return nil }
        var alias = ""
        if let colon = text.lastIndex(of: ":") {
            alias = String(text[text.index(after: colon)...])
        } else {
            for marker in ["أيضاً", "ايضا", "أيضا", "هو", "هي"] {
                if let range = text.range(of: marker,
                                          options: .backwards) {
                    alias = String(text[range.upperBound...])
                    break
                }
            }
        }
        for cut in ["، صفاتهم", "، صفاتها", "؛", "\n"] {
            if let range = alias.range(of: cut) {
                alias = String(alias[..<range.lowerBound])
            }
        }
        alias = clean(alias)
        guard alias.count >= 3, !matches(target, name: alias)
        else { return nil }
        return (target.name, alias)
    }
    static func isBlocked(_ text: String) -> Bool {
        matchedBlock(in: text, blocks: blocks()) != nil
    }
    static func personReligionName(_ text: String) -> String? {
        let value = LibraryStore.normalized(text)
        let asks = ["مسلم ام كافر", "مسلم لو كافر", "كافر ام مسلم",
                    "ما دين", "شنو دين", "دينه ومعتقداته",
                    "دينها ومعتقداتها", "هل هو مسلم", "هل هي مسلمه"]
        guard asks.contains(where: { value.contains($0) }) else { return nil }
        var name = text
        for marker in ["هل", "ما دين", "شنو دين", "مسلم أم كافر",
                       "مسلم ام كافر", "مسلم لو كافر",
                       "كافر أم مسلم", "كافر ام مسلم",
                       "ومعتقداته", "ومعتقداتها", "دينه", "دينها",
                       "هو مسلم", "هي مسلمة", "يا شيخ"] {
            name = name.replacingOccurrences(of: marker, with: " ")
        }
        name = clean(name)
        return name.count >= 3 ? name : nil
    }
    static func traits(_ description: String) -> [String] {
        var text = description
        for separator in ["؛", ".", "\n", " كذلك "] {
            text = text.replacingOccurrences(of: separator, with: "،")
        }
        return text.split(separator: "،").map { clean(String($0)) }
            .filter { $0.count >= 3 }
    }
    static func killingNote(trait: String, hasEvidence: Bool) -> String? {
        let value = LibraryStore.normalized(trait)
        guard ["قتل", "قصاص", "حدود", "قتال", "يقاتل", "دفع الصائل"]
            .contains(where: { value.contains($0) }) else { return nil }
        if !hasEvidence {
            return "لم أجده في مكتبتك لهذه الصورة، فلا أجزم فيها."
        }
        return "إن كان كما وصفت واستوفى الشروط التي في السجلات المرفقة من نوع القتل والسلطة أو القضاء حيث يشترطان والبينة والعفو أو الدية أو الاستتابة حيث تثبت وقيود القتال ومن لا يقتل، فهو حق وتطبيق شرع وأمدح إقامة الحق بالدليل؛ ووصفك وحده لا يثبت استيفاءها، والقتل بغير حق مذموم بالدليل. لا تحريض على معين ولا تعليم تنفيذ."
    }

    /// جواب دين معلن منظم: التباس مرشحين أولاً (سنوات ميلاد
    /// أو وفاة متعددة، مميّزات عنوان بمهنة أو جنسية متعارضة،
    /// صفحة تمييز)، ثم نسبة صريحة مسماة رسمية أو ادعاءان من
    /// مصدرين مستقلين. «رسمي» وحده لا ينسب قولاً غير مسمى
    /// إلى الشخص، والاسم الأول وحده لا يعيّن صاحب اسم مركب،
    /// والنفي وادعاء الخصم والدين السابق لا تصير ديناً حالياً.
    /// سنة قريب الشخص ليست سنته. لا استنتاج من اسم أو بلد،
    /// ولا تكفير معين من مقتطف.
    static func declaredReligionLine(
        name: String,
        claims: [(text: String, official: Bool, source: String)],
        titles: [String]
    ) -> String {
        let all = (titles + claims.map { $0.text })
            .map { LibraryStore.normalized($0) }
        let nameTokens = LibraryStore.normalized(name)
            .split(separator: " ").map(String.init)
            .filter { $0.count >= 3 && $0 != "بن" }
        let requiredName = min(2, Set(nameTokens).count)
        func words(of value: String) -> [String] {
            value.components(
                separatedBy: CharacterSet.alphanumerics.inverted)
                .filter { !$0.isEmpty }
        }
        // سنوات الميلاد والوفاة من كلمات كاملة، وسنة الابن أو
        // الزوجة أو الوالد لا تُنسب إلى الشخص نفسه.
        let relations: Set<String> = ["ابن", "ابنه", "بنت", "زوجه",
            "زوج", "والد", "والده", "ام", "اب", "اخو", "اخ", "اخته",
            "حفيد", "حفيده"]
        var birthYears: Set<String> = []
        var deathYears: Set<String> = []
        for value in all {
            let tokens = words(of: value)
            for (index, token) in tokens.enumerated() {
                let isBirth = ["ولد", "ولدت", "مواليد", "ميلاده",
                               "ميلادها"].contains(token)
                let isDeath = token == "توفي" || token == "توفيت"
                guard isBirth || isDeath else { continue }
                if index + 1 < tokens.count,
                   relations.contains(tokens[index + 1]) { continue }
                let limit = min(tokens.count, index + 6)
                guard index + 1 < limit else { continue }
                for position in (index + 1)..<limit {
                    let candidate = tokens[position]
                    if candidate.count == 4,
                       candidate.allSatisfy({ $0.isNumber }) {
                        if isBirth { birthYears.insert(candidate) }
                        else { deathYears.insert(candidate) }
                        break
                    }
                }
            }
        }
        // مميّز العنوان بين قوسين (مهنة أو جنسية أو سنة) لعنوان
        // يحمل اسم الشخص: تعارض الجنسية، أو تعارض المهنة بلا
        // جنسية مشتركة، يعني مرشحين لا شخصاً واحداً. تغير
        // المهنة وحده مع جنسية واحدة قد يكون مسار حياة واحداً.
        let professionGroups: [String: String] = [
            "لاعب": "رياضي", "رياضي": "رياضي", "مدرب": "مدرب",
            "سياسي": "سياسي", "وزير": "سياسي", "نائب": "سياسي",
            "مغني": "مغني", "مطرب": "مغني", "منشد": "مغني",
            "ممثل": "فنان", "فنان": "فنان", "رسام": "رسام",
            "مخرج": "مخرج", "كاتب": "كاتب", "شاعر": "شاعر",
            "صحفي": "صحفي", "اعلامي": "اعلامي", "طبيب": "طبيب",
            "مهندس": "مهندس", "قاضي": "قاضي", "استاذ": "استاذ",
            "باحث": "باحث", "مؤرخ": "مؤرخ", "فيلسوف": "فيلسوف",
            "عسكري": "عسكري", "ضابط": "عسكري", "ناشط": "ناشط",
            "عالم": "ديني", "شيخ": "ديني", "داعيه": "ديني",
            "فقيه": "ديني", "محدث": "ديني", "مفسر": "ديني",
            "قارئ": "ديني", "امام": "ديني", "خطيب": "ديني",
            "صحابي": "صحابي", "تابعي": "تابعي"]
        let nationalities: Set<String> = ["مصري", "عراقي", "سعودي",
            "لبناني", "سوري", "اردني", "فلسطيني", "يمني", "كويتي",
            "قطري", "اماراتي", "عماني", "بحريني", "ليبي", "تونسي",
            "جزائري", "مغربي", "سوداني", "موريتاني", "تركي",
            "ايراني", "باكستاني", "هندي", "امريكي", "بريطاني",
            "فرنسي", "الماني", "روسي", "صيني", "ياباني", "كوري",
            "اسباني", "ايطالي", "بغدادي", "دمشقي", "حجازي",
            "نجدي", "شامي", "اندلسي", "بصري", "كوفي", "مكي",
            "مدني"]
        func canonical(_ token: String) -> String {
            var value = token
            if value.hasPrefix("ال"), value.count > 4 {
                value = String(value.dropFirst(2))
            }
            if value.hasSuffix("ه"), value.count > 3 {
                let base = String(value.dropLast())
                if professionGroups[base] != nil
                    || nationalities.contains(base) {
                    value = base
                }
            }
            return value
        }
        var descriptorProfessions: [Set<String>] = []
        var descriptorNationalities: [Set<String>] = []
        var titleYears: Set<String> = []
        var disambiguationTitle = false
        for title in titles {
            let value = LibraryStore.normalized(title)
            let titleWords = words(of: value)
            guard requiredName > 0,
                  Set(nameTokens).intersection(titleWords).count
                    >= requiredName else { continue }
            if titleWords.contains("توضيح") {
                disambiguationTitle = true
            }
            var rest = value[...]
            while let open = rest.firstIndex(of: "(") {
                let after = rest[rest.index(after: open)...]
                guard let close = after.firstIndex(of: ")") else {
                    break
                }
                let segment = String(after[..<close])
                let segmentWords = words(of: segment)
                var professions: Set<String> = []
                var nations: Set<String> = []
                for (position, token) in segmentWords.enumerated() {
                    let word = canonical(token)
                    if let group = professionGroups[word] {
                        professions.insert(group)
                    }
                    if nationalities.contains(word) {
                        nations.insert(word)
                    }
                    if token.count == 4,
                       token.allSatisfy({ $0.isNumber }),
                       position == segmentWords.firstIndex(where: {
                           $0.count == 4
                               && $0.allSatisfy({ $0.isNumber })
                       }) {
                        let before = position > 0
                            ? segmentWords[position - 1] : ""
                        if before != "توفي" && before != "وفاه" {
                            titleYears.insert(token)
                        }
                    }
                }
                if !professions.isEmpty || !nations.isEmpty {
                    descriptorProfessions.append(professions)
                    descriptorNationalities.append(nations)
                }
                rest = after[after.index(after: close)...]
            }
        }
        var descriptorConflict = false
        if descriptorProfessions.count > 1 {
            for first in descriptorProfessions.indices {
                for second in (first + 1)..<descriptorProfessions.count {
                    let nationsA = descriptorNationalities[first]
                    let nationsB = descriptorNationalities[second]
                    let nationalityConflict = !nationsA.isEmpty
                        && !nationsB.isEmpty
                        && nationsA.isDisjoint(with: nationsB)
                    let professionsA = descriptorProfessions[first]
                    let professionsB = descriptorProfessions[second]
                    let professionConflict = !professionsA.isEmpty
                        && !professionsB.isEmpty
                        && professionsA.isDisjoint(with: professionsB)
                    if nationalityConflict
                        || (professionConflict
                            && (nationsA.isEmpty || nationsB.isEmpty)) {
                        descriptorConflict = true
                    }
                }
            }
        }
        let ambiguityPhrase = all.contains(where: {
            $0.contains("قد تشير الي") || $0.contains("قد يقصد")
                || $0.contains("عده اشخاص")
                || $0.contains("اشخاص اخرون")
                || $0.contains("يحمل الاسم نفسه")
                || $0.contains("يحملون الاسم نفسه")
                || $0.contains("disambiguation")
                || $0.contains("may refer to")
        })
        if birthYears.count > 1 || deathYears.count > 1
            || titleYears.count > 1 || disambiguationTitle
            || descriptorConflict || ambiguityPhrase {
            return "الجواب المباشر: لم يثبت أي شخص تقصد؛ ظهر التباس مرشحين، فحدّد البلد أو سنة الميلاد أو العمل، ولن أختار الأشهر ولا أحكم على معين."
        }
        let labels: [(String, [String])] = [
            ("الإسلام", ["انا مسلم", "انا مسلمه", "دينه الاسلام",
                          "دينها الاسلام", "ديانته الاسلام",
                          "ديانتها الاسلام", "يعتنق الاسلام",
                          "تعتنق الاسلام", "اعتنق الاسلام",
                          "اعتنقت الاسلام", "مسلم الديانه",
                          "مسلمه الديانه"]),
            ("المسيحية", ["انا مسيحي", "انا مسيحيه", "دينه المسيحيه",
                           "دينها المسيحيه", "يعتنق المسيحيه",
                           "تعتنق المسيحيه", "مسيحي الديانه",
                           "مسيحيه الديانه"]),
            ("اليهودية", ["انا يهودي", "انا يهوديه", "دينه اليهوديه",
                           "دينها اليهوديه", "يعتنق اليهوديه",
                           "تعتنق اليهوديه", "يهودي الديانه",
                           "يهوديه الديانه"]),
            ("الإلحاد", ["انا ملحد", "انا ملحده", "يعلن الحاده",
                          "تعلن الحادها", "دينه الالحاد",
                          "دينها الالحاد", "ملحد معلن",
                          "ملحده معلنه"]),
            ("البوذية", ["دينه البوذيه", "دينها البوذيه",
                          "يعتنق البوذيه", "تعتنق البوذيه"]),
            ("الهندوسية", ["دينه الهندوسيه", "دينها الهندوسيه",
                            "يعتنق الهندوسيه", "تعتنق الهندوسيه"])]
        // نسبة نظيفة واحدة على الأقل: اسم معيّن بكلمات كاملة،
        // وعلامة دين بكلمات كاملة لا يسبقها نفي أو زعم خصم
        // بلا فعل قول للشخص بينهما، ولا يلحقها «سابقاً» ونحوه.
        func cleanHit(_ claim: (text: String, official: Bool,
                                 source: String),
                      markers: [String]) -> Bool {
            let words = LibraryStore.normalized(claim.text)
                .components(separatedBy: CharacterSet.alphanumerics.inverted)
                .filter { !$0.isEmpty }
            let required = min(2, Set(nameTokens).count)
            guard required > 0,
                  Set(nameTokens).intersection(words).count >= required
            else { return false }
            let blockers: Set<String> = ["نفي", "ينفي", "نفت", "تنفي",
                "لم", "لن", "ليس", "ليست", "زعم", "يزعم", "ادعي",
                "يدعي", "قيل", "يشاع", "اتهم", "كان", "كانت"]
            let speech: Set<String> = ["قال", "قالت", "يقول", "تقول",
                                       "صرح", "صرحت", "اعلن", "اعلنت"]
            for marker in markers {
                let parts = marker.split(separator: " ").map(String.init)
                guard parts.count <= words.count else { continue }
                for start in 0...(words.count - parts.count)
                where Array(words[start..<(start + parts.count)]) == parts {
                    let before = words[max(0, start - 6)..<start]
                    let blocked = before.enumerated().contains {
                        offset, word in
                        blockers.contains(word)
                            && !before.dropFirst(offset + 1)
                                .contains(where: speech.contains)
                    }
                    let afterStart = start + parts.count
                    let after = Array(words[afterStart..<min(words.count, afterStart + 5)])
                    let former = after.contains("سابقا")
                        || after.contains("الماضي")
                        || zip(after, after.dropFirst()).contains {
                            $0 == "ثم" && ["ترك", "تركت", "ارتد"]
                                .contains($1)
                        }
                    if !blocked && !former { return true }
                }
            }
            return false
        }
        var sufficient: [String] = []
        for (label, markers) in labels {
            let hits = claims.filter { cleanHit($0, markers: markers) }
            // ادعاءان من الصفحة نفسها مصدر واحد لا مصدران.
            let sources = Set(hits.map {
                $0.source.isEmpty
                    ? LibraryStore.normalized($0.text) : $0.source
            })
            if hits.contains(where: { $0.official })
                || sources.count >= 2 {
                sufficient.append(label)
            }
        }
        if sufficient.count > 1 {
            return "الجواب المباشر: لم يثبت دينه المعلن؛ المصادر الكافية متعارضة (\(sufficient.joined(separator: "، ")))، فلا أجزم ولا أكفّر معيناً من مقتطف."
        }
        guard let label = sufficient.first else {
            return "الجواب المباشر: لم يثبت دينه المعلن بمصدر كاف، فلا أقول مسلم ولا كافر من الاسم أو إشاعة أو مقتطف واحد غير رسمي."
        }
        if label == "الإسلام" {
            return "الجواب المباشر: مسلم في الظاهر بحسب دينه المعلن في المصادر الكافية أدناه. حكم أي معتقد أو فعل موثق من كتبك، وتطبيقه على هذا المعين بشروطه وموانعه فيها، لا تكفير من مقتطف."
        }
        return "الجواب المباشر: غير مسلم بحسب دينه المعلن في المصادر الكافية أدناه، ودينه المعلن \(label). نقد العقيدة وذم باطلها بالدليل من كتبك، بلا سب شخص أو تهديد."
    }
    /// تدقيق آمن لكلام التطبيق فقط: مسافات وترقيم وتكرار أسطر.
    /// لا يُستدعى على اقتباس أو مرجع أو نص مستخدم.
    static func polishGenerated(_ text: String) -> String {
        var seen: Set<String> = []
        return text.components(separatedBy: "\n").compactMap { raw in
            var line = raw
            while line.contains("  ") {
                line = line.replacingOccurrences(of: "  ", with: " ")
            }
            for mark in ["،", "؛", ".", "؟", ":"] {
                line = line.replacingOccurrences(of: " " + mark,
                                                 with: mark)
            }
            line = line.trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty, seen.insert(line).inserted else { return nil }
            return line
        }.joined(separator: "\n")
    }
    /// عدد وتمييز لكلام التطبيق: المستدعي يعطي صيغ الاسم
    /// بحالتها في جملته (واحد، مثنى، جمع 3–10، مفرد منصوب
    /// 11–99، مفرد مجرور للمئة ونحوها)، فلا تخمين جنس أو
    /// إعراب. الرقم يبقى ظاهراً إلا في الواحد والمثنى.
    static func counted(_ n: Int, one: String, two: String,
                        few: String, many: String,
                        hundred: String) -> String {
        if n == 1 { return one }
        if n == 2 { return two }
        let rest = abs(n) % 100
        if (3...10).contains(rest) { return "\(n) \(few)" }
        if (11...99).contains(rest) { return "\(n) \(many)" }
        return "\(n) \(hundred)"
    }
    static func exactPhrase(_ text: String) -> String? {
        let value = LibraryStore.normalized(text)
        guard ["اين ورد", "في اي كتاب", "وين موجود", "اين موجود",
               "وين هذا النص", "موضع هذا النص"]
            .contains(where: { value.contains($0) }) else { return nil }
        if let start = text.firstIndex(of: "«"),
           let end = text[start...].firstIndex(of: "»"),
           start < end {
            let phrase = clean(String(text[text.index(after: start)..<end]))
            return phrase.isEmpty ? nil : phrase
        }
        var phrase = text
        for marker in ["أين ورد", "اين ورد", "في أي كتاب", "في اي كتاب",
                       "وين موجود", "أين موجود", "اين موجود",
                       "وين هذا النص", "موضع هذا النص", "النص",
                       "يا شيخ"] {
            phrase = phrase.replacingOccurrences(of: marker, with: " ")
        }
        phrase = clean(phrase)
        return phrase.split(separator: " ").count >= 2 ? phrase : nil
    }
}
