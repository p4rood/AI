import Foundation

// MARK: - ذاكرة علم «البيان»
//
// طبقة فهرسة وروابط فوق النصوص نفسها، لا نموذج ولا توليد:
// كل عقدة معرفها الحقيقي من كتابها وموضعها وترتيب مقطعها،
// ومصنفة ببابها وموضوعاتها وأحكامها الظاهرة ومراجع الآيات
// والأحاديث المذكورة فيها. الروابط لا تُخترع: آية بتفسيرها
// إن ذكر التفسير مرجعها أو لفظها المميز، وحديث بشرحه إن
// شاركه مرجع الحديث أو بابه ولفظه المميز، وتُعرض كرابط
// مرشح بسببه لا كحقيقة مضمونة. الاقتباس يبقى من السجل.

enum KnowledgeKind: String, Codable {
    case quran, hadith, tafsir, sharh, scholar, book

    var label: String {
        switch self {
        case .quran: return "قرآن"
        case .hadith: return "حديث"
        case .tafsir: return "تفسير"
        case .sharh: return "شرح حديث"
        case .scholar: return "كلام عالم"
        case .book: return "كتاب"
        }
    }
}

struct KnowledgeNode: Codable, Hashable {
    /// معرف حقيقي: الكتاب:المجلد:صفحة المصدر:ترتيب المقطع،
    /// وللقرآن quran-السورة-الآية.
    let id: String
    let bookID: String
    let kind: KnowledgeKind
    let chapter: String
    let locator: String
    let topics: [String]
    let rulings: [String]
    /// مراجع آيات بصيغة "سورة:آية" كما ظهرت في النص أو عنوانه.
    let verseRefs: [String]
    /// مراجع أحاديث كما ظهرت: "حديث 123" أو باب مذكور.
    let hadithRefs: [String]
    /// كلمات مميزة للربط باللفظ، لا نصاً بديلاً عن الاقتباس.
    let fingerprint: [String]
}

struct KnowledgeLink: Hashable {
    let fromID: String
    let toID: String
    let relation: String
    let reason: String
    let confidence: Int
}

enum SheikhKnowledge {
    /// موضوعات معلنة بكلماتها بعد التجريد؛ التصنيف بالظهور
    /// في العنوان أو النص، لا بفهم خفي.
    static let topics: [(id: String, label: String, keywords: [String])] = [
        ("tawhid", "التوحيد", ["توحيد", "لا اله الا الله", "عباده الله", "شرك"]),
        ("prayer", "الصلاة", ["صلاه", "ترك الصلاه", "اقاموا الصلاه"]),
        ("zakat", "الزكاة", ["زكاه", "نصاب"]),
        ("fasting", "الصيام", ["صيام", "صوم", "رمضان"]),
        ("hajj", "الحج", ["حج", "مناسك", "عرفه"]),
        ("purity", "الطهارة", ["وضوء", "طهاره", "غسل", "تيمم"]),
        ("theft", "السرقة", ["سرقه", "سارق", "سارقه", "قطع يد"]),
        ("zina", "الزنا", ["زنا", "زاني", "زانيه", "فاحشه"]),
        ("riba", "الربا", ["ربا", "اكل الربا"]),
        ("khamr", "الخمر", ["خمر", "مسكر", "معازف"]),
        ("music", "الغناء والمعازف", ["غناء", "معازف", "موسيقي"]),
        ("beard", "اللحية", ["لحيه", "لحي", "اعفوا"]),
        ("hijab", "الحجاب", ["حجاب", "نقاب", "خمار", "تبرج"]),
        ("marriage", "النكاح", ["نكاح", "زواج", "مهر"]),
        ("divorce", "الطلاق", ["طلاق", "خلع", "عده"]),
        ("inheritance", "الميراث", ["ميراث", "فرائض", "وارث"]),
        ("hudud", "الحدود", ["حدود", "جلد", "رجم", "قصاص", "ديه"]),
        ("repentance", "التوبة", ["توبه", "استغفار", "ندم"]),
        ("bidah", "البدعة", ["بدعه", "محدثه", "ابتداع"]),
        ("sunnah", "السنة", ["سنه", "حديث", "روايه"]),
        ("companions", "الصحابة", ["صحابه", "اصحاب النبي"]),
        ("qadar", "القدر", ["قدر", "قضاء", "مشيئه"]),
        ("afterlife", "الآخرة", ["قيامه", "جنه", "نار", "اخره"]),
        ("shirk", "الشرك", ["شرك", "مشرك", "عباده غير الله"]),
        ("quran", "القرآن", ["قران", "كلام الله", "مصحف"]),
        ("prophethood", "النبوة", ["نبوه", "خاتم النبيين", "محمد رسول"]),
        ("pillars-islam", "أركان الإسلام", ["اركان الاسلام", "بني الاسلام"]),
        ("pillars-iman", "أركان الإيمان", ["اركان الايمان", "الايمان بالله وملائكته"]),
        ("murder", "قتل النفس", ["قتل", "قاتل", "سفك الدم"]),
        ("magic", "السحر", ["سحر", "ساحر", "كاهن"]),
    ]

