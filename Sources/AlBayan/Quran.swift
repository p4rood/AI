import Combine
import CryptoKit
import Foundation

struct QuranVerse {
    let surah: Int
    let ayah: Int
    /// النص حرفياً كما في ملف Tanzil، لا يُمس.
    let text: String
    /// نسخة بحث مجرّدة منفصلة، لا تحل محل المعروض.
    let search: String
}

/// القرآن الكريم من نص Tanzil العثماني 1.1 وحده، لا ملف مجمع
/// الملك فهد 3.0 ولا خطه. ينزّله التطبيق تلقائياً عند أول تشغيل
/// أو أول حاجة من رابط Tanzil الرسمي، ويحفظ الملف الأصلي حرفياً
/// كما وصل مع كتلة حقوقه وإسناده (CC BY 3.0، نسخ حرفية فقط،
/// بيان المصدر والربط إلى tanzil.net). لا يُغيَّر النص المعروض
/// أبداً؛ البحث بطبقة مجرّدة من الحركات منفصلة تماماً عنه،
/// وملفها المشتق يحمل إشعار الحقوق نفسه. التحقق قبل الاستعمال:
/// بصمة SHA-256 مثبّتة للملف المفحوص، و114 سورة، وتسلسل آيات
/// كامل، والعدد الفعلي في الملف 6236 آية. إن فشل التنزيل أو
/// التحقق ظهر خطأ وزر إعادة، ولا تُخترع آية ولا تُؤخذ من الويب.
@MainActor
final class QuranStore: ObservableObject {
    static let shared = QuranStore()

    nonisolated static let downloadURL =
        "https://tanzil.net/pub/download/index.php?quranType=uthmani&outType=txt-2&marks=true&sajdah=true&rub=true&agree=true"
    /// بصمة الملف كما نُزّل وفُحص فعلياً من الرابط أعلاه.
    nonisolated static let expectedSHA256 =
        "4b91f9e6e8ac645d039e4ed85b3be492e795232a31cd22d668ac58238722e26f"
    nonisolated static let expectedVerses = 6236
    nonisolated static let attribution =
        "نص Tanzil العثماني 1.1 — مشروع Tanzil، tanzil.net — CC BY 3.0. ليس ملف مجمع الملك فهد 3.0 ولا خطه."

    enum State: Equatable {
        case notStarted
        case downloading
        case ready(verses: Int)
        case failed(String)
    }

    @Published private(set) var state: State = .notStarted

    private(set) var verses: [QuranVerse] = []
    /// فهارس ذاكرة العلم للقرآن: آية بمرجعها مباشرة، وكلمة
    /// إلى آياتها، وموضوع وحكم إلى آياتهما. تُبنى مرة عند
    /// التحميل من النص الموثق، فلا مسح 6236 آية في كل سؤال.
    private var verseByRef: [String: QuranVerse] = [:]
    private var wordPostings: [String: [Int]] = [:]
    private var topicPostings: [String: [Int]] = [:]
    private var rulingPostings: [String: [Int]] = [:]
    private var searchCache: [String: [DisplayPassage]] = [:]
    private var loading = false
    private var lastAttempt: Date?

    var isReady: Bool {
        if case .ready = state { return true }
        return false
    }

    var statusText: String {
        switch state {
        case .notStarted:
            return "القرآن: سيُنزَّل نص Tanzil العثماني 1.1 تلقائياً عند أول حاجة."
        case .downloading:
            return "القرآن: ينزّل نص Tanzil العثماني 1.1 ويتحقق منه الآن، والمحادثة تعمل أثناء ذلك."
        case .ready(let count):
            return "القرآن جاهز: \(count) آية في 114 سورة. \(Self.attribution)"
        case .failed(let reason):
            return "القرآن: تعذّر تنزيل نص Tanzil أو التحقق منه: \(reason) لن أخترع آية؛ أعد المحاولة."
        }
    }

