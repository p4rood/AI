import Foundation

// MARK: - عقل شامل خاص (أولوية 23:34)
//
// أقصى عقل خاص ممكن بلا نموذج لغوي: محلل قصد ودلالة بالتجذيع
// والسياق والكيانات، توجيه واقعي تلقائي لبحث Tavily وقراءة
// الصفحات ومقارنة المصادر، محرك ادعاءات ودفاع يفصل ثبوت النسبة
// (ويب) عن الرد الديني (الكتب فقط)، وأدوات محلية: حساب وتحويل
// وتاريخ وتلخيص استخراجي. لا نموذج خارجي ولا جواب Tavily مولّد
// ولا دين من الويب ولا ويكيبيديا. مثله تماماً كنموذج لغوي
// مستحيل بلا نموذج ضخم، ولا يُدّعى هنا.

/// ادعاء منقول: قائل وادعاء كما قاله المستخدم، بلا تحريف.
struct SheikhClaim {
    let speaker: String
    let claim: String
    let religious: Bool
}

enum SheikhUniversal {

    // MARK: محرك الادعاءات والدفاع

    /// «فلان يقول كذا» / «قال فلان إن كذا» / «سمعت أن فلاناً يقول»
    /// / «يقولون إن كذا» / «شبهة: كذا». يفصل القائل عن الادعاء
    /// حتى تُفحص النسبة من الويب والرد الديني من القرآن والكتب وحدها.
    static func parseClaim(normalized: String,
                           original: String) -> SheikhClaim? {
        let value = normalized
        let markers = [" يقول ان ", " يقول ", " قال ان ", " يدعي ان ",
                       " يدعي ", " يزعم ان ", " يزعم ", " يقولون ان ",
                       " يقولون "]
        var speakerPart = ""
        var claimPart = ""
        var found = false
        // نعمل على الأصل ونطابق بصيغته المطبعة كلمة كلمة.
        let oWords = original.components(
            separatedBy: CharacterSet.whitespacesAndNewlines)
            .filter { !$0.isEmpty }
        let nWords = oWords.map { LibraryStore.normalized($0) }
        for (index, word) in nWords.enumerated() {
            if ["يقول", "يدعي", "يزعم", "يقولون", "قال"].contains(word),
               index + 1 < oWords.count {
                speakerPart = oWords[..<index].joined(separator: " ")
                var rest = Array(oWords[(index + 1)...])
                if let first = rest.first,
                   ["ان", "إن", "أن"].contains(
                       LibraryStore.normalized(first)) {
                    rest.removeFirst()
                }
                claimPart = rest.joined(separator: " ")
                found = true
                break
            }
        }
        if !found, value.contains("شبهه") || value.contains("شبهة") {
            speakerPart = "غير مسمى"
            claimPart = original
            found = true
        }
        guard found else { return nil }
        // تنظيف القائل من مقدمات السؤال.
        var speaker = speakerPart
        for prefix in ["هل صحيح أن", "هل صحيح ان", "سمعت أن",
                       "سمعت ان", "يقولون", "قالوا", "هل", "يا شيخ",
                       "شيخ", "سمعت", "وصلني أن", "وصلني ان"] {
            if speaker.hasPrefix(prefix) {
                speaker = String(speaker.dropFirst(prefix.count))
            }
        }
        speaker = speaker.trimmingCharacters(
            in: CharacterSet.whitespaces.union(
                CharacterSet(charactersIn: "،,:")))
        let claim = claimPart.trimmingCharacters(
            in: CharacterSet.whitespaces.union(
                CharacterSet(charactersIn: "؟?،.")))
        guard claim.split(separator: " ").count >= 2 else { return nil }
        if speaker.isEmpty || speaker.split(separator: " ").count > 5 {
            speaker = "غير مسمى"
        }
        // «قال الله/الرسول» نص ديني يُبحث في الكتب لا ادعاء شخص.
        let speakerNorm = LibraryStore.normalized(speaker)
        if speakerNorm.contains("الله") || speakerNorm.contains("الرسول")
            || speakerNorm.contains("النبي") {
            return nil
        }
        if ["هو", "هي", "انا", "انت", "نحن"].contains(speakerNorm) {
            return nil // كلام حوار عادي لا ادعاء منقول عن شخص
        }
        _ = markers
        return SheikhClaim(
            speaker: speaker, claim: claim,
            religious: SheikhDialogue.isReligious(
                LibraryStore.normalized(claim)))
    }