    /// أحكام ظاهرة بلفظ النصوص بعد التجريد.
    static let rulingPhrases: [(id: String, phrases: [String])] = [
        ("hadd", ["فاقطعوا ايديهما", "قطع يد السارق", "فاجلدوا",
                  "مائه جلده", "مئه جلده", "حد الزنا", "يرجم"]),
        ("kufr", ["بين الشرك والكفر", "فقد كفر", "اسم الكفر",
                  "كافر", "شرك"]),
        ("haram", ["حرم الربا", "حرام", "محرم", "لا يجوز",
                   "فاجتنبوه", "لا تقربوا", "رجس", "نهي عن"]),
        ("wajib", ["واجب", "فرض", "يجب", "كتب عليكم", "اقيموا"]),
        ("bidah", ["كل بدعه ضلاله", "بدعه", "محدثه"]),
        ("makruh", ["مكروه", "يكره"]),
        ("halal", ["احل الله", "حلال", "مباح", "يجوز", "لا باس"]),
        ("sunnah", ["سنه", "مستحب", "يستحب"]),
    ]

    static func kind(bookID: String) -> KnowledgeKind {
        switch bookID {
        case "quran-tanzil": return .quran
        case "bukhari", "muslim": return .hadith
        case "tabari": return .tafsir
        case "fath-al-bari": return .sharh
        case "tawhid", "wasitiyah", "alam-al-sunnah": return .scholar
        default: return .book
        }
    }

    static func topicIDs(in normalized: String) -> [String] {
        topics.filter { topic in
            topic.keywords.contains { normalized.contains($0) }
        }.map { $0.id }
    }

    static func topicLabel(_ id: String) -> String {
        topics.first { $0.id == id }?.label ?? id
    }

    static func rulingIDs(in normalized: String) -> [String] {
        rulingPhrases.filter { ruling in
            ruling.phrases.contains { normalized.contains($0) }
        }.map { $0.id }
    }

    /// أرقام عربية مشرقية ومغربية إلى لاتينية لنسخة التحليل
    /// وحدها؛ المعروض حرفي كما هو.
    private static func asciiDigits(_ value: String) -> String {
        String(value.unicodeScalars.map { scalar -> Character in
            switch scalar.value {
            case 0x660...0x669:
                return Character(String(scalar.value - 0x660))
            case 0x6F0...0x6F9:
                return Character(String(scalar.value - 0x6F0))
            default:
                return Character(scalar)
            }
        })
    }

    /// اسم سورة مطبّع (كلمة أو كلمتان) إلى رقمها، للمسح
    /// الموضعي؛ فكل رقم آية يُنسب للسورة المجاورة له في
    /// النص نفسه لا لأول سورة بترتيب المصحف.
    private static let surahByName: [String: Int] = {
        var map: [String: Int] = [:]
        for (index, name) in QuranStore.surahNames.enumerated() {
            let words = QuranText.searchNormalized(name)
                .components(separatedBy: CharacterSet.alphanumerics.inverted)
                .filter { !$0.isEmpty }
            if !words.isEmpty {
                map[words.joined(separator: " ")] = index + 1
            }
        }
        return map
    }()