    private var directory: URL {
        FileManager.default.urls(for: .documentDirectory,
                                 in: .userDomainMask)[0]
            .appendingPathComponent("AlBayanQuran", isDirectory: true)
    }
    /// الملف الأصلي حرفياً كما وصل، بكتلة حقوقه.
    private var originalURL: URL {
        directory.appendingPathComponent("tanzil-uthmani-1.1.txt")
    }
    /// فهرس بحث مشتق منفصل، يحمل إشعار الحقوق في أوله.
    private var indexURL: URL {
        directory.appendingPathComponent("quran-search-index.tsv")
    }

    /// أول تشغيل أو أول حاجة: نسخة محلية موثقة إن وجدت، وإلا
    /// تنزيل تلقائي. لا يحجب المحادثة؛ يُستدعى في الخلفية.
    func ensureLoaded() async {
        if isReady || loading { return }
        // فشل قريب لا يُعاد في كل سؤال؛ زر الإعادة فوري دائماً.
        if case .failed = state, let lastAttempt,
           Date().timeIntervalSince(lastAttempt) < 60 { return }
        lastAttempt = Date()
        loading = true
        defer { loading = false }
        if let data = try? Data(contentsOf: originalURL),
           let parsed = Self.verifiedVerses(from: data) {
            verses = parsed
            buildKnowledgeIndexes()
            state = .ready(verses: parsed.count)
            return
        }
        await download()
    }

    /// إعادة صريحة بعد فشل، من زر الواجهة.
    func retry() async {
        if loading { return }
        lastAttempt = Date()
        loading = true
        defer { loading = false }
        await download()
    }

    private func download() async {
        state = .downloading
        do {
            guard let url = URL(string: Self.downloadURL) else {
                throw URLError(.badURL)
            }
            let (downloaded, response) =
                try await URLSession.shared.download(from: url)
            if let http = response as? HTTPURLResponse,
               !(200..<300).contains(http.statusCode) {
                throw URLError(.badServerResponse)
            }
            let data = try Data(contentsOf: downloaded)
            try? FileManager.default.removeItem(at: downloaded)
            guard let parsed = Self.verifiedVerses(from: data) else {
                state = .failed(
                    "الملف الواصل لم يطابق البصمة أو عدد السور والآيات المثبت، فلم أستعمله.")
                return
            }
            try FileManager.default.createDirectory(
                at: directory, withIntermediateDirectories: true)
            // الأصلي حرفياً كما وصل، بلا أي تعديل.
            try data.write(to: originalURL, options: .atomic)
            writeSearchIndex(parsed)
            verses = parsed
            buildKnowledgeIndexes()
            state = .ready(verses: parsed.count)
        } catch {
            state = .failed(error.localizedDescription)
        }
    }

    private func buildKnowledgeIndexes() {
        verseByRef.removeAll(); wordPostings.removeAll()
        topicPostings.removeAll(); rulingPostings.removeAll()
        searchCache.removeAll()
        for (index, verse) in verses.enumerated() {
            verseByRef["\(verse.surah):\(verse.ayah)"] = verse
            var seen: Set<String> = []
            for word in verse.search.components(
                separatedBy: CharacterSet.alphanumerics.inverted)
            where word.count >= 2 && !seen.contains(word) {
                seen.insert(word)
                wordPostings[word, default: []].append(index)
            }
            for topic in SheikhKnowledge.topicIDs(in: verse.search) {
                topicPostings[topic, default: []].append(index)
            }
            for ruling in SheikhKnowledge.rulingIDs(in: verse.search) {
                rulingPostings[ruling, default: []].append(index)
            }
        }
    }

    /// آيات موضوع أو حكم من فهرس ذاكرة العلم مباشرة.
    func knowledgeVerses(topic: String? = nil, ruling: String? = nil,
                limit: Int = 5) -> [DisplayPassage] {
        var indexes: [Int] = []
        if let topic { indexes += topicPostings[topic] ?? [] }
        if let ruling { indexes += rulingPostings[ruling] ?? [] }
        var seen: Set<Int> = []
        return indexes.filter { seen.insert($0).inserted }
            .prefix(limit).map { Self.display(verses[$0]) }
    }