    /// حكم النسبة من المصادر المقروءة وحدها: ذكر القائل وكلمات
    /// الادعاء معاً في مصدر، أو ذكر القائل وحده، أو لا شيء.
    /// لا تشهير: الغياب يعني «لم تثبت» لا «كذب».
    static func attributionVerdict(claim: SheikhClaim,
                                   records: [ExternalRecord]) -> String {
        if claim.speaker == "غير مسمى" {
            return "القائل غير مسمى في كلامك يا شيخ، فلا نسبة أتحقق منها؛ أفحص الادعاء نفسه فقط، ولا أنسبه لأحد."
        }
        let speakerTokens = SheikhDialogue.words(
            LibraryStore.normalized(claim.speaker)).filter { $0.count > 2 }
        let claimTokens = LibraryStore.tokens(claim.claim)
        var strong = 0
        var weak = 0
        for record in records {
            let text = LibraryStore.normalized(
                record.title + " " + record.snippet)
            let speakerHit = speakerTokens.contains { text.contains($0) }
            let claimHits = claimTokens.filter { text.contains($0) }.count
            if speakerHit && claimHits >= 2 { strong += 1 }
            else if speakerHit { weak += 1 }
        }
        if strong > 0 {
            return "وجدت \(strong) مصدراً يذكر «\(claim.speaker)» مع كلمات الادعاء نفسه (انظر المصادر المرفقة بعناوينها وروابطها). هذا ثبوت نسبة في تلك المصادر، لا حكم على صحتها؛ فرّق بين كلامه نفسه وكلام غيره عنه."
        }
        if weak > 0 {
            return "المصادر التي قرأتها تذكر «\(claim.speaker)» لكن لا تثبت هذا الادعاء بلفظه، فالنسبة غير ثابتة عندي. لن أتهمه بما لم يثبت."
        }
        return "لم تثبت النسبة إلى «\(claim.speaker)» في المصادر التي بحثتها وقرأتها. قد يكون الكلام منسوباً إليه خطأ أو في مصدر لم يصلني؛ لن أشهّر به ولن أبني حكماً على نسبة غير ثابتة."
    }

    // MARK: مقارنة المعتقدات والقرآن غير المدمج

    /// هوية شيخ كما طلبها المستخدم: دينه من كتبه المضافة فقط،
    /// يدافع عن الصحابة وأمهات المؤمنين والأنبياء ورموز الدين،
    /// ولا يسبهم ولا يكرر ألفاظ السب من المصادر المعادية كأنها
    /// كلامه. تُقال في مقارنة المعتقدات لا ادعاءً بلا عمل.
    static let identityLine = "أنا شيخ يا شيخ: مسلم سني سلفي، عقيدتي وديني من القرآن وكتبك المضافة فقط بنصها ومرجعها لا من الويب، أدافع عن التوحيد والسنة والصحابة رضي الله عنهم وأمهات المؤمنين والأنبياء عليهم السلام ورموز الدين، ولا أسبهم ولا أتطاول عليهم أبداً، ولا أكرر ألفاظ السب من المصادر المعادية كأنها كلامي؛ إن وردت في مصدر أشرت إليها وصفاً ولم أنطقها."