    /// مراجع آيات صريحة فقط، وكلها بموضعها: "5:38" و
    /// "[المائدة: 38]" و"سورة المائدة آية 38" و"الآية 38 من
    /// سورة المائدة". يُتحقق من عدد آيات السورة فيُرفض
    /// المستحيل، واسم شخص كمحمد أو هود وحده ليس مرجعاً،
    /// و"الساعة 2:30" ومرجع مجلد وصفحة ليسا آية.
    static func verseRefs(in raw: String) -> [String] {
        let value = asciiDigits(QuranText.searchNormalized(raw))
        var refs: Set<String> = []
        func add(_ surah: Int, _ ayah: Int) {
            if QuranStore.isValidVerse(surah: surah, ayah: ayah) {
                refs.insert("\(surah):\(ayah)")
            }
        }
        // رقمي سورة:آية، إلا إن سبقه لفظ وقت أو مجلد/صفحة.
        if let regex = try? NSRegularExpression(
            pattern: #"\b(1[0-1][0-9]|[1-9][0-9]?)\s*[:：]\s*([1-9][0-9]{0,2})\b"#) {
            let blockers: Set<String> = [
                "الساعه", "ساعه", "المجلد", "مجلد", "الجزء", "جزء",
                "صفحه", "ص", "ج",
            ]
            for match in regex.matches(
                in: value, range: NSRange(value.startIndex..., in: value)) {
                guard let whole = Range(match.range, in: value),
                      let s = Range(match.range(at: 1), in: value),
                      let a = Range(match.range(at: 2), in: value),
                      let surah = Int(value[s]), let ayah = Int(value[a])
                else { continue }
                let before = value[..<whole.lowerBound]
                    .components(
                        separatedBy: CharacterSet.alphanumerics.inverted)
                    .filter { !$0.isEmpty }
                if before.suffix(3).contains(where: blockers.contains) {
                    continue
                }
                add(surah, ayah)
            }
        }
        // قوسي بالاسم: [المائدة: 38] أو (سورة المائدة: 38).
        // الحرف الواحد (ص/ق) مستثنى هنا لأنه علامة صفحة غالباً.
        if let regex = try? NSRegularExpression(
            pattern: #"[\[(]\s*([^\[\]()0-9:：]{2,40}?)\s*[:：]\s*([0-9]{1,3})\s*[\])]"#) {
            for match in regex.matches(
                in: value, range: NSRange(value.startIndex..., in: value)) {
                guard let n = Range(match.range(at: 1), in: value),
                      let a = Range(match.range(at: 2), in: value),
                      let ayah = Int(value[a]) else { continue }
                var words = value[n]
                    .components(
                        separatedBy: CharacterSet.alphanumerics.inverted)
                    .filter { !$0.isEmpty }
                if words.first == "سوره" { words.removeFirst() }
                for length in [2, 1] where words.count >= length {
                    let key = words.suffix(length)
                        .joined(separator: " ")
                    if key.count > 1, let surah = surahByName[key] {
                        add(surah, ayah)
                        break
                    }
                }
            }
        }
        // مسح كلمات موضعي للصيغتين اللفظيتين.
        let words = value
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
        func nameAt(_ index: Int) -> (surah: Int, length: Int)? {
            guard index >= 0, index < words.count else { return nil }
            if index + 1 < words.count,
               let surah = surahByName[words[index] + " " + words[index + 1]] {
                return (surah, 2)
            }
            if let surah = surahByName[words[index]] {
                return (surah, 1)
            }
            return nil
        }
        // واو/فاء ملتصقة: وسورة، وآية، فالآية.
        func isSurahWord(_ word: String) -> Bool {
            ["سوره", "وسوره", "فسوره"].contains(word)
        }
        func isAyahWord(_ word: String) -> Bool {
            ["ايه", "الايه", "وايه", "والايه", "فالايه"].contains(word)
        }
        for index in words.indices {
            if isSurahWord(words[index]), let name = nameAt(index + 1) {
                let after = index + 1 + name.length
                if after + 1 < words.count,
                   isAyahWord(words[after]),
                   let ayah = Int(words[after + 1]) {
                    add(name.surah, ayah)
                } else if after < words.count,
                          let ayah = Int(words[after]) {
                    add(name.surah, ayah)
                }
            }
            if isAyahWord(words[index]),
               index + 2 < words.count,
               let ayah = Int(words[index + 1]),
               words[index + 2] == "من" {
                var cursor = index + 3
                if cursor < words.count, isSurahWord(words[cursor]) {
                    cursor += 1
                }
                if let name = nameAt(cursor) {
                    add(name.surah, ayah)
                }
            }
        }
        return refs.sorted { left, right in
            let l = left.split(separator: ":").compactMap { Int($0) }
            let r = right.split(separator: ":").compactMap { Int($0) }
            return l.lexicographicallyPrecedes(r)
        }
    }