    /// فهرس مشتق منفصل: سورة وآية ونص مجرّد للبحث فقط،
    /// مع إشعار حقوق Tanzil في أوله كما تشترط رخصته.
    private func writeSearchIndex(_ parsed: [QuranVerse]) {
        var lines = [
            "# Derived search index only; displayed text is the verbatim original file.",
            "# Tanzil Quran Text (Uthmani, Version 1.1), Copyright (C) Tanzil Project,",
            "# License: Creative Commons Attribution 3.0, source: tanzil.net",
        ]
        lines += parsed.map { "\($0.surah)\t\($0.ayah)\t\($0.search)" }
        try? lines.joined(separator: "\n")
            .write(to: indexURL, atomically: true, encoding: .utf8)
    }

    /// التحقق الكامل: بصمة، وكتلة حقوق، و114 سورة، وتسلسل آيات
    /// بلا فجوة، والعدد الفعلي. أي خلل يعيد nil فلا يُستعمل الملف.
    nonisolated static func verifiedVerses(from data: Data) -> [QuranVerse]? {
        let digest = SHA256.hash(data: data)
            .map { String(format: "%02x", $0) }.joined()
        guard digest == expectedSHA256,
              let text = String(data: data, encoding: .utf8),
              text.contains("Tanzil Quran Text (Uthmani, Version 1.1)"),
              text.contains("Creative Commons Attribution 3.0")
        else { return nil }
        var parsed: [QuranVerse] = []
        parsed.reserveCapacity(expectedVerses)
        var previousSurah = 0
        var previousAyah = 0
        for line in text.split(separator: "\n", omittingEmptySubsequences: false) {
            if line.isEmpty || line.hasPrefix("#") { continue }
            let parts = line.split(separator: "|", maxSplits: 2,
                                   omittingEmptySubsequences: false)
            guard parts.count == 3,
                  let surah = Int(parts[0]),
                  let ayah = Int(parts[1]),
                  !parts[2].isEmpty else { return nil }
            if ayah == 1 {
                guard surah == previousSurah + 1 else { return nil }
            } else {
                guard surah == previousSurah,
                      ayah == previousAyah + 1 else { return nil }
            }
            previousSurah = surah
            previousAyah = ayah
            let verseText = String(parts[2])
            parsed.append(QuranVerse(
                surah: surah, ayah: ayah, text: verseText,
                search: QuranText.searchNormalized(verseText)))
        }
        guard parsed.count == expectedVerses,
              previousSurah == 114,
              Set(parsed.map { $0.surah }).count == 114
        else { return nil }
        return parsed
    }

    func verse(surah: Int, ayah: Int) -> DisplayPassage? {
        guard let verse = verseByRef["\(surah):\(ayah)"]
        else { return nil }
        return Self.display(verse)
    }

    /// بحث موضوعي في الآيات بطبقة البحث المجرّدة وحدها؛ المعروض
    /// حرفي دائماً. القرآن مصدر الدين الأول، فيتقدم نتائج الكتب.
    func search(_ query: String, limit: Int = 5) -> [DisplayPassage] {
        guard isReady else { return [] }
        let extraStop: Set<String> = [
            "ايه", "ايات", "سوره", "القران", "قران", "هات", "اذكر",
            "اكتب", "اقرا", "نص", "قال", "تعالي", "الله",
        ]
        let tokens = LibraryStore.tokens(query)
            .filter { !extraStop.contains($0) }
        guard !tokens.isEmpty else { return [] }
        let cacheKey = tokens.sorted().joined(separator: " ")
            + "|\(limit)"
        if let cached = searchCache[cacheKey] { return cached }
        let groups = PrivateBrain.queryGroups(tokens)
        let required = max(1, (groups.count + 1) / 2)
        // مرشحون من فهرس الكلمات والموضوعات والأحكام فقط،
        // لا مسح المصحف كله؛ الدرجة بعدها كما كانت.
        var candidateIndexes: Set<Int> = []
        for group in groups {
            for form in group {
                for (word, postings) in wordPostings
                where PrivateBrain.wordMatches(word, form: form) {
                    candidateIndexes.formUnion(postings)
                }
            }
        }
        let normalizedQuery = QuranText.searchNormalized(query)
        for topic in SheikhKnowledge.topicIDs(in: normalizedQuery) {
            candidateIndexes.formUnion(topicPostings[topic] ?? [])
        }
        for ruling in SheikhKnowledge.rulingIDs(in: normalizedQuery) {
            candidateIndexes.formUnion(rulingPostings[ruling] ?? [])
        }
        var scored: [(Double, QuranVerse)] = []
        for index in candidateIndexes {
            let verse = verses[index]
            var matchedGroups = 0
            var hits = 0
            let verseWords = PrivateBrain.haystackWords(verse.search,
                                                        groups: groups)
            for group in groups {
                let best = group.map { form in
                    PrivateBrain.shortRoot(form).count <= 3
                        ? verseWords.filter {
                            PrivateBrain.wordMatches($0, form: form)
                        }.count
                        : PrivateBrain.occurrences(of: form,
                                                   in: verse.search)
                }.max() ?? 0
                if best > 0 {
                    matchedGroups += 1
                    hits += min(best, 5)
                }
            }
            guard matchedGroups >= required else { continue }
            let coverage = Double(matchedGroups) / Double(groups.count)
            scored.append((coverage * 100 + Double(hits), verse))
        }
        let result = scored.sorted { $0.0 > $1.0 }
            .prefix(limit).map { Self.display($0.1) }
        if searchCache.count > 96 { searchCache.removeAll() }
        searchCache[cacheKey] = result
        return result
    }