    /// «ماذا يعتقد كذا وما الرد من كتبي» / «ما عقيدة كذا» /
    /// «عيوب معتقد كذا» / «من الصح: نحن لو كذا». يعيد موضوع
    /// المعتقد كما قاله المستخدم، وإلا nil.
    static func beliefTopic(normalized: String,
                            original: String) -> String? {
        let value = normalized
        let markers = ["ماذا يعتقد", "شنو يعتقد", "ما معتقد", "شنو معتقد",
                       "ما عقيده", "شنو عقيده", "عقيده", "معتقدات",
                       "معتقد", "يعتقدون", "دينهم", "مذهبهم"]
        let asksBelief = markers.contains {
            value.contains(LibraryStore.normalized($0))
        } || (value.contains("من الصح") && value.split(separator: " ").count >= 3)
            || value.contains("عيوب معتقد") || value.contains("الرد علي معتقد")
            || value.contains("مقارنه اديان") || value.contains("مقارنة أديان")
        guard asksBelief else { return nil }
        // درس أو اختبار في العقيدة من الكتب، لا مقارنة معتقدات.
        if ["درس", "اختبرني", "علمني", "اختبار"]
            .contains(where: { value.contains($0) }) { return nil }
        // لا تلتقط سؤال عقيدة أهل السنة نفسه من الكتب مباشرة إن
        // لم يطلب معتقد غيره أو الرد؛ «ما عقيدة أهل السنة» للكتب.
        let ownCreed = ["اهل السنه", "السلف", "السلفيه", "عقيدتنا",
                        "ديننا", "مذهبنا"]
            .contains { value.contains($0) }
        let wantsOther = ["يعتقد", "عيوب", "الرد", "من الصح",
                          "مقارنه", "غيرنا", "غيرهم"]
            .contains { value.contains($0) }
        if ownCreed && !wantsOther { return nil }
        var topic = original
        for marker in ["ماذا يعتقد", "شنو يعتقد", "ما هي عقيدة",
                       "ما عقيدة", "شنو عقيدة", "ما معتقد",
                       "شنو معتقد", "معتقدات", "معتقد", "عقيدة",
                       "عيوب معتقد", "الرد على معتقد", "من الصح",
                       "مقارنة أديان", "مقارنه اديان"] {
            if let range = topic.range(of: marker) {
                topic = String(topic[range.upperBound...])
                break
            }
        }
        for tail in ["وما الرد من كتبي", "وما الرد", "شنو الرد",
                     "وما عيوبها", "وما عيوبه", "من كتبي", "؟", "?"] {
            topic = topic.replacingOccurrences(of: tail, with: "")
        }
        topic = topic.trimmingCharacters(
            in: CharacterSet.whitespaces.union(
                CharacterSet(charactersIn: "؟?،.:\"«»")))
        if topic.isEmpty { return nil }
        return topic
    }

    /// طلب نص آية مباشرة: يُجاب من Tanzil العثماني 1.1 المحفوظ
    /// حرفياً على الجهاز، فلا تُخترع آية ولا تُنسب للقرآن من الويب.
    static func isQuranVerseRequest(normalized: String) -> Bool {
        let value = normalized
        let direct = ["هات ايه", "اذكر ايه", "نص الايه", "اكتب الايه",
                      "اقرا ايه", "ايه عن", "ايه في", "ايات عن",
                      "قال الله تعالي", "قال تعالى", "سورة",
                      "سوره", "من القران", "في القران"]
        // «سورة» وحدها قد تكون اسم كتاب؛ نطلب معها آية/نص/هات.
        if value.contains("سوره") || value.contains("سورة") {
            return ["ايه", "هات", "نص", "اقرا", "اكتب"]
                .contains { value.contains($0) }
        }
        return direct.contains {
            value.contains(LibraryStore.normalized($0))
        }
    }

    // MARK: مقارنة مصادر الويب: مؤكد ومختلف ورأي