    /// مراجع أحاديث صريحة: "حديث رقم 1" و"رواه البخاري
    /// برقم 6018" واختصار "ح 123" قائماً وحده. حرف الحاء في
    /// آخر كلمة (شرح/صحيح) ليس مرجعاً، و"الآية برقم" ليست
    /// حديثاً.
    static func hadithRefs(in raw: String) -> [String] {
        let value = asciiDigits(QuranText.searchNormalized(raw))
        var refs: Set<String> = []
        let patterns = [
            #"(?:^|[^\p{Arabic}])(?:حديث|الحديث)\s*(?:رقم\s*)?([0-9]{1,5})(?![0-9])"#,
            #"(?:^|[\s(\[])ح\s*[:：]?\s*([0-9]{1,5})(?![0-9])"#,
        ]
        for pattern in patterns {
            guard let regex = try? NSRegularExpression(pattern: pattern)
            else { continue }
            for match in regex.matches(
                in: value, range: NSRange(value.startIndex..., in: value)) {
                if let range = Range(match.range(at: 1), in: value),
                   let number = Int(value[range]), number > 0 {
                    refs.insert("حديث \(number)")
                }
            }
        }
        if let regex = try? NSRegularExpression(
            pattern: #"(?:^|[^\p{Arabic}])برقم\s*[:：]?\s*([0-9]{1,5})(?![0-9])"#) {
            for match in regex.matches(
                in: value, range: NSRange(value.startIndex..., in: value)) {
                guard let whole = Range(match.range, in: value),
                      let range = Range(match.range(at: 1), in: value),
                      let number = Int(value[range]), number > 0
                else { continue }
                let before = value[..<whole.lowerBound]
                    .components(
                        separatedBy: CharacterSet.alphanumerics.inverted)
                    .filter { !$0.isEmpty }
                if before.suffix(3).contains(where: {
                    $0 == "ايه" || $0 == "الايه" || $0 == "سوره"
                }) {
                    continue
                }
                refs.insert("حديث \(number)")
            }
        }
        return refs.sorted()
    }

    private static let fingerprintStop: Set<String> = [
        "قال", "حدثنا", "اخبرنا", "عن", "ان", "في", "من", "الي",
        "علي", "ما", "لا", "هو", "هي", "كان", "يكون", "هذا",
        "ذلك", "الله", "رسول", "النبي", "صلي", "عليه", "وسلم",
        "رضي", "عنه", "عنها", "باب", "كتاب",
    ]

    /// بصمة لفظية: أطول كلمات مميزة في العنوان وأول النص،
    /// لربط الشرح بحديثه والتفسير بآيته عند غياب المرجع.
    static func fingerprint(heading: String, normalized: String) -> [String] {
        let source = QuranText.searchNormalized(heading) + " "
            + String(normalized.prefix(900))
        var seen: Set<String> = []
        var words: [String] = []
        for word in source.components(
            separatedBy: CharacterSet.alphanumerics.inverted)
        where word.count >= 4 && !fingerprintStop.contains(word)
            && !seen.contains(word) {
            seen.insert(word)
            words.append(word)
        }
        return Array(words.sorted { $0.count > $1.count }.prefix(14))
    }

    static func node(bookID: String, ordinal: Int, chunk: StoredChunk) -> KnowledgeNode {
        let normalized = chunk.search
        return KnowledgeNode(
            id: "\(bookID):\(chunk.volume ?? 0):\(chunk.page ?? 0):\(ordinal)",
            bookID: bookID, kind: kind(bookID: bookID),
            chapter: chunk.heading, locator: chunk.locator,
            topics: topicIDs(in: normalized),
            rulings: rulingIDs(in: normalized),
            verseRefs: verseRefs(in: chunk.heading + " " + String(chunk.text.prefix(600))),
            hadithRefs: hadithRefs(in: chunk.heading + " " + String(chunk.text.prefix(400))),
            fingerprint: fingerprint(heading: chunk.heading, normalized: normalized))
    }

