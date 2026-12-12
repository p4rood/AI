import Foundation

/// روابط OpenITI مثبتة بالتزام وفُحصت أحجامها وبصماتها في DATA-CHECK.md.
/// كل نص مؤقت غير مدقق وغير مشكول، ولا يسمى باسم الطبعة المطبوعة المرشحة.
enum Catalog {
    /// القرآن من Tanzil وحده؛ حزمة مجمع الملك فهد المحجوبة لا تُرفع.
    static let quranDisclosure =
        "القرآن هنا نص Tanzil العثماني 1.1 من tanzil.net، CC BY 3.0 بنسخ حرفية وإسناد، يُنزَّل تلقائياً أول تشغيل ويُحفظ أصله حرفياً. ليس ملف مجمع الملك فهد 3.0 ولا خطه، وحزمته المحجوبة لم تُرفع."

    static let books: [CatalogBook] = [
        CatalogBook(
            id: "quran-tanzil", title: "القرآن الكريم — Tanzil العثماني 1.1",
            author: "مشروع Tanzil، tanzil.net — CC BY 3.0، نسخ حرفية مع الإسناد. ليس ملف مجمع الملك فهد 3.0 ولا خطه",
            aliases: ["القرآن", "المصحف", "Tanzil", "تنزيل"],
            files: [],
            blockedReason: nil),
        CatalogBook(
            id: "tabari", title: "جامع البيان عن تأويل آي القرآن",
            author: "الطبري — ملف OpenITI قيد العمل، ترويسته التركي/دار هجر، غير مدقق",
            aliases: ["الطبري", "جامع البيان", "تفسير الطبري"],
            files: [CatalogFile(label: "جامع البيان", url: "https://raw.githubusercontent.com/OpenITI/0325AH/515c48147f3da852f6c2a0a8edc3f703a206a335/data/0310Tabari/0310Tabari.JamicBayan/0310Tabari.JamicBayan.Shamela0007798-ara1.inProgress")],
            blockedReason: nil),
        CatalogBook(
            id: "fath-al-bari", title: "فتح الباري وهدي الساري",
            author: "ابن حجر — دار المعرفة/الخطيب بحسب الترويسة، بلا عناوين أبواب، غير مدقق",
            aliases: ["فتح الباري", "هدي الساري", "شرح البخاري", "ابن حجر"],
            files: [
                CatalogFile(label: "هدي الساري", url: "https://raw.githubusercontent.com/OpenITI/0875AH/84bcccb29e25e83b29d8a662c20a088d0d278a43/data/0852IbnHajarCasqalani/0852IbnHajarCasqalani.MuqaddimatFathBari/0852IbnHajarCasqalani.MuqaddimatFathBari.JK000136-ara1"),
                CatalogFile(label: "فتح الباري", url: "https://raw.githubusercontent.com/OpenITI/0875AH/84bcccb29e25e83b29d8a662c20a088d0d278a43/data/0852IbnHajarCasqalani/0852IbnHajarCasqalani.FathBari/0852IbnHajarCasqalani.FathBari.JK000166-ara1"),
            ],
            blockedReason: nil),
        CatalogBook(
            id: "bukhari", title: "صحيح البخاري",
            author: "البخاري — البغا/دار ابن كثير 1407هـ بحسب الترويسة، لا السلطانية، غير مدقق",
            aliases: ["البخاري", "صحيح البخاري"],
            files: [CatalogFile(label: "صحيح البخاري", url: "https://raw.githubusercontent.com/OpenITI/0275AH/bcd338b0a4d98cfda90ff189320ddc4142e0f992/data/0256Bukhari/0256Bukhari.Sahih/0256Bukhari.Sahih.JK000110-ara1.completed")],
            blockedReason: nil),
        CatalogBook(
            id: "muslim", title: "صحيح مسلم",
            author: "مسلم — دار إحياء التراث بحسب الترويسة، صفحاته مضطربة، غير مدقق",
            aliases: ["مسلم", "صحيح مسلم"],
            files: [CatalogFile(label: "صحيح مسلم", url: "https://raw.githubusercontent.com/OpenITI/0275AH/bcd338b0a4d98cfda90ff189320ddc4142e0f992/data/0261Muslim/0261Muslim.Sahih/0261Muslim.Sahih.Shamela0001727-ara1.mARkdown")],
            blockedReason: nil),
        CatalogBook(
            id: "tawhid", title: "كتاب التوحيد",
            author: "محمد بن عبد الوهاب — مطابع الرياض بحسب الترويسة، غير مدقق",
            aliases: ["كتاب التوحيد", "التوحيد"],
            files: [CatalogFile(label: "كتاب التوحيد", url: "https://raw.githubusercontent.com/OpenITI/1225AH/4ec30fc763750fc1233d3774c4416b28c5c8b886/data/1206IbnCabdWahhab/1206IbnCabdWahhab.Tawhid/1206IbnCabdWahhab.Tawhid.JK006870-ara1")],
            blockedReason: nil),
        CatalogBook(
            id: "wasitiyah", title: "العقيدة الواسطية",
            author: "ابن تيمية — ابن مانع 1412هـ، وفي آخر الملف سطر شارد، غير مدقق",
            aliases: ["الواسطية", "العقيدة الواسطية", "ابن تيمية"],
            files: [CatalogFile(label: "العقيدة الواسطية", url: "https://raw.githubusercontent.com/OpenITI/0750AH/ba5be3fa48bd0787c636982937df1a3da102b5af/data/0728IbnTaymiyya/0728IbnTaymiyya.CaqidaWasitiyya/0728IbnTaymiyya.CaqidaWasitiyya.JK000359-ara1")],
            blockedReason: nil),
        CatalogBook(
            id: "alam-al-sunnah", title: "أعلام السنة المنشورة",
            author: "حافظ الحكمي",
            aliases: ["أعلام السنة", "الحكمي"],
            files: [],
            blockedReason: "محجوب عاماً: لا مصدر رقمي مشروع كافٍ بترخيص واضح. يمكن إرفاق نسخة مشروعة تملكها PDF محلياً."),
    ]
}