    /// يلخص المصادر المقروءة بلا إعادة صياغة مخترعة: عددها
    /// وتواريخها، واتفاق لفظي أو تعارض محتمل، وعلامات رأي.
    static func webSynthesis(_ records: [ExternalRecord],
                             query: String) -> String {
        guard !records.isEmpty else { return "" }
        let tokens = LibraryStore.tokens(query)
        var lines: [String] = []
        let dated = records.compactMap { $0.publishedDate }
        lines.append("مقارنة مصادري يا شيخ: \(SheikhEntityPolicy.counted(records.count, one: "مصدر واحد قرأته", two: "مصدران قرأتهما", few: "مصادر قرأتها", many: "مصدراً قرأته", hundred: "مصدر قرأته"))\(dated.isEmpty ? " بلا تاريخ نشر ظاهر" : "، تواريخ نشر ظاهرة: \(dated.prefix(4).joined(separator: "، "))"). الأحدث ليس الأصح دائماً؛ انظر التاريخ والرابط.")
        // كلمات السؤال التي تتفق عليها أغلب المصادر لفظياً.
        let agreed = tokens.filter { token in
            records.filter {
                LibraryStore.normalized($0.title + " " + $0.snippet)
                    .contains(token)
            }.count * 2 >= records.count
        }
        if !agreed.isEmpty {
            lines.append("ما تتفق عليه أغلب المصادر لفظياً: \(agreed.joined(separator: "، ")). الاتفاق اللفظي قرينة لا يقين.")
        }
        let negation = ["لا ", "لم ", "لن ", "نفي", "ينفي", "أنكر", "ينكر"]
        let affirmation = ["أكد", "يؤكد", "ثبت", "صحيح", "أعلن"]
        let hasNegation = records.contains { record in
            negation.contains { record.snippet.contains($0) }
        }
        let hasAffirmation = records.contains { record in
            affirmation.contains { record.snippet.contains($0) }
        }
        if hasNegation && hasAffirmation {
            lines.append("تنبيه: في المصادر ألفاظ نفي وإنكار وألفاظ تأكيد معاً، فقد يكون بينها اختلاف حقيقي؛ اقرأ كل مصدر بعنوانه ولا تأخذ أول نتيجة وحدها.")
        }
        let opinion = ["برأيي", "أرى أن", "في رأيي", "افتتاحية", "مقال رأي",
                       "أعتقد أن"]
        let opinionCount = records.filter { record in
            opinion.contains { record.snippet.contains($0) }
        }.count
        if opinionCount > 0 {
            lines.append("\(opinionCount) من المصادر يحمل علامات رأي صريحة، فعامله رأياً لا خبراً مؤكداً.")
        }
        lines.append("المؤكد عندي ما في نص المصدر المرفق بعنوانه ورابطه، والمختلف ما تعارضت ألفاظه، والرأي ما وسم نفسه رأياً؛ لا أزيد من عندي.")
        return lines.joined(separator: "\n")
    }

    /// جواب ويب مباشر أولاً: أقوى جملة من المصادر المقروءة
    /// تطابق كلمات السؤال، منسوبة لمصدرها بعنوانه، لا مقدمات
    /// طويلة قبل الجواب ولا إعادة صياغة مخترعة. بقية المصادر
    /// ومقارنتها بعدها، وروابطها مرفقة.
    static func webDirectAnswer(_ records: [ExternalRecord],
                                query: String) -> String? {
        let tokens = LibraryStore.tokens(query)
        var best: (score: Int, sentence: String, title: String)?
        for record in records.prefix(6) {
            let pieces = record.snippet.components(
                separatedBy: CharacterSet(charactersIn: ".\n؛"))
            for piece in pieces {
                let sentence = piece.trimmingCharacters(
                    in: .whitespacesAndNewlines)
                guard sentence.count >= 25, sentence.count <= 340
                else { continue }
                let normalized = LibraryStore.normalized(sentence)
                let hits = tokens.filter {
                    normalized.contains($0)
                }.count
                guard hits > 0 else { continue }
                let score = hits * 10
                    + (record.extracted == true ? 3 : 0)
                if best == nil || score > (best?.score ?? 0) {
                    best = (score, sentence, record.title)
                }
            }
        }
        guard let best else { return nil }
        return "يا شيخ، بحسب «\(best.title)»: \(best.sentence)."
    }

    // MARK: أدوات محلية: حساب وتحويل وتاريخ وتلخيص