    static func node(for passage: DisplayPassage) -> KnowledgeNode {
        let normalized = QuranText.searchNormalized(
            passage.heading + " " + passage.text)
        // مراجع الاستشهاد في متن المقطع أيضاً لا عنوانه فقط،
        // فكتاب التوحيد والواسطية يستشهدان في المتن.
        var refs = verseRefs(
            in: passage.heading + " " + passage.locator + " "
                + String(passage.text.prefix(600)))
        if passage.bookID == "quran-tanzil",
           passage.id.hasPrefix("quran-") {
            let parts = passage.id.split(separator: "-")
            if parts.count == 3 { refs = ["\(parts[1]):\(parts[2])"] }
        }
        return KnowledgeNode(
            id: passage.id, bookID: passage.bookID,
            kind: kind(bookID: passage.bookID),
            chapter: passage.heading, locator: passage.locator,
            topics: topicIDs(in: normalized),
            rulings: rulingIDs(in: normalized),
            verseRefs: refs,
            hadithRefs: hadithRefs(in: passage.heading + " " + passage.text),
            fingerprint: fingerprint(heading: passage.heading,
                                     normalized: normalized))
    }

    /// رابط مرشح بين عقدتين بسببه وثقته، أو nil. لا رابط
    /// بمجرد تشابه موضوع عام وحده.
    static func link(from: KnowledgeNode, to: KnowledgeNode) -> KnowledgeLink? {
        guard from.id != to.id else { return nil }
        let sharedVerses = Set(from.verseRefs).intersection(to.verseRefs)
        if !sharedVerses.isEmpty,
           (from.kind == .quran && to.kind == .tafsir)
            || (from.kind == .tafsir && to.kind == .quran) {
            return KnowledgeLink(
                fromID: from.id, toID: to.id, relation: "تفسير الآية",
                reason: "يذكر مرجع الآية \(sharedVerses.sorted().joined(separator: "، ")) صراحة",
                confidence: 95)
        }
        let sharedHadith = Set(from.hadithRefs).intersection(to.hadithRefs)
        if !sharedHadith.isEmpty,
           (from.kind == .hadith && to.kind == .sharh)
            || (from.kind == .sharh && to.kind == .hadith) {
            return KnowledgeLink(
                fromID: from.id, toID: to.id, relation: "شرح الحديث",
                reason: "يشاركه مرجع \(sharedHadith.sorted().joined(separator: "، "))",
                confidence: 90)
        }
        // استشهاد صريح: كتاب عالم أو تفسير أو شرح يذكر مرجع
        // الآية، فيُربط بنصها من القرآن نفسه لا بملخص عنه.
        if !sharedVerses.isEmpty, to.kind == .quran,
           from.kind != .quran {
            return KnowledgeLink(
                fromID: from.id, toID: to.id, relation: "يستشهد بالآية",
                reason: "يذكر مرجع الآية \(sharedVerses.sorted().joined(separator: "، ")) صراحة، والنص المعروض من القرآن نفسه",
                confidence: 92)
        }
        if !sharedVerses.isEmpty, from.kind == .quran,
           to.kind == .scholar || to.kind == .book {
            return KnowledgeLink(
                fromID: from.id, toID: to.id,
                relation: "استشهاد بالآية في كتاب",
                reason: "يذكر مرجع الآية \(sharedVerses.sorted().joined(separator: "، ")) صراحة",
                confidence: 88)
        }
        // ذكر مرجع حديث برقمه: مرشح بثقة أدنى، لأن الرقم
        // وحده قد يختلف بين الصحيحين وغيرهما فلا جزم به.
        if !sharedHadith.isEmpty, to.kind == .hadith,
           from.kind == .scholar || from.kind == .book
            || from.kind == .tafsir {
            return KnowledgeLink(
                fromID: from.id, toID: to.id,
                relation: "يذكر مرجع الحديث",
                reason: "يشاركه مرجع \(sharedHadith.sorted().joined(separator: "، "))، ورقم الحديث قد يختلف بين الصحيحين فهو مرشح لا جزم",
                confidence: 70)
        }
        if !sharedHadith.isEmpty, from.kind == .hadith,
           to.kind == .scholar || to.kind == .book {
            return KnowledgeLink(
                fromID: from.id, toID: to.id,
                relation: "ذكر مرجع الحديث في كتاب",
                reason: "يشاركه مرجع \(sharedHadith.sorted().joined(separator: "، "))، ورقم الحديث قد يختلف بين الصحيحين فهو مرشح لا جزم",
                confidence: 68)
        }
        let overlap = Set(from.fingerprint).intersection(to.fingerprint).count
        let sharedTopics = Set(from.topics).intersection(to.topics)
        let verseTafsir = (from.kind == .quran && to.kind == .tafsir)
            || (from.kind == .tafsir && to.kind == .quran)
        let hadithSharh = (from.kind == .hadith && to.kind == .sharh)
            || (from.kind == .sharh && to.kind == .hadith)
        if (verseTafsir || hadithSharh), overlap >= 4, !sharedTopics.isEmpty {
            return KnowledgeLink(
                fromID: from.id, toID: to.id,
                relation: verseTafsir ? "تفسير مرشح للآية" : "شرح مرشح للحديث",
                reason: "يشترك في \(overlap) كلمات مميزة وموضوع \(sharedTopics.map(topicLabel).joined(separator: "، "))",
                confidence: min(85, 55 + overlap * 5))
        }
        return nil
    }