    nonisolated static func display(_ verse: QuranVerse) -> DisplayPassage {
        DisplayPassage(
            id: "quran-\(verse.surah)-\(verse.ayah)",
            bookID: "quran-tanzil",
            bookTitle: "القرآن الكريم — Tanzil العثماني 1.1",
            locator: "سورة \(surahName(verse.surah))، الآية \(verse.ayah) (\(verse.surah):\(verse.ayah))",
            heading: attribution,
            text: verse.text,
            category: .trusted, provisional: false)
    }

    nonisolated static func surahName(_ number: Int) -> String {
        guard (1...114).contains(number) else { return "\(number)" }
        return surahNames[number - 1]
    }

    /// عدد آيات كل سورة، مجموعه 6236 كما في ملف Tanzil
    /// الموثق؛ به يُرفض مرجع مستحيل مثل 2:999 أو 114:286
    /// فلا يصير رابطاً ولا مدخل فهرس.
    nonisolated static let ayahCounts: [Int] = [
        7, 286, 200, 176, 120, 165, 206, 75, 129, 109,
        123, 111, 43, 52, 99, 128, 111, 110, 98, 135,
        112, 78, 118, 64, 77, 227, 93, 88, 69, 60,
        34, 30, 73, 54, 45, 83, 182, 88, 75, 85,
        54, 53, 89, 59, 37, 35, 38, 29, 18, 45,
        60, 49, 62, 55, 78, 96, 29, 22, 24, 13,
        14, 11, 11, 18, 12, 12, 30, 52, 52, 44,
        28, 28, 20, 56, 40, 31, 50, 40, 46, 42,
        29, 19, 36, 25, 22, 17, 19, 26, 30, 20,
        15, 21, 11, 8, 8, 19, 5, 8, 8, 11,
        11, 8, 3, 9, 5, 4, 7, 3, 6, 3,
        5, 4, 5, 6,
    ]

    nonisolated static func isValidVerse(surah: Int, ayah: Int) -> Bool {
        (1...114).contains(surah) && ayah >= 1
            && ayah <= ayahCounts[surah - 1]
    }

    /// آية بمرجعها «سورة:آية» من النص الموثق المحمل وحده،
    /// لربط استشهاد كتاب بها؛ nil إن لم يُحمَّل القرآن بعد
    /// أو لم يوجد المرجع، فلا تُخترع آية.
    func verseDisplay(ref: String) -> DisplayPassage? {
        verseByRef[ref].map(Self.display)
    }