    /// يرجع جواب أداة محلية إن كان الطلب حساباً أو تحويلاً أو
    /// تاريخاً أو تلخيص نص مرفق؛ وإلا nil فيكمل التوجيه طريقه.
    static func localTool(normalized: String,
                          original: String) -> String? {
        if let summary = summarize(normalized: normalized,
                                   original: original) {
            return summary
        }
        if let date = dateAnswer(normalized: normalized) { return date }
        if let converted = convert(normalized: normalized,
                                   original: original) {
            return converted
        }
        if let math = calculate(normalized: normalized,
                                original: original) {
            return math
        }
        return nil
    }

    private static func westernDigits(_ text: String) -> String {
        String(text.unicodeScalars.map { scalar -> Character in
            switch scalar.value {
            case 0x660...0x669:
                return Character(String(scalar.value - 0x660))
            case 0x6F0...0x6F9:
                return Character(String(scalar.value - 0x6F0))
            default: return Character(scalar)
            }
        })
    }

    private static func numbers(in text: String) -> [Double] {
        westernDigits(text)
            .components(separatedBy: CharacterSet(
                charactersIn: "0123456789.").inverted)
            .compactMap(Double.init)
    }

    private static func format(_ value: Double) -> String {
        if value == value.rounded(), abs(value) < 1e15 {
            return String(Int64(value))
        }
        return String(format: "%.6g", value)
    }

    /// حساب: «احسب 12×3+5» / «كم ٥ زائد ٣» / «20% من 500».
    /// محلل تعبير بأقواس وأولويات، بلا تنفيذ أي كود.
    static func calculate(normalized: String,
                          original: String) -> String? {
        var expr = westernDigits(original)
        // نسبة مئوية: «20% من 500» أو «20 بالمئة من 500».
        if normalized.contains("بالمئه") || expr.contains("%")
            || expr.contains("٪") {
            let nums = numbers(in: expr)
            if nums.count >= 2, normalized.contains("من") {
                let result = nums[0] / 100 * nums[1]
                return "يا شيخ: \(format(nums[0]))٪ من \(format(nums[1])) = \(format(result)). حساب محلي على جهازك."
            }
        }
        let wantsMath = ["احسب", "حساب", "ناتج", "يساوي", "كم يساوي",
                         "جمع", "طرح", "ضرب", "قسمه"]
            .contains { normalized.contains($0) }
        for (word, symbol) in [("زائد", "+"), ("ناقص", "-"),
                               ("ضرب", "*"), ("مضروب", "*"),
                               ("قسمة", "/"), ("تقسيم", "/"),
                               ("على", "/"), ("×", "*"), ("÷", "/"),
                               ("x", "*")] {
            expr = expr.replacingOccurrences(of: word, with: " \(symbol) ")
        }
        let allowed = CharacterSet(charactersIn: "0123456789.+-*/() ")
        let cleaned = String(expr.unicodeScalars.filter {
            allowed.contains($0)
        })
        let hasOperator = cleaned.contains(where: { "+-*/".contains($0) })
        let nums = numbers(in: cleaned)
        let explicitMath = wantsMath
            || ["+", "*", "/", "×", "÷", "=", "زائد", "ناقص"]
                .contains { original.contains($0) }
        guard hasOperator, nums.count >= 2, explicitMath else {
            return nil
        }
        var parser = ExpressionParser(text: cleaned)
        guard let value = parser.parse(), parser.atEnd else { return nil }
        return "يا شيخ: \(cleaned.trimmingCharacters(in: .whitespaces)) = \(format(value)). حساب محلي على جهازك، لا ويب ولا كتب."
    }