    /// أفضل مرشح رابط من نتائج بحث كتاب هدف: ثقة الرابط
    /// أولاً ثم درجة البحث، فلا يتقدم مرشح بصمة عالي الدرجة
    /// على مرجع صريح، ولا يُكتفى بأول قابل للربط في أول
    /// أربعة كما كان.
    static func bestCandidateIndex(
        from: KnowledgeNode,
        candidates: [(score: Double, node: KnowledgeNode)]
    ) -> (index: Int, link: KnowledgeLink)? {
        var best: (index: Int, link: KnowledgeLink, score: Double)?
        for (index, candidate) in candidates.enumerated() {
            guard let link = link(from: from, to: candidate.node)
            else { continue }
            if let current = best,
               link.confidence < current.link.confidence
                || (link.confidence == current.link.confidence
                    && candidate.score <= current.score) {
                continue
            }
            best = (index, link, candidate.score)
        }
        guard let best else { return nil }
        return (best.index, best.link)
    }

    /// استعلام ربط: مرجع الآية/الحديث أولاً ثم بصمة اللفظ،
    /// ليصل بحث الكتاب الهدف إلى موضعه لا إلى موضوع عام.
    static func linkQuery(for passage: DisplayPassage) -> String {
        let node = node(for: passage)
        var parts: [String] = []
        if let ref = node.verseRefs.first {
            let pieces = ref.split(separator: ":")
            if pieces.count == 2, let surah = Int(pieces[0]) {
                parts.append("سورة \(QuranStore.surahName(surah)) آية \(pieces[1])")
                parts.append(ref)
            }
        }
        if let ref = node.hadithRefs.first { parts.append(ref) }
        if !passage.heading.isEmpty { parts.append(passage.heading) }
        parts.append(contentsOf: node.fingerprint.prefix(6))
        return parts.joined(separator: " ")
    }
}

/// كاش سريع محدود بسقف، بمفتاح يشمل حالة المكتبة فلا يقدّم
/// نتيجة كتاب حُذف أو مقطع أُخفي. ذاكرة فقط، لا دين محفوظ
/// خارج سجلاته.
/// كل حالة متغيرة خاصة ومحروسة بـNSLock في كل طريقة،
/// فالمشاركة بين مهام البحث المتوازية آمنة فعلاً لا ادعاء.
final class KnowledgeCache: @unchecked Sendable {
    static let shared = KnowledgeCache()
    private let lock = NSLock()
    private var results: [String: [DisplayPassage]] = [:]
    private var order: [String] = []
    private var nodes: [String: [KnowledgeNode]] = [:]
    private let resultCap = 96

    func result(for key: String) -> [DisplayPassage]? {
        lock.lock(); defer { lock.unlock() }
        return results[key]
    }

    func store(_ value: [DisplayPassage], for key: String) {
        lock.lock(); defer { lock.unlock() }
        if results[key] == nil { order.append(key) }
        results[key] = value
        while order.count > resultCap {
            results[order.removeFirst()] = nil
        }
    }

    func nodes(for bookID: String) -> [KnowledgeNode]? {
        lock.lock(); defer { lock.unlock() }
        return nodes[bookID]
    }

    func storeNodes(_ value: [KnowledgeNode], for bookID: String) {
        lock.lock(); defer { lock.unlock() }
        nodes[bookID] = value
    }

    func invalidate(bookID: String? = nil) {
        lock.lock(); defer { lock.unlock() }
        results.removeAll(); order.removeAll()
        if let bookID { nodes[bookID] = nil } else { nodes.removeAll() }
    }
}
