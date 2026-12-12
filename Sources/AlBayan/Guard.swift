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