    /// تحويل وحدات: «حول 5 كيلومتر إلى متر» / «كم متر في 2 كيلو».
    static func convert(normalized: String,
                        original: String) -> String? {
        let units: [(names: [String], factor: Double, label: String)] = [
            (["كيلومتر", "كيلو متر", "كم"], 1000, "متر"),
            (["متر", "امتار", "أمتار"], 1, "متر"),
            (["سنتيمتر", "سم"], 0.01, "متر"),
            (["مليمتر", "ملم"], 0.001, "متر"),
            (["ميل"], 1609.344, "متر"),
            (["طن"], 1000, "كيلوغرام"),
            (["كيلوغرام", "كيلو غرام", "كغم"], 1, "كيلوغرام"),
            (["غرام", "جرام"], 0.001, "كيلوغرام"),
            (["رطل"], 0.453592, "كيلوغرام"),
            (["يوم", "ايام", "أيام"], 86400, "ثانية"),
            (["ساعه", "ساعة", "ساعات"], 3600, "ثانية"),
            (["دقيقه", "دقيقة", "دقائق"], 60, "ثانية"),
            (["ثانيه", "ثانية", "ثواني"], 1, "ثانية"),
            (["لتر"], 1, "لتر"),
            (["مليلتر", "مل"], 0.001, "لتر"),
        ]
        guard normalized.contains("حول") || normalized.contains("كم")
            || normalized.contains("يساوي") else { return nil }
        // حرارة خاصة.
        let nums = numbers(in: original)
        guard let amount = nums.first else { return nil }
        if normalized.contains("مئويه") || normalized.contains("مئوية"),
           normalized.contains("فهرنهايت") {
            return "يا شيخ: \(format(amount)) درجة مئوية = \(format(amount * 9 / 5 + 32)) فهرنهايت."
        }
        if normalized.contains("فهرنهايت"),
           normalized.contains("مئويه") || normalized.contains("مئوية") {
            return "يا شيخ: \(format(amount)) فهرنهايت = \(format((amount - 32) * 5 / 9)) درجة مئوية."
        }
        var found: [(factor: Double, label: String, name: String)] = []
        for unit in units {
            for name in unit.names
            where normalized.contains(LibraryStore.normalized(name)) {
                found.append((unit.factor, unit.label, name))
                break
            }
        }
        // وحدتان من الأساس نفسه: الأولى مصدر والثانية هدف إن اختلفتا.
        let distinct = found.reduce(
            into: [(factor: Double, label: String, name: String)]()
        ) { acc, item in
            if !acc.contains(where: { $0.factor == item.factor }) {
                acc.append(item)
            }
        }
        guard distinct.count >= 2,
              distinct[0].label == distinct[1].label else { return nil }
        let result = amount * distinct[0].factor / distinct[1].factor
        return "يا شيخ: \(format(amount)) \(distinct[0].name) = \(format(result)) \(distinct[1].name). تحويل محلي على جهازك."
    }