    /// رقم سورة من اسمها كما يقوله المستخدم، بمطابقة كلمات
    /// كاملة متتالية بعد التجريد، فلا تلتقط «يس» من «ليس»
    /// ولا «ص» من أي كلمة فيها صاد.
    nonisolated static func surahNumber(named raw: String) -> Int? {
        let words = QuranText.searchNormalized(raw)
            .components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
        for (index, name) in surahNames.enumerated() {
            let nameWords = QuranText.searchNormalized(name)
                .components(separatedBy: CharacterSet.alphanumerics.inverted)
                .filter { !$0.isEmpty }
            guard !nameWords.isEmpty, nameWords.count <= words.count
            else { continue }
            for start in 0...(words.count - nameWords.count)
            where Array(words[start..<(start + nameWords.count)]) == nameWords {
                return index + 1
            }
        }
        return nil
    }

    nonisolated static let surahNames: [String] = [
        "الفاتحة", "البقرة", "آل عمران", "النساء", "المائدة",
        "الأنعام", "الأعراف", "الأنفال", "التوبة", "يونس",
        "هود", "يوسف", "الرعد", "إبراهيم", "الحجر",
        "النحل", "الإسراء", "الكهف", "مريم", "طه",
        "الأنبياء", "الحج", "المؤمنون", "النور", "الفرقان",
        "الشعراء", "النمل", "القصص", "العنكبوت", "الروم",
        "لقمان", "السجدة", "الأحزاب", "سبأ", "فاطر",
        "يس", "الصافات", "ص", "الزمر", "غافر",
        "فصلت", "الشورى", "الزخرف", "الدخان", "الجاثية",
        "الأحقاف", "محمد", "الفتح", "الحجرات", "ق",
        "الذاريات", "الطور", "النجم", "القمر", "الرحمن",
        "الواقعة", "الحديد", "المجادلة", "الحشر", "الممتحنة",
        "الصف", "الجمعة", "المنافقون", "التغابن", "الطلاق",
        "التحريم", "الملك", "القلم", "الحاقة", "المعارج",
        "نوح", "الجن", "المزمل", "المدثر", "القيامة",
        "الإنسان", "المرسلات", "النبأ", "النازعات", "عبس",
        "التكوير", "الانفطار", "المطففين", "الانشقاق", "البروج",
        "الطارق", "الأعلى", "الغاشية", "الفجر", "البلد",
        "الشمس", "الليل", "الضحى", "الشرح", "التين",
        "العلق", "القدر", "البينة", "الزلزلة", "العاديات",
        "القارعة", "التكاثر", "العصر", "الهمزة", "الفيل",
        "قريش", "الماعون", "الكوثر", "الكافرون", "النصر",
        "المسد", "الإخلاص", "الفلق", "الناس",
    ]
}

/// تجريد بحثي أقوى من تطبيع الكتب: ينزع حركات القرآن وعلامات
/// الوقف والسجدة والربع والألفات الفوقية من نسخة البحث وحدها،
/// فلا يمس النص المعروض حرفياً أبداً.
enum QuranText {
    nonisolated static func searchNormalized(_ text: String) -> String {
        var scalars: [UnicodeScalar] = []
        scalars.reserveCapacity(text.unicodeScalars.count)
        for scalar in text.unicodeScalars {
            switch scalar.value {
            case 0x064B...0x065F, 0x06D6...0x06ED,
                 0x0640, 0x0654, 0x0655:
                continue
            case 0x0670:
                // الألف الفوقية ألف في البحث: ٱلْعَٰلَمِينَ ← العالمين.
                scalars.append("ا")
            case 0x0671, 0x0622, 0x0623, 0x0625:
                scalars.append("ا")
            case 0x0649:
                scalars.append("ي")
            case 0x0629:
                scalars.append("ه")
            default:
                scalars.append(scalar)
            }
        }
        var value = LibraryStore.normalized(
            String(String.UnicodeScalarView(scalars)))
        // رسم عثماني بواو مكان ألف: الصلوٰة/الزكوٰة/الحيوٰة
        // والربوٰا، تُقابل في نسخة البحث وحدها بصيغة السؤال.
        value = value.replacingOccurrences(of: "واه", with: "اه")
        value = value.replacingOccurrences(of: "واا", with: "ا")
        return value
    }
}