    /// تاريخ ووقت الجهاز: «شنو تاريخ اليوم» / «كم الساعة».
    static func dateAnswer(normalized: String) -> String? {
        let wantsDate = ["تاريخ اليوم", "شنو اليوم", "ما اليوم",
                         "اي يوم", "أي يوم", "زماننا", "تاريخنا",
                         "في اي سنه", "في أي سنة", "شنو تاريخنا"]
            .contains { normalized.contains(LibraryStore.normalized($0)) }
        let wantsPlace = ["مكاننا", "وين احنا", "اين نحن", "أين نحن"]
            .contains { normalized.contains(LibraryStore.normalized($0)) }
        let wantsTime = ["كم الساعه", "كم الساعة", "الوقت الان",
                         "الوقت الآن"]
            .contains { normalized.contains($0) }
        guard wantsDate || wantsTime || wantsPlace else { return nil }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "ar")
        formatter.dateStyle = .full
        formatter.timeStyle = wantsTime ? .short : .none
        var answer = "يا شيخ، زماننا بحسب ساعة جهازك الآن: \(formatter.string(from: Date()))."
        if wantsPlace {
            answer += " أما مكاننا فلا أصل إلى موقع جهازك ولا أخمنه؛ قل لي مدينتك أو بلدك فأبحث عن حكامه ونظامه وقوانينه وأخباره الآن بمصادر، وإن قصدت العراق فقل «حكامنا» أو «نظام العراق» فأبحث حالياً لا من ذاكرة قديمة."
        }
        return answer
    }

    /// تلخيص استخراجي: «لخص هذا النص: …» يختار أهم الجمل
    /// بلفظها كما هي ويرتب نقاطها، بلا إعادة صياغة مخترعة.
    static func summarize(normalized: String,
                          original: String) -> String? {
        let triggers = ["لخص هذا النص", "لخص النص", "لخص هذا",
                        "رتب هذه النقاط", "رتب النقاط"]
        guard triggers.contains(where: { normalized.contains($0) })
        else { return nil }
        var body = original
        if let colon = body.firstIndex(of: ":") {
            body = String(body[body.index(after: colon)...])
        } else {
            for trigger in ["لخص هذا النص", "لخص النص", "لخص هذا",
                            "رتب هذه النقاط", "رتب النقاط"] {
                if let range = body.range(of: trigger) {
                    body = String(body[range.upperBound...])
                    break
                }
            }
        }
        body = body.trimmingCharacters(in: .whitespacesAndNewlines)
        guard body.count >= 80 else {
            return "الصق النص بعد «لخص هذا النص:» يا شيخ، فألخصه من لفظه نفسه استخراجياً بلا زيادة من عندي."
        }
        let sentences = body.components(
            separatedBy: CharacterSet(charactersIn: ".؟!؛\n"))
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { $0.count >= 15 }
        guard sentences.count >= 2 else {
            return "النص قصير يا شيخ، هذا لفظه كما هو: «\(String(body.prefix(400)))»."
        }
        let keywords = SheikhMind.keywords(from: body, limit: 8)
        let scored = sentences.enumerated().map { index, sentence in
            let value = LibraryStore.normalized(sentence)
            let hits = keywords.filter { value.contains($0) }.count
            return (index: index, hits: hits, sentence: sentence)
        }
        let picked = scored.sorted { $0.hits > $1.hits }
            .prefix(3).sorted { $0.index < $1.index }
        var lines = ["تلخيص استخراجي من نصك نفسه يا شيخ، الجمل بلفظها لا بصياغتي:"]
        for (offset, item) in picked.enumerated() {
            lines.append("\(offset + 1). \(item.sentence).")
        }
        lines.append("كلماته المفتاحية: \(keywords.joined(separator: "، ")).")
        return lines.joined(separator: "\n")
    }
}

/// محلل تعبير حسابي صغير: أعداد و+ - * / وأقواس وسالب.
struct ExpressionParser {
    let chars: [Character]
    var index = 0
    init(text: String) { chars = Array(text) }
    var atEnd: Bool {
        var i = index
        while i < chars.count, chars[i] == " " { i += 1 }
        return i >= chars.count
    }
    mutating func skipSpaces() {
        while index < chars.count, chars[index] == " " { index += 1 }
    }
    mutating func parse() -> Double? { parseSum() }
    mutating func parseSum() -> Double? {
        guard var value = parseProduct() else { return nil }
        while true {
            skipSpaces()
            guard index < chars.count,
                  chars[index] == "+" || chars[index] == "-" else {
                return value
            }
            let op = chars[index]; index += 1
            guard let next = parseProduct() else { return nil }
            value = op == "+" ? value + next : value - next
        }
    }
    mutating func parseProduct() -> Double? {
        guard var value = parseAtom() else { return nil }
        while true {
            skipSpaces()
            guard index < chars.count,
                  chars[index] == "*" || chars[index] == "/" else {
                return value
            }
            let op = chars[index]; index += 1
            guard let next = parseAtom() else { return nil }
            if op == "/" {
                if next == 0 { return nil }
                value /= next
            } else {
                value *= next
            }
        }
    }
    mutating func parseAtom() -> Double? {
        skipSpaces()
        guard index < chars.count else { return nil }
        if chars[index] == "-" {
            index += 1
            guard let value = parseAtom() else { return nil }
            return -value
        }
        if chars[index] == "(" {
            index += 1
            guard let value = parseSum() else { return nil }
            skipSpaces()
            guard index < chars.count, chars[index] == ")" else {
                return nil
            }
            index += 1
            return value
        }
        var text = ""
        while index < chars.count,
              chars[index].isNumber || chars[index] == "." {
            text.append(chars[index]); index += 1
        }
        return Double(text)
    }
}
